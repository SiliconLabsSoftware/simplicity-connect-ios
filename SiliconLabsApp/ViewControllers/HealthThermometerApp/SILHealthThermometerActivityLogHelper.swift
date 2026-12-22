//
//  SILHealthThermometerActivityLogHelper.swift
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//
//  Objective-C bridge for Health Thermometer Activity Log integration. Mirrors
//  the GATT event format used by other demos (plain title, structured subtitle).
//

import CoreBluetooth
import Foundation

@objcMembers
final class SILHealthThermometerActivityLogHelper: NSObject {

    private static let healthThermometerServiceUUID = CBUUID(string: "1809")
    private static let temperatureMeasurementUUID = CBUUID(string: "2A1C")
    private static let temperatureTypeUUID = CBUUID(string: "2A1D")

    private var logger: SILDemoLogger?
    private var isSessionActive = false
    private var hasLoggedNotificationsEnabled = false
    private var didLogSessionStart = false
    private var didLogServicesDiscovered = false
    private var loggedCharacteristicServiceUUIDs = Set<String>()

    func startSession() {
        logger = SILDemoActivityLogService.shared.startSession(
            demoName: SILHealthThermometerDemoConfiguration.demoName,
            demoLabel: SILHealthThermometerDemoConfiguration.demoLabel
        )
        isSessionActive = true
        hasLoggedNotificationsEnabled = false
        didLogServicesDiscovered = false
        loggedCharacteristicServiceUUIDs.removeAll()
    }

    func endSession(reason: String) {
        guard isSessionActive else { return }
        isSessionActive = false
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
        logInfo(title: "Demo Started", source: .central, details: "Triggered by: App")
        logConnected(deviceName: deviceName)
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

    @objc(peripheral:didUpdateNotificationStateForCharacteristic:error:)
    func peripheral(_ peripheral: CBPeripheral,
                    didUpdateNotificationStateFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard isSessionActive else { return }
        guard characteristic.uuid == Self.temperatureMeasurementUUID else { return }

        let technicalDetails = characteristicDetails(for: characteristic)

        if let error = error as NSError? {
            logError(title: "Notifications Enable Failed",
                     source: .peripheral,
                     details: "\(technicalDetails)\nError code: \(error.code)")
            return
        }

        guard characteristic.isNotifying else { return }
        guard !hasLoggedNotificationsEnabled else { return }
        hasLoggedNotificationsEnabled = true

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

        let value = characteristic.value
        let hex = hexValueString(for: value)
        let title = characteristic.isNotifying
            ? "Notify Response \(hex)"
            : "Read Response \(hex)"

        logInfo(title: title,
                source: .peripheral,
                details: "\(technicalDetails)\n\(temperatureValueSummary(for: characteristic, data: value))")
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
        if uuid == Self.healthThermometerServiceUUID {
            return "Health Thermometer"
        }
        return uuid.uuidString
    }

    private func characteristicDisplayName(for uuid: CBUUID) -> String {
        switch uuid {
        case Self.temperatureMeasurementUUID:
            return "Temperature Measurement"
        case Self.temperatureTypeUUID:
            return "Temperature Type"
        default:
            return uuid.uuidString
        }
    }

    private func serviceList(for services: [CBService]) -> String {
        services.map { service in
            let name = serviceDisplayName(for: service.uuid)
            return name == service.uuid.uuidString ? name : "\(name) (\(service.uuid.uuidString))"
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
            if serviceName == service.uuid.uuidString {
                lines.insert("Service: \(serviceName)", at: 0)
            } else {
                lines.insert("Service: \(serviceName) (\(service.uuid.uuidString))", at: 0)
            }
        }
        return lines.joined(separator: "\n")
    }

    private func temperatureValueSummary(for characteristic: CBCharacteristic, data: Data?) -> String {
        guard let data = data else { return "Value: empty" }

        if characteristic.uuid == Self.temperatureMeasurementUUID,
           let measurement = SILTemperatureMeasurement.decode(withData: data) {
            let celsius = measurement.valueInCelsius()
            let fahrenheit = measurement.valueInFahrenheit()
            return String(format: "Value: %.1f °C / %.1f °F", celsius, fahrenheit)
        }

        if characteristic.uuid == Self.temperatureTypeUUID,
           let measurement = SILTemperatureMeasurement.decode(withTemptype: data) {
            return "Value: \(SILTemperatureTypeDisplayName(measurement.temperatureType))"
        }

        return "Value: \(hexValueString(for: data))"
    }
}
