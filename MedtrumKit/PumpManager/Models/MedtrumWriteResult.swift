enum MedtrumWriteResult<T> {
    case success(data: T)
    case failure(error: MedtrumWriteError)
}

enum MedtrumWriteError: LocalizedError {
    case timeout
    case alreadyRunning
    case noData
    case invalidData
    case invalidResponse(code: UInt16)
    case noManager
    case noWriteCharacteristic

    /// Whether the patch can have received, and acted on, the command despite this error.
    /// False only when the command was never sent, or when the patch answered that it refused it.
    var commandMayHaveBeenReceived: Bool {
        switch self {
        case .invalidData,
             .noData,
             .timeout:
            return true
        case .alreadyRunning,
             .invalidResponse,
             .noManager,
             .noWriteCharacteristic:
            return false
        }
    }

    public var errorDescription: String {
        switch self {
        case .timeout:
            return "A command timeout is hit"
        case .alreadyRunning:
            return "A command is already running"
        case .noData:
            return "No data"
        case .invalidData:
            return "Invalid data received"
        case let .invalidResponse(code):
            return "Invalid response code: \(code)"
        case .noManager:
            return "No peripheral manager"
        case .noWriteCharacteristic:
            return "No write characteristic. Device might be disconnected"
        }
    }
}
