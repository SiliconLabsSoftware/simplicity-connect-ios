//
//  GATTReliabilityView.swift
//  BlueGecko
//

import SwiftUI
import UniformTypeIdentifiers
import Introspect


// MARK: - Stolzl fonts
private enum GATTReliabilityFont {
    static func medium(_ size: CGFloat) -> Font {
        .custom("Stolzl-Medium", size: size)
    }
    static func regular(_ size: CGFloat) -> Font {
        .custom("Stolzl-Regular", size: size)
    }
    static func bold(_ size: CGFloat) -> Font {
        .custom("Stolzl-Bold", size: size)
    }

    static let navTitle = medium(17)
    static let sectionTitle = bold(12)
    static let body = medium(14)
    static let bodyRegular = regular(14)
    static let subheadline = medium(13)
    static let caption = regular(12)
    static let captionMedium = medium(12)
    static let micro = regular(11)
    static let pickerValue = regular(12)
    static let pickerValueCompact = regular(15)
    static let deviceName = medium(14)
    static let button = medium(16)
    static let status = regular(13)
}

struct ReliabilityView: PickerTabSubview {
    @ObservedObject var viewModel: GATTReliabilityViewModel
    private let chrome = ReliabilityChromeBridge()

    var title = "Reliability Test"
    var buttons: [NavBarButton] {
        [NavBarButton(id: "Info button", image: Image(systemName: "questionmark.circle"), action: {
            chrome.presentAboutInfo()
        })]
    }
    var hidesPickerDivider: Bool { true }

    var body: some View {
        GATTReliabilityRootView(viewModel: viewModel, chrome: chrome)
    }

    func floatingButtonAction() {}

    func setFloatingButton(settings: FloatingButtonSettings) {
        settings.setPresented(false)
        chrome.bind(settings)
        chrome.apply(for: viewModel.screen)
    }
}

/// Keeps Test tab chrome (segment + tab bar) in sync with Reliability screen.
private final class ReliabilityChromeBridge {
    private weak var settings: FloatingButtonSettings?
    private weak var navigationController: UINavigationController?

    private let aboutBody =
        "Runs repeated connection and optional GATT stress loops against the selected BLE device(s). "
        + "Review each test round for pass/fail details, then export logs if needed."

    func bind(_ settings: FloatingButtonSettings) {
        self.settings = settings
    }

    func bindNavigationController(_ navigationController: UINavigationController?) {
        self.navigationController = navigationController
    }

    func apply(for screen: GATTReliabilityScreen) {
        let hideChrome = (screen == .configuration || screen == .test)
        settings?.setHidesTopPicker(hideChrome)
        settings?.setHidesTabBar(hideChrome)
    }

    func presentAboutInfo() {
        guard let presenter = navigationController?.visibleViewController
                ?? navigationController
                ?? UIApplication.shared.windows.first(where: { $0.isKeyWindow })?.rootViewController
        else { return }

        let alert = UIAlertController(
            title: "GATT Reliability Test",
            message: aboutBody,
            preferredStyle: .alert
        )
        let ok = UIAlertAction(title: "OK", style: .default)
        ok.setValue(UIColor.appPrimaryText, forKey: "titleTextColor")
        alert.addAction(ok)
        presenter.present(alert, animated: true)
    }
}

private struct GATTReliabilityRootView: View {
    @ObservedObject var viewModel: GATTReliabilityViewModel
    let chrome: ReliabilityChromeBridge
    @State private var importingConfiguration = false
    @State private var sharePayload: GATTReliabilitySharePayload?
    @State private var navHolder = NavControllerHolder()

    @State private var isDevicesViewExpanded = false
    @State private var displayedDevices: [GATTReliabilityDevice] = []
    @State private var deviceSearchText = ""
    private let deviceListRefreshInterval: TimeInterval = 2
    @State private var expandedRoundKeys: Set<String> = []
    @State private var activeOptionPicker: GATTReliabilityOptionPicker?

    var body: some View {
        Group {
            switch viewModel.screen {
            case .deviceSelection:
                deviceSelection
            case .configuration:
                configuration
            case .test:
                testRun
            }
        }
        .background(Color(.systemGroupedBackground))
        .onAppear { chrome.apply(for: viewModel.screen) }
        .onChange(of: viewModel.screen) { screen in
            chrome.apply(for: screen)
        }
        .introspectNavigationController { navigationController in
            navHolder.navigationController = navigationController
            chrome.bindNavigationController(navigationController)
            // Allow interactive pop of Live Activity Log without tearing down Reliability.
            if navigationController.interactivePopGestureRecognizer?.delegate == nil {
                navigationController.interactivePopGestureRecognizer?.isEnabled = true
            }
        }
        .fileImporter(
            isPresented: $importingConfiguration,
            allowedContentTypes: [.json, .text],
            allowsMultipleSelection: false
        ) { result in
            if case let .success(urls) = result, let url = urls.first {
                viewModel.importConfiguration(from: url)
            }
        }
        .sheet(item: $sharePayload) { payload in
            GATTReliabilityActivityView(items: [payload.url])
        }
        .alert("Cannot proceed", isPresented: $viewModel.showGattMismatch) {
            Button("Back to device selection") {
                viewModel.backToDeviceSelection()
            }
        } message: {
            Text(
                "Selected devices have different GATT services or characteristics. "
                    + "Select devices with the same service and characteristic UUIDs."
            )
        }
    }

    /// Pushes the shared Live Activity Log (same stack as Throughput / Demo LOGS).
    private func openLiveActivityLog() {
        // If Live Log is already on top, don't push another copy.
        if navHolder.navigationController?.topViewController is SILDemoActivityLogViewController {
            return
        }
        viewModel.ensureActivityLogSession()
        let logViewController = SILDemoActivityLogViewController(source: .currentSession)
        navHolder.navigationController?.pushViewController(logViewController, animated: true)
    }

    @ViewBuilder
    private var liveActivityLogButton: some View {
        if viewModel.isActivityLogSessionActive || viewModel.isRunning || viewModel.isDiscovering {
            Button(action: openLiveActivityLog) {
                Image("logsIcon")
                    .renderingMode(.template)
            }
            .accessibilityLabel("Live Activity Log")
        }
    }

    //MARK: Device List view
    private var deviceSelection: some View {
        GeometryReader { geometry in
            let headerMaxHeight = max(50, geometry.size.height * 0.020)
            deviceSelectionContent(headerMaxHeight: headerMaxHeight)
        }
    }

    private func deviceSelectionContent(headerMaxHeight: CGFloat) -> some View {
        ZStack(alignment: .bottom){
            Image("bgView_image")
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .clipped()
                .ignoresSafeArea()
            
            VStack(spacing: 0) {
                HStack {
                    Text("Select Devices")
                        .font(GATTReliabilityFont.navTitle)
                        .foregroundColor(.white)
                    Spacer()
                    Button {
                        viewModel.startScanning()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .foregroundColor(.white)
                    }
                    .accessibilityLabel("Rescan")
                }
                .padding(.horizontal)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 50, maxHeight: headerMaxHeight)
                .background(Color.appNavigationPrimary)
                
                
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Nearby BLE Devices")
                            .font(GATTReliabilityFont.sectionTitle)
                            .foregroundColor(.appPrimaryText)
                        Text(viewModel.isScanning ? "Scanning…" : viewModel.status)
                            .font(GATTReliabilityFont.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                }
                .padding()
                .background(Color.white)
                
                Rectangle()
                    .fill(Color.appPrimaryBrand)
                    .frame(height: 1)

                deviceSearchField
                    .padding(.horizontal)
                    .padding(.top, 10)

                HStack {
                    Text("\(viewModel.selectedDeviceIDs.count) selected")
                        .font(GATTReliabilityFont.subheadline)
                        .foregroundColor(.appPrimaryText)
                    Spacer()
                    if !deviceSearchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text("\(displayedDevices.count) shown")
                            .font(GATTReliabilityFont.caption)
                            .foregroundColor(.secondary)
                    }
                }
                .padding([.horizontal, .bottom])
                .padding(.top, 6)
                if let error = viewModel.validationError {
                    errorText(error)
                }
                
                List(displayedDevices) { device in
                    Button {
                        viewModel.toggleSelection(device)
                        refreshDisplayedDevices()
                    } label: {
                        HStack {
                            Image(viewModel.selectedDeviceIDs.contains(device.id)
                                  ? "checkBoxActive" : "checkBoxInactive")
                            .foregroundColor(.appPrimaryBrand)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(device.name)
                                    .font(GATTReliabilityFont.deviceName)
                                    .foregroundColor(.appPrimaryText)
                                Text(device.id.uuidString)
                                    .font(GATTReliabilityFont.micro)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                            }
                            Spacer()
                            Text("\(device.rssi) dBm")
                                .font(GATTReliabilityFont.caption)
                                .foregroundColor(.green)
                        }
                        .padding(EdgeInsets(
                            top: 15,
                            leading: 10,
                            bottom: 15,
                            trailing: 10
                            ))
                        .background(RoundedRectangle(cornerRadius: 10)
                            .fill(Color(.white)))
                    }
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 6, leading: 10, bottom: 6, trailing: 10))
                    .listRowBackground(Color.clear)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .scrollIndicators(.hidden)
                .overlay {
                    if displayedDevices.isEmpty {
                        Text(deviceListEmptyMessage)
                            .font(GATTReliabilityFont.bodyRegular)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(32)
                    }
                }
                
//                Button("Continue to Configuration") {
//                    viewModel.discoverSelectedDevices()
//                }
//                .buttonStyle(GATTReliabilityPrimaryButtonStyle())
//                .disabled(viewModel.selectedDeviceIDs.isEmpty || viewModel.isDiscovering)
//                .padding()
            }
            .overlay {
                if viewModel.isDiscovering {
                    ZStack {
                        Color.black.opacity(0.45).ignoresSafeArea()
                        VStack(spacing: 12) {
                            ProgressView()
                                .tint(.white)
                            Text(viewModel.status)
                                .font(GATTReliabilityFont.bodyRegular)
                                .foregroundColor(.white)
                                .multilineTextAlignment(.center)
                        }
                        .padding()
                    }
                }
            }
            .onAppear {
                refreshDisplayedDevices()
                viewModel.startScanning()
            }
            .onChange(of: deviceSearchText) { _ in
                refreshDisplayedDevices()
            }
            .task {
                let interval = UInt64(deviceListRefreshInterval * 1_000_000_000)
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: interval)
                    guard !Task.isCancelled else { return }
                    refreshDisplayedDevices()
                }
            }
            .onDisappear {
                if !viewModel.isDiscovering {
                    viewModel.stopScanning()
                }
            }
            HStack {
                Spacer()
                Button {
                    viewModel.discoverSelectedDevices()
                } label: {
                    Text("Configure")
                        .font(GATTReliabilityFont.button)
                        .padding(.horizontal, 3)
                        .padding(.vertical, 3)
                }
                .buttonStyle(GATTReliabilityPrimaryButtonStyle())
                .disabled(viewModel.selectedDeviceIDs.isEmpty || viewModel.isDiscovering)
                .frame(width:122)
            }
            .padding(.trailing, 20)
            .padding(.bottom, 20)
        }
    }
    //MARK: Device Configuration view
    private var configuration: some View {
        ZStack(alignment: .bottom){
            Image("bgView_image")
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .clipped()
                .ignoresSafeArea()
            VStack(spacing: 0) {
                toolbar(
                    title: "Configuration",
                    backAction: {
                        // If Live Activity Log is showing, toolbar/system back only pops it.
                        if let nav = navHolder.navigationController,
                           nav.topViewController is SILDemoActivityLogViewController {
                            nav.popViewController(animated: true)
                            return
                        }
                        viewModel.backToDeviceSelection()
                    },
                    actions: {
                        //liveActivityLogButton

                        Button {
                            if let url = viewModel.exportConfigurationURL() {
                                sharePayload = GATTReliabilitySharePayload(url: url)
                            }
                        } label: {
                            //Image(systemName: "square.and.arrow.up")
                            Image("export")
                        }
                        .accessibilityLabel("Export configuration")
                        
                        Button {
                            importingConfiguration = true
                        } label: {
                            //Image(systemName: "square.and.arrow.down")
                            Image("import")
                        }
                        .accessibilityLabel("Import configuration")
                    }
                )
                
                //expand/collapse View
                VStack(alignment: .leading, spacing: 5) {
                    Button {
                        withAnimation {
                            isDevicesViewExpanded.toggle()
                        }
                    } label: {
                        HStack {
                            sectionTitle("Selected devices (\(viewModel.selectedDevices.count))")

                            Spacer()

                            Image(systemName: isDevicesViewExpanded ? "chevron.up" : "chevron.down")
                                .foregroundColor(.appPrimaryText)
                        }
                    }

                    if isDevicesViewExpanded {
                        ForEach(viewModel.selectedDevices) { device in
                            Text("• \(device.name) (\(device.id.uuidString))")
                                .font(GATTReliabilityFont.caption)
                        }
                    }

                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white)
                
                Rectangle()
                    .fill(Color.appPrimaryBrand)
                    .frame(height: 1)
                Spacer(minLength:0)
                
                ScrollView {
                    //expand/collapse view using DisclosureGroup
//                    DisclosureGroup(
//                        isExpanded: $isDevicesViewExpanded
//                    ) {
//                        VStack(alignment: .leading, spacing: 5) {
//                            ForEach(viewModel.selectedDevices) { device in
//                                Text("• \(device.name) (\(device.id.uuidString))")
//                                    .font(GATTReliabilityFont.caption)
//                            }
//                        }
//                        .padding(.top, 5)
//                    } label: {
//                        HStack {
//                            sectionTitle("Selected devices (\(viewModel.selectedDevices.count))")
//                            Spacer()
//                            //Image(systemName: isDevicesViewExpanded ? "chevron.up" : "chevron.down")
//                                //.foregroundColor(.black)
//                        }
//                       
//                    }
//                    .padding()
//                    .background(Color.white)
//                    .cornerRadius(8)
                    
                    VStack(alignment: .leading, spacing: 16) {
//                        sectionTitle("Selected devices")
//                        ForEach(viewModel.selectedDevices) { device in
//                            Text("• \(device.name) (\(device.id.uuidString))")
//                                .font(GATTReliabilityFont.caption)
//                        }
                        advancedOptionsSection

                       // Divider()
                        gattReliabilitySwitchRow(
                            title: "Perform GATT data testing",
                            isOn: $viewModel.gattDataTesting
                        )
                        
                        Group {
                            sectionTitle("Connection loop")
                            numericField(
                                "Number of connection iterations",
                                text: $viewModel.mainLoopCount,
                                maxValue: GATTReliabilityFieldLimits.connectionIterations.upperBound,
                                errorMessage: GATTReliabilityFieldLimits.rangeError(
                                    label: "Number of connection iterations",
                                    value: viewModel.mainLoopCount,
                                    range: GATTReliabilityFieldLimits.connectionIterations
                                )
                            )
                            numericField(
                                "Delay between main loops (ms)",
                                text: $viewModel.mainLoopDelay,
                                maxValue: GATTReliabilityFieldLimits.mainLoopDelayMs.upperBound,
                                errorMessage: GATTReliabilityFieldLimits.rangeError(
                                    label: "Delay between main loops",
                                    value: viewModel.mainLoopDelay,
                                    range: GATTReliabilityFieldLimits.mainLoopDelayMs
                                )
                            )
                            if !viewModel.gattDataTesting && !viewModel.extrasEnabled {
                                numericField(
                                    "Connection duration (ms)",
                                    text: $viewModel.connectionDuration,
                                    maxValue: GATTReliabilityFieldLimits.connectionDurationMs.upperBound,
                                    errorMessage: GATTReliabilityFieldLimits.rangeError(
                                        label: "Connection duration",
                                        value: viewModel.connectionDuration,
                                        range: GATTReliabilityFieldLimits.connectionDurationMs
                                    )
                                )
                            }
                        }

                        //advancedOptionsSection
                        
                        if viewModel.gattDataTesting {
                            gattConfiguration
                        }
                        
                        VStack(alignment: .leading, spacing: 4) {
                            Label("Managed by iOS", systemImage: "info.circle")
                                .font(GATTReliabilityFont.subheadline)
                            Text(
                                "CoreBluetooth negotiates PHY and ATT MTU automatically. Pairing is "
                                + "requested by iOS when a secured characteristic requires it."
                            )
                            .font(GATTReliabilityFont.caption)
                            .foregroundColor(.secondary)
                        }
                        
                        if let error = viewModel.validationError {
                            errorText(error)
                        }
                        
//                        Button("Continue to GATT Reliability Test") {
//                            viewModel.continueToTest()
//                        }
//                        .buttonStyle(GATTReliabilityPrimaryButtonStyle())
                    }
                    .padding(EdgeInsets(
                        top: 15,
                        leading: 15,
                        bottom: 100,
                        trailing: 15
                        ))
                }
                .scrollIndicators(.hidden)
            }
            HStack {
                Spacer()
                Button {
                    viewModel.continueToTest()
                } label: {
                    Text("Start Test")
                        .font(GATTReliabilityFont.button)
                        .padding(.horizontal, 3)
                        .padding(.vertical, 3)
                }
                .buttonStyle(GATTReliabilityPrimaryButtonStyle())
                .frame(width:122)
            }
            .padding(.trailing, 20)
            .padding(.bottom, 20)
        }
        .background(
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {
                    UIApplication.shared.endEditing()
                }
        )
        .overlay {
            // Animate only the dimming overlay — not the ScrollView beneath it
            // (a view-wide .animation caused the form to jump on select/dismiss).
            ZStack {
                if let picker = activeOptionPicker {
                    GATTReliabilityOptionPopup(
                        title: picker.title,
                        options: picker.options,
                        selected: picker.selected,
                        onSelect: { value in
                            var transaction = Transaction()
                            transaction.disablesAnimations = true
                            withTransaction(transaction) {
                                picker.onSelect(value)
                                activeOptionPicker = nil
                            }
                        },
                        onDismiss: {
                            var transaction = Transaction()
                            transaction.disablesAnimations = true
                            withTransaction(transaction) {
                                activeOptionPicker = nil
                            }
                        }
                    )
                    .transition(.opacity)
                    .zIndex(10)
                }
            }
            .animation(.easeInOut(duration: 0.15), value: activeOptionPicker?.id)
        }
    }

    private var advancedOptionsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            gattReliabilitySwitchRow(
                title: "Advanced controls (extras)",
                isOn: $viewModel.extrasEnabled
            )
            .onChange(of: viewModel.extrasEnabled) { _ in
                viewModel.advancedControlsToggled()
            }

            if viewModel.extrasEnabled {
                sectionTitle("Timeouts")
                numericField(
                    "Scan timeout (ms)",
                    text: $viewModel.scanTimeoutMs,
                    maxValue: GATTReliabilityFieldLimits.timeoutMs.upperBound,
                    errorMessage: GATTReliabilityFieldLimits.rangeError(
                        label: "Scan timeout",
                        value: viewModel.scanTimeoutMs,
                        range: GATTReliabilityFieldLimits.timeoutMs
                    )
                )
                numericField(
                    "Discover timeout (ms)",
                    text: $viewModel.discoverTimeoutMs,
                    maxValue: GATTReliabilityFieldLimits.timeoutMs.upperBound,
                    errorMessage: GATTReliabilityFieldLimits.rangeError(
                        label: "Discover timeout",
                        value: viewModel.discoverTimeoutMs,
                        range: GATTReliabilityFieldLimits.timeoutMs
                    )
                )
                numericField(
                    "Connect timeout (ms)",
                    text: $viewModel.connectTimeoutMs,
                    maxValue: GATTReliabilityFieldLimits.timeoutMs.upperBound,
                    errorMessage: GATTReliabilityFieldLimits.rangeError(
                        label: "Connect timeout",
                        value: viewModel.connectTimeoutMs,
                        range: GATTReliabilityFieldLimits.timeoutMs
                    )
                )
                numericField(
                    "Disconnect timeout (ms)",
                    text: $viewModel.disconnectTimeoutMs,
                    maxValue: GATTReliabilityFieldLimits.timeoutMs.upperBound,
                    errorMessage: GATTReliabilityFieldLimits.rangeError(
                        label: "Disconnect timeout",
                        value: viewModel.disconnectTimeoutMs,
                        range: GATTReliabilityFieldLimits.timeoutMs
                    )
                )

                Divider()
                
                sectionTitle("Stop condition")
                borderedEnumPicker(
                    "Stop condition",
                    selection: $viewModel.stopCondition,
                    options: GATTReliabilityStopCondition.allCases,
                    titleKey: \.title,
                    showsFieldLabel: false
                )

                if viewModel.stopCondition == .stopAfterConsecutiveFails {
                    numericField(
                        "Consecutive fails (X)",
                        text: $viewModel.consecutiveFailLimit,
                        maxValue: GATTReliabilityFieldLimits.consecutiveFails.upperBound,
                        errorMessage: GATTReliabilityFieldLimits.rangeError(
                            label: "Consecutive fails (X)",
                            value: viewModel.consecutiveFailLimit,
                            range: GATTReliabilityFieldLimits.consecutiveFails
                        )
                    )
                }

                Divider()
                
                sectionTitle("Retry policy")
                numericField(
                    "Retry connect up to N times",
                    text: $viewModel.connectRetryCount,
                    maxValue: GATTReliabilityFieldLimits.connectRetryCount.upperBound,
                    errorMessage: GATTReliabilityFieldLimits.rangeError(
                        label: "Connect retry count",
                        value: viewModel.connectRetryCount,
                        range: GATTReliabilityFieldLimits.connectRetryCount
                    )
                )

                Divider()

                selectedConfigurationSection
                operationsSection

//                Text(
//                    "Timeouts are in milliseconds (e.g. 12000 = 12s). "
//                        + "When Advanced controls are off, defaults are used "
//                        + "(scan 12000, discover 10000, connect 5000, disconnect 5000), "
//                        + "Continue on fail, and 0 connect retries. "
//                        + "Discover timeout applies only when Perform GATT Data Testing is on."
//                )
//                .font(GATTReliabilityFont.caption)
//                .foregroundColor(.secondary)
            }
        }
    }

    // MARK: Advanced controls — Selected Configuration + Operations

    /// Characteristic the Advanced operation runs on. Its properties drive the Operations radios.
    private var selectedConfigurationSection: some View {
        let options = viewModel.advancedCharOptions
        let multiService = viewModel.advancedHasMultipleCharServices
        let labels = options.map { $0.label(multiService: multiService) }
        let selectedLabel = viewModel.advancedSelectedCharOption?
            .label(multiService: multiService)
            ?? viewModel.operationCharUUID
        let binding = Binding<String>(
            get: { selectedLabel },
            set: { label in
                guard let option = options.first(where: {
                    $0.label(multiService: multiService) == label
                }) else { return }
                viewModel.selectAdvancedChar(option)
            }
        )
        return VStack(alignment: .leading, spacing: 8) {
            sectionTitle("Selected configuration")
            if options.isEmpty {
                errorText("No characteristics were discovered.")
                    .padding(.horizontal, 0)
            } else {
                picker(
                    "Characteristic UUID",
                    selection: binding,
                    options: labels,
                    errorMessage: viewModel.operationCharUUID.isEmpty
                        ? "Characteristic UUID is required" : nil
                )
            }
        }
        .accessibilityIdentifier("reliability_selected_configuration")
    }

    /// Read / write / notify radios; write method + payload mode follow only when write.
    private var operationsSection: some View {
        let choices = viewModel.availableOperationChoices
        let selected = viewModel.effectiveSelectedOperation
        return VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Operations")
            if choices.isEmpty {
                Text("No supported operations")
                    .font(GATTReliabilityFont.caption)
                    .foregroundColor(.secondary)
            } else {
                HStack(spacing: 4) {
                    ForEach(choices) { choice in
                        operationRadio(choice, isSelected: selected == choice)
                    }
                    Spacer(minLength: 0)
                }
            }

            if selected == .write {
                sectionTitle("Write method")
                borderedEnumPicker(
                    "Write method",
                    selection: $viewModel.writeMethod,
                    options: GATTReliabilityWriteMethod.allCases,
                    titleKey: \.title,
                    showsFieldLabel: false
                )

                sectionTitle("Payload mode")
                borderedEnumPicker(
                    "Payload mode",
                    selection: $viewModel.payloadMode,
                    options: GATTReliabilityPayloadMode.allCases,
                    titleKey: \.title,
                    showsFieldLabel: false
                )

                switch viewModel.payloadMode {
                case .fixedHex:
                    hexField(
                        "Fixed hex payload",
                        text: $viewModel.fixedHexPayload,
                        errorMessage: viewModel.fixedHexPayloadError
                    )
                case .randomWithFixedSeed:
                    numericField(
                        "Payload seed",
                        text: $viewModel.payloadSeed,
                        maxValue: Int.max,
                        errorMessage: viewModel.payloadSeedError
                    )
                case .random:
                    EmptyView()
                }
            }
        }
        .accessibilityIdentifier("reliability_operations")
    }

    private func operationRadio(
        _ choice: GATTReliabilityOperationChoice,
        isSelected: Bool
    ) -> some View {
        Button {
            viewModel.selectedOperation = choice
        } label: {
            HStack(spacing: 6) {
                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                    .foregroundColor(isSelected ? Color.appPrimaryBrand : .secondary)
                Text(choice.title)
                    .font(GATTReliabilityFont.bodyRegular)
                    .foregroundColor(.primary)
            }
            .padding(.trailing, 12)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("reliability_operation_\(choice.rawValue.lowercased())")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// Hex payload entry (digits, a-f, `x`, space, `:`, `-`).
    private func hexField(
        _ title: String,
        text: Binding<String>,
        errorMessage: String? = nil
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(GATTReliabilityFont.caption)
                .foregroundColor(.secondary)
            TextField(title, text: text)
                .font(GATTReliabilityFont.bodyRegular)
                .foregroundColor(.appPrimaryText)
                .accentColor(.appPrimaryBrand)
                .textFieldStyle(.roundedBorder)
                .keyboardType(.asciiCapable)
                .autocapitalization(.none)
                .disableAutocorrection(true)
                .onChange(of: text.wrappedValue) { newValue in
                    let filtered = GATTReliabilityPayloadUtils.filterHexInput(newValue)
                    if filtered != newValue { text.wrappedValue = filtered }
                }
            if let errorMessage {
                Text(errorMessage)
                    .font(GATTReliabilityFont.caption)
                    .foregroundColor(.red)
            }
        }
    }

    private var gattConfiguration: some View {
        Group {
            Divider()
            sectionTitle("GATT operations")
            numericField(
                "Number of GATT iterations",
                text: $viewModel.gattLoopCount,
                maxValue: GATTReliabilityFieldLimits.gattIterations.upperBound,
                errorMessage: GATTReliabilityFieldLimits.rangeError(
                    label: "Number of GATT iterations",
                    value: viewModel.gattLoopCount,
                    range: GATTReliabilityFieldLimits.gattIterations
                )
            )
            numericField(
                "Delay between GATT iterations (ms)",
                text: $viewModel.gattLoopDelay,
                maxValue: GATTReliabilityFieldLimits.gattLoopDelayMs.upperBound,
                errorMessage: GATTReliabilityFieldLimits.rangeError(
                    label: "Delay between GATT iterations",
                    value: viewModel.gattLoopDelay,
                    range: GATTReliabilityFieldLimits.gattLoopDelayMs
                )
            )

            if viewModel.availableServices.isEmpty {
                errorText("No custom GATT services discovered on selected device(s)")
            } else {
                picker(
                    "Service UUID",
                    selection: $viewModel.selectedServiceUUID,
                    options: viewModel.availableServices.map(\.uuid),
                    errorMessage: viewModel.selectedServiceUUID.isEmpty
                        ? "Service UUID is required" : nil
                )
                .onChange(of: viewModel.selectedServiceUUID) { uuid in
                    viewModel.selectService(uuid)
                }

                borderedEnumPicker(
                    "GATT test type",
                    selection: $viewModel.testCase,
                    options: GATTReliabilityTestCase.allCases,
                    titleKey: \.title
                )
                .onChange(of: viewModel.testCase) { _ in
                    viewModel.testCaseChanged()
                }

                picker(
                    "Write characteristic UUID",
                    selection: $viewModel.selectedWriteUUID,
                    options: writeOptions,
                    errorMessage: viewModel.selectedWriteUUID.isEmpty
                        ? "Write characteristic UUID is required" : nil
                )

                if viewModel.testCase == .writeNotify {
                    picker(
                        "Notify characteristic UUID",
                        selection: $viewModel.selectedNotifyUUID,
                        options: viewModel.selectedService?
                            .notifyCharacteristics.map(\.uuid) ?? [],
                        errorMessage: viewModel.selectedNotifyUUID.isEmpty
                            ? "Notify characteristic UUID is required" : nil
                    )
                }
            }

            numericField(
                "Write data size (bytes)",
                text: $viewModel.writeDataSize,
                maxValue: GATTReliabilityFieldLimits.writeDataSize.upperBound,
                errorMessage: GATTReliabilityFieldLimits.rangeError(
                    label: "Write data size",
                    value: viewModel.writeDataSize,
                    range: GATTReliabilityFieldLimits.writeDataSize
                )
            )
            if viewModel.testCase == .writeNotify {
                numericField(
                    "Expected notification size (bytes)",
                    text: $viewModel.expectedNotificationSize,
                    maxValue: GATTReliabilityFieldLimits.expectedNotificationSize.upperBound,
                    errorMessage: GATTReliabilityFieldLimits.rangeError(
                        label: "Expected notification size",
                        value: viewModel.expectedNotificationSize,
                        range: GATTReliabilityFieldLimits.expectedNotificationSize
                    )
                )
            }
        }
    }

    private var writeOptions: [String] {
        guard let service = viewModel.selectedService else { return [] }
        switch viewModel.testCase {
        case .writeNotify:
            return service.writeCharacteristics.map(\.uuid)
        case .writeRead:
            let preferred = service.readWriteCharacteristics
            return (preferred.isEmpty ? service.writeCharacteristics : preferred).map(\.uuid)
        }
    }
    
    //MARK: Test Run view
    private var testRun: some View {
        ZStack(alignment: .bottom) {
            Image("bgView_image")
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .clipped()
                .ignoresSafeArea()

            VStack(spacing: 0) {
                toolbar(
                    title: "GATT Reliability Test",
                    backAction: viewModel.isRunning ? nil : {
                        // Only leave the test screen when Reliability itself is top-most.
                        // If Live Activity Log is pushed, UIKit owns back / interactive pop.
                        if let nav = navHolder.navigationController,
                           nav.topViewController is SILDemoActivityLogViewController {
                            nav.popViewController(animated: true)
                            return
                        }
                        expandedRoundKeys.removeAll()
                        viewModel.backToConfiguration()
                    },
                    actions: {
                        liveActivityLogButton

                        if !viewModel.logs.isEmpty {
                            Button {
                                if let url = viewModel.exportLogsURL() {
                                    sharePayload = GATTReliabilitySharePayload(url: url)
                                }
                            } label: {
                                Image(systemName: "doc.plaintext")
                            }
                            .accessibilityLabel("Export logs")
                        }

                        if viewModel.lastTestData != nil {
                            Button {
                                if let url = viewModel.exportResultsURL() {
                                    sharePayload = GATTReliabilitySharePayload(url: url)
                                }
                            } label: {
                                //Image(systemName: "square.and.arrow.up")
                                Image("share_icon")
                            }
                            .accessibilityLabel("Export results")
                        }
                    }
                )
                testRunHeaderCard
                Rectangle()
                    .fill(Color.appPrimaryBrand)
                    .frame(height: 1)
                Spacer(minLength:0)
                
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
//                        testRunHeaderCard
                        if !viewModel.steps.isEmpty {
                            testRunProgressCard
                        }
                        testRoundsSection
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 12)
                    .padding(.bottom, 96)
                }
            }

            HStack {
                Spacer()
                Button {
                    if viewModel.isRunning {
                        viewModel.stopTest()
                    } else {
                        expandedRoundKeys.removeAll()
                        viewModel.startTest()
                    }
                } label: {
                    Text(viewModel.isRunning ? "Stop Test" : "Start Test")
                        .font(GATTReliabilityFont.button)
                        .padding(.horizontal, 3)
                        .padding(.vertical, 3)
                }
                .buttonStyle(GATTReliabilityPrimaryButtonStyle())
                .frame(width: 122)
            }
            .padding(.trailing, 20)
            .padding(.bottom, 20)
        }
        .onChange(of: viewModel.currentMainLoop) { _ in
            ensureActiveRoundExpanded()
        }
        .onChange(of: viewModel.currentDeviceName) { _ in
            ensureActiveRoundExpanded()
        }
        .onAppear {
            ensureActiveRoundExpanded()
        }
    }

    private var testRunHeaderCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("GATT Reliability Test")
                .font(GATTReliabilityFont.sectionTitle)
                .foregroundColor(.appPrimaryText)
            if !viewModel.currentDeviceName.isEmpty {
                Text(
                    "Running: \(viewModel.currentDeviceName) "
                        + "(\(viewModel.currentDeviceIndex)/\(max(viewModel.selectedDevices.count, 1)))"
                )
                .font(GATTReliabilityFont.body)
                .foregroundColor(.appPrimaryText)
                Text(
                    "Main loop: \(viewModel.currentMainLoop)/"
                        + "\(Int(viewModel.mainLoopCount) ?? 0)"
                )
                .font(GATTReliabilityFont.body)
                .foregroundColor(.appPrimaryText)
            }
            Text("Status: \(viewModel.status)")
                .font(GATTReliabilityFont.status)
                .foregroundColor(.GATTreliabilityStatus)
            Text("Devices: \(viewModel.selectedDevices.map(\.name).joined(separator: ", "))")
                .font(GATTReliabilityFont.caption)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(white: 0.96))
        )
    }

    private var testRunProgressCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(viewModel.steps) { step in
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(step.title) (\(step.currentRound)/\(step.totalRounds))")
                        .font(GATTReliabilityFont.body)
                        .foregroundColor(.appPrimaryText)
                    ProgressView(value: Double(step.progress))
                        .progressViewStyle(
                            LinearProgressViewStyle(tint: Color.appPrimaryBrand)
                        )
                        .scaleEffect(x: 1, y: 1.6, anchor: .center)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.white)
        )
    }

    private var testRoundsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Test rounds")
                .font(GATTReliabilityFont.sectionTitle)
                .foregroundColor(.appPrimaryText)

            if let data = viewModel.lastTestData {
                Text(
                    "Summary: \(viewModel.passedCount)/\(data.results.count) passed  •  "
                        + "\(Int(data.info.totalExecutionTimeMs.rounded())) ms"
                )
                .font(GATTReliabilityFont.subheadline)
            } else if !viewModel.results.isEmpty {
                Text(
                    "Summary: \(viewModel.passedCount)/\(viewModel.results.count) passed"
                )
                .font(GATTReliabilityFont.subheadline)
            }

            if resultGroups.isEmpty {
                Text(
                    viewModel.isRunning
                        ? "Waiting for first round…"
                        : "Press Start Test to run the GATT reliability test."
                )
                .font(GATTReliabilityFont.bodyRegular)
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color.white)
                )
            } else {
                ForEach(resultGroups, id: \.key) { group in
                    expandableRoundCard(group)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.white)
        )
    }

    private func expandableRoundCard(_ group: TestRoundGroup) -> some View {
        let expanded = expandedRoundKeys.contains(group.key)
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                if expanded {
                    expandedRoundKeys.remove(group.key)
                } else {
                    expandedRoundKeys.insert(group.key)
                }
            } label: {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(group.title)
                            .font(GATTReliabilityFont.medium(14))
                            .foregroundColor(.primary)
                        Text(group.subtitle)
                            .font(GATTReliabilityFont.caption)
                            .foregroundColor(.secondary)
                        if group.isActive && viewModel.isRunning {
                            Text("In progress…")
                                .font(GATTReliabilityFont.caption)
                                .foregroundColor(.appStrongAccent)
                        } else if !group.results.isEmpty {
                            let passed = group.results.filter(\.testPass).count
                            Text("\(passed) / \(group.results.count) passed")
                                .font(GATTReliabilityFont.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    Spacer()
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(GATTReliabilityFont.captionMedium)
                        .foregroundColor(.secondary)
                }
                .padding(12)
            }
            .buttonStyle(.plain)

            if expanded {
                VStack(alignment: .leading, spacing: 8) {
                    Divider()
                    if group.results.isEmpty {
                        Text("No results yet for this round.")
                            .font(GATTReliabilityFont.caption)
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(group.results) { result in
                            resultRow(result)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(roundBackground(for: group))
        )
    }

    private func roundBackground(for group: TestRoundGroup) -> Color {
        if group.isActive && viewModel.isRunning {
            return Color(red: 0.89, green: 0.95, blue: 0.99)
        }
        if group.results.contains(where: { !$0.testPass }) {
            return Color(red: 1.0, green: 0.92, blue: 0.93)
        }
        if !group.results.isEmpty && group.results.allSatisfy(\.testPass) {
            return Color(red: 0.91, green: 0.96, blue: 0.91)
        }
        return Color(white: 0.97)
    }

    private struct TestRoundGroup {
        let key: String
        let title: String
        let subtitle: String
        let isActive: Bool
        let results: [GATTReliabilityResult]
    }

    private var resultGroups: [TestRoundGroup] {
        var order: [(key: String, results: [GATTReliabilityResult])] = []
        var indexByKey: [String: Int] = [:]
        for result in viewModel.results {
            let key = "\(result.mainLoopNumber)|\(result.deviceName)"
            if let index = indexByKey[key] {
                order[index].results.append(result)
            } else {
                indexByKey[key] = order.count
                order.append((key, [result]))
            }
        }
        if viewModel.isRunning,
           !viewModel.currentDeviceName.isEmpty,
           viewModel.currentMainLoop > 0 {
            let activeKey = "\(viewModel.currentMainLoop)|\(viewModel.currentDeviceName)"
            if indexByKey[activeKey] == nil {
                order.append((activeKey, []))
            }
        }
        return order.map { entry in
            let parts = entry.key.split(separator: "|", maxSplits: 1).map(String.init)
            let loop = Int(parts.first ?? "0") ?? 0
            let device = parts.count > 1 ? parts[1] : ""
            return TestRoundGroup(
                key: entry.key,
                title: "Test Round \(loop)",
                subtitle: "Device: \(device)",
                isActive: device == viewModel.currentDeviceName
                    && loop == viewModel.currentMainLoop,
                results: entry.results
            )
        }
    }

    private func ensureActiveRoundExpanded() {
        guard viewModel.currentMainLoop > 0,
              !viewModel.currentDeviceName.isEmpty else { return }
        let key = "\(viewModel.currentMainLoop)|\(viewModel.currentDeviceName)"
        expandedRoundKeys.insert(key)
    }

    private func resultRow(_ result: GATTReliabilityResult) -> some View {
        let label = result.gattTestLoopNumber.map { "GATT #\($0)" } ?? "Connection"
        return VStack(alignment: .leading, spacing: 3) {
            Text("\(label)  •  \(result.testPass ? "PASS" : "FAIL")")
                .font(GATTReliabilityFont.subheadline)
                .foregroundColor(result.testPass
                    ? Color(red: 0.18, green: 0.49, blue: 0.20)
                    : Color(red: 0.78, green: 0.16, blue: 0.16))
            if let error = result.errorMessage, !error.isEmpty {
                Text(error)
                    .font(GATTReliabilityFont.caption)
                    .foregroundColor(.red)
            }
            Text(
                "conn=\(boolText(result.connection)) bond=\(boolText(result.bonded)) "
                    + "write=\(boolText(result.write)) notif=\(boolText(result.gotExpectedNotification)) "
                    + "read=\(boolText(result.readExpectedValue)) disc=\(boolText(result.disconnected))"
            )
            .font(GATTReliabilityFont.micro)
            .foregroundColor(Color(white: 0.35))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.white.opacity(0.55))
        )
    }

    private func boolText(_ value: Bool?) -> String {
        guard let value else { return "null" }
        return value ? "true" : "false"
    }

    private func toolbar<Actions: View>(
        title: String,
        backAction: (() -> Void)?,
        @ViewBuilder actions: () -> Actions
    ) -> some View {
        HStack {
            if let backAction {
                Button(action: backAction) {
                    Image(systemName: "chevron.left")
                }
                .accessibilityLabel("Back")
            }
            Text(title)
                .font(GATTReliabilityFont.navTitle)
            Spacer()
            actions()
        }
        .foregroundColor(.white)
        .padding(.horizontal)
        .frame(height: 46)
        .background(Color.appNavigationPrimary)
    }
    
    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(GATTReliabilityFont.sectionTitle)
            .foregroundColor(.appPrimaryText)
    }

    private var deviceSearchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundColor(.secondary)
            TextField("Search by name", text: $deviceSearchText)
                .font(GATTReliabilityFont.bodyRegular)
                .foregroundColor(.primary)
                .autocapitalization(.none)
                .disableAutocorrection(true)
            if !deviceSearchText.isEmpty {
                Button {
                    deviceSearchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.secondary)
                }
                .accessibilityLabel("Clear search")
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.white)
        )
    }

    private var deviceListEmptyMessage: String {
        let query = deviceSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            if viewModel.devices.isEmpty {
                return "No devices found yet. Keep BLE peripherals advertising nearby."
            }
            return "No devices match \"\(query)\"."
        }
        return "No devices found yet. Keep BLE peripherals advertising nearby."
    }

    private func refreshDisplayedDevices() {
        displayedDevices = filteredDevices(from: viewModel.devices)
    }

    private func filteredDevices(from devices: [GATTReliabilityDevice]) -> [GATTReliabilityDevice] {
        let query = deviceSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered: [GATTReliabilityDevice]
        if query.isEmpty {
            filtered = devices
        } else {
            filtered = devices.filter { device in
                device.name.localizedCaseInsensitiveContains(query)
                    || device.id.uuidString.localizedCaseInsensitiveContains(query)
            }
        }
        // Selected devices stay at the top; order within each group is unchanged.
        return filtered.sorted { lhs, rhs in
            let lhsSelected = viewModel.selectedDeviceIDs.contains(lhs.id)
            let rhsSelected = viewModel.selectedDeviceIDs.contains(rhs.id)
            if lhsSelected != rhsSelected {
                return lhsSelected && !rhsSelected
            }
            return false
        }
    }

    private func gattReliabilitySwitchRow(title: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(title)
                .font(GATTReliabilityFont.bodyRegular)
                .foregroundColor(.appPrimaryText)
            Spacer(minLength: 12)
            GATTReliabilitySILSwitch(isOn: isOn)
                .frame(width: 44, height: 24)
        }
        .accessibilityElement(children: .combine)
    }

    private func numericField(
        _ title: String,
        text: Binding<String>,
        maxValue: Int,
        errorMessage: String? = nil
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(GATTReliabilityFont.caption)
                .foregroundColor(.secondary)
            GATTReliabilityNumericTextField(
                placeholder: title,
                text: text,
                maxValue: maxValue
            )
                .id(title)
                .foregroundColor(.primary)
            if let errorMessage {
                Text(errorMessage)
                    .font(GATTReliabilityFont.caption)
                    .foregroundColor(.red)
            }
        }
    }

    private func picker(
        _ title: String,
        selection: Binding<String>,
        options: [String],
        errorMessage: String? = nil
    ) -> some View {
        let looksLikeUUID = options.contains { $0.count >= 32 } || selection.wrappedValue.count >= 32
        return VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(GATTReliabilityFont.caption)
                .foregroundColor(.secondary)
            borderedPickerField(
                displayText: selection.wrappedValue.isEmpty ? title : selection.wrappedValue,
                isPlaceholder: selection.wrappedValue.isEmpty,
                compact: looksLikeUUID
            ) {
                presentOptionPicker(
                    title: title,
                    options: options,
                    selected: selection.wrappedValue
                ) { selection.wrappedValue = $0 }
            }
            if let errorMessage {
                Text(errorMessage)
                    .font(GATTReliabilityFont.caption)
                    .foregroundColor(.red)
            }
        }
    }

    // Bordered enum picker
    private func borderedEnumPicker<T: Hashable>(
        _ title: String,
        selection: Binding<T>,
        options: [T],
        titleKey: KeyPath<T, String>,
        showsFieldLabel: Bool = true,
        errorMessage: String? = nil
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            if showsFieldLabel {
                Text(title)
                    .font(GATTReliabilityFont.caption)
                    .foregroundColor(.secondary)
            }
            borderedPickerField(
                displayText: selection.wrappedValue[keyPath: titleKey],
                isPlaceholder: false,
                compact: false
            ) {
                presentOptionPicker(
                    title: title,
                    options: options.map { $0[keyPath: titleKey] },
                    selected: selection.wrappedValue[keyPath: titleKey]
                ) { label in
                    if let match = options.first(where: { $0[keyPath: titleKey] == label }) {
                        selection.wrappedValue = match
                    }
                }
            }
            if let errorMessage {
                Text(errorMessage)
                    .font(GATTReliabilityFont.caption)
                    .foregroundColor(.red)
            }
        }
    }

    private func presentOptionPicker(
        title: String,
        options: [String],
        selected: String,
        onSelect: @escaping (String) -> Void
    ) {
        UIApplication.shared.endEditing()
        activeOptionPicker = GATTReliabilityOptionPicker(
            title: title,
            options: options,
            selected: selected,
            onSelect: onSelect
        )
    }

    private func borderedPickerField(
        displayText: String,
        isPlaceholder: Bool,
        compact: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(displayText)
                    .font(compact
                          ? GATTReliabilityFont.pickerValueCompact
                          : GATTReliabilityFont.pickerValue)
                    .foregroundColor(isPlaceholder ? .secondary : .appPrimaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(compact ? 0.8 : 0.75)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
            .background(Color.white)
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .stroke(Color(UIColor.separator), lineWidth: 0.8)
            )
            .cornerRadius(5)
        }
        .buttonStyle(.plain)
    }

    private func errorText(_ message: String) -> some View {
        Text(message)
            .font(GATTReliabilityFont.caption)
            .foregroundColor(.red)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal)
    }
}

private struct GATTReliabilityPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(GATTReliabilityFont.button)
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(
                Color.appPrimaryBrand.opacity(
                    isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.4
                )
            )
            .cornerRadius(8)
    }
}

private struct GATTReliabilitySharePayload: Identifiable {
    let id = UUID()
    let url: URL
}

private struct GATTReliabilityOptionPicker: Identifiable {
    let id = UUID()
    let title: String
    let options: [String]
    let selected: String
    let onSelect: (String) -> Void
}

// Option selection popup
private struct GATTReliabilityOptionPopup: View {
    let title: String
    let options: [String]
    let selected: String
    let onSelect: (String) -> Void
    let onDismiss: () -> Void

    private var usesCompactRows: Bool {
        options.contains { $0.count >= 24 } || selected.count >= 24
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.35)
                .ignoresSafeArea()
                .onTapGesture(perform: onDismiss)

            VStack(spacing: 0) {
                Text(title)
                    .font(GATTReliabilityFont.sectionTitle)
                    .foregroundColor(.appPrimaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)

                Divider()

                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(options, id: \.self) { option in
                            Button {
                                onSelect(option)
                            } label: {
                                HStack(spacing: 8) {
                                    Text(option)
                                        .font(usesCompactRows
                                              ? GATTReliabilityFont.pickerValueCompact
                                              : GATTReliabilityFont.pickerValue)
                                        .foregroundColor(.appPrimaryText)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.8)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    if option == selected {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundColor(.appPrimaryBrand)
                                    }
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 11)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if option != options.last {
                                Divider().padding(.leading, 14)
                            }
                        }
                    }
                }
                .frame(maxHeight: min(CGFloat(options.count) * 42 + 8, 280))
            }
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.white)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color(UIColor.separator).opacity(0.5), lineWidth: 0.5)
            )
            .shadow(color: Color.black.opacity(0.18), radius: 16, x: 0, y: 8)
            .padding(.horizontal, 28)
        }
    }
}

/// App custom switch (`SILSwitch`) for Reliability configuration toggles.
private struct GATTReliabilitySILSwitch: UIViewRepresentable {
    @Binding var isOn: Bool

    func makeUIView(context: Context) -> SILSwitch {
        let silSwitch = SILSwitch(frame: CGRect(x: 0, y: 0, width: 44, height: 24))
        silSwitch.onColor = .appPrimaryBrand
        silSwitch.offColor = .lightGray
        silSwitch.isOn = isOn
        silSwitch.addTarget(
            context.coordinator,
            action: #selector(Coordinator.valueChanged(_:)),
            for: .valueChanged
        )
        return silSwitch
    }

    func updateUIView(_ uiView: SILSwitch, context: Context) {
        context.coordinator.isOn = $isOn
        if uiView.isOn != isOn {
            uiView.isOn = isOn
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(isOn: $isOn)
    }

    final class Coordinator: NSObject {
        var isOn: Binding<Bool>

        init(isOn: Binding<Bool>) {
            self.isOn = isOn
        }

        @objc func valueChanged(_ sender: SILSwitch) {
            if isOn.wrappedValue != sender.isOn {
                isOn.wrappedValue = sender.isOn
            }
        }
    }
}

/// UIKit-backed number field: SwiftUI's `.toolbar(placement: .keyboard)` is not
/// attached when the view is hosted outside a NavigationView, so the "Done"
/// accessory is added via `UITextField.addDoneButton()` instead.
private struct GATTReliabilityNumericTextField: UIViewRepresentable {
    let placeholder: String
    @Binding var text: String
    let maxValue: Int

    // Explicit init — memberwise synthesis for UIViewRepresentable + @Binding
    // can omit later stored properties and yield "Extra argument 'maxValue'".
    init(placeholder: String, text: Binding<String>, maxValue: Int) {
        self.placeholder = placeholder
        self._text = text
        self.maxValue = maxValue
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text, maxValue: maxValue)
    }

    func makeUIView(context: Context) -> UITextField {
        let textField = UITextField()
        textField.placeholder = placeholder
        textField.borderStyle = .roundedRect
        textField.keyboardType = .numberPad
        textField.font = UIFont.stolzlRegular(size: 14) ?? .systemFont(ofSize: 14)
        textField.textColor = .appPrimaryText
        textField.adjustsFontForContentSizeCategory = false
        textField.setContentHuggingPriority(.defaultHigh, for: .vertical)
        textField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        textField.addDoneButton()
        textField.delegate = context.coordinator
        textField.addTarget(
            context.coordinator,
            action: #selector(Coordinator.textChanged(_:)),
            for: .editingChanged
        )
        textField.text = text
        return textField
    }

    func updateUIView(_ textField: UITextField, context: Context) {
        context.coordinator.text = $text
        context.coordinator.maxValue = maxValue
        // Never overwrite while the user is typing — avoids cross-field binding glitches
        // when many numeric fields (GATT + Advanced timeouts) are on screen.
        guard !textField.isFirstResponder else { return }
        if textField.text != text {
            textField.text = text
        }
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var text: Binding<String>
        var maxValue: Int

        init(text: Binding<String>, maxValue: Int) {
            self.text = text
            self.maxValue = maxValue
        }

        func textField(
            _ textField: UITextField,
            shouldChangeCharactersIn range: NSRange,
            replacementString string: String
        ) -> Bool {
            // Allow deletions.
            if string.isEmpty { return true }
            // Digits only.
            guard string.allSatisfy(\.isNumber) else { return false }

            let current = textField.text ?? ""
            guard let textRange = Range(range, in: current) else { return false }
            let proposed = current.replacingCharacters(in: textRange, with: string)
            if proposed.isEmpty { return true }
            // Limit by digit count of max (e.g. 60000 → 5 digits), not numeric value.
            // Value-based blocking wrongly capped prefixes like "6666" at 4 digits when
            // max is 60000; out-of-range values stay editable so the inline error can show.
            let maxDigits = String(max(maxValue, 0)).count
            guard proposed.count <= maxDigits else { return false }
            // Still reject Int overflow (more digits than Int can hold).
            return Int(proposed) != nil
        }

        @objc func textChanged(_ sender: UITextField) {
            let filtered = (sender.text ?? "").filter(\.isNumber)
            if filtered != sender.text {
                sender.text = filtered
            }
            if text.wrappedValue != filtered {
                text.wrappedValue = filtered
            }
        }

        func textFieldDidEndEditing(_ textField: UITextField) {
            let filtered = (textField.text ?? "").filter(\.isNumber)
            textField.text = filtered
            text.wrappedValue = filtered
        }
    }
}

private struct GATTReliabilityActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(
        _ uiViewController: UIActivityViewController,
        context: Context
    ) {}
}
extension UIApplication {
    func endEditing() {
        sendAction(
            #selector(UIResponder.resignFirstResponder),
            to: nil,
            from: nil,
            for: nil
        )
    }
}
