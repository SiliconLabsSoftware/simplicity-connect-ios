//
//  SILConnectedDeviceActivityLogHelper.swift
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//

import CoreBluetooth
import Foundation

@objcMembers
final class SILConnectedDeviceActivityLogHelper: NSObject {

    private static let lightStateUUID = CBUUID(string: "76E137AC-B15F-49D7-9C4C-E278E6492AD9")
    private static let switchSourceUUID = CBUUID(string: "2F16EE52-0BFD-4597-85D4-A5141FDBAE15")
    private static let sourceAddressUUID = CBUUID(string: "82A1CB54-3921-4C9C-BA34-34F78BAB9A1B")

    private var logger: SILDemoLogger?
    private var isSessionActive = false
    private var variant: SILConnectedDeviceVariant = .connectedLight
    private var loggedNotificationCharacteristicUUIDs = Set<String>()
    private var didLogSessionStart = false
    private var didLogServicesDiscovered = false
    private var loggedCharacteristicServiceUUIDs = Set<String>()

    private var isAWSIoTLockMode: Bool {
        variant == .awsIoTLock
    }

    func configure(variant: SILConnectedDeviceVariant) {
        self.variant = variant
    }

    @objc(configureFromDiscoveredPeripheral:)
    func configure(from peripheral: SILDiscoveredPeripheral) {
        configure(variant: SILConnectedDeviceDemoConfiguration.detectVariant(from: peripheral))
    }

    func startSession() {
        logger = SILDemoActivityLogService.shared.startSession(
            demoName: SILConnectedDeviceDemoConfiguration.demoName,
            demoLabel: SILConnectedDeviceDemoConfiguration.label(for: variant)
        )
        isSessionActive = true
        loggedNotificationCharacteristicUUIDs.removeAll()
        didLogServicesDiscovered = false
        loggedCharacteristicServiceUUIDs.removeAll()
    }

    func endSession(reason: String) {
        guard isSessionActive else { return }
        isSessionActive = false
        SILDemoActivityLogService.shared.flushLiveSessionToRealmNow()
        logger = nil
        SILDemoActivityLogService.shared.endCurrentSession(reason: reason)
    }

    func logSessionStartIfNeeded(deviceName: String) {
        if didLogSessionStart {
            logConnected(deviceName: deviceName)
            return
        }
        didLogSessionStart = true
        logDemoStarted(deviceName: deviceName)
    }

    func logDemoStarted(deviceName: String) {
        let variantName = SILConnectedDeviceDemoConfiguration.variantName(for: variant)
        logInfo(title: "Demo Started",
                source: .central,
                details: "Triggered by: App\nVariant: \(variantName)")
    }

    @objc(logWifiCommissioningCompletedWithAccessPointName:)
    func logWifiCommissioningCompleted(accessPointName: String?) {
        guard isSessionActive else { return }
        var details = "Device Wi-Fi provisioning completed"
        if let accessPointName = accessPointName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !accessPointName.isEmpty {
            details += "\nNetwork: \(accessPointName)"
        }
        logInfo(title: "Wi-Fi Commissioning Completed", source: .central, details: details)
    }

    func logConnected(deviceName: String) {
        logInfo(title: "Connected",
                source: .central,
                details: "Triggered by: App\nDevice: \(deviceName)")
    }

    func logDiscoverServicesRequest() {
        logInfo(title: "Discover Services Request",
                source: .central,
                details: "Central requested available GATT services from the peripheral")
    }

    func logDiscoverCharacteristicsRequest(services: [CBService]) {
        logInfo(title: "Discover Characteristics Request",
                source: .central,
                details: "Central requested characteristics for:\n\(serviceList(for: services))")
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

    @objc(peripheral:didDiscoverCharacteristicsForService:error:)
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

    @objc(logReadRequestForCharacteristic:)
    func logReadRequest(for characteristic: CBCharacteristic) {
        logInfo(title: "Read Request",
                source: .central,
                details: characteristicDetails(for: characteristic))
    }

    @objc(logWriteRequestForCharacteristic:data:)
    func logWriteRequest(for characteristic: CBCharacteristic, data: Data) {
        logInfo(title: "Write Request \(hexValueString(for: data))",
                source: .central,
                details: "\(characteristicDetails(for: characteristic))\n\(valueSummary(for: characteristic, data: data))")
    }

    @objc(peripheral:didUpdateNotificationStateForCharacteristic:error:)
    func peripheral(_ peripheral: CBPeripheral,
                    didUpdateNotificationStateFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard isSessionActive else { return }

        let technicalDetails = characteristicDetails(for: characteristic)

        if let error = error as NSError? {
            logError(title: "Notifications Enable Failed",
                     source: .peripheral,
                     details: "\(technicalDetails)\nError code: \(error.code)")
            return
        }

        guard characteristic.isNotifying else { return }
        let uuidKey = characteristic.uuid.uuidString
        guard !loggedNotificationCharacteristicUUIDs.contains(uuidKey) else { return }
        loggedNotificationCharacteristicUUIDs.insert(uuidKey)

        logInfo(title: "Notifications Enabled",
                source: .peripheral,
                details: "\(technicalDetails)\nPeripheral confirmed CCCD notifications are active")
    }

    @objc(peripheral:didUpdateValueForCharacteristic:error:)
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

        let value = characteristic.value ?? Data()
        let hex = hexValueString(for: value.isEmpty ? nil : value)
        let title = characteristic.isNotifying
            ? "Notify Response \(hex)"
            : "Read Response \(hex)"

        logInfo(title: title,
                source: .peripheral,
                details: "\(technicalDetails)\n\(valueSummary(for: characteristic, data: value.isEmpty ? nil : value))")
    }

    @objc(peripheral:didWriteValueForCharacteristic:error:)
    func peripheral(_ peripheral: CBPeripheral,
                    didWriteValueFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard isSessionActive else { return }

        let technicalDetails = characteristicDetails(for: characteristic)

        if let error = error as NSError? {
            logError(title: "Write Failed",
                     source: .peripheral,
                     details: "\(technicalDetails)\nError code: \(error.code)")
            return
        }

        logInfo(title: "Write Response",
                source: .peripheral,
                details: technicalDetails)
    }

    func logDisconnected() {
        logWarning(title: "Disconnected",
                   source: .system,
                   details: "Device connection ended")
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

    // MARK: - Private logging

    private func logInfo(title: String, source: SILDemoLogSource, details: String) {
        logger?.info(title, source: source, details: details)
    }

    private func logWarning(title: String, source: SILDemoLogSource, details: String) {
        logger?.warning(title, source: source, details: details)
    }

    private func logError(title: String, source: SILDemoLogSource, details: String) {
        logger?.error(title, source: source, details: details)
    }

    private func hexValueString(for data: Data?) -> String {
        guard let data = data, !data.isEmpty else { return "empty" }
        return "0x" + data.map { String(format: "%02x", $0) }.joined()
    }

    private func errorCodeString(_ error: Error) -> String {
        let nsError = error as NSError
        return "\(nsError.code)"
    }

    private func serviceDisplayName(for uuid: CBUUID) -> String {
        if let protocolName = SILConnectedDeviceDemoConfiguration.protocolName(forServiceUUID: uuid) {
            return protocolName
        }
        return uuid.uuidString
    }

    private func characteristicDisplayName(for uuid: CBUUID) -> String {
        switch uuid {
        case Self.lightStateUUID:
            return isAWSIoTLockMode ? "Lock State" : "Light State"
        case Self.switchSourceUUID:
            return "Switch Source"
        case Self.sourceAddressUUID:
            return "Source Address"
        default:
            return uuid.uuidString
        }
    }

    private func serviceList(for services: [CBService]) -> String {
        services.map { service in
            serviceDisplayName(for: service.uuid)
        }.joined(separator: "\n")
    }

    private func characteristicList(for service: CBService) -> String {
        guard let characteristics = service.characteristics, !characteristics.isEmpty else {
            return "None"
        }
        return characteristics.map { characteristic in
            let name = characteristicDisplayName(for: characteristic.uuid)
            return "- \(name) (\(characteristic.uuid.uuidString))"
        }.joined(separator: "\n")
    }

    private func characteristicPropertiesLabel(for characteristic: CBCharacteristic) -> String {
        let properties = characteristic.properties
        var parts: [String] = []
        if properties.contains(.broadcast) { parts.append("Broadcast") }
        if properties.contains(.read) { parts.append("Read") }
        if properties.contains(.writeWithoutResponse) { parts.append("Write Without Response") }
        if properties.contains(.write) { parts.append("Write") }
        if properties.contains(.notify) { parts.append("Notify") }
        if properties.contains(.indicate) { parts.append("Indicate") }
        if properties.contains(.authenticatedSignedWrites) { parts.append("Authenticated Signed Writes") }
        if properties.contains(.extendedProperties) { parts.append("Extended Properties") }
        return parts.isEmpty ? "None" : parts.joined(separator: ", ")
    }

    private func characteristicDetails(for characteristic: CBCharacteristic) -> String {
        var lines = [
            "Properties: \(characteristicPropertiesLabel(for: characteristic))",
            "UUID: \(characteristic.uuid.uuidString)"
        ]
        if let service = characteristic.service {
            let serviceName = serviceDisplayName(for: service.uuid)
            lines.insert("Service: \(serviceName)", at: 0)
        }
        return lines.joined(separator: "\n")
    }

    private func valueSummary(for characteristic: CBCharacteristic, data: Data?) -> String {
        guard let data = data, !data.isEmpty else { return "Value: empty" }

        if characteristic.uuid == Self.lightStateUUID {
            let byte = data[data.startIndex]
            if isAWSIoTLockMode {
                return byte == 1 ? "Value: Lock" : "Value: Unlock"
            }
            return byte == 1 ? "Value: Light On" : "Value: Light Off"
        }

        if characteristic.uuid == Self.switchSourceUUID {
            let byte = data[data.startIndex]
            switch byte {
            case 0: return "Value: Bluetooth"
            case 1: return networkSourceLabel()
            case 2: return "Value: Local control"
            default: return "Value: \(hexValueString(for: data))"
            }
        }

        if characteristic.uuid == Self.sourceAddressUUID {
            let allZero = Data(repeating: 0, count: 8)
            if data == allZero {
                return "Value: Unknown"
            }
            let hex = data.reversed().map { String(format: "%02X", $0) }.joined(separator: ":")
            return "Value: \(hex)"
        }

        return "Value: \(hexValueString(for: data))"
    }

    private func networkSourceLabel() -> String {
        switch variant {
        case .connect: return "Value: Connect"
        case .thread: return "Value: Thread"
        case .zigbee: return "Value: Zigbee"
        case .amazonSidewalk: return "Value: Amazon Sidewalk"
        case .awsIoTLock: return "Value: AWS MQTT"
        case .proprietary: return "Value: Proprietary"
        case .connectedLight: return "Value: Network Source"
        }
    }
}
