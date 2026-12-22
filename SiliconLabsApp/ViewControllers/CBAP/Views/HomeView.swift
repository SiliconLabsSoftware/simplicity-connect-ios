import SwiftUI
import CoreBluetooth

struct HomeView: View {
    @ObservedObject var viewModel: MainViewModel
    @ObservedObject private var certificateStore = CertificateStore.shared

    /// Uses published readiness (refreshed on every CBAP Demo appear) so wrong defaults stay blocked.
    private var hasCertificates: Bool { certificateStore.isReadyForDemo }

    var body: some View {
        VStack(spacing: 0) {
            if hasCertificates {
                logArea
                    .layoutPriority(1)

                // Connected UI only after a link exists (central role or peripheral client).
                // Do not show a Stop Advertising card merely because advertising started.
                if !viewModel.connectedDevices.isEmpty {
                    DeviceButtonGrid(viewModel: viewModel)
                        .padding(.horizontal)
                        .padding(.top, 8)
                } else if viewModel.peripheralConnectedCentralId != nil {
                    PeripheralStatusView(viewModel: viewModel)
                        .padding(.horizontal)
                        .padding(.top, 8)
                }

                bottomActionBar
            } else {
                // Brief empty state while hosting controller pushes Certificate.
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .layoutPriority(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .cbapScreenBackground()
        .onAppear {
            // Force chain re-check whenever Home appears (Cancel / relaunch / wrong default).
            let ready = certificateStore.refreshDemoReadiness(forceCrypto: true)
            if !ready {
                // Demo list entry and return to CBAP home both open Certificate directly.
                viewModel.openCertificateHandler?()
            }
        }
    }

    private var bottomActionBar: some View {
        CBAPCard {
            let isAdvertising = viewModel.isPeripheralAdvertising
            CBAPSplitActionRow(
                leftTitle: isAdvertising ? "Stop Advertising" : "Start Advertisement",
                canTapLeft: viewModel.connectedDevices.isEmpty && !viewModel.isCentralLinking,
                canTapScan: !isAdvertising && viewModel.peripheralConnectedCentralId == nil,
                onLeft: {
                    if isAdvertising {
                        viewModel.stopAdvertisingOnly()
                    } else {
                        viewModel.onStartAdvertisingTapped()
                    }
                },
                onScan: { viewModel.onScanDeviceTapped() }
            )
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 20)
        // Shift action row 20pt toward the bottom edge.
        .offset(y: 20)
    }

    // MARK: - Log area

    private var logArea: some View {
        ScrollViewReader { proxy in
            CBAPCard {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(viewModel.uiLogs) { log in
                            LogRow(message: log)
                                .id(log.id)
                        }
                    }
                    .padding(4)
                }
            }
            .frame(maxHeight: .infinity)
            .padding(.horizontal)
            .padding(.top, 8)
            .onChange(of: viewModel.uiLogs.count) { _ in
                if let last = viewModel.uiLogs.last {
                    withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
        }
    }
}

// MARK: - Log Row

struct LogRow: View {
    let message: LogMessage

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            Text(message.isFromDevice ? "[D]" : "[I]")
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundColor(CBAPStyle.title)
            Text(message.text)
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(CBAPStyle.title)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 1)
    }
}

// MARK: - Peripheral Status

struct PeripheralStatusView: View {
    @ObservedObject var viewModel: MainViewModel
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)

    var body: some View {
        // Same Connected devices + Disconnect pattern as phone-as-central.
        CBAPCard {
            VStack(alignment: .leading, spacing: 8) {
                CBAPStatusHeader(
                    systemImage: "link",
                    title: "Connected devices",
                    iconColor: .blue,
                    trailing: "1"
                )
                if let id = viewModel.peripheralConnectedCentralId {
                    LazyVGrid(columns: columns, spacing: 8) {
                        VStack(spacing: 2) {
                            Text("D1")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(CBAPStyle.title)
                            Text(String(id.suffix(5)))
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundColor(CBAPStyle.titleSecondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color.blue.opacity(0.2))
                        .cornerRadius(8)
                    }
                }
                CBAPMaroonButton(title: "Disconnect", action: { viewModel.disconnectPeripheralClient() })
            }
        }
    }
}

// MARK: - Device Button Grid

struct DeviceButtonGrid: View {
    @ObservedObject var viewModel: MainViewModel
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)

    var body: some View {
        let sortedKeys = viewModel.connectedDevices.keys.sorted()
        CBAPCard {
            VStack(alignment: .leading, spacing: 8) {
                CBAPStatusHeader(
                    systemImage: "link",
                    title: "Connected devices",
                    iconColor: .blue,
                    trailing: "\(sortedKeys.count)"
                )
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(Array(sortedKeys.enumerated()), id: \.element) { index, id in
                        Button {
                            viewModel.sendDigitalToggle(identifier: id)
                        } label: {
                            VStack(spacing: 2) {
                                Text("D\(index + 1)")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(CBAPStyle.title)
                                Text(String(id.suffix(5)))
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundColor(CBAPStyle.titleSecondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Color.blue.opacity(0.2))
                            .cornerRadius(8)
                        }
                        .buttonStyle(.plain)
                    }
                }

                Button {
                    viewModel.disconnectAllConnectedDevices()
                } label: {
                    Text("Disconnect")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(CBAPStyle.startAdvBlue)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }
}
