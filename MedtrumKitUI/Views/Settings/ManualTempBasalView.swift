import LoopKit
import LoopKitUI
import SwiftUI

struct ManualTempBasalView: View {
    @Environment(\.appName) private var appName
    @ObservedObject var viewModel: ManualTempBasalViewModel

    private static let resourceBundle = Bundle(for: MedtrumKitHUDProvider.self)

    private static let rateFormatter: QuantityFormatter = {
        let formatter = QuantityFormatter(for: .internationalUnitsPerHour)
        formatter.numberFormatter.minimumFractionDigits = 2
        return formatter
    }()

    var body: some View {
        VStack {
            List {
                Section {
                    HStack {
                        Text("Rate", bundle: Self.resourceBundle, comment: "Label text for basal rate summary")
                        Spacer()
                        Text(String(
                            format: String(
                                localized: "%@ for %@",
                                bundle: Self.resourceBundle,
                                comment: "Summary string for temporary basal rate configuration page"
                            ),
                            Self.rateFormatter.string(from: LoopQuantity(unit: .internationalUnitsPerHour, doubleValue: viewModel.selectedRate)) ?? "",
                            DurationWheelPicker.localizedString(from: viewModel.selectedDuration)
                        ))
                    }
                    HStack {
                        QuantityPicker(
                            value: $viewModel.selectedRate.withUnit(.internationalUnitsPerHour),
                            unit: .internationalUnitsPerHour,
                            selectableValues: viewModel.allowedRates,
                            formatter: Self.rateFormatter.numberFormatter,
                            accessibilityLabel: NSLocalizedString("Rate", bundle: Self.resourceBundle, comment: "Label text for basal rate summary")
                        )

                        DurationWheelPicker(
                            duration: $viewModel.selectedDuration,
                            selectableDurations: viewModel.allowedDurations
                        )
                    }
                    .frame(height: 216)
                    .disabled(viewModel.enacting)
                } footer: {
                    Text(
                        String(
                            format:
                            String(
                                localized: "%@ will not automatically adjust your insulin delivery until the temporary basal rate finishes or is canceled.",
                                bundle: Self.resourceBundle,
                                comment: "Description text on manual temp basal action sheet"
                            ),
                            appName
                        )
                    )
                }
            }

            if let error = viewModel.error {
                Text(error)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.red)
            }
            Button(action: viewModel.enact) {
                HStack(alignment: .center, spacing: 10) {
                    if viewModel.enactingBolus {
                        ActivityIndicator()
                        Text("Bolus in progress...", bundle: Self.resourceBundle, comment: "Button text for setting manual temporary basal rate")
                    } else if viewModel.enacting {
                        ActivityIndicator()
                    } else {
                        Text("Set Manual Temp Basal", bundle: Self.resourceBundle, comment: "Button text for setting manual temporary basal rate")
                    }
                }
            }
            .buttonStyle(ActionButtonStyle(.primary))
            .disabled(viewModel.enacting || viewModel.enactingBolus)
            .padding()
        }
    }
}
