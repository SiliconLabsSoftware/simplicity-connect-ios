//
//  SILRangeTestActivityLogHelper.swift
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//

import CoreBluetooth
import Foundation

struct SILRangeTestActivityLogContext {
    let helper: SILRangeTestActivityLogHelper
}

final class SILRangeTestActivityLogHelper: NSObject {

    private var logger: SILDemoLogger?
    private var isSessionActive = false
    private var didLogSessionStart = false
    private var loggedNotificationCharacteristicUUIDs = Set<String>()
    private var loggedActivityLogServiceUUIDs = Set<String>()
    private var loggedServicesDiscoveredPartitions = Set<String>()
    private var lastProgressLogDateByPartition: [String: Date] = [:]
    private let progressLogInterval: TimeInterval = 0.2
    private var selectedModes = Set<SILRangeTestMode>()

    func startSession() {
        logger = SILDemoActivityLogService.shared.startSession(
            demoName: SILRangeTestDemoConfiguration.demoName,
            demoLabel: SILRangeTestDemoConfiguration.demoLabel
        )
        isSessionActive = true
        didLogSessionStart = false
        loggedNotificationCharacteristicUUIDs.removeAll()
        loggedActivityLogServiceUUIDs.removeAll()
        loggedServicesDiscoveredPartitions.removeAll()
        lastProgressLogDateByPartition.removeAll()
        selectedModes.removeAll()
    }

    func endSession(reason: String) {
        guard isSessionActive else { return }
        isSessionActive = false
        logger = nil
        SILDemoActivityLogService.shared.endCurrentSession(reason: reason)
    }

    // MARK: - Session lifecycle

    func logDemoStarted() {
        guard isSessionActive else { return }
        guard !didLogSessionStart else { return }
        didLogSessionStart = true
        logInfo(title: "Demo Started",
                source: .central,
                details: "Triggered by: App",
                partitionKey: SILRangeTestDemoConfiguration.Partition.shared)
    }

    func logModeSelected(_ mode: SILRangeTestMode) {
        selectedModes.insert(mode)
        let label = mode == .TX ? "TX" : "RX"
        logInfo(title: "Mode Selected",
                source: .central,
                details: "Mode: \(label)",
                partitionKey: SILRangeTestDemoConfiguration.partition(for: mode))
    }

    func logDeviceConnected(deviceName: String, mode: SILRangeTestMode) {
        logInfo(title: "Connected",
                source: .central,
                details: "Triggered by: App\nDevice: \(deviceName)",
                partitionKey: SILRangeTestDemoConfiguration.partition(for: mode))
    }

    func logDemoStopped(deviceName: String, mode: SILRangeTestMode) {
        logInfo(title: "Demo Stopped",
                source: .central,
                details: "Disconnecting from \(deviceName)",
                partitionKey: SILRangeTestDemoConfiguration.partition(for: mode))
    }

    func logDisconnected(mode: SILRangeTestMode) {
        logWarning(title: "Disconnected",
                   source: .system,
                   details: "Device connection ended",
                   partitionKey: SILRangeTestDemoConfiguration.partition(for: mode))
    }

    func logExpectedDisconnect(mode: SILRangeTestMode) {
        logInfo(title: "Expected Disconnect",
                source: .peripheral,
                details: "RX test started; peripheral disconnected as expected",
                partitionKey: SILRangeTestDemoConfiguration.partition(for: mode))
    }

    func logBluetoothDisabled() {
        logError(title: "Bluetooth Disabled",
                 source: .system,
                 details: "Bluetooth was turned off on the host",
                 partitionKey: SILRangeTestDemoConfiguration.Partition.shared)
    }

    // MARK: - Test lifecycle

    func logTestStarted(mode: SILRangeTestMode) {
        let label = mode == .TX ? "TX" : "RX"
        logInfo(title: "Test Started",
                source: .central,
                details: "Mode: \(label)",
                partitionKey: SILRangeTestDemoConfiguration.partition(for: mode))
    }

    func logTestStopped(mode: SILRangeTestMode) {
        let label = mode == .TX ? "TX" : "RX"
        logInfo(title: "Test Stopped",
                source: .central,
                details: "Mode: \(label)",
                partitionKey: SILRangeTestDemoConfiguration.partition(for: mode))
    }

    func isModeSelected(_ mode: SILRangeTestMode) -> Bool {
        selectedModes.contains(mode)
    }

    func logScanStarted(partitionKey: String) {
        logInfo(title: "Scan Started",
                source: .central,
                details: "Phone started scanning for range test advertisement data",
                partitionKey: partitionKey)
    }

    func logScanStopped(partitionKey: String) {
        logInfo(title: "Scan Stopped",
                source: .central,
                details: "Phone stopped scanning for range test advertisement data",
                partitionKey: partitionKey)
    }

    func logSettingChanged(setting: SILRangeTestSetting, value: Double, mode: SILRangeTestMode) {
        let title = settingTitle(setting)
        logInfo(title: "Setting Changed",
                source: .central,
                details: "\(title): \(value)",
                partitionKey: SILRangeTestDemoConfiguration.partition(for: mode))
    }

    func logPacketRepeatEnabled(_ enabled: Bool, mode: SILRangeTestMode) {
        logInfo(title: enabled ? "Packet Repeat Enabled" : "Packet Repeat Disabled",
                source: .central,
                details: enabled ? "Packet count set to repeat" : "Packet count restored",
                partitionKey: SILRangeTestDemoConfiguration.partition(for: mode))
    }

    func logUartLogEnabled(_ enabled: Bool, mode: SILRangeTestMode) {
        logInfo(title: enabled ? "UART Log Enabled" : "UART Log Disabled",
                source: .central,
                details: "Firmware UART logging \(enabled ? "enabled" : "disabled")",
                partitionKey: SILRangeTestDemoConfiguration.partition(for: mode))
    }

    func logTXProgress(packetsSent: Int, totalRequiredPackets: Int, partitionKey: String) {
        guard shouldLogProgress(for: partitionKey) else { return }
        logInfo(title: "Test Progress",
                source: .peripheral,
                details: """
                Packets sent: \(packetsSent)
                Total required packets: \(totalRequiredPackets)
                """,
                aggregateKey: "range_test_tx_progress",
                partitionKey: partitionKey)
    }

    func logRXProgress(rssi: Int, rx: Int, totalRx: Int, per: Float, ma: Float, partitionKey: String) {
        guard shouldLogProgress(for: partitionKey) else { return }
        logInfo(title: "Test Progress",
                source: .peripheral,
                details: """
                RSSI: \(rssi) dBm
                RX: \(rx)
                Total RX: \(totalRx)
                PER: \(String(format: "%.1f", per))%
                MA: \(String(format: "%.1f", ma))%
                """,
                aggregateKey: "range_test_rx_progress",
                partitionKey: partitionKey)
    }

    // MARK: - GATT discovery

    func logDiscoverServicesRequest(partitionKey: String) {
        logInfo(title: "Discover Services Request",
                source: .central,
                details: "Central requested available GATT services from the peripheral",
                partitionKey: partitionKey)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?, partitionKey: String) {
        guard isSessionActive else { return }
        if let error = error {
            logError(title: "Discover Services Failed",
                     source: .peripheral,
                     details: "Error code: \(errorCodeString(error))",
                     partitionKey: partitionKey)
            return
        }
        guard !loggedServicesDiscoveredPartitions.contains(partitionKey) else { return }
        loggedServicesDiscoveredPartitions.insert(partitionKey)
        logInfo(title: "Services Discovered",
                source: .peripheral,
                details: "Peripheral returned the GATT service list",
                partitionKey: partitionKey)
    }

    func logDiscoverCharacteristicsRequest(services: [CBService], partitionKey: String) {
        logInfo(title: "Discover Characteristics Request",
                source: .central,
                details: "Central requested characteristics for:\n\(serviceList(for: services))",
                partitionKey: partitionKey)
    }

    func logCharacteristicsDiscovered(for service: CBService, error: Error?, partitionKey: String) {
        guard isSessionActive else { return }
        let serviceUUID = "\(partitionKey)_\(service.uuid.uuidString)"
        guard !loggedActivityLogServiceUUIDs.contains(serviceUUID) else { return }
        loggedActivityLogServiceUUIDs.insert(serviceUUID)

        let serviceName = serviceDisplayName(for: service.uuid)
        logInfo(title: "Characteristics Discovered - \(serviceName)",
                source: .peripheral,
                details: "Service UUID: \(service.uuid.uuidString)\nCharacteristics:\n\(characteristicList(for: service))",
                partitionKey: partitionKey)
        if let error = error {
            logError(title: "Discover Characteristics Failed",
                     source: .peripheral,
                     details: "Service UUID: \(service.uuid.uuidString)\nError code: \(errorCodeString(error))",
                     partitionKey: partitionKey)
        }
    }

    func logReadRequest(for characteristic: CBCharacteristic, partitionKey: String) {
        logInfo(title: "Read Request",
                source: .central,
                details: characteristicDetails(for: characteristic),
                partitionKey: partitionKey)
    }

    func logWriteRequest(data: Data, for characteristic: CBCharacteristic, partitionKey: String) {
        logInfo(title: "Write Request \(hexValueString(for: data))",
                source: .central,
                details: characteristicDetails(for: characteristic),
                partitionKey: partitionKey)
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didDiscoverCharacteristicsFor service: CBService,
                    error: Error?,
                    partitionKey: String) {
        logCharacteristicsDiscovered(for: service, error: error, partitionKey: partitionKey)
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didUpdateValueFor characteristic: CBCharacteristic,
                    error: Error?,
                    partitionKey: String) {
        guard isSessionActive else { return }
        let technicalDetails = characteristicDetails(for: characteristic)
        if let error = error as NSError? {
            logError(title: "Read Failed",
                     source: .peripheral,
                     details: "\(technicalDetails)\nError code: \(error.code)",
                     partitionKey: partitionKey)
            return
        }

        if characteristic.isNotifying, isNotificationCharacteristic(characteristic) {
            let hex = hexValueString(for: characteristic.value)
            logInfo(title: "Notify Response \(hex)",
                    source: .peripheral,
                    details: technicalDetails,
                    partitionKey: partitionKey)
            return
        }

        logInfo(title: "Read Response \(hexValueString(for: characteristic.value))",
                source: .peripheral,
                details: technicalDetails,
                partitionKey: partitionKey)
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didWriteValueFor characteristic: CBCharacteristic,
                    error: Error?,
                    partitionKey: String) {
        guard isSessionActive else { return }
        let technicalDetails = characteristicDetails(for: characteristic)
        if let error = error as NSError? {
            logError(title: "Write Failed",
                     source: .peripheral,
                     details: "\(technicalDetails)\nError code: \(error.code)",
                     partitionKey: partitionKey)
            return
        }
        logInfo(title: "Write Confirmed",
                source: .peripheral,
                details: technicalDetails,
                partitionKey: partitionKey)
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didUpdateNotificationStateFor characteristic: CBCharacteristic,
                    error: Error?,
                    partitionKey: String) {
        guard isSessionActive else { return }
        let uuidKey = "\(partitionKey)_\(characteristic.uuid.uuidString)"
        guard !loggedNotificationCharacteristicUUIDs.contains(uuidKey) else { return }

        let technicalDetails = characteristicDetails(for: characteristic)
        if let error = error as NSError? {
            logError(title: "Notifications Enable Failed",
                     source: .peripheral,
                     details: "\(technicalDetails)\nError code: \(error.code)",
                     partitionKey: partitionKey)
            return
        }
        guard characteristic.isNotifying else { return }
        loggedNotificationCharacteristicUUIDs.insert(uuidKey)
        logInfo(title: "Notifications Enabled",
                source: .peripheral,
                details: "\(technicalDetails)\nPeripheral confirmed CCCD notifications are active",
                partitionKey: partitionKey)
    }

    // MARK: - Private

    private func shouldLogProgress(for partitionKey: String) -> Bool {
        let now = Date()
        if let last = lastProgressLogDateByPartition[partitionKey],
           now.timeIntervalSince(last) < progressLogInterval {
            return false
        }
        lastProgressLogDateByPartition[partitionKey] = now
        return true
    }

    private func settingTitle(_ setting: SILRangeTestSetting) -> String {
        switch setting {
        case .txPower: return "TX Power"
        case .payloadLength: return "Payload Length"
        case .maWindowSize: return "MA Window Size"
        case .channelNumber: return "Channel Number"
        case .packetCount: return "Packet Count"
        case .remoteId: return "Remote ID"
        case .selfId: return "Self ID"
        case .phyConfig: return "PHY Configuration"
        case .all: return "All"
        }
    }

    private func logInfo(title: String,
                         source: SILDemoLogSource,
                         details: String,
                         aggregateKey: String? = nil,
                         partitionKey: String) {
        logger?.info(title, source: source, details: details, aggregateKey: aggregateKey, partitionKey: partitionKey)
    }

    private func logWarning(title: String, source: SILDemoLogSource, details: String, partitionKey: String) {
        logger?.warning(title, source: source, details: details, partitionKey: partitionKey)
    }

    private func logError(title: String, source: SILDemoLogSource, details: String, partitionKey: String) {
        logger?.error(title, source: source, details: details, partitionKey: partitionKey)
    }

    private func hexValueString(for data: Data?) -> String {
        guard let data = data, !data.isEmpty else { return "empty" }
        return "0x" + data.map { String(format: "%02x", $0) }.joined()
    }

    private func errorCodeString(_ error: Error) -> String {
        "\((error as NSError).code)"
    }

    private func isNotificationCharacteristic(_ characteristic: CBCharacteristic) -> Bool {
        guard let enumValue = SILRangeTestCharacteristic.rangeTestServiceCharacteristics.first(where: {
            $1.caseInsensitiveCompare(characteristic.uuid.uuidString) == .orderedSame
        })?.key else { return false }
        return SILRangeTestCharacteristic.doesSupportNotifications(enumValue)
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
        if uuid.uuidString.caseInsensitiveCompare(SILServiceNumberRangeTest) == .orderedSame {
            return "Range Test"
        }
        return uuid.uuidString
    }

    private func isRangeTestService(_ uuid: CBUUID) -> Bool {
        uuid.uuidString.caseInsensitiveCompare(SILServiceNumberRangeTest) == .orderedSame
    }

    private func characteristicDisplayName(for uuid: CBUUID) -> String {
        if let deviceInfo = SILRangeTestCharacteristic.deviceInformationServiceCharacteristics.first(where: {
            $1.caseInsensitiveCompare(uuid.uuidString) == .orderedSame
        })?.key {
            switch deviceInfo {
            case .manufacturerName: return "Manufacturer Name"
            case .modelNumber: return "Model Number"
            case .systemId: return "System ID"
            }
        }
        if let rangeTest = SILRangeTestCharacteristic.rangeTestServiceCharacteristics.first(where: {
            $1.caseInsensitiveCompare(uuid.uuidString) == .orderedSame
        })?.key {
            switch rangeTest {
            case .per: return "PER"
            case .ma: return "MA"
            case .packetsSent: return "Packets Sent"
            case .packetsCount: return "Packets Count"
            case .packetsReceived: return "Packets Received"
            case .packetsRequired: return "Packets Required"
            case .channel: return "Channel"
            case .radioMode: return "Radio Mode"
            case .frequency: return "Frequency"
            case .phyConfigList: return "PHY Config List"
            case .phyConfig: return "PHY Config"
            case .txPower: return "TX Power"
            case .destinationId: return "Destination ID"
            case .sourceId: return "Source ID"
            case .payload: return "Payload"
            case .maSize: return "MA Size"
            case .log: return "Log"
            case .isRunning: return "Is Running"
            }
        }
        return uuid.uuidString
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

    private func characteristicList(for service: CBService) -> String {
        guard let characteristics = service.characteristics, !characteristics.isEmpty else {
            return "None"
        }
        if isRangeTestService(service.uuid) {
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
}
