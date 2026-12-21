import SwiftUI
import CoreBluetooth

/// Centered device picker dialog (not a full-screen sheet).
struct DevicePickerView: View {
    @ObservedObject var viewModel: MainViewModel

    private let dialogCorner: CGFloat = 16
    private let cancelCorner: CGFloat = 10
    private let headerGray = Color(white: 0.92)
    private let separator = Color(white: 0.82)
    /// Same as Certificate list names / other CBAP rows.
    private let deviceNameFont = Font.system(size: 16, weight: .semibold)
    /// Same as Scan Device in `CBAPSplitActionRow`.
    private let actionButtonFont = Font.system(size: 13, weight: .bold)

    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture {
                    viewModel.dismissDevicePicker()
                }

            VStack(spacing: 0) {
                Text("Tap the device you wish to connect")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundColor(CBAPStyle.title)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 20)
                    .padding(.top, 20)
                    .padding(.bottom, 16)
                    .background(headerGray)

                fullWidthLine

                Text("DEVICE LIST")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(CBAPStyle.titleSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.top, 14)
                    .padding(.bottom, 10)

                fullWidthLine

                ScrollView {
                    LazyVStack(spacing: 0) {
                        if viewModel.discoveredPeripherals.isEmpty {
                            HStack(spacing: 10) {
                                ProgressView()
                                Text("Scanning for CBAP devices…")
                                    .font(.subheadline)
                                    .foregroundColor(CBAPStyle.titleSecondary)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 20)
                            .padding(.vertical, 18)

                            fullWidthLine
                        } else {
                            ForEach(Array(viewModel.discoveredPeripherals.enumerated()), id: \.element.identifier) { _, peripheral in
                                Button {
                                    viewModel.onDeviceSelected(peripheral)
                                } label: {
                                    HStack(spacing: 12) {
                                        Image("BTMedium")
                                            .resizable()
                                            .scaledToFit()
                                            .frame(width: 36, height: 36)

                                        Text(displayTitle(for: peripheral))
                                            .font(deviceNameFont)
                                            .foregroundColor(CBAPStyle.title)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)

                                        Spacer(minLength: 0)
                                    }
                                    .padding(.horizontal, 20)
                                    .padding(.vertical, 14)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                fullWidthLine
                            }
                        }
                    }
                }
                .frame(maxHeight: 280)

                Button {
                    viewModel.dismissDevicePicker()
                } label: {
                    Text("CANCEL")
                        .font(actionButtonFont)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(CBAPStyle.startAdvBlue)
                        .clipShape(RoundedRectangle(cornerRadius: cancelCorner, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 16)
            }
            .frame(maxWidth: 360)
            .background(
                RoundedRectangle(cornerRadius: dialogCorner, style: .continuous)
                    .fill(Color.white)
            )
            .clipShape(RoundedRectangle(cornerRadius: dialogCorner, style: .continuous))
            .shadow(color: .black.opacity(0.25), radius: 20, y: 8)
            .padding(.horizontal, 28)
        }
    }

    private var fullWidthLine: some View {
        Rectangle()
            .fill(separator)
            .frame(height: 1)
            .frame(maxWidth: .infinity)
    }

    /// Display "name + short id" (Core Bluetooth has no public MAC address).
    private func displayTitle(for peripheral: CBPeripheral) -> String {
        let name = peripheral.name?.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = (name?.isEmpty == false) ? name! : "CBAP"
        let hex = peripheral.identifier.uuidString.replacingOccurrences(of: "-", with: "")
        let suffix = String(hex.suffix(12)).uppercased()
        guard suffix.count == 12 else { return label }
        let macLike = stride(from: 0, to: 12, by: 2).map { offset -> String in
            let start = suffix.index(suffix.startIndex, offsetBy: offset)
            let end = suffix.index(start, offsetBy: 2)
            return String(suffix[start..<end])
        }.joined(separator: ":")
        return "\(label) \(macLike)"
    }
}
