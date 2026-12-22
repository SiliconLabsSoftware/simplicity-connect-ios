//
//  SILIoActivityLogHelper.swift
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//

import CoreBluetooth
import Foundation

final class SILIoActivityLogHelper: NSObject {

    private var logger: SILDemoLogger?
    private var isSessionActive = false
    private var didLogSessionStart = false
    private var didLogGATTDiscoverySummary = false
    private var didLogServicesDiscovered = false
    private var loggedCharacteristicServiceUUIDs = Set<String>()
    private var loggedNotificationCharacteristicUUIDs = Set<String>()
    private var lastLoggedSwitchStates: [Int: Bool] = [:]

    private let digitalBitsPerIndex = 2

    func startSession() {
        logger = SILDemoActivityLogService.shared.startSession(
            demoName: SILIoDemoConfiguration.demoName,
            demoLabel: SILIoDemoConfiguration.demoLabel
        )
        isSessionActive = true
        didLogGATTDiscoverySummary = false
        didLogServicesDiscovered = false
        loggedCharacteristicServiceUUIDs.removeAll()
        loggedNotificationCharacteristicUUIDs.removeAll()
        lastLoggedSwitchStates.removeAll()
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

    func logAppDisconnected(deviceName: String) {
        logInfo(title: "Disconnected",
                source: .central,
                details: "Triggered by: App\nDevice: \(deviceName)")
    }

    func logBluetoothDisabled() {
        logError(title: "Bluetooth Disabled",
                 source: .system,
                 details: "Bluetooth was turned off on the host")
    }

    func logBrokenSensors(_ capabilities: Set<DeviceCapability>) {
        logWarning(title: "Characteristics Missing",
                   source: .system,
                   details: missingCapabilitiesDetails(capabilities))
    }

    // MARK: - IO UX events

    func logLedToggled(led: Int, on: Bool) {
        guard isSessionActive else { return }
        logInfo(title: "LED Toggled",
                source: .central,
                details: "Triggered by: App\nLED \(led): \(on ? "ON" : "OFF")")
    }

    func logRgbSectionEnabled(_ enabled: Bool) {
        guard isSessionActive else { return }
        logInfo(title: enabled ? "RGB LED Enabled" : "RGB LED Disabled",
                source: .central,
                details: "Triggered by: App")
    }

    func logRgbColorSet(on: Bool, color: LedRgb) {
        guard isSessionActive else { return }
        let red = Int(color.red * 255)
        let green = Int(color.green * 255)
        let blue = Int(color.blue * 255)
        logInfo(title: "RGB Color Set",
                source: .central,
                details: "Triggered by: App\nRGB LED: \(on ? "ON" : "OFF")\nRGB(\(red), \(green), \(blue))")
    }

    func logSwitchState(switch index: Int, pressed: Bool) {
        guard isSessionActive else { return }
        if lastLoggedSwitchStates[index] == pressed { return }
        lastLoggedSwitchStates[index] = pressed
        logInfo(title: "BTN State",
                source: .peripheral,
                details: "BTN \(index): \(pressed ? "Pressed" : "Released")")
    }

    // MARK: - GATT discovery summary

    func logGATTDiscoverySummary(from bleDevice: BleDevice) {
        guard isSessionActive, !didLogGATTDiscoverySummary, let services = bleDevice.cbPeripheral?.services, !services.isEmpty else { return }
        didLogGATTDiscoverySummary = true
        didLogServicesDiscovered = true

        logInfo(title: "Services Discovered",
                source: .peripheral,
                details: "Peripheral returned the GATT service list")

        for service in services {
            loggedCharacteristicServiceUUIDs.insert(service.uuid.uuidString)
            let serviceName = serviceDisplayName(for: service.uuid)
            logInfo(title: "Characteristics Discovered - \(serviceName)",
                    source: .peripheral,
                    details: "Service UUID: \(service.uuid.uuidString)\nCharacteristics:\n\(characteristicList(for: service))")
        }

        for service in services {
            for characteristic in service.characteristics ?? [] where characteristic.isNotifying {
                logNotificationsEnabled(for: characteristic)
            }
        }
    }

    // MARK: - GATT operations

    func logReadRequest(for characteristic: CBCharacteristic) {
        logInfo(title: "Read Request",
                source: .central,
                details: characteristicDetails(for: characteristic))
    }

    func logWriteRequest(for characteristic: CBCharacteristic, value: Data) {
        logInfo(title: "Write Request \(hexValueString(for: value))",
                source: .central,
                details: writeRequestDetails(for: characteristic, value: value))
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

    func peripheral(_ peripheral: CBPeripheral,
                    didUpdateNotificationStateFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard isSessionActive else { return }
        logNotificationsEnabled(for: characteristic, error: error)
    }

    func logNotificationsEnabled(for characteristic: CBCharacteristic, error: Error? = nil) {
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

        let hex = hexValueString(for: characteristic.value)
        let valueDetails = valueDetails(for: characteristic, technicalDetails: technicalDetails)
        let title = characteristic.isNotifying
            ? "Notify Response \(hex)"
            : "Read Response \(hex)"
        logInfo(title: title, source: .peripheral, details: valueDetails)
    }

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

    private func missingCapabilitiesDetails(_ capabilities: Set<DeviceCapability>) -> String {
        let names = capabilities.map { $0.name }.sorted().joined(separator: ", ")
        return "Missing capabilities: \(names)"
    }

    private func hexValueString(for data: Data?) -> String {
        guard let data = data, !data.isEmpty else { return "empty" }
        return "0x" + data.map { String(format: "%02x", $0) }.joined()
    }

    private func describe(_ data: Data?) -> String {
        guard let data = data, !data.isEmpty else { return "data: empty" }
        let hex = data.map { String(format: "%02x", $0) }.joined()
        let ascii = (String(data: data, encoding: .ascii) ?? "").replacingOccurrences(of: "\0", with: "")
        let dec = data.map { "\($0)" }.joined(separator: " ")
        return "data: 0x\(hex) (hex), \(ascii.isEmpty ? "n/a" : ascii) (ascii), \(dec) (dec)"
    }

    private func errorCodeString(_ error: Error) -> String {
        "\((error as NSError).code)"
    }

    private func serviceDisplayName(for uuid: CBUUID) -> String {
        switch uuid.uuidString.uppercased() {
        case CBUUID.AutomationIO.uuidString.uppercased(), "1815", "00001815-0000-1000-8000-00805F9B34FB":
            return "Automation IO"
        case "1800", "00001800-0000-1000-8000-00805F9B34FB":
            return "Generic Access"
        case "1801", "00001801-0000-1000-8000-00805F9B34FB":
            return "Generic Attribute"
        case "180A", "0000180A-0000-1000-8000-00805F9B34FB":
            return "Device Information"
        case CBUUID.BatteryService.uuidString.uppercased():
            return "Battery Service"
        default:
            return uuid.uuidString
        }
    }

    private func characteristicDisplayName(for uuid: CBUUID) -> String {
        switch uuid {
        case CBUUID.Digital: return "Digital"
        case CBUUID.SenseRGBOutput: return "RGB Output"
        case CBUUID.BatteryLevel: return "Battery Level"
        default: return uuid.uuidString
        }
    }

    private func characteristicList(for service: CBService) -> String {
        guard let characteristics = service.characteristics, !characteristics.isEmpty else {
            return "None"
        }
        return characteristics.map {
            let name = characteristicDisplayName(for: $0.uuid)
            if name == $0.uuid.uuidString {
                return "• \(name)"
            }
            return "• \(name) (\($0.uuid.uuidString))"
        }.joined(separator: "\n")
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

    private func writeRequestDetails(for characteristic: CBCharacteristic, value: Data) -> String {
        var lines = [characteristicDetails(for: characteristic), describe(value)]
        if let display = boardValueDescription(for: characteristic, value: value, isNotifyPath: false) {
            lines.append(display)
        }
        return lines.joined(separator: "\n")
    }

    private func valueDetails(for characteristic: CBCharacteristic, technicalDetails: String) -> String {
        var lines = [technicalDetails, describe(characteristic.value)]
        if let display = boardValueDescription(for: characteristic,
                                               value: characteristic.value,
                                               isNotifyPath: characteristic.isNotifying) {
            lines.append(display)
        }
        return lines.joined(separator: "\n")
    }

    private func boardValueDescription(for characteristic: CBCharacteristic,
                                       value: Data?,
                                       isNotifyPath: Bool) -> String? {
        guard let value = value, !value.isEmpty else { return nil }

        switch characteristic.uuid {
        case CBUUID.Digital:
            guard let mask = value.first else { return nil }
            if isNotifyPath {
                return switchMaskDescription(mask)
            }
            return digitalLedMaskDescription(mask)
        case CBUUID.SenseRGBOutput:
            return rgbValueDescription(value)
        default:
            return nil
        }
    }

    private func digitalLedMaskDescription(_ mask: UInt8) -> String {
        var lines = ["Value: LED mask 0x\(String(format: "%02x", mask))"]
        lines.append("LED 0: \(isBitHigh(mask, index: 0) ? "ON" : "OFF")")
        lines.append("LED 1: \(isBitHigh(mask, index: 1) ? "ON" : "OFF")")
        return lines.joined(separator: "\n")
    }

    private func switchMaskDescription(_ mask: UInt8) -> String {
        var lines = ["Value: BTN mask 0x\(String(format: "%02x", mask))"]
        lines.append("BTN 0: \(isBitHigh(mask, index: 0) ? "Pressed" : "Released")")
        lines.append("BTN 1: \(isBitHigh(mask, index: 1) ? "Pressed" : "Released")")
        return lines.joined(separator: "\n")
    }

    private func rgbValueDescription(_ value: Data) -> String? {
        guard value.count >= 4 else { return nil }
        let bytes = [UInt8](value)
        let on = bytes[0] != 0
        let red = Int(bytes[1])
        let green = Int(bytes[2])
        let blue = Int(bytes[3])
        return "Value: RGB LED \(on ? "ON" : "OFF")\nRGB(\(red), \(green), \(blue))"
    }

    private func isBitHigh(_ mask: UInt8, index: Int) -> Bool {
        let shift = index * digitalBitsPerIndex
        return (mask & UInt8(1 << shift)) != 0
    }
}
