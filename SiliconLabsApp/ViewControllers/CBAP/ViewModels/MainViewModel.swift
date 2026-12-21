import Foundation
import Security
import UIKit
import CoreBluetooth
import Combine

enum BLEMode: Equatable {
    case idle, advertising, scanning
}

/// Coordinates the demo: **Central** (scan + `CBCentralManager` + one shared `CentralBLEManager`)
/// or **Peripheral** (`PeripheralBLEManager`), logs, and passkey banner. Only one mode is active at a time;
/// switching Scan ↔ Start Adv tears down the other side’s connections and clears ephemeral UI.
class MainViewModel: NSObject, ObservableObject {
    // MARK: - Published UI state
    @Published var uiLogs: [LogMessage] = []
    @Published var showDevicePicker = false
    @Published var discoveredPeripherals: [CBPeripheral] = []
    /// Authenticated central-role links only (UI "Connected devices"). Not set until CBAP succeeds.
    @Published var connectedDevices: [String: CBPeripheral] = [:]
    /// True while a central-role BLE link is up but not yet authenticated (hides Connected UI / blocks Start Adv).
    @Published private(set) var isCentralLinking = false
    @Published var currentMode: BLEMode = .idle
    @Published var passkeyToShow: Int?
    @Published var isBluetoothOn = true
    /// Authenticated peripheral-role client only (UI "Connected devices"). Set after encrypted Digital.
    @Published var peripheralConnectedCentralId: String?
    /// True after the success path that logs "Advertising started as 'CBAP'" (enables Stop Advertisement UI)
    @Published var isPeripheralAdvertising = false
    /// Shown when user tries Scan or Start ADV without default root, factory, batch, device, and private key.
    @Published var showCertificateRequiredAlert = false
    /// Wired by `CBAPDemoHostingController` to push the Certificate screen.
    var openCertificateHandler: (() -> Void)?
    /// Blinky-style Activity Log session (Central + Peripheral).
    let activityLogHelper = SILCBAPActivityLogHelper()
    // MARK: - Private BLE
    private var centralManager: CBCentralManager!
    private var bleCentral: CentralBLEManager?
    private var blePeripheral: PeripheralBLEManager?
    /// Cancels a pending stop→start after Disconnect so Stop / Start Adv cannot race.
    private var peripheralRestartWorkItem: DispatchWorkItem?
    /// BLE link up but CBAP/passkey not finished yet — not shown in Connected devices UI.
    private var linkingDevices: [String: CBPeripheral] = [:]
    /// Peripheral-role: client subscribed but not yet authenticated (passkey / Digital pending).
    private var linkingPeripheralCentralId: String?
    /// Local 0/1 for D1 button labels per `CBPeripheral.identifier`; writes go to 2A56.
    private var deviceDigitalStates: [String: UInt8] = [:]

    override init() {
        super.init()
        if !CBAPSession.testVectorsMatch() {
            NSLog("[CBAP] Session test vectors FAILED")
        }
        centralManager = CBCentralManager(delegate: self, queue: .main)
    }

    /// Firmware checks root ← factory ← batch ← device once at startup.
    /// Do the same the first time this demo opens. A later connection reuses the result
    /// unless one of the four certificates changed.
    func checkLocalChainOnLaunch() {
        // Force readiness refresh so wrong persisted defaults never open Scan by mistake.
        let ready = CertificateStore.shared.refreshDemoReadiness(forceCrypto: true)
        if ready {
            addLog("[CBAP] Local certificate chain checked: root, factory, batch, device")
        } else if CertificateStore.shared.hasAllDefaults {
            addLog("[CBAP ERROR] Local certificate chain is not valid. Select proper certificates.")
        } else {
            addLog("[CBAP ERROR] Set default Root, Factory, Batch, Device, and private key.")
        }
    }

    // MARK: - Logging

    func addLog(_ text: String, fromDevice: Bool = false) {
        // LogRow already draws the [I]/[D] badge — strip any leading tag from callers.
        var cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["[I] ", "[D] ", "[I]", "[D]"] {
            if cleaned.hasPrefix(prefix) {
                cleaned = String(cleaned.dropFirst(prefix.count))
                    .trimmingCharacters(in: .whitespaces)
                break
            }
        }
        uiLogs.append(LogMessage(text: cleaned, isFromDevice: fromDevice))
        // Mirror into shared Activity Log (Blinky infrastructure).
        let tagged = fromDevice ? "[D] \(cleaned)" : "[I] \(cleaned)"
        let modeRaw: Int
        switch currentMode {
        case .idle: modeRaw = 0
        case .advertising: modeRaw = 1
        case .scanning: modeRaw = 2
        }
        activityLogHelper.logConsoleLine(tagged, isFromDevice: fromDevice, modeRaw: modeRaw)
    }

    func clearLogs() { uiLogs.removeAll() }

    /// Teardown central role: stop scan, drop GATT sessions, cancel all connections.
    private func disconnectAllCentralRoleConnections() {
        if centralManager.state == .poweredOn {
            centralManager.stopScan()
        }
        for p in Array(connectedDevices.values) {
            centralManager.cancelPeripheralConnection(p)
        }
        bleCentral?.disconnectAll()
        connectedDevices.removeAll()
        linkingDevices.removeAll()
        isCentralLinking = false
        deviceDigitalStates.removeAll()
    }

    private func refreshCentralLinkingFlag() {
        isCentralLinking = !linkingDevices.isEmpty
    }

    /// Dismiss passkey UI and clear logs (used when switching Scan ↔ Start Adv).
    private func resetEphemeralUIState() {
        dismissPasskey()
        clearLogs()
    }

    // MARK: - Central (Scan)

    func onScanDeviceTapped() {
        guard CertificateStore.shared.isReadyForDemo else {
            // Defer alert so we don't mutate presentation state mid-button hit-test
            // (can EXC_BAD_ACCESS inside UIHostingController).
            addLog("[CBAP ERROR] Set default Root, Factory, Batch, Device, and private key before scanning.")
            DispatchQueue.main.async { [weak self] in
                self?.showCertificateRequiredAlert = true
            }
            return
        }
        // Phone as peripheral: Scan is disabled in UI; refuse if still advertising/linked.
        guard currentMode != .advertising,
              !isPeripheralAdvertising,
              peripheralConnectedCentralId == nil else {
            addLog("Stop advertising / disconnect before scanning.")
            return
        }
        // Do not tear down existing central links — Scan only opens the picker.
        dismissPasskey()
        currentMode = .scanning
        discoveredPeripherals.removeAll()
        addLog("[I] Searching for CBAP devices...")

        // Present sheet first; start CB scan on the next run-loop turn to avoid a
        // UIHostingController + CoreBluetooth race (EXC_BAD_ACCESS on Scan tap).
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.showDevicePicker = true
            self.startCentralScan()
        }
    }

    private func startCentralScan() {
        guard centralManager.state == .poweredOn else {
            isBluetoothOn = false
            addLog("[CBAP ERROR] Bluetooth is not powered on. Enable Bluetooth and try again.")
            return
        }
        centralManager.scanForPeripherals(
            withServices: [CBAPServiceUUID.cbap],
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )
        addLog("[I] Scanning started.")
    }

    func onDeviceSelected(_ peripheral: CBPeripheral) {
        showDevicePicker = false
        if centralManager.state == .poweredOn {
            centralManager.stopScan()
            centralManager.connect(peripheral, options: nil)
        }
        addLog("[I] Connection opened to \(peripheral.name ?? peripheral.identifier.uuidString).")
    }

    func dismissDevicePicker() {
        // Guard: Cancel + dimmed-backdrop can both fire once; log only on a real dismiss.
        guard showDevicePicker else { return }
        showDevicePicker = false
        if centralManager.state == .poweredOn {
            centralManager.stopScan()
        }
        // LogRow already renders the [I] badge — do not prefix again.
        addLog("Scanning stopped.")
        if connectedDevices.isEmpty && linkingDevices.isEmpty {
            currentMode = .idle
        }
    }

    func sendDigitalToggle(identifier: String) {
        let current = deviceDigitalStates[identifier] ?? 0
        let newState: UInt8 = current == 0 ? 1 : 0
        deviceDigitalStates[identifier] = newState
        bleCentral?.writeDigital(identifier: identifier, value: newState)
        addLog("[I] Toggled digital (\(current)->\(newState)) to …\(identifier.suffix(8))")
    }

    func disconnect(_ identifier: String) {
        if let p = connectedDevices[identifier] ?? linkingDevices[identifier] {
            centralManager.cancelPeripheralConnection(p)
        }
        bleCentral?.disconnect(identifier: identifier)
        connectedDevices.removeValue(forKey: identifier)
        linkingDevices.removeValue(forKey: identifier)
        refreshCentralLinkingFlag()
        deviceDigitalStates.removeValue(forKey: identifier)
    }

    /// Disconnect every central-role device and clear the Connected devices UI.
    func disconnectAllConnectedDevices() {
        let ids = Set(connectedDevices.keys).union(linkingDevices.keys)
        guard !ids.isEmpty else { return }
        for id in ids {
            disconnect(id)
        }
        dismissPasskey()
        addLog("[I] Disconnected.")
        if currentMode == .scanning {
            currentMode = .idle
        }
    }

    // MARK: - Peripheral (Advertise)

    func onStartAdvertisingTapped() {
        guard CertificateStore.shared.isReadyForDemo else {
            addLog("[CBAP ERROR] Set default Root, Factory, Batch, Device, and private key before advertising.")
            showCertificateRequiredAlert = true
            return
        }
        // Phone as central: must Disconnect before switching to peripheral advertising.
        guard connectedDevices.isEmpty && linkingDevices.isEmpty else {
            addLog("Disconnect the connected device before starting advertisement.")
            return
        }
        // Client already linked: only resume ADV — never rebuild GATT / never re-ask passkey.
        if blePeripheral != nil,
           (peripheralConnectedCentralId != nil
            || linkingPeripheralCentralId != nil
            || blePeripheral?.hasActiveCentral == true) {
            dismissPasskey()
            currentMode = .advertising
            blePeripheral?.resumeAdvertising()
            isPeripheralAdvertising = true
            addLog("[I] Peripheral: Advertising started as 'CBAP'")
            return
        }
        // Manager still up (ADV was stopped) with no client — resume without tearing down.
        if blePeripheral != nil {
            dismissPasskey()
            currentMode = .advertising
            blePeripheral?.resumeAdvertising()
            isPeripheralAdvertising = true
            addLog("[I] Peripheral: Advertising started as 'CBAP'")
            return
        }
        showDevicePicker = false
        discoveredPeripherals.removeAll()
        resetEphemeralUIState()
        peripheralRestartWorkItem?.cancel()
        peripheralRestartWorkItem = nil
        currentMode = .advertising
        startPeripheral()
    }

    private func startPeripheral() {
        // Replace any prior manager cleanly (Disconnect / Stop → Start must not leak the old server).
        blePeripheral?.stop()
        blePeripheral = nil
        peripheralConnectedCentralId = nil
        linkingPeripheralCentralId = nil
        isPeripheralAdvertising = false
        // New GATT server → require CBAP/passkey again. Stale bonds after Settings-forget
        // or peer reset must not skip pairing (in-memory / legacy UserDefaults).
        CBAPBondStore.forgetAll()
        guard CertificateStore.shared.isReadyForDemo else {
            addLog("[CBAP ERROR] Please select default Root, Factory, Batch, Device, and private key in the Certificate tab.")
            currentMode = .idle
            return
        }
        blePeripheral = PeripheralBLEManager()
        blePeripheral?.delegate = self
        blePeripheral?.start(deviceName: "CBAP") { [weak self] success in
            if success {
                self?.addLog("[I] Peripheral: Advertising started as 'CBAP'")
                self?.isPeripheralAdvertising = true
            } else {
                self?.addLog("[CBAP ERROR] Failed to start peripheral")
                self?.currentMode = .idle
                self?.isPeripheralAdvertising = false
            }
        }
    }

    /// Stop Advertising while a client is connected: leave the GATT link + Connected UI intact.
    /// With no client, tears down the peripheral server (same as before).
    func stopAdvertisingOnly() {
        if peripheralConnectedCentralId != nil || linkingPeripheralCentralId != nil {
            guard blePeripheral != nil else { return }
            let wasAdvertising = isPeripheralAdvertising
            blePeripheral?.stopAdvertisingOnly()
            isPeripheralAdvertising = false
            // Keep `currentMode == .advertising` so disconnect logging / role stay coherent.
            if wasAdvertising {
                addLog("[I] Advertising stopped")
            }
            return
        }
        stopPeripheral(logStop: true)
    }

    /// Tears down the peripheral GATT server. Pass `logStop: true` when logging an explicit stop.
    func stopPeripheral(logStop: Bool = false) {
        let wasActive = isPeripheralAdvertising || peripheralConnectedCentralId != nil || linkingPeripheralCentralId != nil || blePeripheral != nil
        peripheralRestartWorkItem?.cancel()
        peripheralRestartWorkItem = nil
        currentMode = .idle
        isPeripheralAdvertising = false
        peripheralConnectedCentralId = nil
        linkingPeripheralCentralId = nil
        blePeripheral?.stop()
        blePeripheral = nil
        CBAPBondStore.forgetAll()
        if logStop, wasActive {
            addLog("[I] Advertising stopped")
        }
    }

    /// Phone as peripheral: drop the client and stop the GATT server. Does not auto-restart advertising.
    func disconnectPeripheralClient() {
        guard peripheralConnectedCentralId != nil || isPeripheralAdvertising || linkingPeripheralCentralId != nil else { return }
        dismissPasskey()
        addLog("Disconnected.")
        stopPeripheral(logStop: false)
    }

    // MARK: - Passkey

    func dismissPasskey() { passkeyToShow = nil }

    /// From “Certificates required” alert: open the Certificate screen.
    func openCertificateTabFromAlert() {
        showCertificateRequiredAlert = false
        openCertificateHandler?()
    }

    /// Writes clipboard first, on main, then publishes so iOS can paste the code into the system pairing dialog.
    private func receivePasskeyForPairingUI(_ passkey: Int) {
        let s = String(format: "%06d", passkey)
        let work = { [weak self] in
            UIPasteboard.general.string = s
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            self?.passkeyToShow = passkey
        }
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.sync(execute: work)
        }
    }
}

// MARK: - CBCentralManagerDelegate

extension MainViewModel: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        isBluetoothOn = central.state == .poweredOn
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                         advertisementData: [String: Any], rssi RSSI: NSNumber) {
        if !discoveredPeripherals.contains(where: { $0.identifier == peripheral.identifier }) {
            discoveredPeripherals.append(peripheral)
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        let id = peripheral.identifier.uuidString
        // Link is up; CBAP/passkey still pending — do not show Connected devices yet.
        linkingDevices[id] = peripheral
        refreshCentralLinkingFlag()
        addLog("[I] Connected to \(peripheral.name ?? id)")

        // Reuse a single manager; it holds one `CentralSession` per peripheral UUID in `connect`.
        if bleCentral == nil {
            bleCentral = CentralBLEManager()
            bleCentral?.delegate = self
        }
        bleCentral?.connect(peripheral: peripheral)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        let id = peripheral.identifier.uuidString
        linkingDevices.removeValue(forKey: id)
        refreshCentralLinkingFlag()
        addLog("[ERROR] Connection failed: \(error?.localizedDescription ?? "unknown")")
    }

    // Clear maps here first; `handleDisconnect` also ends the protocol session and fires `centralDidDisconnect`
    // (which may remove the same id again if still present).
    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        let id = peripheral.identifier.uuidString
        let wasShown = connectedDevices.removeValue(forKey: id) != nil
        let wasLinking = linkingDevices.removeValue(forKey: id) != nil
        refreshCentralLinkingFlag()
        deviceDigitalStates.removeValue(forKey: id)
        if wasLinking { dismissPasskey() }
        bleCentral?.handleDisconnect(peripheral: peripheral)
        if wasShown || wasLinking { addLog("[I] Disconnected \(peripheral.name ?? id)") }
    }
}

// MARK: - CentralBLEDelegate

extension MainViewModel: CentralBLEDelegate {
    func centralDidDisconnect(_ peripheral: CBPeripheral) {
        let id = peripheral.identifier.uuidString
        connectedDevices.removeValue(forKey: id)
        linkingDevices.removeValue(forKey: id)
        refreshCentralLinkingFlag()
        deviceDigitalStates.removeValue(forKey: id)
        dismissPasskey()
    }

    func centralDidLog(_ message: String, isFromDevice: Bool) {
        addLog(message, fromDevice: isFromDevice)
    }

    func centralDidPreparePasskey(_ passkey: String, peripheral: CBPeripheral) {
        if let value = Int(passkey) {
            receivePasskeyForPairingUI(value)
        }
        addLog("[I] Passkey received: \(passkey)")
    }

    func centralDidAuthenticate(_ peripheral: CBPeripheral) {
        let id = peripheral.identifier.uuidString
        linkingDevices.removeValue(forKey: id)
        refreshCentralLinkingFlag()
        connectedDevices[id] = peripheral
        dismissPasskey()
        addLog("[I] Authenticated \(peripheral.name ?? id)")
    }

    func centralShouldDisconnect(_ peripheral: CBPeripheral) {
        centralManager.cancelPeripheralConnection(peripheral)
    }
}

// MARK: - PeripheralBLEDelegate

extension MainViewModel: PeripheralBLEDelegate {
    func peripheralDidStartAdvertising() {
        addLog("[I] Peripheral: Advertising started", fromDevice: false)
    }

    func peripheralDidConnect(_ central: CBCentral) {
        // Link/subscribe started; CBAP/passkey still pending — do not show Connected devices yet.
        linkingPeripheralCentralId = central.identifier.uuidString
        addLog("[I] Peripheral: Client connected", fromDevice: false)
    }

    func peripheralDidAuthenticate(_ central: CBCentral) {
        let apply = { [weak self] in
            guard let self else { return }
            let id = central.identifier.uuidString
            self.linkingPeripheralCentralId = id
            guard self.peripheralConnectedCentralId != id else { return }
            self.peripheralConnectedCentralId = id
            self.dismissPasskey()
            self.addLog("[I] Peripheral: Client authenticated", fromDevice: false)
        }
        if Thread.isMainThread {
            apply()
        } else {
            DispatchQueue.main.async(execute: apply)
        }
    }

    func peripheralDidDisconnect(_ central: CBCentral) {
        let id = central.identifier.uuidString
        let wasShown = peripheralConnectedCentralId == id
        let wasLinking = linkingPeripheralCentralId == id
        if wasShown { peripheralConnectedCentralId = nil }
        if wasLinking { linkingPeripheralCentralId = nil }
        dismissPasskey()
        // Clear Connected UI when the peer drops (including EFR power-off).
        if wasShown || wasLinking {
            addLog("[I] Peripheral: Client disconnected", fromDevice: false)
        }
    }

    func peripheralDidLog(_ message: String, isFromDevice: Bool) {
        addLog(message, fromDevice: isFromDevice)
    }

    func peripheralDidPreparePasskey(_ passkey: String) {
        // Already showing Connected — ignore a late/spurious passkey (e.g. Start Adv while linked).
        if peripheralConnectedCentralId != nil {
            addLog("[I] Peripheral: Ignoring passkey; client already connected.")
            return
        }
        if let value = Int(passkey) {
            receivePasskeyForPairingUI(value)
        }
        addLog("[I] Peripheral: Passkey: \(passkey)")
    }

    func peripheralDidReceiveDigital(_ value: UInt8) {
        addLog(value == 0 ? "[I] LED off" : "[I] LED on", fromDevice: true)
    }
}

// MARK: - Activity Log (embedded so target membership cannot miss these types)

enum SILCBAPDemoConfiguration {
    static let demoName = "CBAP"
    static let demoLabel = "CBAP Demo"

    enum Partition {
        static let central = "central"
        static let peripheral = "peripheral"
        /// Shown under both Central and Peripheral segments.
        static let shared = "shared"
    }

    enum Role {
        case central
        case peripheral
    }

    static func partition(for source: SILDemoLogSource) -> String {
        switch source {
        case .central: return Partition.central
        case .peripheral: return Partition.peripheral
        case .system: return Partition.shared
        }
    }

    static func partition(for role: Role) -> String {
        switch role {
        case .central: return Partition.central
        case .peripheral: return Partition.peripheral
        }
    }

    static func partitionKeys(for role: Role) -> [String] {
        [partition(for: role), Partition.shared]
    }
}


final class SILCBAPActivityLogHelper: NSObject {

    /// Active helper for the open CBAP demo session (used when setting certificate defaults).
    static weak var active: SILCBAPActivityLogHelper?

    private var logger: SILDemoLogger?
    private(set) var isSessionActive = false
    private var didLogSessionStart = false
    private var loggedCertificateIds = Set<String>()
    private var certificateDefaultObserver: NSObjectProtocol?

    func startSession() {
        logger = SILDemoActivityLogService.shared.startSession(
            demoName: SILCBAPDemoConfiguration.demoName,
            demoLabel: SILCBAPDemoConfiguration.demoLabel
        )
        isSessionActive = true
        didLogSessionStart = false
        loggedCertificateIds.removeAll()
        Self.active = self
        certificateDefaultObserver = NotificationCenter.default.addObserver(
            forName: CertificateViewModel.certificateDefaultSetNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let item = note.object as? CertificateItem else { return }
            self?.logCertificateAttached(item)
        }
    }

    func endSession(reason: String) {
        guard isSessionActive else { return }
        isSessionActive = false
        if let observer = certificateDefaultObserver {
            NotificationCenter.default.removeObserver(observer)
            certificateDefaultObserver = nil
        }
        logger = nil
        if Self.active === self { Self.active = nil }
        SILDemoActivityLogService.shared.endCurrentSession(reason: reason)
    }

    // MARK: - Session

    func logDemoStarted() {
        guard isSessionActive, !didLogSessionStart else { return }
        didLogSessionStart = true
        logInfo(
            title: "Demo Started",
            source: .central,
            details: "Triggered by: App"
        )
        logInfo(
            title: "CBAP session",
            source: .system,
            details: "Protocol events from central and peripheral modes are recorded here."
        )
        logAttachedDefaultsIfNeeded()
    }

    func logDemoStopped() {
        logInfo(title: "Demo Stopped", source: .central, details: "Triggered by: App")
    }

    // MARK: - Certificates

    func logCertificateAttached(_ item: CertificateItem) {
        guard isSessionActive else { return }
        let key = item.id.uuidString
        guard !loggedCertificateIds.contains(key) else { return }
        loggedCertificateIds.insert(key)

        let typeLabel: String
        switch item.type {
        case .root:       typeLabel = "ROOT"
        case .factory:    typeLabel = "FACTORY"
        case .batch:      typeLabel = "BATCH"
        case .device:     typeLabel = "DEVICE"
        case .privateKey: typeLabel = "Device Private Key"
        }

        logInfo(
            title: "Certificate attached (\(typeLabel))",
            source: .central,
            details: Self.certificateDetailBody(for: item)
        )
    }

    func logAttachedDefaultsIfNeeded() {
        let store = CertificateStore.shared
        if let item = store.defaultRoot { logCertificateAttached(item) }
        if let item = store.defaultFactory { logCertificateAttached(item) }
        if let item = store.defaultBatch { logCertificateAttached(item) }
        if let item = store.defaultDevice { logCertificateAttached(item) }
        if let item = store.defaultDevicePrivateKey { logCertificateAttached(item) }
    }

    // MARK: - Central role

    func logScanStarted() {
        logInfo(title: "INFO", source: .central, details: "[I] Searching for CBAP devices...")
    }

    func logScanStopped() {
        logInfo(title: "INFO", source: .central, details: "Scanning stopped.")
    }

    func logCentralConnecting(name: String) {
        logInfo(title: "INFO", source: .central, details: "[I] Connection opened to \(name).")
    }

    func logCentralConnected(name: String) {
        logInfo(title: "INFO", source: .central, details: "[I] Connected to \(name)")
    }

    func logCentralAuthenticated(name: String) {
        logInfo(title: "INFO", source: .central, details: "[I] Authenticated \(name)")
    }

    func logCentralDisconnected(name: String) {
        logInfo(title: "INFO", source: .central, details: "[I] Disconnected \(name)")
    }

    func logPasskeyReceived(_ passkey: String) {
        logInfo(title: "INFO", source: .central, details: "[I] Passkey received: \(passkey)")
    }

    // MARK: - Peripheral role

    func logAdvertisingStarted() {
        logInfo(title: "INFO", source: .peripheral, details: "[I] Peripheral: Advertising started")
        logInfo(title: "INFO", source: .peripheral, details: "[I] Peripheral: Started advertising as 'CBAP'")
    }

    func logAdvertisingStopped() {
        logInfo(title: "INFO", source: .peripheral, details: "[I] Advertising stopped")
    }

    func logPeripheralClientConnected() {
        logInfo(title: "INFO", source: .peripheral, details: "[I] Peripheral: Client connected")
    }

    func logPeripheralClientAuthenticated() {
        logInfo(title: "INFO", source: .peripheral, details: "[I] Peripheral: Client authenticated")
    }

    func logPeripheralClientDisconnected() {
        logInfo(title: "INFO", source: .peripheral, details: "[I] Peripheral: Client disconnected")
    }

    func logPeripheralDisconnectedByUser() {
        logInfo(title: "INFO", source: .peripheral, details: "Disconnected.")
    }

    func logPeripheralPasskey(_ passkey: String) {
        logInfo(title: "INFO", source: .peripheral, details: "[I] Peripheral: Passkey: \(passkey)")
    }

    // MARK: - Generic console mirror

    /// Mirrors CBAP on-screen console lines into the Activity Log with Central/Peripheral source.
    /// - Parameter modeRaw: 0 idle, 1 advertising (peripheral), 2 scanning (central)
    func logConsoleLine(_ text: String, isFromDevice: Bool, modeRaw: Int) {
        guard isSessionActive else { return }
        let source: SILDemoLogSource
        switch modeRaw {
        case 1:  source = .peripheral
        case 2:  source = .central
        default: source = isFromDevice ? .peripheral : .system
        }
        let title = isFromDevice ? "DETAIL" : "INFO"
        let body = text.hasPrefix("[") ? text : (isFromDevice ? "[D] \(text)" : "[I] \(text)")
        logInfo(title: title, source: source, details: body)
    }

    // MARK: - Internals

    private func logInfo(title: String, source: SILDemoLogSource, details: String?) {
        guard isSessionActive else { return }
        logger?.info(
            title,
            source: source,
            details: details,
            partitionKey: SILCBAPDemoConfiguration.partition(for: source)
        )
    }

    static func certificateDetailBody(for item: CertificateItem) -> String {
        let sizePart: String
        if let bytes = item.sizeBytes {
            sizePart = "\(item.name) (\(bytes) bytes)"
        } else {
            sizePart = item.name
        }

        if item.type == .privateKey {
            return """
            \(sizePart)
            Material: private key file (contents not logged)
            """
        }

        // iOS: use SecCertificateCopySubjectSummary only (SecCertificateCopyValues is unavailable).
        guard let der = CBAPCertificateManager.loadCertDer(from: item),
              let cert = SecCertificateCreateWithData(nil, der as CFData) else {
            return sizePart
        }

        var lines = [sizePart]
        if let summary = SecCertificateCopySubjectSummary(cert) as String?, !summary.isEmpty {
            lines.append("Subject: \(summary)")
        }
        lines.append("Size: \(der.count) bytes")
        return lines.joined(separator: "\n")
    }
}
