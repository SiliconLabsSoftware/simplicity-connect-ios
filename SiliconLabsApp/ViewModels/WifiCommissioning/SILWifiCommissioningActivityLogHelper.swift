//
//  SILWifiCommissioningActivityLogHelper.swift
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//

import CoreBluetooth
import Foundation

class SILWifiCommissioningActivityLogHelper: NSObject, SILWifiCommissioningActivityLogging {

    private(set) var logger: SILDemoLogger?
    private(set) var isSessionActive = false
    private var didLogSessionStart = false
    private var didLogGATTDiscoverySummary = false
    private var didLogServicesDiscovered = false
    private var loggedCharacteristicServiceUUIDs = Set<String>()
    private var loggedNotificationCharacteristicUUIDs = Set<String>()

    func startSession() {
        startSession(demoName: SILWifiCommissioningDemoConfiguration.demoName,
                     demoLabel: SILWifiCommissioningDemoConfiguration.demoLabel)
    }

    func startSession(demoName: String, demoLabel: String) {
        logger = SILDemoActivityLogService.shared.startSession(demoName: demoName, demoLabel: demoLabel)
        isSessionActive = true
        didLogSessionStart = false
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

    func logTimeoutExpired(context: String) {
        logError(title: "Timeout Expired",
                 source: .system,
                 details: context)
    }

    // MARK: - Wi-Fi UX events

    func logScanStarted(refresh: Bool) {
        let trigger = refresh ? "Pull to refresh" : "App"
        logInfo(title: "Scan Started",
                source: .central,
                details: "Triggered by: \(trigger)")
    }

    func logCharacteristicNotification(data: Data,
                                       characteristic: CBCharacteristic,
                                       valueDetails: String) {
        let technicalDetails = characteristicDetails(for: characteristic)
        let hex = hexValueString(for: data)
        logInfo(title: "Notify Response \(hex)",
                source: .peripheral,
                details: "\(technicalDetails)\n\(describe(data))\n\(valueDetails)")
    }

    func logAccessPointSelected(name: String, security: SILWifiCommissioningSecurityType) {
        logInfo(title: "Network Selected",
                source: .central,
                details: "Triggered by: App\nNetwork: \(name)\nSecurity: \(security.name)")
    }

    func logPasswordPopupShown(network: String) {
        logInfo(title: "Password Requested",
                source: .central,
                details: "Network: \(network)")
    }

    func logPasswordPopupCancelled(network: String) {
        logInfo(title: "Password Cancelled",
                source: .central,
                details: "Network: \(network)")
    }

    func logPasswordConfirmed(network: String, passwordLength: Int) {
        logInfo(title: "Password Submitted",
                source: .central,
                details: "Network: \(network)\nPassword length: \(passwordLength) chars")
    }

    func logInvalidPassword(network: String) {
        logWarning(title: "Invalid Password",
                   source: .central,
                   details: "Network: \(network)")
    }

    func logDisconnectPopupShown(context: String) {
        logInfo(title: "Disconnect Requested",
                source: .central,
                details: context)
    }

    func logDisconnectConfirmed() {
        logInfo(title: "Disconnect Confirmed",
                source: .central,
                details: "Triggered by: App")
    }

    func logDisconnectCancelled() {
        logInfo(title: "Disconnect Cancelled",
                source: .central,
                details: "Triggered by: App")
    }

    func logSwitchAPBlocked() {
        logWarning(title: "Network Switch Blocked",
                   source: .central,
                   details: "Disconnect from the current network before joining another")
    }

    func logAlreadyConnectedOverlayShown() {
        logInfo(title: "Already Connected",
                source: .peripheral,
                details: "Device is already connected to an access point")
    }

    func logWifiConnectSuccess(network: String) {
        logInfo(title: "Network Connected",
                source: .peripheral,
                details: "Network: \(network)")
    }

    func logWifiConnectFailed() {
        logWarning(title: "Network Connection Failed",
                   source: .peripheral,
                   details: "Join request failed. Check the Wi-Fi password and try again.")
    }

    func logWifiDisconnectSuccess() {
        logInfo(title: "Network Disconnected",
                source: .peripheral,
                details: "Access point disconnected successfully")
    }

    func logWifiUnexpectedDisconnect() {
        logWarning(title: "Network Disconnected",
                   source: .peripheral,
                   details: "Access point disconnected unexpectedly")
    }

    func logLoaderTimeout() {
        logTimeoutExpired(context: "Initial device connection timed out after 30 seconds")
    }

    // MARK: - GATT discovery summary

    func logGATTDiscoverySummary(peripheral: CBPeripheral) {
        guard isSessionActive, !didLogGATTDiscoverySummary, let services = peripheral.services else { return }
        didLogGATTDiscoverySummary = true
        didLogServicesDiscovered = true

        logInfo(title: "Services Discovered",
                source: .peripheral,
                details: "Peripheral returned the GATT service list")

        for service in services where service.uuid == SILWifiCommissioningPeripheralGATTDatabase.WifiCommissioningService.cbUUID {
            loggedCharacteristicServiceUUIDs.insert(service.uuid.uuidString)
            let serviceName = serviceDisplayName(for: service.uuid)
            logInfo(title: "Characteristics Discovered - \(serviceName)",
                    source: .peripheral,
                    details: "Service UUID: \(service.uuid.uuidString)\nCharacteristics:\n\(characteristicList(for: service))")
            for characteristic in service.characteristics ?? [] where characteristic.isNotifying {
                logNotificationsEnabled(for: characteristic)
            }
        }
    }

    // MARK: - GATT operations

    func logDiscoverServicesRequest() {
        logInfo(title: "Discover Services Request",
                source: .central,
                details: "Central requested available GATT services from the peripheral")
    }

    func logServicesDiscovered() {
        guard !didLogServicesDiscovered else { return }
        didLogServicesDiscovered = true
        logInfo(title: "Services Discovered",
                source: .peripheral,
                details: "Peripheral returned the GATT service list")
    }

    func logDiscoverServicesFailed(reason: String) {
        logError(title: "Discover Services Failed",
                 source: .peripheral,
                 details: reason)
    }

    func logDiscoverCharacteristicsRequest(service: CBService) {
        logInfo(title: "Discover Characteristics Request",
                source: .central,
                details: "Service UUID: \(service.uuid.uuidString)")
    }

    func logCharacteristicsDiscovered(service: CBService, characteristics: [CBCharacteristic]) {
        let serviceUUID = service.uuid.uuidString
        guard !loggedCharacteristicServiceUUIDs.contains(serviceUUID) else { return }
        loggedCharacteristicServiceUUIDs.insert(serviceUUID)
        let serviceName = serviceDisplayName(for: service.uuid)
        let list = characteristics.map { "• \($0.uuid.uuidString)" }.joined(separator: "\n")
        logInfo(title: "Characteristics Discovered - \(serviceName)",
                source: .peripheral,
                details: "Service UUID: \(service.uuid.uuidString)\nCharacteristics:\n\(list)")
    }

    func logCharacteristicsDiscoveryFailed(reason: String) {
        logError(title: "Discover Characteristics Failed",
                 source: .peripheral,
                 details: reason)
    }

    func logEnableNotificationsRequest(for characteristic: CBCharacteristic) {
        logInfo(title: "Enable Notifications Request",
                source: .central,
                details: characteristicDetails(for: characteristic))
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

    func logReadPollingStarted(context: String) {
        logInfo(title: "Read Polling Started",
                source: .central,
                details: "Characteristic: 1BB1 (results)\n\(context)\nInterval: 1 second\nTimeout: 60 seconds")
    }

    func logReadPollingStopped(reason: String) {
        logInfo(title: "Read Polling Stopped",
                source: .central,
                details: reason)
    }

    func logReadRequest(for characteristic: CBCharacteristic, context: SILWifiCommissioningReadContext = .afterWrite) {
        let contextLine = context == .polling
            ? "Context: Polling for Wi-Fi join/disconnect result on 1BB1"
            : "Context: Single read after write command on 1BB1"
        logInfo(title: "Read Request",
                source: .central,
                details: "\(characteristicDetails(for: characteristic))\n\(contextLine)")
    }

    func logReadSkippedBecauseInFlight() {
        logInfo(title: "Read Request Skipped",
                source: .central,
                details: "Previous read on 1BB1 is still in flight; waiting for response before issuing another read")
    }

    func logReadResponse(data: Data, characteristic: CBCharacteristic, value: String? = nil) {
        let technicalDetails = characteristicDetails(for: characteristic, includeRole: false)
        let hex = hexValueString(for: data)
        var details = "\(technicalDetails)\n\(describe(data))"
        if let value = value {
            details += "\nValue: \(value)"
        }
        logInfo(title: "Read Response \(hex)",
                source: .peripheral,
                details: details)
    }

    func logReadResponseEmpty(for characteristic: CBCharacteristic) {
        logWarning(title: "Read Response empty",
                   source: .peripheral,
                   details: "\(characteristicDetails(for: characteristic, includeRole: false))\nPeripheral returned no data for 1BB1")
    }

    func logReadResponseIgnored(data: Data,
                                characteristic: CBCharacteristic,
                                reason: String) {
        let technicalDetails = characteristicDetails(for: characteristic, includeRole: false)
        let hex = hexValueString(for: data)
        logInfo(title: "Read Response \(hex)",
                source: .peripheral,
                details: "\(technicalDetails)\n\(describe(data))\nIgnored: \(reason)")
    }

    func logWriteRequest(for characteristic: CBCharacteristic, data: Data, command: WriteCommandType) {
        logInfo(title: "Write Request \(hexValueString(for: data))",
                source: .central,
                details: "\(characteristicDetails(for: characteristic))\n\(describe(data))\n\(commandDetails(for: command))")
    }

    func logWriteResponse(for characteristic: CBCharacteristic) {
        logInfo(title: "Write Response",
                source: .peripheral,
                details: characteristicDetails(for: characteristic))
    }

    func logPeripheralError(_ error: Error, context: String? = nil) {
        var details = error.localizedDescription
        if let context = context {
            details = "\(context)\n\(details)"
        }
        logError(title: "GATT Operation Failed",
                 source: .peripheral,
                 details: details)
    }

    // MARK: - Internal helpers (subclasses)

    func logInfo(title: String, source: SILDemoLogSource, details: String) {
        guard isSessionActive else { return }
        logger?.info(title, source: source, details: details)
    }

    func logWarning(title: String, source: SILDemoLogSource, details: String) {
        guard isSessionActive else { return }
        logger?.warning(title, source: source, details: details)
    }

    func logError(title: String, source: SILDemoLogSource, details: String) {
        guard isSessionActive else { return }
        logger?.error(title, source: source, details: details)
    }

    private func hexValueString(for data: Data?) -> String {
        guard let data = data, !data.isEmpty else { return "empty" }
        return "0x" + data.map { String(format: "%02x", $0) }.joined()
    }

    private func describe(_ data: Data?) -> String {
        guard let data = data, !data.isEmpty else { return "data: empty" }
        return "data: \(hexValueString(for: data))"
    }

    private func serviceDisplayName(for uuid: CBUUID) -> String {
        if uuid == SILWifiCommissioningPeripheralGATTDatabase.WifiCommissioningService.cbUUID {
            return "Wi-Fi Commissioning"
        }
        return uuid.uuidString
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

    private func characteristicRole(for uuid: CBUUID) -> String? {
        switch uuid {
        case SILWifiCommissioningPeripheralGATTDatabase.WifiCommissioningService.ReadCharacteristic.cbUUID:
            return "Role: Read results (firmware, join status, MAC/IP on 1BB1)"
        case SILWifiCommissioningPeripheralGATTDatabase.WifiCommissioningService.NotifyCharacteristic.cbUUID:
            return "Role: Notify events (scan APs, unexpected disconnect on 1CC1)"
        case SILWifiCommissioningPeripheralGATTDatabase.WifiCommissioningService.WriteCharacteristic.cbUUID:
            return "Role: Write commands (join, scan, password on 1AA1)"
        default:
            return nil
        }
    }

    private func characteristicDetails(for characteristic: CBCharacteristic, includeRole: Bool = true) -> String {
        var lines = [
            "Properties: \(characteristicPropertiesLabel(for: characteristic))",
            "UUID: \(characteristic.uuid.uuidString)"
        ]
        if includeRole, let role = characteristicRole(for: characteristic.uuid) {
            lines.append(role)
        }
        if let service = characteristic.service {
            lines.insert("Service: \(serviceDisplayName(for: service.uuid)) (\(service.uuid.uuidString))", at: 0)
        }
        return lines.joined(separator: "\n")
    }

    private func commandDetails(for command: WriteCommandType) -> String {
        switch command {
        case .readFirmware:
            return "Command: Read firmware"
        case .join(let name):
            return "Command: Join\nNetwork: \(name ?? "unknown")"
        case .scan:
            return "Command: Scan networks"
        case .disconnect:
            return "Command: Disconnect"
        case .security(let type):
            return "Command: Set security\nType: \(type?.name ?? "unknown")"
        case .password(let password):
            let length = password?.count ?? 0
            return "Command: Set password\nPassword length: \(length) chars"
        case .connectionStatus:
            return "Command: Connection status"
        case .unknown, .customId:
            return "Command: Unknown"
        }
    }
}
