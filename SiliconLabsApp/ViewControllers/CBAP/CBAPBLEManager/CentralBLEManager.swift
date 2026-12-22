import Foundation
import CoreBluetooth
import CryptoKit

protocol CentralBLEDelegate: AnyObject {
    func centralDidDisconnect(_ peripheral: CBPeripheral)
    func centralDidLog(_ message: String, isFromDevice: Bool)
    func centralDidAuthenticate(_ peripheral: CBPeripheral)
    func centralDidPreparePasskey(_ passkey: String, peripheral: CBPeripheral)
    func centralShouldDisconnect(_ peripheral: CBPeripheral)
}

/// One manager, one `CentralSession` per peripheral UUID.
class CentralBLEManager: NSObject {
    weak var delegate: CentralBLEDelegate?
    private var sessions: [String: CentralSession] = [:]

    func connect(peripheral: CBPeripheral) {
        let id = peripheral.identifier.uuidString
        sessions[id]?.cleanup()
        let session = CentralSession(peripheral: peripheral, delegate: delegate)
        sessions[id] = session
        peripheral.delegate = session
        peripheral.discoverServices([CBAPServiceUUID.cbap, CBAPServiceUUID.automationIO])
        delegate?.centralDidLog("[I] Connected to \(id)", isFromDevice: false)
        delegate?.centralDidLog("[GATT] Discovering services...", isFromDevice: false)
    }

    func disconnect(identifier: String) {
        sessions[identifier]?.cleanup()
        sessions.removeValue(forKey: identifier)
    }

    func disconnectAll() {
        sessions.values.forEach { $0.cleanup() }
        sessions.removeAll()
    }

    func writeDigital(identifier: String, value: UInt8) {
        sessions[identifier]?.writeDigital(value)
    }

    func handleDisconnect(peripheral: CBPeripheral) {
        let id = peripheral.identifier.uuidString
        sessions[id]?.linkLost()
        sessions.removeValue(forKey: id)
        delegate?.centralDidDisconnect(peripheral)
    }
}

// MARK: - CentralSession

/// Phone as GATT central against an EFR peripheral.
/// Order: write local batch (0x08 means a bonded reconnect), receive remote batch,
/// write local device, receive remote device, session key, pairing parameters, then passkey entry.
/// A peripheral in `CBAPPeripheralBondStore` skips all of that: the encrypted Digital
/// write makes iOS restore the link with the stored key.
private class CentralSession: NSObject, CBPeripheralDelegate {
    private enum Phase {
        case discover
        case writeBatch
        case receiveBatch
        case writeDevice
        case receiveDevice
        case receiveSession
        case writeSession
        case receivePairing
        case waitPairing
        case digital
        case done
        case failed
    }

    let peripheral: CBPeripheral
    weak var delegate: CentralBLEDelegate?

    private let certManager = CBAPCertificateManager()
    private var phase: Phase = .discover

    private var batchServerChar: CBCharacteristic?
    private var batchClientChar: CBCharacteristic?
    private var deviceServerChar: CBCharacteristic?
    private var deviceClientChar: CBCharacteristic?
    private var sessionServerChar: CBCharacteristic?
    private var sessionClientChar: CBCharacteristic?
    private var pairingChar: CBCharacteristic?
    private var digitalChar: CBCharacteristic?

    private var writeQueue: [Data] = []
    private var writing = false
    private var localAgreement: P256.KeyAgreement.PrivateKey?
    private var sessionKeys: CBAPSession.Keys?
    private var digitalAttempts = 0
    /// Characteristic discoveries still outstanding; the procedure starts once both services report.
    private var pendingCharacteristicDiscoveries = 0
    /// Remembered bond: Digital is written without CBAP. Cleared once it fails over to CBAP.
    private var restoringBond = false
    private var bondRestoreFailures = 0
    private static let bondRestoreMaxFailures = 3
    private static let bondRestoreRetryDelay: TimeInterval = 1.5

    init(peripheral: CBPeripheral, delegate: CentralBLEDelegate?) {
        self.peripheral = peripheral
        self.delegate = delegate
        super.init()
    }

    func cleanup() {
        certManager.resetState()
        writeQueue.removeAll()
        writing = false
        localAgreement = nil
        sessionKeys = nil
        restoringBond = false
        phase = .failed
    }

    /// Link closed by the peer or the radio. A bond that never got restored is stale.
    func linkLost() {
        if restoringBond && phase != .done {
            CBAPPeripheralBondStore.forget(peripheral)
            delegate?.centralDidLog("[CBAP] Link closed before the bond was restored. The next connection runs CBAP.", isFromDevice: false)
        }
        cleanup()
    }

    func writeDigital(_ value: UInt8) {
        guard let char = digitalChar else {
            delegate?.centralDidLog("[ERROR] Digital characteristic not found", isFromDevice: false)
            return
        }
        peripheral.writeValue(Data([value]), for: char, type: .withResponse)
    }

    /// ATT value limit is `withoutResponse`. Write Request still uses `.withResponse`,
    /// but a longer value becomes a long write, which the EFR rejects.
    private var fragmentPayloadLen: Int {
        let attValueMax = peripheral.maximumWriteValueLength(for: .withoutResponse)
        return max(1, attValueMax - CBAPCertificateManager.fragmentHeaderLen)
    }

    // MARK: - Discovery

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let error {
            delegate?.centralDidLog("[ERROR] Service discovery: \(error.localizedDescription)", isFromDevice: false)
            return
        }
        guard let services = peripheral.services else { return }
        let ours = services.filter { $0.uuid == CBAPServiceUUID.cbap || $0.uuid == CBAPServiceUUID.automationIO }
        pendingCharacteristicDiscoveries = ours.count
        for svc in ours {
            if svc.uuid == CBAPServiceUUID.cbap {
                peripheral.discoverCharacteristics(CBAPCharUUID.allCBAP, for: svc)
            } else {
                peripheral.discoverCharacteristics([CBAPCharUUID.digital], for: svc)
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard service.uuid == CBAPServiceUUID.cbap || service.uuid == CBAPServiceUUID.automationIO else { return }
        pendingCharacteristicDiscoveries = max(0, pendingCharacteristicDiscoveries - 1)
        if let error {
            delegate?.centralDidLog("[ERROR] Char discovery: \(error.localizedDescription)", isFromDevice: false)
            if service.uuid == CBAPServiceUUID.cbap { return }
            beginAfterDiscovery()
            return
        }
        for c in service.characteristics ?? [] {
            switch c.uuid {
            case CBAPCharUUID.batchCertServer:         batchServerChar = c
            case CBAPCharUUID.batchCertClient:         batchClientChar = c
            case CBAPCharUUID.deviceCertServer:        deviceServerChar = c
            case CBAPCharUUID.deviceCertClient:        deviceClientChar = c
            case CBAPCharUUID.sessionKeyServer:        sessionServerChar = c
            case CBAPCharUUID.sessionKeyClient:        sessionClientChar = c
            case CBAPCharUUID.pairingParametersServer: pairingChar = c
            case CBAPCharUUID.digital:                 digitalChar = c
            default: break
            }
        }
        beginAfterDiscovery()
    }

    private func beginAfterDiscovery() {
        guard pendingCharacteristicDiscoveries == 0, phase == .discover else { return }
        guard batchServerChar != nil, batchClientChar != nil,
              deviceServerChar != nil, deviceClientChar != nil,
              sessionServerChar != nil, sessionClientChar != nil,
              pairingChar != nil else {
            delegate?.centralDidLog("[CBAP ERROR] Missing CBAP characteristics (need batch, device, session key, pairing parameters)", isFromDevice: false)
            phase = .failed
            return
        }
        if CBAPPeripheralBondStore.isBonded(peripheral), digitalChar != nil {
            startBondedReconnect()
            return
        }
        startCBAP()
    }

    private func startCBAP() {
        guard certManager.loadLocalMaterials() else {
            delegate?.centralDidLog("[CBAP ERROR] \(certManager.localChainError ?? "Local certificate chain is not valid")", isFromDevice: false)
            phase = .failed
            return
        }
        delegate?.centralDidLog(
            "[CBAP] GATT discovery complete. Fragment payload \(fragmentPayloadLen) B",
            isFromDevice: false
        )
        startWriteBatch()
    }

    // MARK: - Bonded reconnect

    /// The EFR skips CBAP for a bonded peer and asks for encryption instead.
    /// Writing Digital (encryption required) makes iOS restore it with the stored key.
    private func startBondedReconnect() {
        phase = .waitPairing
        restoringBond = true
        bondRestoreFailures = 0
        delegate?.centralDidLog("[CBAP] GATT discovery complete. Bonded peer; restoring encryption without CBAP.", isFromDevice: false)
        attemptDigital()
    }

    private func handleBondRestoreFailure(_ error: Error) {
        bondRestoreFailures += 1
        if bondRestoreFailures < Self.bondRestoreMaxFailures {
            delegate?.centralDidLog("[CBAP] Bonded Digital write not accepted yet (\(error.localizedDescription)). Retrying.", isFromDevice: false)
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.bondRestoreRetryDelay) { [weak self] in
                guard let self, self.restoringBond, self.phase == .waitPairing else { return }
                self.attemptDigital()
            }
            return
        }
        restoringBond = false
        CBAPPeripheralBondStore.forget(peripheral)
        delegate?.centralDidLog("[CBAP] Stored bond was not accepted. Running the CBAP procedure.", isFromDevice: false)
        phase = .discover
        startCBAP()
    }

    // MARK: - Certificates

    private func startWriteBatch() {
        phase = .writeBatch
        guard let der = certManager.localBatchDer else { return }
        beginWrites(der, to: batchClientChar, label: "local batch certificate")
    }

    private func startReceiveBatch() {
        phase = .receiveBatch
        certManager.beginReception()
        guard let char = batchServerChar else { return }
        delegate?.centralDidLog("[CBAP] Requesting remote batch certificate", isFromDevice: false)
        peripheral.setNotifyValue(true, for: char)
    }

    private func startWriteDevice() {
        phase = .writeDevice
        guard let der = certManager.localDeviceDer else { return }
        beginWrites(der, to: deviceClientChar, label: "local device certificate")
    }

    private func startReceiveDevice() {
        phase = .receiveDevice
        certManager.beginReception()
        guard let char = deviceServerChar else { return }
        delegate?.centralDidLog("[CBAP] Requesting remote device certificate", isFromDevice: false)
        peripheral.setNotifyValue(true, for: char)
    }

    private func finishCertificates() {
        guard certManager.verifyRemoteChain() else {
            delegate?.centralDidLog("[CBAP ERROR] Remote certificate chain verification failed", isFromDevice: false)
            failAndDisconnect()
            return
        }
        delegate?.centralDidLog("[CBAP] Remote certificate chain verified (factory anchor)", isFromDevice: false)
        startReceiveSession()
    }

    // MARK: - Session key

    private func startReceiveSession() {
        phase = .receiveSession
        certManager.beginReception()
        guard let char = sessionServerChar else { return }
        delegate?.centralDidLog("[CBAP] Requesting remote session key", isFromDevice: false)
        peripheral.setNotifyValue(true, for: char)
    }

    private func acceptRemoteSession(_ data: Data) {
        guard data.count == CBAPSession.sessionDataLen,
              let pub = certManager.remoteDevicePubKey,
              let remote = CBAPSession.parseRemoteSession(data, deviceCertificateKey: pub) else {
            delegate?.centralDidLog("[CBAP ERROR] Remote session signature failed or length is \(data.count)", isFromDevice: false)
            failAndDisconnect()
            return
        }
        delegate?.centralDidLog("[CBAP] Remote session signature verified", isFromDevice: false)
        startWriteSession(remotePublic: remote.publicKey)
    }

    private func startWriteSession(remotePublic: P256.KeyAgreement.PublicKey) {
        phase = .writeSession
        guard let keyItem = CertificateStore.shared.defaultDevicePrivateKey,
              let deviceKey = CBAPSession.loadDeviceKey(from: keyItem) else {
            delegate?.centralDidLog("[CBAP ERROR] Device private key missing", isFromDevice: false)
            failAndDisconnect()
            return
        }
        do {
            let made = try CBAPSession.makeLocalSessionData(deviceKey: deviceKey)
            localAgreement = made.agreement
            sessionKeys = try CBAPSession.deriveKeys(local: made.agreement, remote: remotePublic)
            beginWrites(made.data, to: sessionClientChar, label: "local session data")
        } catch {
            delegate?.centralDidLog("[CBAP ERROR] Session key: \(error.localizedDescription)", isFromDevice: false)
            failAndDisconnect()
        }
    }

    // MARK: - Pairing parameters

    private func startReceivePairing() {
        phase = .receivePairing
        certManager.beginReception()
        guard let char = pairingChar else { return }
        delegate?.centralDidLog("[CBAP] Requesting pairing parameters", isFromDevice: false)
        peripheral.setNotifyValue(true, for: char)
    }

    private func acceptPairingParameters(_ data: Data) {
        guard let keys = sessionKeys,
              let parsed = CBAPSession.decryptPairingParameters(data, keys: keys) else {
            delegate?.centralDidLog("[CBAP ERROR] Pairing parameters decrypt failed (\(data.count) B)", isFromDevice: false)
            failAndDisconnect()
            return
        }
        guard parsed.ioCapability == CBAPSession.displayOnlyIOCapability else {
            delegate?.centralDidLog("[CBAP ERROR] Expected DisplayOnly IO capability, got \(parsed.ioCapability)", isFromDevice: false)
            failAndDisconnect()
            return
        }
        let text = String(format: "%06d", parsed.passkey)
        phase = .waitPairing
        delegate?.centralDidLog("[CBAP] Passkey \(text). Type it into the iOS pairing dialog.", isFromDevice: false)
        delegate?.centralDidPreparePasskey(text, peripheral: peripheral)
        scheduleDigitalAttempts()
    }

    private func scheduleDigitalAttempts() {
        for delay in [2.0, 6.0, 12.0, 20.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.phase == .waitPairing else { return }
                self.attemptDigital()
            }
        }
    }

    private func attemptDigital() {
        guard digitalChar != nil else {
            delegate?.centralDidLog("[CBAP] No Digital characteristic. Passkey entry is the remaining step.", isFromDevice: false)
            return
        }
        digitalAttempts += 1
        delegate?.centralDidLog("[CBAP] Digital write attempt \(digitalAttempts)", isFromDevice: false)
        writeDigital(0x01)
    }

    // MARK: - Writes

    private func beginWrites(_ value: Data, to char: CBCharacteristic?, label: String) {
        guard let char else {
            delegate?.centralDidLog("[CBAP ERROR] Missing characteristic for \(label)", isFromDevice: false)
            failAndDisconnect()
            return
        }
        certManager.beginSending(value)
        writeQueue.removeAll()
        while let chunk = certManager.nextOutboundChunk(payloadLen: fragmentPayloadLen) {
            writeQueue.append(chunk)
        }
        writing = false
        delegate?.centralDidLog("[CBAP] Sending \(label) (\(value.count) B, \(writeQueue.count) fragment(s))", isFromDevice: false)
        sendNextWrite(to: char)
    }

    private func sendNextWrite(to char: CBCharacteristic) {
        guard !writing else { return }
        guard !writeQueue.isEmpty else {
            onWritesComplete()
            return
        }
        writing = true
        let chunk = writeQueue.removeFirst()
        peripheral.writeValue(chunk, for: char, type: .withResponse)
    }

    private func onWritesComplete() {
        switch phase {
        case .writeBatch:
            startReceiveBatch()
        case .writeDevice:
            startReceiveDevice()
        case .writeSession:
            localAgreement = nil
            startReceivePairing()
        default:
            break
        }
    }

    private func handleInbound(_ value: Data, expect: Int?, onComplete: (Data) -> Void) {
        let (complete, err) = certManager.handleRemoteCertChunk(value)
        if let err {
            delegate?.centralDidLog("[CBAP ERROR] Fragment: \(err)", isFromDevice: false)
            failAndDisconnect()
            return
        }
        guard let data = complete else { return }
        if let expect, data.count != expect {
            delegate?.centralDidLog("[CBAP ERROR] Assembled \(data.count) B, expected \(expect)", isFromDevice: false)
            failAndDisconnect()
            return
        }
        onComplete(data)
    }

    private func failAndDisconnect() {
        phase = .failed
        delegate?.centralShouldDisconnect(peripheral)
    }

    private func treatAsBondedReconnect() {
        phase = .waitPairing
        delegate?.centralDidLog("[CBAP] EFR refused CBAP (already bonded). Waiting for encryption, then Digital.", isFromDevice: false)
        scheduleDigitalAttempts()
    }

    private func isInsufficientAuthorization(_ error: Error) -> Bool {
        let ns = error as NSError
        return ns.domain == CBATTErrorDomain && ns.code == CBATTError.insufficientAuthorization.rawValue
    }

    // MARK: - CBPeripheralDelegate

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        if let error {
            delegate?.centralDidLog("[ERROR] Indicate \(characteristic.uuid): \(error.localizedDescription)", isFromDevice: false)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        if let error {
            delegate?.centralDidLog("[ERROR] Value \(characteristic.uuid): \(error.localizedDescription)", isFromDevice: false)
            return
        }
        guard let value = characteristic.value else { return }

        switch (phase, characteristic.uuid) {
        case (.receiveBatch, CBAPCharUUID.batchCertServer):
            handleInbound(value, expect: nil) { [weak self] der in
                self?.certManager.storeRemoteBatch(der)
                self?.delegate?.centralDidLog("[CBAP] Remote batch certificate received (\(der.count) B)", isFromDevice: true)
                self?.startWriteDevice()
            }
        case (.receiveDevice, CBAPCharUUID.deviceCertServer):
            handleInbound(value, expect: nil) { [weak self] der in
                self?.certManager.storeRemoteDevice(der)
                self?.delegate?.centralDidLog("[CBAP] Remote device certificate received (\(der.count) B)", isFromDevice: true)
                self?.finishCertificates()
            }
        case (.receiveSession, CBAPCharUUID.sessionKeyServer):
            handleInbound(value, expect: CBAPSession.sessionDataLen) { [weak self] data in
                self?.delegate?.centralDidLog("[CBAP] Remote session data received (\(data.count) B)", isFromDevice: true)
                self?.acceptRemoteSession(data)
            }
        case (.receivePairing, CBAPCharUUID.pairingParametersServer):
            handleInbound(value, expect: CBAPSession.pairingCipherLen) { [weak self] data in
                self?.acceptPairingParameters(data)
            }
        default:
            break
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        if let error {
            writing = false
            if restoringBond, characteristic.uuid == CBAPCharUUID.digital {
                handleBondRestoreFailure(error)
                return
            }
            if isInsufficientAuthorization(error) {
                treatAsBondedReconnect()
                return
            }
            if phase == .waitPairing || phase == .digital {
                delegate?.centralDidLog("[CBAP] Digital write not accepted yet. Enter the passkey if the dialog is up.", isFromDevice: false)
                return
            }
            delegate?.centralDidLog("[ERROR] Write \(characteristic.uuid): \(error.localizedDescription)", isFromDevice: false)
            failAndDisconnect()
            return
        }

        switch phase {
        case .writeBatch:
            writing = false
            if let char = batchClientChar { sendNextWrite(to: char) }
        case .writeDevice:
            writing = false
            if let char = deviceClientChar { sendNextWrite(to: char) }
        case .writeSession:
            writing = false
            if let char = sessionClientChar { sendNextWrite(to: char) }
        case .waitPairing, .digital:
            delegate?.centralDidLog("[CBAP] Digital write accepted. Link is authenticated.", isFromDevice: false)
            phase = .done
            restoringBond = false
            // A bonding EFR keeps this pairing, so the next connection skips CBAP. Against a
            // non-bonding EFR the bonded Digital write fails and the session falls back to CBAP.
            CBAPPeripheralBondStore.remember(peripheral)
            delegate?.centralDidAuthenticate(peripheral)
        default:
            break
        }
    }
}
