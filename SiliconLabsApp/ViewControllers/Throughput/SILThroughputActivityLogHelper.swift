//
//  SILThroughputActivityLogHelper.swift
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//

import CoreBluetooth
import Foundation

final class SILThroughputActivityLogHelper: NSObject {

    private var logger: SILDemoLogger?
    private var isSessionActive = false
    private var didLogSessionStart = false
    private var didLogServicesDiscovered = false
    private var loggedCharacteristicServiceUUIDs = Set<String>()
    private var loggedNotificationCharacteristicUUIDs = Set<String>()
    private var isEFRToPhoneTestActive = false
    private var lastPhoneToEFRTestType: SILThroughputTestType = .none
    private var lastPhoneToEFRPacketCount = 0
    private var lastPhoneToEFRThroughputBits = 0

    func startSession() {
        logger = SILDemoActivityLogService.shared.startSession(
            demoName: SILThroughputDemoConfiguration.demoName,
            demoLabel: SILThroughputDemoConfiguration.demoLabel
        )
        isSessionActive = true
        loggedNotificationCharacteristicUUIDs.removeAll()
        didLogServicesDiscovered = false
        loggedCharacteristicServiceUUIDs.removeAll()
        isEFRToPhoneTestActive = false
        lastPhoneToEFRTestType = .none
    }

    func endSession(reason: String) {
        guard isSessionActive else { return }
        isSessionActive = false
        logger = nil
        SILDemoActivityLogService.shared.endCurrentSession(reason: reason)
    }

    // MARK: - Session lifecycle

    func logDemoStarted(deviceName: String) {
        guard isSessionActive else { return }
        if didLogSessionStart {
            logConnected(deviceName: deviceName)
            return
        }
        didLogSessionStart = true
        logInfo(title: "Demo Started", source: .central, details: "Triggered by: App")
        logConnected(deviceName: deviceName)
    }

    func logConnected(deviceName: String) {
        logInfo(title: "Connected",
                source: .central,
                details: "Triggered by: App\nDevice: \(deviceName)")
    }

    func logDisconnected() {
        logWarning(title: "Disconnected", source: .system, details: "Device connection ended")
    }

    func logDemoStopped(deviceName: String) {
        logInfo(title: "Demo Stopped",
                source: .central,
                details: "Disconnecting from \(deviceName)")
    }

    func logBluetoothDisabled() {
        logError(title: "Bluetooth Disabled",
                 source: .system,
                 details: "Bluetooth was turned off on the host")
    }

    func logGATTSetupFailed(reason: String) {
        logError(title: "GATT Setup Failed", source: .peripheral, details: reason)
    }

    func logEFRSubscribedToPhoneGATT() {
        logInfo(title: "EFR Subscribed to Phone GATT",
                source: .peripheral,
                details: "Remote central subscribed to all phone throughput characteristics")
    }

    func logConnectionParametersLoaded(phy: String,
                                       intervalMs: String,
                                       latencyMs: String,
                                       supervisionMs: String,
                                       mtu: String,
                                       pdu: String) {
        logInfo(title: "Connection Parameters Loaded",
                source: .peripheral,
                details: """
                PHY: \(phy)
                Interval: \(intervalMs)
                Latency: \(latencyMs)
                Supervision Timeout: \(supervisionMs)
                MTU: \(mtu)
                PDU: \(pdu)
                """)
    }

    func logTestModeChanged(mode: SILThroughputPhoneTestMode) {
        let label = mode == .notificationsSelected ? "Notifications" : "Indications"
        logInfo(title: "Test Mode Changed",
                source: .central,
                details: "Mode: \(label)")
    }

    // MARK: - Test lifecycle

    func logPhoneToEFRTestStarted(type: SILThroughputTestType, pduSize: Int) {
        lastPhoneToEFRTestType = type
        lastPhoneToEFRPacketCount = 0
        lastPhoneToEFRThroughputBits = 0
        logInfo(title: "Test Started",
                source: .central,
                details: """
                Direction: Phone → EFR
                Mode: \(testTypeLabel(type))
                PDU size: \(pduSize) bytes
                """)
    }

    func logPhoneToEFRTestStopped(packetCount: Int, throughputBits: Int) {
        logInfo(title: "Test Stopped",
                source: .central,
                details: """
                Direction: Phone → EFR
                Mode: \(testTypeLabel(lastPhoneToEFRTestType))
                Packets sent: \(packetCount)
                Throughput: \(formatThroughput(bits: throughputBits))
                """)
        lastPhoneToEFRTestType = .none
    }

    func logEFRToPhoneTestStarted(type: SILThroughputTestType) {
        isEFRToPhoneTestActive = true
        logInfo(title: "Test Started",
                source: .peripheral,
                details: """
                Direction: EFR → Phone
                Mode: \(testTypeLabel(type))
                """)
    }

    func logEFRToPhoneTestStopped(packetCount: Int, throughputBits: Int) {
        guard isEFRToPhoneTestActive else { return }
        isEFRToPhoneTestActive = false
        logInfo(title: "Test Stopped",
                source: .peripheral,
                details: """
                Direction: EFR → Phone
                Packets received: \(packetCount)
                Throughput: \(formatThroughput(bits: throughputBits))
                """)
    }

    func logLiveTransferProgress(direction: SILThroughputTestDirection,
                                 testType: SILThroughputTestType,
                                 packetCount: Int,
                                 intervalThroughputBits: Int,
                                 pduSize: Int? = nil) {
        guard isSessionActive else { return }

        if direction == .phoneToEFR {
            lastPhoneToEFRPacketCount = packetCount
            lastPhoneToEFRThroughputBits = intervalThroughputBits
        }

        let directionLabel = direction == .phoneToEFR ? "Phone → EFR" : "EFR → Phone"
        let source: SILDemoLogSource = direction == .phoneToEFR ? .central : .peripheral
        var details = """
        Direction: \(directionLabel)
        Mode: \(testTypeLabel(testType))
        Packets: \(packetCount)
        Throughput: \(formatThroughput(bits: intervalThroughputBits))
        """
        if let pduSize = pduSize {
            details += "\nPDU: \(pduSize) bytes"
        }
        logInfo(title: "Data Transfer",
                source: source,
                details: details)
    }

    // MARK: - Central GATT (EFR as peripheral)

    func logDiscoverServicesRequest() {
        logInfo(title: "Discover Services Request",
                source: .central,
                details: "Central requested available GATT services from the peripheral")
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard isSessionActive else { return }
        if let error = error {
            logError(title: "Discover Services Failed",
                     source: .peripheral,
                     details: "Error code: \(errorCodeString(error))")
            return
        }
        guard !didLogServicesDiscovered else { return }
        didLogServicesDiscovered = true
        logInfo(title: "Services Discovered",
                source: .peripheral,
                details: "Peripheral returned the GATT service list")
    }

    func logDiscoverCharacteristicsRequest(services: [CBService]) {
        logInfo(title: "Discover Characteristics Request",
                source: .central,
                details: "Central requested characteristics for:\n\(serviceList(for: services))")
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didDiscoverCharacteristicsFor service: CBService,
                    error: Error?) {
        guard isSessionActive else { return }
        let serviceUUID = service.uuid.uuidString
        guard !loggedCharacteristicServiceUUIDs.contains(serviceUUID) else { return }
        loggedCharacteristicServiceUUIDs.insert(serviceUUID)
        let serviceName = serviceDisplayName(for: service.uuid)
        logInfo(title: "Characteristics Discovered - \(serviceName)",
                source: .peripheral,
                details: "Service UUID: \(service.uuid.uuidString)\nCharacteristics:\n\(characteristicList(for: service))")
        if let error = error {
            logError(title: "Discover Characteristics Failed",
                     source: .peripheral,
                     details: "Service UUID: \(service.uuid.uuidString)\nError code: \(errorCodeString(error))")
        }
    }

    func logReadRequest(for characteristic: CBCharacteristic) {
        logInfo(title: "Read Request",
                source: .central,
                details: characteristicDetails(for: characteristic))
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didUpdateNotificationStateFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard isSessionActive else { return }
        let uuidKey = characteristic.uuid.uuidString
        guard !loggedNotificationCharacteristicUUIDs.contains(uuidKey) else { return }

        let technicalDetails = characteristicDetails(for: characteristic)
        if let error = error as NSError? {
            logError(title: "Notifications Enable Failed",
                     source: .peripheral,
                     details: "\(technicalDetails)\nError code: \(error.code)")
            return
        }
        guard characteristic.isNotifying else { return }
        loggedNotificationCharacteristicUUIDs.insert(uuidKey)
        logInfo(title: "Notifications Enabled",
                source: .peripheral,
                details: "\(technicalDetails)\nPeripheral confirmed CCCD notifications are active")
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didUpdateValueFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard isSessionActive else { return }
        let technicalDetails = characteristicDetails(for: characteristic)

        if let error = error as NSError? {
            logError(title: "Read Failed",
                     source: .peripheral,
                     details: "\(technicalDetails)\nError code: \(error.code)")
            return
        }

        let uuid = characteristic.uuid
        if uuid == SILThroughputPeripheralGATTDatabase.ThroughputService.TransmissionOn.cbUUID {
            let hex = hexValueString(for: characteristic.value)
            let active = characteristic.value?.hexa() == "0x01"
            logInfo(title: "Notify Response \(hex)",
                    source: .peripheral,
                    details: "\(technicalDetails)\nTest \(active ? "Active" : "Inactive")")
            return
        }

        if uuid == SILThroughputPeripheralGATTDatabase.ThroughputService.ThroughputResult.cbUUID {
            logInfo(title: "Throughput Result Received",
                    source: .peripheral,
                    details: "\(technicalDetails)\nValue: \(hexValueString(for: characteristic.value))")
            return
        }

        if isInformationCharacteristic(uuid) {
            let decoded = decodedConnectionParameterSummary(data: characteristic.value, uuid: uuid)
            logInfo(title: "Read Response \(hexValueString(for: characteristic.value))",
                    source: .peripheral,
                    details: "\(technicalDetails)\n\(decoded)")
            return
        }
    }

    func logTransmissionOnStateChange(isActive: Bool) {
        let hex = isActive ? "0x01" : "0x00"
        logInfo(title: "Notify Response \(hex)",
                source: .peripheral,
                details: "Characteristic: Transmission On\nTest \(isActive ? "Active" : "Inactive")")
    }

    func logThroughputResultReceived(value: Data?) {
        logInfo(title: "Throughput Result Received",
                source: .peripheral,
                details: "Characteristic: Throughput Result\nValue: \(hexValueString(for: value))")
    }

    // MARK: - Phone peripheral role

    func logAdvertisingStarted() {
        logInfo(title: "Advertising Started",
                source: .central,
                details: "Phone started advertising the local Throughput GATT service")
    }

    func logAdvertisingStopped() {
        logInfo(title: "Advertising Stopped",
                source: .central,
                details: "Phone stopped advertising the local Throughput GATT service")
    }

    func logCentralSubscribed(characteristicUUID: CBUUID, centralIdentifier: String) {
        logInfo(title: "Central Subscribed",
                source: .peripheral,
                details: """
                Characteristic: \(characteristicDisplayName(for: characteristicUUID))
                Central: \(centralIdentifier)
                """)
    }

    func logCentralUnsubscribed(characteristicUUID: CBUUID) {
        logInfo(title: "Central Unsubscribed",
                source: .peripheral,
                details: "Characteristic: \(characteristicDisplayName(for: characteristicUUID))")
    }

    func logWriteRequestTransmissionOn(active: Bool) {
        logInfo(title: active ? "Write Request 0x01" : "Write Request 0x00",
                source: .central,
                details: "Characteristic: Transmission On\nTest \(active ? "Active" : "Inactive")")
    }

    // MARK: - Private helpers

    private func logInfo(title: String, source: SILDemoLogSource, details: String) {
        logger?.info(title, source: source, details: details)
    }

    private func logWarning(title: String, source: SILDemoLogSource, details: String) {
        logger?.warning(title, source: source, details: details)
    }

    private func logError(title: String, source: SILDemoLogSource, details: String) {
        logger?.error(title, source: source, details: details)
    }

    private func testTypeLabel(_ type: SILThroughputTestType) -> String {
        switch type {
        case .notifications: return "Notifications"
        case .indications: return "Indications"
        case .none: return "None"
        }
    }

    private func formatThroughput(bits: Int) -> String {
        let kbps = Double(bits) / 1000.0
        if kbps >= 1000.0 {
            return String(format: "%.2f Mbps", kbps / 1000.0)
        }
        return String(format: "%.2f kbps", kbps)
    }

    private func hexValueString(for data: Data?) -> String {
        guard let data = data, !data.isEmpty else { return "empty" }
        return "0x" + data.map { String(format: "%02x", $0) }.joined()
    }

    private func errorCodeString(_ error: Error) -> String {
        "\((error as NSError).code)"
    }

    private func isInformationCharacteristic(_ uuid: CBUUID) -> Bool {
        let info = SILThroughputPeripheralGATTDatabase.ThroughputInformationService.self
        return uuid == info.PHYStatus.cbUUID
            || uuid == info.ConnectionInterval.cbUUID
            || uuid == info.SlaveLatency.cbUUID
            || uuid == info.SupervisionTimeout.cbUUID
            || uuid == info.MTUSize.cbUUID
            || uuid == info.PDUSize.cbUUID
    }

    private func serviceDisplayName(for uuid: CBUUID) -> String {
        switch uuid.uuidString.uppercased() {
        case "1800", "00001800-0000-1000-8000-00805F9B34FB":
            return "Generic Access"
        case "1801", "00001801-0000-1000-8000-00805F9B34FB":
            return "Generic Attribute"
        case "180A", "0000180A-0000-1000-8000-00805F9B34FB":
            return "Device Information"
        default:
            break
        }
        if uuid == SILThroughputPeripheralGATTDatabase.ThroughputService.cbUUID {
            return "Throughput Test"
        }
        if uuid == SILThroughputPeripheralGATTDatabase.ThroughputInformationService.cbUUID {
            return "Throughput Information"
        }
        return uuid.uuidString
    }

    private func isThroughputService(_ uuid: CBUUID) -> Bool {
        uuid == SILThroughputPeripheralGATTDatabase.ThroughputService.cbUUID
            || uuid == SILThroughputPeripheralGATTDatabase.ThroughputInformationService.cbUUID
    }

    private func serviceList(for services: [CBService]) -> String {
        services.map { service in
            let name = serviceDisplayName(for: service.uuid)
            if name == service.uuid.uuidString {
                return "• \(name)"
            }
            return "• \(name) (\(service.uuid.uuidString))"
        }.joined(separator: "\n")
    }

    private func characteristicDisplayName(for uuid: CBUUID) -> String {
        let db = SILThroughputPeripheralGATTDatabase.self
        switch uuid {
        case db.ThroughputService.ThroughputIndications.cbUUID: return "Throughput Indications"
        case db.ThroughputService.ThroughputNotifications.cbUUID: return "Throughput Notifications"
        case db.ThroughputService.TransmissionOn.cbUUID: return "Transmission On"
        case db.ThroughputService.ThroughputResult.cbUUID: return "Throughput Result"
        case db.ThroughputInformationService.PHYStatus.cbUUID: return "PHY Status"
        case db.ThroughputInformationService.ConnectionInterval.cbUUID: return "Connection Interval"
        case db.ThroughputInformationService.SlaveLatency.cbUUID: return "Slave Latency"
        case db.ThroughputInformationService.SupervisionTimeout.cbUUID: return "Supervision Timeout"
        case db.ThroughputInformationService.MTUSize.cbUUID: return "MTU Size"
        case db.ThroughputInformationService.PDUSize.cbUUID: return "PDU Size"
        default: return uuid.uuidString
        }
    }

    private func characteristicList(for service: CBService) -> String {
        guard let characteristics = service.characteristics, !characteristics.isEmpty else {
            return "None"
        }
        if isThroughputService(service.uuid) {
            return characteristics.map { characteristic in
                "- \(characteristicDisplayName(for: characteristic.uuid)) (\(characteristic.uuid.uuidString))"
            }.joined(separator: "\n")
        }
        return characteristics.map { "- \($0.uuid.uuidString)" }.joined(separator: "\n")
    }

    private func characteristicPropertiesLabel(for characteristic: CBCharacteristic) -> String {
        let properties = characteristic.properties
        var parts: [String] = []
        if properties.contains(.read) { parts.append("Read") }
        if properties.contains(.write) { parts.append("Write") }
        if properties.contains(.notify) { parts.append("Notify") }
        if properties.contains(.indicate) { parts.append("Indicate") }
        return parts.isEmpty ? "None" : parts.joined(separator: ", ")
    }

    private func characteristicDetails(for characteristic: CBCharacteristic) -> String {
        var lines = [
            "Properties: \(characteristicPropertiesLabel(for: characteristic))",
            "UUID: \(characteristic.uuid.uuidString)"
        ]
        if let service = characteristic.service {
            lines.insert("Service: \(serviceDisplayName(for: service.uuid)) (\(service.uuid.uuidString))", at: 0)
        }
        return lines.joined(separator: "\n")
    }

    private func decodedConnectionParameterSummary(data: Data?, uuid: CBUUID) -> String {
        guard let data = data else { return "Value: empty" }
        let decoder = SILThroughputConnectionParametersDecoder()
        switch decoder.decode(data: data, characterisitc: uuid) {
        case .phy(let phy): return "PHY: \(phy.rawValue)"
        case .connectionInterval(let value): return String(format: "Interval: %.2f ms", value)
        case .slaveLatency(let value): return String(format: "Latency: %.2f ms", value)
        case .supervisionTimeout(let value): return String(format: "Supervision Timeout: %.2f ms", value)
        case .pdu(let value): return "PDU: \(value) bytes"
        case .mtu(let value): return "MTU: \(value) bytes"
        case .unknown: return "Value: \(hexValueString(for: data))"
        }
    }
}
