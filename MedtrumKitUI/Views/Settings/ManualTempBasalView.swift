import LoopKit
import LoopKitUI
import SwiftUI

struct ManualTempBasalView: View {
    @Environment(\.appName) private var appName
    @ObservedObject var viewModel: ManualTempBasalViewModel

    private static let rateFormatter: NumberFormatter = {
        let formatter = QuantityFormatter(for: .internationalUnitsPerHour).numberFormatter
        formatter.minimumFractionDigits = 2
        return formatter
    }()

    var body: some View {
        VStack {
            List {
                Section {
                    HStack {
                        Text("Rate", comment: "Label text for basal rate summary")
                        Spacer()
                        Text(String(
                            format: String(
                                localized: "%@ for %@",
                                comment: "Summary string for temporary basal rate configuration page"
                            ),
                            viewModel.rateFormatter(for: viewModel.selectedRate),
                            DurationWheelPicker.localizedString(from: viewModel.selectedDuration)
                        ))
                    }
                    HStack {
                        QuantityPicker(
                            value: $viewModel.selectedRate.withUnit(.internationalUnitsPerHour),
                            unit: .internationalUnitsPerHour,
                            selectableValues: viewModel.allowedRates,
                            formatter: Self.rateFormatter
                        )
                        .accessibilityLabel(Text("Rate", comment: "Label text for basal rate summary"))

                        DurationWheelPicker(
                            duration: $viewModel.selectedDuration,
                            selectableDurations: viewModel.allowedDurations
                        )
                        .accessibilityLabel(Text("Duration", comment: "Label for temporary basal duration"))
                    }
                    .frame(height: 216)
                    .disabled(viewModel.enacting)
                } footer: {
                    Text(
                        String(
                            format:
                            String(
                                localized: "%@ will not automatically adjust your insulin delivery until the temporary basal rate finishes or is canceled.",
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
                        Text("Bolus in progress...", comment: "Button text for setting manual temporary basal rate")
                    } else if viewModel.enacting {
                        ActivityIndicator()
                    } else {
                        Text("Set Manual Temp Basal", comment: "Button text for setting manual temporary basal rate")
                    }
                }
            }
            .buttonStyle(ActionButtonStyle(.primary))
            .disabled(viewModel.enacting || viewModel.enactingBolus)
            .padding()
        }
    }
}
