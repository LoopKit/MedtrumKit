import LoopKit
@testable import MedtrumKit
import XCTest

private final class FakeBluetoothManager: BluetoothManager {
    var pendingConnects: [(MedtrumConnectError?) -> Void] = []
    var writeResults: [MedtrumWriteResult<Any>] = []
    var writes = 0
    var sessionRestarts = 0

    override func restartSession() {
        sessionRestarts += 1
    }

    override func ensureConnected(_ completion: @escaping (MedtrumConnectError?) -> Void) {
        DispatchQueue.main.async { self.pendingConnects.append(completion) }
    }

    override func write(_: any MedtrumBasePacketProtocol) -> MedtrumWriteResult<Any> {
        writes += 1
        return writeResults.isEmpty ? .success(data: ()) : writeResults.removeFirst()
    }
}

final class EnactBolusTests: XCTestCase {
    private var pumpManager: MedtrumPumpManager!
    private var bluetooth: FakeBluetoothManager!

    override func setUp() {
        let state = MedtrumPumpState(nil)
        state.pumpState = .active
        state.patchSessionEnded = false
        bluetooth = FakeBluetoothManager(knownPeripheralIdentifier: nil, restoresState: false)
        pumpManager = MedtrumPumpManager(state: state, bluetooth: bluetooth)
    }

    private func waitForConnects(_ count: Int) {
        let predicate = NSPredicate { _, _ in self.bluetooth.pendingConnects.count == count }
        wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: nil)], timeout: 2)
    }

    // tomacs, jbr7rr/MedtrumKit#216: a remote bolus and an SMB in the same second
    func testSecondBolusWhileFirstIsBeingSentIsRejectedAndFirstIsKept() {
        let first = expectation(description: "first bolus")
        pumpManager.enactBolus(doseId: UUID(), units: 2.8, activationType: .manualNoRecommendation) { error in
            XCTAssertNil(error)
            first.fulfill()
        }

        let second = expectation(description: "second bolus")
        pumpManager.enactBolus(doseId: UUID(), units: 0.3, activationType: .automatic) { error in
            guard case let .deviceState(deviceError)? = error,
                  case .isBolussing? = deviceError as? MedtrumConnectError
            else {
                return XCTFail("Expected isBolussing, got \(String(describing: error))")
            }
            second.fulfill()
        }
        wait(for: [second], timeout: 1)

        waitForConnects(1)
        DispatchQueue.global().async { self.bluetooth.pendingConnects[0](nil) }
        wait(for: [first], timeout: 2)

        XCTAssertEqual(bluetooth.writes, 1)
        XCTAssertEqual(pumpManager.state.bolusDose?.value, 2.8)
        XCTAssertEqual(pumpManager.state.bolusState, .inProgress)
    }

    func testFailedBolusReleasesTheClaimWithoutRecordingADose() {
        bluetooth.writeResults = [.failure(error: .invalidResponse(code: 8))]
        let failed = expectation(description: "failed bolus")
        pumpManager.enactBolus(doseId: UUID(), units: 1, activationType: .manualNoRecommendation) { error in
            XCTAssertNotNil(error)
            failed.fulfill()
        }
        waitForConnects(1)
        DispatchQueue.global().async { self.bluetooth.pendingConnects[0](nil) }
        wait(for: [failed], timeout: 2)
        XCTAssertNil(pumpManager.state.bolusDose)

        let retried = expectation(description: "retried bolus")
        pumpManager.enactBolus(doseId: UUID(), units: 1, activationType: .manualNoRecommendation) { error in
            XCTAssertNil(error)
            retried.fulfill()
        }
        waitForConnects(2)
        DispatchQueue.global().async { self.bluetooth.pendingConnects[1](nil) }
        wait(for: [retried], timeout: 2)
        XCTAssertEqual(pumpManager.state.bolusDose?.value, 1)
    }

    private func enactBolus(units: Double, result: MedtrumWriteResult<Any>) -> PumpManagerError? {
        bluetooth.writeResults = [result]
        let connects = bluetooth.pendingConnects.count
        let done = expectation(description: "bolus")
        var bolusError: PumpManagerError?
        pumpManager.enactBolus(doseId: UUID(), units: units, activationType: .manualNoRecommendation) { error in
            bolusError = error
            done.fulfill()
        }
        waitForConnects(connects + 1)
        DispatchQueue.global().async { self.bluetooth.pendingConnects[connects](nil) }
        wait(for: [done], timeout: 2)
        return bolusError
    }

    private func reconnect(bolus: BolusData?) {
        StateSyncer.sync(
            syncResponse: SynchronizePacketResponse(state: .active, bolus: bolus, activeAlarms: []),
            state: pumpManager.state,
            pumpManager: pumpManager,
            duringReconnect: true,
            fullSync: true
        )
    }

    // The patch can have started the bolus: a failure would invite a second one, and it has to count as IOB
    func testUnansweredBolusIsUncertainAndRecorded() {
        for error in [MedtrumWriteError.timeout, .invalidData, .noData] {
            setUp()
            guard case .uncertainDelivery? = enactBolus(units: 2, result: .failure(error: error)) else {
                XCTFail("Expected uncertainDelivery for \(error)")
                continue
            }
            XCTAssertEqual(pumpManager.state.bolusDose?.value, 2)
            XCTAssertEqual(bluetooth.sessionRestarts, 1)
        }
    }

    func testBolusThatWasNotSentOrWasRefusedIsAFailure() {
        for error in [MedtrumWriteError.noManager, .noWriteCharacteristic, .alreadyRunning, .invalidResponse(code: 8)] {
            setUp()
            guard case .communication? = enactBolus(units: 2, result: .failure(error: error)) else {
                XCTFail("Expected communication for \(error)")
                continue
            }
            XCTAssertNil(pumpManager.state.bolusDose)
            XCTAssertEqual(bluetooth.sessionRestarts, 0)
        }
    }

    func testNoSecondBolusWhileTheFirstIsUnanswered() {
        _ = enactBolus(units: 2, result: .failure(error: .timeout))

        let second = expectation(description: "second bolus")
        pumpManager.enactBolus(doseId: UUID(), units: 2, activationType: .manualNoRecommendation) { error in
            guard case .deviceState? = error else {
                return XCTFail("Expected deviceState, got \(String(describing: error))")
            }
            second.fulfill()
        }
        wait(for: [second], timeout: 1)
        XCTAssertEqual(bluetooth.writes, 1)
    }

    func testReconnectSettlesAnUnansweredBolus() {
        _ = enactBolus(units: 2, result: .failure(error: .timeout))
        let dose = pumpManager.state.bolusDose

        reconnect(bolus: BolusData(type: 1, completed: false, delivered: 0.5))
        XCTAssertEqual(pumpManager.state.bolusDose?.deliveredUnits, 0.5)

        reconnect(bolus: BolusData(type: 1, completed: true, delivered: 1.2))
        XCTAssertEqual(dose?.deliveredUnits, 1.2)
        XCTAssertNil(pumpManager.state.bolusDose)
    }

    func testReconnectWithoutBolusStatusCountsAnUnansweredBolusInFull() {
        _ = enactBolus(units: 2, result: .failure(error: .timeout))
        let dose = pumpManager.state.bolusDose

        reconnect(bolus: nil)
        XCTAssertEqual(dose?.deliveredUnits, 2)
        XCTAssertNil(pumpManager.state.bolusDose)
    }
}
