//
//  SILMotionActivityLogHelper.swift
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//

import CoreBluetooth
import Foundation

final class SILMotionActivityLogHelper: NSObject {

    private var logger: SILDemoLogger?
    private var isSessionActive = false
    private var didLogSessionStart = false
    private var didLogGATTDiscoverySummary = false
    private var didLogServicesDiscovered = false
    private var loggedCharacteristicServiceUUIDs = Set<String>()
    private var loggedNotificationCharacteristicUUIDs = Set<String>()
    private var latestOrientation: ThunderboardInclination?
    private var latestAcceleration: ThunderboardVector?
    private var lastMotionDataLogTime = Date.distantPast
    private let liveDataLogInterval: TimeInterval = 0.25

    private static let highFrequencyCharacteristicUUIDs: Set<String> = [
        CBUUID.CSCMeasurement.uuidString,
        CBUUID.OrientationMeasurement.uuidString,
        CBUUID.AccelerationMeasurement.uuidString
    ]

    func startSession() {
        logger = SILDemoActivityLogService.shared.startSession(
            demoName: SILMotionDemoConfiguration.demoName,
            demoLabel: SILMotionDemoConfiguration.demoLabel
        )
        isSessionActive = true
        didLogGATTDiscoverySummary = false
        didLogServicesDiscovered = false
        loggedCharacteristicServiceUUIDs.removeAll()
        loggedNotificationCharacteristicUUIDs.removeAll()
        latestOrientation = nil
        latestAcceleration = nil
        lastMotionDataLogTime = .distantPast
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

    func logBrokenSensors(_ capabilities: Set<DeviceCapability>) {
        let names = capabilities.map { $0.name }.joined(separator: ", ")
        logWarning(title: "Broken Sensors",
                   source: .system,
                   details: "Missing capabilities: \(names)")
    }

    // MARK: - Motion-specific events

    func logCalibrateButtonPressed(includesRevolutionsReset: Bool) {
        var details = """
        Triggered by: App
        Sequence:
        1. Send calibration command (0x01) to Command characteristic
        2. Wait for calibration complete notification
        3. Send orientation reset command (0x02) to Command characteristic
        4. Wait for orientation reset complete notification
        """
        if includesRevolutionsReset {
            details += """

            5. Send revolutions reset to CSC Control Point
            6. Wait for revolutions reset notification
            """
        }
        details += "\n\nNote: Keep the Thunderboard stationary during calibration."
        logInfo(title: "Calibrate Button Pressed", source: .central, details: details)
    }

    func logCalibrationCommandSent() {
        logInfo(title: "Calibration Command Sent",
                source: .central,
                details: """
                Characteristic: Command
                Value: 0x01
                Action: Start sensor calibration
                """)
    }

    func logCalibrationInProgress() {
        logInfo(title: "Calibration In Progress",
                source: .peripheral,
                details: "Waiting for calibration to complete (may take up to 10 seconds)")
    }

    func logCalibrateStarted() {
        logInfo(title: "Calibrate Started", source: .central, details: "Calibration sequence initiated")
    }

    func logCalibrateFinished() {
        logInfo(title: "Calibrate Finished",
                source: .peripheral,
                details: "Calibration command completed successfully")
    }

    func logOrientationResetStarted() {
        logInfo(title: "Orientation Reset Started",
                source: .central,
                details: """
                Characteristic: Command
                Value: 0x02
                Action: Reset orientation reference
                """)
    }

    func logOrientationResetFinished() {
        logInfo(title: "Orientation Reset Finished",
                source: .peripheral,
                details: "Orientation reset command completed successfully")
    }

    func logRevolutionsResetStarted() {
        logInfo(title: "Revolutions Reset Started",
                source: .central,
                details: """
                Characteristic: CSC Control Point
                Value: 0x0100000000
                Action: Reset revolution counter
                """)
    }

    func logRevolutionsResetFinished() {
        logInfo(title: "Revolutions Reset Finished",
                source: .peripheral,
                details: "Revolutions reset command completed successfully")
    }

    func logCalibrationSequenceComplete(includesRevolutionsReset: Bool) {
        var details = "Completed steps:\n• Sensor calibration\n• Orientation reset"
        if includesRevolutionsReset {
            details += "\n• Revolutions reset"
        }
        logInfo(title: "Calibration Complete",
                source: .central,
                details: details)
    }

    func logLiveOrientation(_ inclination: ThunderboardInclination) {
        guard isSessionActive else { return }
        latestOrientation = inclination
        logLiveMotionDataIfNeeded()
    }

    func logLiveAcceleration(_ vector: ThunderboardVector) {
        guard isSessionActive else { return }
        latestAcceleration = vector
        logLiveMotionDataIfNeeded()
    }

    private func logLiveMotionDataIfNeeded() {
        guard let orientation = latestOrientation, let acceleration = latestAcceleration else { return }
        let now = Date()
        guard now.timeIntervalSince(lastMotionDataLogTime) >= liveDataLogInterval else { return }
        lastMotionDataLogTime = now
        logInfo(title: "Motion Data",
                source: .peripheral,
                details: "\(orientationLine(orientation))\n\(accelerationLine(acceleration))")
    }

    private func orientationLine(_ inclination: ThunderboardInclination) -> String {
        "Orientation(X: \(formatDegrees(inclination.x))°, Y: \(formatDegrees(inclination.y))°, Z: \(formatDegrees(inclination.z))°)"
    }

    private func accelerationLine(_ vector: ThunderboardVector) -> String {
        "Acceleration(X: \(formatAcceleration(vector.x)) g, Y: \(formatAcceleration(vector.y)) g, Z: \(formatAcceleration(vector.z)) g)"
    }

    // MARK: - GATT discovery summary (retroactive at session start)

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

    // MARK: - GATT operations (live during session)

    func logReadRequest(for characteristic: CBCharacteristic) {
        logInfo(title: "Read Request",
                source: .central,
                details: characteristicDetails(for: characteristic))
    }

    func logReadRequest(for uuid: CBUUID, on bleDevice: BleDevice) {
        guard let characteristic = characteristic(on: bleDevice, uuid: uuid) else {
            logInfo(title: "Read Request",
                    source: .central,
                    details: "UUID: \(uuid.uuidString)")
            return
        }
        logReadRequest(for: characteristic)
    }

    func logWriteRequest(for characteristic: CBCharacteristic, value: Data) {
        logInfo(title: "Write Request \(hexValueString(for: value))",
                source: .central,
                details: characteristicDetails(for: characteristic))
    }

    func logWriteRequest(for uuid: CBUUID, value: Data, on bleDevice: BleDevice) {
        guard let characteristic = characteristic(on: bleDevice, uuid: uuid) else {
            logInfo(title: "Write Request \(hexValueString(for: value))",
                    source: .central,
                    details: "UUID: \(uuid.uuidString)")
            return
        }
        logWriteRequest(for: characteristic, value: value)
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
        if shouldSkipStreamingCharacteristic(characteristic.uuid) { return }

        let technicalDetails = characteristicDetails(for: characteristic)
        if let error = error as NSError? {
            logError(title: "Read Failed",
                     source: .peripheral,
                     details: "\(technicalDetails)\nError code: \(error.code)")
            return
        }

        if characteristic.uuid == CBUUID.Command {
            logInfo(title: valueUpdateTitle(for: characteristic),
                    source: .peripheral,
                    details: technicalDetails)
            return
        }

        if characteristic.uuid == CBUUID.CSCControlPoint {
            logInfo(title: valueUpdateTitle(for: characteristic),
                    source: .peripheral,
                    details: "\(technicalDetails)\nRevolutions reset completed")
            return
        }

        if characteristic.uuid == CBUUID.SenseRGBOutput {
            logInfo(title: valueUpdateTitle(for: characteristic),
                    source: .peripheral,
                    details: ledColorDetails(for: characteristic, technicalDetails: technicalDetails))
            return
        }

        logInfo(title: valueUpdateTitle(for: characteristic),
                source: .peripheral,
                details: decodedReadDetails(for: characteristic, technicalDetails: technicalDetails))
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

    func logCommandNotifyResponse(_ characteristic: CBCharacteristic) {
        guard isSessionActive, !shouldSkipStreamingCharacteristic(characteristic.uuid) else { return }
        logInfo(title: valueUpdateTitle(for: characteristic),
                source: .peripheral,
                details: characteristicDetails(for: characteristic))
    }

    func logLedColorNotify(_ characteristic: CBCharacteristic) {
        guard isSessionActive else { return }
        let technicalDetails = characteristicDetails(for: characteristic)
        logInfo(title: valueUpdateTitle(for: characteristic),
                source: .peripheral,
                details: ledColorDetails(for: characteristic, technicalDetails: technicalDetails))
    }

    // MARK: - Private helpers

    private func valueUpdateTitle(for characteristic: CBCharacteristic) -> String {
        let hex = hexValueString(for: characteristic.value)
        return characteristic.isNotifying
            ? "Notify Response \(hex)"
            : "Read Response \(hex)"
    }

    private func logInfo(title: String, source: SILDemoLogSource, details: String) {
        logger?.info(title, source: source, details: details)
    }

    private func logWarning(title: String, source: SILDemoLogSource, details: String) {
        logger?.warning(title, source: source, details: details)
    }

    private func logError(title: String, source: SILDemoLogSource, details: String) {
        logger?.error(title, source: source, details: details)
    }

    private func shouldSkipStreamingCharacteristic(_ uuid: CBUUID) -> Bool {
        Self.highFrequencyCharacteristicUUIDs.contains(uuid.uuidString)
    }

    private func hexValueString(for data: Data?) -> String {
        guard let data = data, !data.isEmpty else { return "empty" }
        return "0x" + data.map { String(format: "%02x", $0) }.joined()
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
        case CBUUID.InertialMeasurement.uuidString.uppercased():
            return "Inertial Measurement"
        case CBUUID.CyclingSpeedAndCadence.uuidString.uppercased():
            return "Cycling Speed and Cadence"
        case CBUUID.AutomationIO.uuidString.uppercased():
            return "Automation IO"
        case CBUUID.BatteryService.uuidString.uppercased():
            return "Battery Service"
        default:
            return uuid.uuidString
        }
    }

    private func characteristicDisplayName(for uuid: CBUUID) -> String {
        switch uuid {
        case CBUUID.Command: return "Command"
        case CBUUID.OrientationMeasurement: return "Orientation Measurement"
        case CBUUID.AccelerationMeasurement: return "Acceleration Measurement"
        case CBUUID.CSCMeasurement: return "CSC Measurement"
        case CBUUID.CSCControlPoint: return "CSC Control Point"
        case CBUUID.CSCFeature: return "CSC Feature"
        case CBUUID.SenseRGBOutput: return "RGB Output"
        case CBUUID.ModelNumber: return "Model Number"
        case CBUUID.FirmwareRevision: return "Firmware Revision"
        case CBUUID.HardwareRevision: return "Hardware Revision"
        case CBUUID.ManufacturerName: return "Manufacturer Name"
        case CBUUID.SystemIdentifier: return "System Identifier"
        case CBUUID.BatteryLevel: return "Battery Level"
        default: return uuid.uuidString
        }
    }

    private func characteristicList(for service: CBService) -> String {
        guard let characteristics = service.characteristics, !characteristics.isEmpty else {
            return "None"
        }
        return characteristics.map { characteristic in
            let name = characteristicDisplayName(for: characteristic.uuid)
            if name == characteristic.uuid.uuidString {
                return "- \(name)"
            }
            return "- \(name) (\(characteristic.uuid.uuidString))"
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

    private func decodedReadDetails(for characteristic: CBCharacteristic, technicalDetails: String) -> String {
        switch characteristic.uuid {
        case CBUUID.ModelNumber:
            if let model = characteristic.tb_stringValue() {
                return "\(technicalDetails)\nModel: \(model)"
            }
        case CBUUID.FirmwareRevision:
            if let value = characteristic.tb_stringValue() {
                return "\(technicalDetails)\nFirmware: \(value)"
            }
        case CBUUID.HardwareRevision:
            if let value = characteristic.tb_stringValue() {
                return "\(technicalDetails)\nHardware: \(value)"
            }
        case CBUUID.BatteryLevel:
            if let value = characteristic.tb_int8Value() {
                return "\(technicalDetails)\nBattery: \(value)%"
            }
        default:
            break
        }
        return technicalDetails
    }

    private func characteristic(on bleDevice: BleDevice, uuid: CBUUID) -> CBCharacteristic? {
        bleDevice.allCharacteristics.first { $0.uuid == uuid }
    }

    private func formatDegrees(_ value: Degree) -> String {
        String(format: "%.1f", value)
    }

    private func formatAcceleration(_ value: α) -> String {
        String(format: "%.3f", value)
    }

    private func ledColorDetails(for characteristic: CBCharacteristic, technicalDetails: String) -> String {
        guard let ledState = characteristic.tb_analogLedState() else {
            return technicalDetails
        }
        switch ledState {
        case .rgb(let on, let color):
            return "\(technicalDetails)\nLED: \(on ? "On" : "Off"), RGB(\(color.red), \(color.green), \(color.blue))"
        default:
            return technicalDetails
        }
    }
}
