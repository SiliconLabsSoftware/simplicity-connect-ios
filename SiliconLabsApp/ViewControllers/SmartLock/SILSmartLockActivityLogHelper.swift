//
//  SILSmartLockActivityLogHelper.swift
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//

import AWSIoT
import Foundation

final class SILSmartLockActivityLogHelper: SILWifiCommissioningActivityLogHelper {

    override func startSession() {
        startSession(demoName: SILSmartLockDemoConfiguration.demoName,
                     demoLabel: SILSmartLockDemoConfiguration.demoLabel)
    }

    override func logDemoStopped(deviceName: String) {
        logInfo(title: "Demo Stopped",
                source: .central,
                details: "Session ended with Smart Lock")
    }

    // MARK: - Session

    func logSessionDisconnected() {
        logWarning(title: "Disconnected", source: .system, details: "Device connection ended")
    }

    func logSmartLockDemoReady() {
        logInfo(title: "Smart Lock Demo Ready",
                source: .central,
                details: "Triggered by: App\nWi-Fi commissioning completed")
    }

    func logModeSwitched(mode: String) {
        logInfo(title: "Mode Switched",
                source: .central,
                details: "Triggered by: App\nMode: \(mode)")
    }

    // MARK: - BLE GATT

    func logBLEServiceDiscoveryStarted() {
        logInfo(title: "BLE Service Discovery Started",
                source: .central,
                details: "Triggered by: App\nSmart Lock service discovery")
    }

    func logBLEServiceDiscoverySucceeded() {
        logInfo(title: "BLE Service Discovery Succeeded",
                source: .peripheral,
                details: "Smart Lock service discovered")
    }

    func logBLEServiceDiscoveryFailed(reason: String) {
        logError(title: "BLE Service Discovery Failed",
                 source: .system,
                 details: reason)
    }

    func logBLECharacteristicDiscovered(name: String, uuid: String) {
        logInfo(title: "BLE Characteristic Discovered",
                source: .peripheral,
                details: "Name: \(name)\nUUID: \(uuid)")
    }

    func logBLENotificationEnabled(characteristicUUID: String) {
        logInfo(title: "BLE Notification Enabled",
                source: .central,
                details: "Characteristic UUID: \(characteristicUUID)")
    }

    func logBLEWrite(command: String, characteristicUUID: String) {
        logInfo(title: "BLE Write",
                source: .central,
                details: """
                Triggered by: App
                Transport: BLE
                Command: \(command)
                Characteristic UUID: \(characteristicUUID)
                """)
    }

    func logBLEWriteFailed(reason: String) {
        logError(title: "BLE Write Failed",
                 source: .system,
                 details: reason)
    }

    private var didLogBLESetupInitiated = false

    func logBLEStateReceived(state: String, dataValue: String) {
        logInfo(title: "Lock State Received",
                source: .peripheral,
                details: """
                Triggered by: Board
                Transport: BLE
                State: \(state)
                data: \(dataValue)
                """)
    }

    enum CommandTransport: String {
        case ble = "BLE"
        case aws = "Wi-Fi (AWS)"
    }

    func logLockCommandSent(transport: CommandTransport, topic: String? = nil, characteristicUUID: String? = nil) {
        var details = """
        Triggered by: App
        Transport: \(transport.rawValue)
        Command: \(SmartLockConstants.lockCommand)
        """
        if let topic, !topic.isEmpty {
            details += "\nTopic: \(topic)"
        }
        if let characteristicUUID, !characteristicUUID.isEmpty {
            details += "\nCharacteristic UUID: \(characteristicUUID)"
        }
        logInfo(title: "Lock Command Sent",
                source: .central,
                details: details)
    }

    func logUnlockCommandSent(transport: CommandTransport, topic: String? = nil, characteristicUUID: String? = nil) {
        var details = """
        Triggered by: App
        Transport: \(transport.rawValue)
        Command: \(SmartLockConstants.unlockCommand)
        """
        if let topic, !topic.isEmpty {
            details += "\nTopic: \(topic)"
        }
        if let characteristicUUID, !characteristicUUID.isEmpty {
            details += "\nCharacteristic UUID: \(characteristicUUID)"
        }
        logInfo(title: "Unlock Command Sent",
                source: .central,
                details: details)
    }

    func logBLELockRequested() {
        logLockCommandSent(transport: .ble)
    }

    func logBLEUnlockRequested() {
        logUnlockCommandSent(transport: .ble)
    }

    func logBLEQueryRequested() {
        logInfo(title: "BLE Query Requested",
                source: .central,
                details: "Triggered by: App")
    }

    func logBLESetupFailed(reason: String) {
        logError(title: "BLE Setup Failed",
                 source: .system,
                 details: reason)
    }

    func logBLESetupInitiated() {
        guard !didLogBLESetupInitiated else { return }
        didLogBLESetupInitiated = true
        logInfo(title: "BLE Setup Initiated",
                source: .central,
                details: "Triggered by: App")
    }

    static func lockStateLabel(from value: Data) -> String {
        guard value.count >= 3 else { return "Unknown" }
        let prefix = value[0]
        let flag = value[1]
        let lockByte = value[2]
        guard (prefix == 9 || prefix == 11), flag == 1 else { return "Unknown" }
        switch lockByte {
        case 1: return "Locked"
        case 0: return "Unlocked"
        default: return "Unknown"
        }
    }

    static func formatStateData(_ value: Data) -> String {
        value.map { String($0) }.joined(separator: ",")
    }

    // MARK: - AWS connection configuration

    struct ConnectionConfiguration {
        let certificateFileName: String
        let endpoint: String
        let subscribeTopic: String
        let publishTopic: String
        let passwordProvided: Bool
    }

    private var lastConnectionConfiguration: ConnectionConfiguration?

    func rememberConnectionConfiguration(_ configuration: ConnectionConfiguration) {
        lastConnectionConfiguration = configuration
    }

    func logConnectRequested(configuration: ConnectionConfiguration) {
        lastConnectionConfiguration = configuration
        logInfo(title: "AWS Connect Requested",
                source: .central,
                details: """
                Triggered by: App
                \(formattedConfiguration(configuration))
                """)
    }

    func logAWSConnectionSucceeded() {
        logInfo(title: "AWS Connected",
                source: .peripheral,
                details: """
                Successfully connected to AWS Smart Lock
                \(formattedConfiguration())
                """)
    }

    func logAWSConnectionFailed(reason: String, status: AWSIoTMQTTStatus? = nil) {
        var details = "Reason: \(reason)"
        if let status {
            details += "\nMQTT Status: \(mqttStatusLabel(status))"
        }
        details += "\n\(formattedConfiguration())"
        logError(title: "AWS Connection Failed",
                 source: .system,
                 details: details)
    }

    private func formattedConfiguration(_ configuration: ConnectionConfiguration? = nil) -> String {
        guard let config = configuration ?? lastConnectionConfiguration else {
            return "Configuration: Not recorded"
        }
        return """
        Certificate File: \(config.certificateFileName)
        Endpoint: \(config.endpoint)
        Subscribe Topic: \(config.subscribeTopic)
        Publish Topic: \(config.publishTopic)
        Certificate Password: \(config.passwordProvided ? "Provided" : "Not provided")
        """
    }

    private func mqttStatusLabel(_ status: AWSIoTMQTTStatus) -> String {
        switch status {
        case .connecting: return "Connecting"
        case .connected: return "Connected"
        case .disconnected: return "Disconnected"
        case .connectionRefused: return "Connection Refused"
        case .connectionError: return "Connection Error"
        case .protocolError: return "Protocol Error"
        default: return "Status \(status.rawValue)"
        }
    }

    // MARK: - AWS configuration / UI

    func logCertificateSelected(fileName: String) {
        logInfo(title: "Certificate Selected",
                source: .central,
                details: "Triggered by: App\nFile Name: \(fileName)")
    }

    func logCertificateSelectionCancelled() {
        logInfo(title: "Certificate Selection Cancelled",
                source: .central,
                details: "Triggered by: App")
    }

    func logConfigurationInvalid(reason: String) {
        logAWSConnectionFailed(reason: reason)
    }

    func logEndpointValidationFailed(endpoint: String) {
        logAWSConnectionFailed(reason: "Please enter a valid AWS IoT endpoint\nEntered Endpoint: \(endpoint)")
    }

    func logAWSConfigOpened() {
        logInfo(title: "AWS Configuration Opened",
                source: .central,
                details: "Triggered by: App")
    }

    func logAWSReconfigureRequested() {
        logInfo(title: "AWS Reconfigure Requested",
                source: .central,
                details: "Triggered by: App")
    }

    func logAWSConfigCancelled() {
        logInfo(title: "AWS Configuration Cancelled",
                source: .central,
                details: "Triggered by: App")
    }

    func logNetworkOffline() {
        logWarning(title: "Network Offline",
                   source: .system,
                   details: "Internet connection is not available")
    }

    func logNetworkOnline() {
        logInfo(title: "Network Online",
                source: .system,
                details: "Internet connection is available")
    }

    func logNetworkSlow() {
        logWarning(title: "Network Slow",
                   source: .system,
                   details: SmartLockConstants.internetSlowText)
    }

    // MARK: - Certificate / MQTT lifecycle

    func logCertificateImportStarted(fileName: String) {
        logInfo(title: "Certificate Import Started",
                source: .central,
                details: """
                Triggered by: App
                Certificate File: \(fileName)
                """)
    }

    func logCertificateImported(fileName: String) {
        logInfo(title: "Certificate Imported",
                source: .central,
                details: """
                Triggered by: App
                Certificate File: \(fileName)
                """)
    }

    func logCertificateReused(fileName: String) {
        logInfo(title: "Certificate Reused",
                source: .central,
                details: """
                Triggered by: App
                Certificate File: \(fileName)
                """)
    }

    func logCertificateCreated() {
        logInfo(title: "Certificate Created",
                source: .peripheral,
                details: "AWS IoT certificate created and policy attached")
    }

    func logCertificateFailed(error: String) {
        logAWSConnectionFailed(reason: "Certificate error: \(error)")
    }

    func logMQTTStatus(_ status: AWSIoTMQTTStatus, message: String) {
        switch status {
        case .connecting:
            logInfo(title: "MQTT Connecting",
                    source: .central,
                    details: """
                    Triggered by: App
                    \(formattedConfiguration())
                    """)
        case .connected:
            logAWSConnectionSucceeded()
        case .disconnected:
            logAWSConnectionFailed(reason: message, status: status)
        case .connectionRefused:
            logAWSConnectionFailed(reason: message, status: status)
        case .connectionError:
            logAWSConnectionFailed(reason: message, status: status)
        case .protocolError:
            logAWSConnectionFailed(reason: message, status: status)
        default:
            logAWSConnectionFailed(reason: message, status: status)
        }
    }

    func logMQTTDisconnectRequested() {
        logInfo(title: "MQTT Disconnect Requested",
                source: .central,
                details: "Triggered by: App")
    }

    // MARK: - Subscribe / publish

    func logSubscribeStarted(topic: String) {
        logInfo(title: "MQTT Subscribe",
                source: .central,
                details: "Triggered by: App\nTopic: \(topic)")
    }

    func logUnsubscribe(topic: String) {
        logInfo(title: "MQTT Unsubscribe",
                source: .central,
                details: "Triggered by: App\nTopic: \(topic)")
    }

    func logMessageReceived(topic: String, payload: String) {
        logInfo(title: "MQTT Message Received",
                source: .peripheral,
                details: "Topic: \(topic)\nPayload: \(payload)")
    }

    func logMQTTPublish(command: String, topic: String) {
        logInfo(title: "MQTT Publish - Smart Lock",
                source: .central,
                details: """
                Triggered by: App
                Transport: Wi-Fi (AWS)
                Topic: \(topic)
                Command: \(command)
                """)
    }

    func logAWSLockCommandSent(topic: String) {
        logLockCommandSent(transport: .aws, topic: topic)
    }

    func logAWSUnlockCommandSent(topic: String) {
        logUnlockCommandSent(transport: .aws, topic: topic)
    }

    func logMQTTPublishFailed(error: String) {
        logError(title: "MQTT Publish Failed",
                 source: .system,
                 details: error)
    }

    func logLockStateFromMQTT(message: String) {
        logInfo(title: "Lock State Received",
                source: .peripheral,
                details: """
                Transport: Wi-Fi (AWS)
                Triggered by: MQTT
                Message: \(message)
                """)
    }

    func logLockStateFromButton(message: String) {
        logInfo(title: "Lock State Received",
                source: .peripheral,
                details: """
                Transport: Wi-Fi (AWS)
                Triggered by: Board Button
                Message: \(message)
                """)
    }
}
