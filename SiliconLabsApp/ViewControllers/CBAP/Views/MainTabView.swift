import SwiftUI

/// CBAP Demo root content (Home). Certificate is pushed via UIKit nav (see `CBAPDemoHostingController`).
struct MainTabView: View {
    @ObservedObject var viewModel: MainViewModel

    var body: some View {
        ZStack {
            HomeView(viewModel: viewModel)
                .alert("Certificates required", isPresented: $viewModel.showCertificateRequiredAlert) {
                    Button("Open Certificate", role: .none) { viewModel.openCertificateTabFromAlert() }
                    Button("Not now", role: .cancel) {}
                } message: {
                    Text("Set default Root, Factory, Batch, Device, and private key. CBAP (scan and advertise) needs all of them before use.")
                }
                // Compact strip under the nav bar — system pairing dialog covers mid-screen only.
                .safeAreaInset(edge: .top, spacing: 0) {
                    if !viewModel.isBluetoothOn || viewModel.passkeyToShow != nil {
                        VStack(spacing: 6) {
                            if !viewModel.isBluetoothOn {
                                BluetoothDisabledBar()
                            }
                            if let pk = viewModel.passkeyToShow {
                                PasskeyPairingBanner(
                                    passkey: pk,
                                    onDismiss: { viewModel.dismissPasskey() }
                                )
                                .transition(.move(edge: .top).combined(with: .opacity))
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.top, 6)
                        .padding(.bottom, 4)
                        .frame(maxWidth: .infinity)
                        .background(Color(UIColor.systemGroupedBackground).opacity(0.98))
                    }
                }
                .animation(.spring(response: 0.35, dampingFraction: 0.86), value: viewModel.passkeyToShow)

            // Centered dialog over the demo (not a full-screen sheet).
            if viewModel.showDevicePicker {
                DevicePickerView(viewModel: viewModel)
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: viewModel.showDevicePicker)
    }
}

// MARK: - Passkey
// Kept short so it sits in the gap above the centered system Bluetooth pairing dialog.
// Digits are also shown in the nav title (always visible above that dialog). Clipboard is pre-filled.

private struct PasskeyPairingBanner: View {
    let passkey: Int
    let onDismiss: () -> Void

    private var formatted: String { String(format: "%06d", passkey) }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "key.fill")
                .foregroundColor(.orange)
            Text(formatted)
                .font(.system(size: 28, weight: .bold, design: .monospaced))
                .foregroundColor(CBAPStyle.title)
                .textSelection(.enabled)
            Text("Copied")
                .font(.caption.weight(.semibold))
                .foregroundColor(CBAPStyle.titleSecondary)
            Spacer(minLength: 0)
            Button("Dismiss", action: onDismiss)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(CBAPStyle.startAdvBlue)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: CBAPStyle.corner, style: .continuous)
                .fill(Color(UIColor.secondarySystemGroupedBackground))
                .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
        )
    }
}

struct BluetoothDisabledBar: View {
    var body: some View {
        HStack {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(.white)
            Text("Bluetooth adapter is disabled.")
                .font(.subheadline).fontWeight(.semibold)
                .foregroundColor(.white)
            Spacer()
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: CBAPStyle.corner, style: .continuous)
                .fill(Color.red.opacity(0.9))
        )
        .shadow(color: .black.opacity(0.25), radius: 8, y: 2)
    }
}
