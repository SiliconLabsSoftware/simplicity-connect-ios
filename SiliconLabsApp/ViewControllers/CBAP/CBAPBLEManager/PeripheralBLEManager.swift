import Foundation
import CoreBluetooth
import CryptoKit

protocol PeripheralBLEDelegate: AnyObject {
    func peripheralDidStartAdvertising()
    func peripheralDidConnect(_ central: CBCentral)
    /// Bonded reconnect or first-time auth complete — show Connected devices UI.
    func peripheralDidAuthenticate(_ central: CBCentral)
    func peripheralDidDisconnect(_ central: CBCentral)
    func peripheralDidLog(_ message: String, isFromDevice: Bool)
    func peripheralDidPreparePasskey(_ passkey: String)
    func peripheralDidReceiveDigital(_ value: UInt8)
}

/// iPhone as GATT server. The EFR central drives the 7 CBAP characteristics.
class PeripheralBLEManager: NSObject {
    weak var delegate: PeripheralBLEDelegate?

    private var manager: CBPeripheralManager?
    private var deviceName = "CBAP"
    private var startCompletion: ((Bool) -> Void)?

    private var batchServerChar: CBMutableCharacteristic?
    private var batchClientChar: CBMutableCharacteristic?
    private var deviceServerChar: CBMutableCharacteristic?
    private var deviceClientChar: CBMutableCharacteristic?
    private var sessionServerChar: CBMutableCharacteristic?
    private var sessionClientChar: CBMutableCharacteristic?
    private var pairingChar: CBMutableCharacteristic?
    private var digitalChar: CBMutableCharacteristic?

    private let certManager = CBAPCertificateManager()
    private var connectedCentral: CBCentral?
    private var didAnnounceConnection = false
    private var fragmentPayloadLen = 19

    private var indicateChar: CBMutableCharacteristic?
    private var pendingFragment: Data?
    private var localAgreement: P256.KeyAgreement.PrivateKey?
    private var sessionKeys: CBAPSession.Keys?
    private var inboundKind: String?
    private var pendingServiceAdds = 0
    private var sentBatch = false
    private var sentDevice = false
    private var sentPairing = false
    /// Last Digital byte applied — central retries 0x01 during pairing; only log on change.
    private var lastDigitalValue: UInt8?
    /// Subscribed characteristic UUIDs per central — empty set means the peer has left.
    private var subscribedCharacteristicUUIDs: [UUID: Set<CBUUID>] = [:]
    /// Log "already bonded" once per connection cycle.
    private var didLogBondedReconnect = false
    /// Fire `peripheralDidAuthenticate` once per connection cycle.
    private var didAnnounceAuthenticated = false
    /// When the user taps Stop Advertising, do not auto-restart ADV on CCCD teardown.
    private var userStoppedAdvertising = false
    /// Watches system ACL disconnect (EFR power-off). No GATT silence timer —
    /// bonded peers stay quiet with empty CCCDs while still powered.
    private var peerACLWatcher: CBAPPeerACLWatcher?
    /// Pending confirmation that an authenticated central left after dropping every subscription.
    private var linkLossCheck: DispatchWorkItem?
    private static let linkLossGrace: TimeInterval = 2.0

    /// True while a central is attached to this GATT server (authenticated or linking).
    var hasActiveCentral: Bool { connectedCentral != nil }

    func start(deviceName: String = "CBAP", completion: ((Bool) -> Void)? = nil) {
        self.deviceName = deviceName
        self.startCompletion = completion
        userStoppedAdvertising = false
        stopPeerACLWatcher()
        resetSession()
        guard certManager.loadLocalMaterials() else {
            delegate?.peripheralDidLog("[CBAP ERROR] \(certManager.localChainError ?? "Local certificate chain is not valid")", isFromDevice: false)
            completion?(false)
            return
        }
        guard CertificateStore.shared.defaultDevicePrivateKey.flatMap(CBAPSession.loadDeviceKey) != nil else {
            delegate?.peripheralDidLog("[CBAP ERROR] Device private key could not be loaded", isFromDevice: false)
            completion?(false)
            return
        }
        manager = CBPeripheralManager(delegate: self, queue: .main)
    }

    func stop() {
        stopPeerACLWatcher()
        manager?.stopAdvertising()
        manager?.removeAllServices()
        manager = nil
        connectedCentral = nil
        userStoppedAdvertising = false
        resetSession()
    }

    /// Stop broadcasting only — keep GATT services and any connected central.
    func stopAdvertisingOnly() {
        userStoppedAdvertising = true
        manager?.stopAdvertising()
    }

    /// Resume advertising without rebuilding the peripheral server.
    func resumeAdvertising() {
        userStoppedAdvertising = false
        startAdvertising()
    }

    private func shouldSkipCBAP(for central: CBCentral) -> Bool {
        // Already authenticated this link, or remembered bond — never mint a new passkey.
        didAnnounceAuthenticated || CBAPBondStore.resolveBonded(central)
    }

    private func resetSession() {
        cancelLinkLossCheck()
        certManager.resetState()
        indicateChar = nil
        pendingFragment = nil
        localAgreement = nil
        sessionKeys = nil
        inboundKind = nil
        didAnnounceConnection = false
        sentBatch = false
        sentDevice = false
        sentPairing = false
        lastDigitalValue = nil
        subscribedCharacteristicUUIDs.removeAll()
        pendingServiceAdds = 0
        didLogBondedReconnect = false
        didAnnounceAuthenticated = false
    }

    private func logBondedReconnectIfNeeded() {
        guard !didLogBondedReconnect else { return }
        didLogBondedReconnect = true
        delegate?.peripheralDidLog(
            "[CBAP] Central already bonded — skipping CBAP/passkey.",
            isFromDevice: false
        )
    }

    private func announceAuthenticatedIfNeeded(_ central: CBCentral) {
        guard !didAnnounceAuthenticated else { return }
        didAnnounceAuthenticated = true
        delegate?.peripheralDidAuthenticate(central)
        startPeerACLWatcher(for: central.identifier)
        peerACLWatcher?.arm()
    }

    /// iOS reports a dropped link to a GATT server only as unsubscribes. Wait briefly so
    /// a central that is still there (GATT activity, live mirror link) keeps Connected.
    private func scheduleLinkLossCheck() {
        guard linkLossCheck == nil else { return }
        delegate?.peripheralDidLog("[CBAP] Central dropped every subscription. Confirming link loss.", isFromDevice: false)
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.linkLossCheck = nil
            guard self.didAnnounceAuthenticated, let central = self.connectedCentral else { return }
            if self.peerACLWatcher?.hasConnectedMirror == true { return }
            self.delegate?.peripheralDidLog("[CBAP] Subscriptions gone — client disconnected.", isFromDevice: false)
            self.handleCentralDisconnected(central)
        }
        linkLossCheck = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.linkLossGrace, execute: work)
    }

    private func cancelLinkLossCheck() {
        linkLossCheck?.cancel()
        linkLossCheck = nil
    }

    private func hasAnySubscription(besides central: CBCentral, on characteristic: CBCharacteristic) -> Bool {
        let chars = [batchServerChar, deviceServerChar, sessionServerChar, pairingChar, digitalChar].compactMap { $0 }
        return chars.contains { char in
            (char.subscribedCentrals ?? []).contains { subscriber in
                !(char.uuid == characteristic.uuid && subscriber.identifier == central.identifier)
            }
        }
    }

    private func startPeerACLWatcher(for peerId: UUID) {
        // Refresh association even if a watcher already exists from noteCentral.
        if let peerACLWatcher {
            peerACLWatcher.associate(peerId: peerId)
            return
        }
        let watcher = CBAPPeerACLWatcher(
            peerId: peerId,
            onLog: { [weak self] msg in
                self?.delegate?.peripheralDidLog(msg, isFromDevice: false)
            },
            onDisconnected: { [weak self] in
                DispatchQueue.main.async {
                    // Ignore ACL events until Connected is shown — avoids pairing disruption
                    // when unrelated system peers disconnect.
                    guard let self, self.didAnnounceAuthenticated,
                          let central = self.connectedCentral else { return }
                    self.delegate?.peripheralDidLog(
                        "[CBAP] Peer ACL disconnected — client disconnected.",
                        isFromDevice: false
                    )
                    self.handleCentralDisconnected(central)
                }
            }
        )
        peerACLWatcher = watcher
        watcher.start()
    }

    private func stopPeerACLWatcher() {
        peerACLWatcher?.stop()
        peerACLWatcher = nil
    }

    /// Central fully unsubscribed — clear connection, reset CBAP session, keep advertising.
    private func handleCentralDisconnected(_ central: CBCentral) {
        guard connectedCentral?.identifier == central.identifier else {
            subscribedCharacteristicUUIDs[central.identifier] = nil
            return
        }
        stopPeerACLWatcher()
        connectedCentral = nil
        resetSession()
        _ = certManager.loadLocalMaterials()
        delegate?.peripheralDidDisconnect(central)
        // Do not fight an explicit Stop Advertising (would restart ADV and can re-trigger CBAP/passkey).
        if userStoppedAdvertising { return }
        if let manager, manager.state == .poweredOn, !manager.isAdvertising {
            startAdvertising()
        }
    }

    private func completeStart(success: Bool) {
        let cb = startCompletion
        startCompletion = nil
        cb?(success)
    }

    private func indicateOnly(_ uuid: CBUUID) -> CBMutableCharacteristic {
        CBMutableCharacteristic(type: uuid, properties: [.indicate], value: nil, permissions: [.readable])
    }

    private func writeOnly(_ uuid: CBUUID) -> CBMutableCharacteristic {
        CBMutableCharacteristic(type: uuid, properties: [.write], value: nil, permissions: [.writeable])
    }

    private func buildAndAddServices() {
        guard let manager, manager.state == .poweredOn else { return }

        batchServerChar = indicateOnly(CBAPCharUUID.batchCertServer)
        batchClientChar = writeOnly(CBAPCharUUID.batchCertClient)
        deviceServerChar = indicateOnly(CBAPCharUUID.deviceCertServer)
        deviceClientChar = writeOnly(CBAPCharUUID.deviceCertClient)
        sessionServerChar = indicateOnly(CBAPCharUUID.sessionKeyServer)
        sessionClientChar = writeOnly(CBAPCharUUID.sessionKeyClient)
        pairingChar = indicateOnly(CBAPCharUUID.pairingParametersServer)

        let cbapSvc = CBMutableService(type: CBAPServiceUUID.cbap, primary: true)
        cbapSvc.characteristics = [
            batchServerChar!, batchClientChar!,
            deviceServerChar!, deviceClientChar!,
            sessionServerChar!, sessionClientChar!,
            pairingChar!
        ]

        // .notify lets the EFR keep a CCCD after bonded CBAP unsubscribes; power-off then
        // delivers didUnsubscribe (no silence timer — that falsely dropped live links).
        digitalChar = CBMutableCharacteristic(
            type: CBAPCharUUID.digital,
            properties: [.read, .write, .notify],
            value: nil,
            permissions: [.readable, .writeable, .readEncryptionRequired, .writeEncryptionRequired]
        )
        let ioSvc = CBMutableService(type: CBAPServiceUUID.automationIO, primary: true)
        ioSvc.characteristics = [digitalChar!]

        pendingServiceAdds = 2
        manager.removeAllServices()
        manager.add(cbapSvc)
        manager.add(ioSvc)
        delegate?.peripheralDidLog("[GATT] Registered 7 CBAP characteristics + Digital", isFromDevice: false)
    }

    private func startAdvertising() {
        guard let manager, manager.state == .poweredOn else { return }
        // Short name so the 128-bit UUID stays in the advertising data. The EFR scans passively.
        manager.startAdvertising([
            CBAdvertisementDataLocalNameKey: deviceName,
            CBAdvertisementDataServiceUUIDsKey: [CBAPServiceUUID.cbap]
        ])
    }

    private func noteCentral(_ central: CBCentral) {
        // GATT activity: the central is still there.
        cancelLinkLossCheck()
        // New connection cycle (including same CBCentral.identifier after disconnect).
        if connectedCentral == nil || connectedCentral?.identifier != central.identifier {
            stopPeerACLWatcher()
            resetSession()
            _ = certManager.loadLocalMaterials()
        }
        connectedCentral = central
        // Start ACL watch early so peerConnected around link-up is captured for power-off.
        startPeerACLWatcher(for: central.identifier)
        let mtuPayload = central.maximumUpdateValueLength
        fragmentPayloadLen = max(1, mtuPayload - CBAPCertificateManager.fragmentHeaderLen)
        if !didAnnounceConnection {
            didAnnounceConnection = true
            delegate?.peripheralDidConnect(central)
            delegate?.peripheralDidLog("[CBAP] Indication payload \(fragmentPayloadLen) B", isFromDevice: false)
            // Already authenticated / bonded: show Connected immediately (do not wait for Digital).
            if shouldSkipCBAP(for: central) {
                logBondedReconnectIfNeeded()
                announceAuthenticatedIfNeeded(central)
            }
        }
    }

    private func startIndicate(_ data: Data, on char: CBMutableCharacteristic, label: String) {
        certManager.beginSending(data)
        indicateChar = char
        pendingFragment = certManager.nextOutboundChunk(payloadLen: fragmentPayloadLen)
        delegate?.peripheralDidLog("[CBAP] Indicating \(label) (\(data.count) B)", isFromDevice: false)
        pumpIndicates()
    }

    private func pumpIndicates() {
        guard let manager, let char = indicateChar, let central = connectedCentral else { return }
        while let fragment = pendingFragment {
            let accepted = manager.updateValue(fragment, for: char, onSubscribedCentrals: [central])
            if !accepted { return }
            pendingFragment = certManager.nextOutboundChunk(payloadLen: fragmentPayloadLen)
        }
        indicateChar = nil
        delegate?.peripheralDidLog("[CBAP] Indication complete", isFromDevice: false)
    }

    private func absorbWrite(_ value: Data, kind: String) -> Data? {
        if inboundKind != kind {
            certManager.beginReception()
            inboundKind = kind
        }
        let (complete, err) = certManager.handleRemoteCertChunk(value)
        if let err {
            delegate?.peripheralDidLog("[CBAP ERROR] \(kind) fragment: \(err)", isFromDevice: false)
            inboundKind = nil
            return nil
        }
        if complete != nil {
            inboundKind = nil
        }
        return complete
    }
}

extension PeripheralBLEManager: CBPeripheralManagerDelegate {
    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        delegate?.peripheralDidLog("[BLE] CBPeripheralManager state → \(peripheral.state.bleLogLabel)", isFromDevice: false)
        switch peripheral.state {
        case .poweredOn:
            buildAndAddServices()
        case .unsupported, .unauthorized, .poweredOff:
            completeStart(success: false)
        default:
            break
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        if let error {
            delegate?.peripheralDidLog("[ERROR] Add service: \(error.localizedDescription)", isFromDevice: false)
            completeStart(success: false)
            return
        }
        pendingServiceAdds = max(0, pendingServiceAdds - 1)
        if pendingServiceAdds == 0 {
            startAdvertising()
        }
    }

    func peripheralManagerDidStartAdvertising(_ peripheral: CBPeripheralManager, error: Error?) {
        if let error {
            delegate?.peripheralDidLog("[CBAP WARN] Advertising failed: \(error.localizedDescription)", isFromDevice: true)
            completeStart(success: false)
            return
        }
        delegate?.peripheralDidStartAdvertising()
        completeStart(success: true)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didSubscribeTo characteristic: CBCharacteristic) {
        noteCentral(central)
        var set = subscribedCharacteristicUUIDs[central.identifier] ?? []
        set.insert(characteristic.uuid)
        subscribedCharacteristicUUIDs[central.identifier] = set

        // Digital notify is link-loss only — do not start CBAP from it.
        if characteristic.uuid == CBAPCharUUID.digital {
            if shouldSkipCBAP(for: central) {
                logBondedReconnectIfNeeded()
                announceAuthenticatedIfNeeded(central)
            }
            return
        }

        // Already authenticated / bonded: reuse link — do not re-run CBAP or mint a new passkey.
        if shouldSkipCBAP(for: central) {
            logBondedReconnectIfNeeded()
            announceAuthenticatedIfNeeded(central)
            return
        }

        switch characteristic.uuid {
        case CBAPCharUUID.batchCertServer:
            // iOS can deliver the same subscription again. Sending the certificate
            // a second time makes the central reject the procedure.
            if sentBatch { return }
            guard let char = batchServerChar, let der = certManager.localBatchDer else { return }
            sentBatch = true
            startIndicate(der, on: char, label: "batch certificate")
        case CBAPCharUUID.deviceCertServer:
            if sentDevice { return }
            guard let char = deviceServerChar, let der = certManager.localDeviceDer else { return }
            sentDevice = true
            startIndicate(der, on: char, label: "device certificate")
        case CBAPCharUUID.sessionKeyServer:
            sendLocalSession(on: characteristic)
        case CBAPCharUUID.pairingParametersServer:
            if sentPairing { return }
            sendPairingParameters(on: characteristic)
        default:
            break
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didUnsubscribeFrom characteristic: CBCharacteristic) {
        let tracked = subscribedCharacteristicUUIDs[central.identifier] != nil
        if var set = subscribedCharacteristicUUIDs[central.identifier] {
            set.remove(characteristic.uuid)
            subscribedCharacteristicUUIDs[central.identifier] = set.isEmpty ? nil : set
        }
        guard let current = connectedCentral else { return }

        if didAnnounceAuthenticated {
            // Digital notify CCCD is our link-loss signal when the EFR enables it.
            if characteristic.uuid == CBAPCharUUID.digital,
               tracked || current.identifier == central.identifier {
                delegate?.peripheralDidLog(
                    "[CBAP] Digital notify unsubscribed — client disconnected.",
                    isFromDevice: false
                )
                handleCentralDisconnected(current)
                return
            }
            // The EFR never turns its CBAP indications off, so losing the last subscription
            // after authentication means the link dropped (EFR reset / power-off). iOS may
            // report it under the pre-pairing CBCentral identifier, so check every central.
            if !hasAnySubscription(besides: central, on: characteristic) {
                peerACLWatcher?.associate(peerId: central.identifier)
                scheduleLinkLossCheck()
            }
            return
        }

        if tracked, subscribedCharacteristicUUIDs[central.identifier] == nil {
            handleCentralDisconnected(central)
        }
    }

    func peripheralManagerIsReady(toUpdateSubscribers peripheral: CBPeripheralManager) {
        pumpIndicates()
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveRead request: CBATTRequest) {
        if request.characteristic.uuid == CBAPCharUUID.digital {
            noteCentral(request.central)
            request.value = Data([0x00])
            peripheral.respond(to: request, withResult: .success)
            return
        }
        peripheral.respond(to: request, withResult: .requestNotSupported)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        for req in requests {
            guard let value = req.value else {
                peripheral.respond(to: req, withResult: .invalidAttributeValueLength)
                continue
            }
            switch req.characteristic.uuid {
            case CBAPCharUUID.batchCertClient,
                 CBAPCharUUID.deviceCertClient,
                 CBAPCharUUID.sessionKeyClient:
                // Match EFR: bonded / already-authenticated peer skips CBAP (no new passkey).
                if shouldSkipCBAP(for: req.central) {
                    noteCentral(req.central)
                    logBondedReconnectIfNeeded()
                    announceAuthenticatedIfNeeded(req.central)
                    peripheral.respond(to: req, withResult: .insufficientAuthorization)
                    continue
                }
                if req.characteristic.uuid == CBAPCharUUID.batchCertClient {
                    if let der = absorbWrite(value, kind: "batch") {
                        certManager.storeRemoteBatch(der)
                        delegate?.peripheralDidLog("[CBAP] Remote batch certificate received (\(der.count) B)", isFromDevice: true)
                    }
                    peripheral.respond(to: req, withResult: .success)
                } else if req.characteristic.uuid == CBAPCharUUID.deviceCertClient {
                    if let der = absorbWrite(value, kind: "device") {
                        certManager.storeRemoteDevice(der)
                        delegate?.peripheralDidLog("[CBAP] Remote device certificate received (\(der.count) B)", isFromDevice: true)
                    }
                    peripheral.respond(to: req, withResult: .success)
                } else {
                    if let data = absorbWrite(value, kind: "session") {
                        if acceptRemoteSession(data) {
                            peripheral.respond(to: req, withResult: .success)
                        } else {
                            peripheral.respond(to: req, withResult: .unlikelyError)
                        }
                    } else {
                        peripheral.respond(to: req, withResult: .success)
                    }
                }
            case CBAPCharUUID.digital:
                noteCentral(req.central)
                // Encrypted Digital write proves the link is authenticated — remember for reconnect.
                CBAPBondStore.remember(req.central)
                announceAuthenticatedIfNeeded(req.central)
                let byte = value.first ?? 0
                // Central retries Digital writes while waiting for passkey; ignore duplicates.
                if lastDigitalValue != byte {
                    lastDigitalValue = byte
                    delegate?.peripheralDidLog(String(format: "[CBAP] Central wrote Digital 0x%02X", byte), isFromDevice: true)
                    delegate?.peripheralDidReceiveDigital(byte)
                    if let char = digitalChar,
                       char.subscribedCentrals?.contains(where: { $0.identifier == req.central.identifier }) == true {
                        _ = peripheral.updateValue(Data([byte]), for: char, onSubscribedCentrals: [req.central])
                    }
                }
                peripheral.respond(to: req, withResult: .success)
            default:
                peripheral.respond(to: req, withResult: .requestNotSupported)
            }
        }
    }

    private func sendLocalSession(on characteristic: CBCharacteristic) {
        if localAgreement != nil || sessionKeys != nil { return }
        guard certManager.verifyRemoteChain() else {
            delegate?.peripheralDidLog("[CBAP ERROR] Remote chain failed. Not sending a session key.", isFromDevice: false)
            return
        }
        delegate?.peripheralDidLog("[CBAP] Remote certificate chain verified (factory anchor)", isFromDevice: false)
        guard let keyItem = CertificateStore.shared.defaultDevicePrivateKey,
              let deviceKey = CBAPSession.loadDeviceKey(from: keyItem),
              let char = sessionServerChar, char.uuid == characteristic.uuid else {
            delegate?.peripheralDidLog("[CBAP ERROR] Device private key missing", isFromDevice: false)
            return
        }
        do {
            let made = try CBAPSession.makeLocalSessionData(deviceKey: deviceKey)
            localAgreement = made.agreement
            startIndicate(made.data, on: char, label: "session data")
        } catch {
            delegate?.peripheralDidLog("[CBAP ERROR] Session key: \(error.localizedDescription)", isFromDevice: false)
        }
    }

    private func acceptRemoteSession(_ data: Data) -> Bool {
        guard data.count == CBAPSession.sessionDataLen,
              let agreement = localAgreement,
              let pub = certManager.remoteDevicePubKey,
              let remote = CBAPSession.parseRemoteSession(data, deviceCertificateKey: pub) else {
            delegate?.peripheralDidLog("[CBAP ERROR] Remote session rejected (\(data.count) B)", isFromDevice: false)
            return false
        }
        do {
            sessionKeys = try CBAPSession.deriveKeys(local: agreement, remote: remote.publicKey)
            localAgreement = nil
            delegate?.peripheralDidLog("[CBAP] Remote session signature verified. Keys derived.", isFromDevice: false)
            return true
        } catch {
            delegate?.peripheralDidLog("[CBAP ERROR] Key agreement failed", isFromDevice: false)
            return false
        }
    }

    private func sendPairingParameters(on characteristic: CBCharacteristic) {
        guard let keys = sessionKeys, let char = pairingChar, char.uuid == characteristic.uuid else {
            delegate?.peripheralDidLog("[CBAP ERROR] Pairing parameters requested before the session key", isFromDevice: false)
            return
        }
        // Already connected/authenticated: never mint or surface a new passkey.
        if let central = connectedCentral, shouldSkipCBAP(for: central) {
            sentPairing = true
            return
        }
        let passkey = CBAPSession.randomPasskey()
        guard let cipher = CBAPSession.encryptPairingParameters(
            passkey: passkey,
            ioCapability: CBAPSession.phoneIOCapability,
            keys: keys
        ) else {
            delegate?.peripheralDidLog("[CBAP ERROR] Failed to encrypt pairing parameters", isFromDevice: false)
            return
        }
        sentPairing = true
        let text = String(format: "%06d", passkey)
        delegate?.peripheralDidLog("[CBAP] Passkey \(text). Type it into the iOS pairing dialog.", isFromDevice: false)
        delegate?.peripheralDidPreparePasskey(text)
        startIndicate(cipher, on: char, label: "pairing parameters")
    }
}

// MARK: - Peer ACL watcher

/// iOS GATT-server role has no ACL-down callback. Watch system connection events and a
/// mirrored CBCentralManager link so EFR power-off clears Connected — without a GATT
/// silence timer (that falsely dropped live idle bonded links).
private final class CBAPPeerACLWatcher: NSObject, CBCentralManagerDelegate {
    private var associatedPeerIds: Set<UUID>
    private let onLog: (String) -> Void
    private let onDisconnected: () -> Void
    private var centralManager: CBCentralManager?
    private var watchedPeripherals: [UUID: CBPeripheral] = [:]
    private var mirrorConnectedIds: Set<UUID> = []
    private var didFire = false
    private var statePollTimer: Timer?
    /// Set once the client is authenticated. Before that, events (pairing, unrelated
    /// system peers) are ignored instead of using up the single disconnect report.
    /// Once armed, any system peerDisconnected counts (CBCentral.identifier
    /// often differs from the CBPeripheral UUID for the same physical EFR).
    private var armed = false

    init(peerId: UUID, onLog: @escaping (String) -> Void, onDisconnected: @escaping () -> Void) {
        self.associatedPeerIds = [peerId]
        self.onLog = onLog
        self.onDisconnected = onDisconnected
        super.init()
    }

    /// True while a mirror link to the peer is up, i.e. the ACL is still alive.
    var hasConnectedMirror: Bool {
        watchedPeripherals.values.contains { $0.state == .connected }
    }

    func associate(peerId: UUID) {
        associatedPeerIds.insert(peerId)
        attemptMirrorConnect(for: peerId)
    }

    func arm() {
        guard !armed else { return }
        armed = true
        // Only drops seen from now on count.
        mirrorConnectedIds = Set(watchedPeripherals.filter { $0.value.state == .connected }.keys)
    }

    func start() {
        onLog("[CBAP] ACL watcher started for peer …\(associatedPeerIds.first?.uuidString.suffix(8) ?? "?")")
        centralManager = CBCentralManager(delegate: self, queue: .main, options: [
            CBCentralManagerOptionShowPowerAlertKey: false
        ])
    }

    func stop() {
        statePollTimer?.invalidate()
        statePollTimer = nil
        if let centralManager {
            for peripheral in watchedPeripherals.values {
                centralManager.cancelPeripheralConnection(peripheral)
            }
        }
        watchedPeripherals.removeAll()
        mirrorConnectedIds.removeAll()
        centralManager?.delegate = nil
        centralManager = nil
        armed = false
    }

    private func fireDisconnected() {
        guard armed, !didFire else { return }
        didFire = true
        statePollTimer?.invalidate()
        statePollTimer = nil
        onDisconnected()
    }

    private func attemptMirrorConnect(for peerId: UUID) {
        guard let central = centralManager, central.state == .poweredOn else { return }
        let known = central.retrievePeripherals(withIdentifiers: [peerId])
        for peripheral in known {
            watchAndConnect(peripheral, on: central)
        }
        let connected = central.retrieveConnectedPeripherals(withServices: [
            CBAPServiceUUID.cbap,
            CBAPServiceUUID.automationIO
        ])
        for peripheral in connected {
            associatedPeerIds.insert(peripheral.identifier)
            watchAndConnect(peripheral, on: central)
        }
    }

    private func watchAndConnect(_ peripheral: CBPeripheral, on central: CBCentralManager) {
        associatedPeerIds.insert(peripheral.identifier)
        watchedPeripherals[peripheral.identifier] = peripheral
        if peripheral.state == .connected {
            mirrorConnectedIds.insert(peripheral.identifier)
        }
        central.connect(peripheral, options: [
            CBConnectPeripheralOptionNotifyOnDisconnectionKey: true
        ])
    }

    private func startStatePollIfNeeded() {
        guard statePollTimer == nil else { return }
        let timer = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
            self?.pollMirrorStates()
        }
        statePollTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    /// Mirror CBPeripheral.state → disconnected after we had .connected = ACL drop / power-off.
    private func pollMirrorStates() {
        guard !didFire else { return }
        for (id, peripheral) in watchedPeripherals {
            if peripheral.state == .connected {
                mirrorConnectedIds.insert(id)
            } else if mirrorConnectedIds.contains(id),
                      peripheral.state == .disconnected {
                fireDisconnected()
                return
            }
        }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central.state == .poweredOn else { return }

        // nil = all peers. Service-UUID filter misses EFR-as-central (it does not advertise
        // our GATT-server UUIDs), which is exactly the phone-as-peripheral demo path.
        central.registerForConnectionEvents(options: nil)

        for peerId in associatedPeerIds {
            attemptMirrorConnect(for: peerId)
        }
        startStatePollIfNeeded()
    }

    func centralManager(
        _ central: CBCentralManager,
        connectionEventDidOccur event: CBConnectionEvent,
        for peripheral: CBPeripheral
    ) {
        watchedPeripherals[peripheral.identifier] = peripheral

        switch event {
        case .peerDisconnected:
            let known = mirrorConnectedIds.contains(peripheral.identifier)
                || associatedPeerIds.contains(peripheral.identifier)
            onLog("[CBAP] ACL event peerDisconnected …\(peripheral.identifier.uuidString.suffix(8)) known=\(known)")
            // CBCentral.identifier (GATT server) often differs from CBPeripheral.identifier.
            // After Connected, accept any system peerDisconnected as client loss when we
            // never got a mirror link — that is the EFR power-off path on iOS.
            if known || (armed && mirrorConnectedIds.isEmpty) {
                fireDisconnected()
            }
        case .peerConnected:
            onLog("[CBAP] ACL event peerConnected …\(peripheral.identifier.uuidString.suffix(8))")
            associatedPeerIds.insert(peripheral.identifier)
            watchAndConnect(peripheral, on: central)
        @unknown default:
            break
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        associatedPeerIds.insert(peripheral.identifier)
        watchedPeripherals[peripheral.identifier] = peripheral
        mirrorConnectedIds.insert(peripheral.identifier)
        onLog("[CBAP] ACL mirror connected …\(peripheral.identifier.uuidString.suffix(8))")
        startStatePollIfNeeded()
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        watchedPeripherals[peripheral.identifier] = peripheral
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        onLog("[CBAP] ACL mirror didDisconnect …\(peripheral.identifier.uuidString.suffix(8))")
        if mirrorConnectedIds.contains(peripheral.identifier)
            || associatedPeerIds.contains(peripheral.identifier)
            || armed {
            fireDisconnected()
        }
    }
}
