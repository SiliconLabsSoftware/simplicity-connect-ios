//
//  SILEnvironmentActivityLogHelper.swift
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//

import CoreBluetooth
import Foundation

final class SILEnvironmentActivityLogHelper: NSObject {

    private var logger: SILDemoLogger?
    private var isSessionActive = false
    private var didLogSessionStart = false
    private var didLogGATTDiscoverySummary = false
    private var didLogServicesDiscovered = false
    private var loggedCharacteristicServiceUUIDs = Set<String>()
    private var loggedNotificationCharacteristicUUIDs = Set<String>()

    func startSession() {
        logger = SILDemoActivityLogService.shared.startSession(
            demoName: SILEnvironmentDemoConfiguration.demoName,
            demoLabel: SILEnvironmentDemoConfiguration.demoLabel
        )
        isSessionActive = true
        didLogGATTDiscoverySummary = false
        didLogServicesDiscovered = false
        loggedCharacteristicServiceUUIDs.removeAll()
        loggedNotificationCharacteristicUUIDs.removeAll()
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
                   details: missingCharacteristicsDetails(capabilities, prefix: "No readable characteristics found"))
    }

    func logPartialBrokenSensors(_ capabilities: Set<DeviceCapability>) {
        logWarning(title: "Characteristics Missing",
                   source: .system,
                   details: missingCharacteristicsDetails(capabilities, prefix: "Unreadable characteristics"))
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

    private func missingCharacteristicsDetails(_ capabilities: Set<DeviceCapability>, prefix: String) -> String {
        let uuids = capabilities
            .compactMap { characteristicUUID(for: $0) }
            .sorted()
            .map { "• \($0)" }
            .joined(separator: "\n")
        return "\(prefix)\n\(uuids)"
    }

    private func characteristicUUID(for capability: DeviceCapability) -> String? {
        switch capability {
        case .temperature:
            return CBUUID.Temperature.uuidString
        case .humidity:
            return CBUUID.Humidity.uuidString
        case .uvIndex:
            return CBUUID.UVIndex.uuidString
        case .ambientLight:
            return CBUUID.AmbientLight.uuidString
        case .airQualityCO2:
            return CBUUID.SenseAirQualityCarbonDioxide.uuidString
        case .airQualityVOC:
            return CBUUID.SenseAirQualityVolatileOrganicCompounds.uuidString
        case .soundLevel:
            return CBUUID.SoundLevelCustom.uuidString
        case .airPressure:
            return CBUUID.Pressure.uuidString
        case .hallEffectState:
            return CBUUID.HallState.uuidString
        case .hallEffectFieldStrength:
            return CBUUID.HallFieldStrength.uuidString
        default:
            return nil
        }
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
        case "1800", "00001800-0000-1000-8000-00805F9B34FB":
            return "Generic Access"
        case "1801", "00001801-0000-1000-8000-00805F9B34FB":
            return "Generic Attribute"
        case "180A", "0000180A-0000-1000-8000-00805F9B34FB":
            return "Device Information"
        case CBUUID.EnvironmentalSensing.uuidString.uppercased():
            return "Environmental Sensing"
        case CBUUID.IndoorAirQualityCustom.uuidString.uppercased():
            return "Indoor Air Quality"
        case CBUUID.HallEffectCustom.uuidString.uppercased():
            return "Hall Effect"
        case CBUUID.BatteryService.uuidString.uppercased():
            return "Battery Service"
        default:
            return uuid.uuidString
        }
    }

    private func characteristicList(for service: CBService) -> String {
        guard let characteristics = service.characteristics, !characteristics.isEmpty else {
            return "None"
        }
        return characteristics.map { "• \($0.uuid.uuidString)" }.joined(separator: "\n")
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
        if let boardValue = boardValueDescription(for: characteristic, value: value) {
            lines.append(boardValue)
        }
        return lines.joined(separator: "\n")
    }

    private func valueDetails(for characteristic: CBCharacteristic, technicalDetails: String) -> String {
        var lines = [technicalDetails, describe(characteristic.value)]
        if let boardValue = boardValueDescription(for: characteristic, value: characteristic.value) {
            lines.append(boardValue)
        }
        if let displayValue = displayValueLine(for: characteristic) {
            lines.append(displayValue)
        }
        return lines.joined(separator: "\n")
    }

    private func boardValueDescription(for characteristic: CBCharacteristic, value: Data?) -> String? {
        switch characteristic.uuid {
        case CBUUID.HallControlPoint:
            guard value != nil, value?.isEmpty == false else { return nil }
            return "Value: Tamper reset"
        default:
            return nil
        }
    }

    private func displayValueLine(for characteristic: CBCharacteristic) -> String? {
        switch characteristic.uuid {
        case CBUUID.ModelNumber, CBUUID.FirmwareRevision:
            if let text = characteristic.tb_stringValue() {
                return "Value: \(text)"
            }
        case CBUUID.BatteryLevel:
            if let value = characteristic.tb_int8Value() {
                return "Value: \(value)%"
            }
        case CBUUID.Temperature:
            if let raw = characteristic.tb_int16Value() {
                let temperature = Double(raw) / 100
                let settings = ThunderboardSettings()
                switch settings.temperature {
                case .fahrenheit:
                    return "Value: \(Int(temperature.tb_FahrenheitValue))°F"
                case .celsius:
                    return "Value: \(temperature.tb_roundToTenths())°C"
                }
            }
        case CBUUID.Humidity:
            if let raw = characteristic.tb_int16Value() {
                return "Value: \(Int(Double(raw) / 100))%"
            }
        case CBUUID.UVIndex:
            if let raw = characteristic.tb_uint8Value() {
                let uvIndex = Double(raw)
                return "Value: \(uvIndex.tb_toString(0) ?? "\(raw)")"
            }
        case CBUUID.AmbientLight:
            if let raw = characteristic.tb_uint32Value() {
                let ambientLight = Double(raw / 100)
                return "Value: \(ambientLight.tb_toString(0)!) lx"
            }
        case CBUUID.SenseAirQualityCarbonDioxide:
            if let raw = characteristic.tb_uint16Value() {
                return "Value: \(Int(raw)) ppm"
            }
        case CBUUID.SenseAirQualityVolatileOrganicCompounds:
            if let raw = characteristic.tb_uint16Value() {
                return "Value: \(Int(raw)) ppb"
            }
        case CBUUID.SoundLevelCustom:
            if let raw = characteristic.tb_int16Value() {
                return "Value: \(Int(raw / 100)) dB"
            }
        case CBUUID.Pressure:
            if let raw = characteristic.tb_uint32Value() {
                return "Value: \(Int(raw / 1000)) mbar"
            }
        case CBUUID.HallState:
            if let raw = characteristic.tb_uint8Value(),
               let state = HallEffectState(rawValue: raw) {
                return "Value: \(displayHallState(state))"
            }
        case CBUUID.HallFieldStrength:
            if let raw = characteristic.tb_int32Value() {
                return "Value: \(raw) uT"
            }
        default:
            break
        }
        return nil
    }

    private func displayHallState(_ state: HallEffectState) -> String {
        switch state {
        case .closed: return "Closed"
        case .open: return "Opened"
        case .tamper: return "Tampered"
        }
    }
}
