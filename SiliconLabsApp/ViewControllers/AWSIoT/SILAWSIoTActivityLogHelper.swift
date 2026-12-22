//
//  SILAWSIoTActivityLogHelper.swift
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//

import AWSIoT
import Foundation

final class SILAWSIoTActivityLogHelper: SILWifiCommissioningActivityLogHelper {

    override func startSession() {
        startSession(demoName: SILAWSIoTDemoConfiguration.demoName,
                     demoLabel: SILAWSIoTDemoConfiguration.demoLabel)
    }

    override func logDemoStopped(deviceName: String) {
        logInfo(title: "Demo Stopped",
                source: .central,
                details: "Session ended with AWS IoT")
    }

    func logSessionDisconnected() {
        logWarning(title: "Disconnected", source: .system, details: "Device connection ended")
    }

    func logCloudDashboardReady() {
        logInfo(title: "AWS Dashboard Ready",
                source: .central,
                details: "Triggered by: App\nWi-Fi commissioning completed")
    }

    // MARK: - Connection configuration

    struct ConnectionConfiguration {
        let certificateFileName: String
        let endpoint: String
        let subscribeTopic: String
        let publishTopic: String
        let passwordProvided: Bool
    }

    private var lastConnectionConfiguration: ConnectionConfiguration?

    func logConnectRequested(configuration: ConnectionConfiguration) {
        lastConnectionConfiguration = configuration
        logInfo(title: "AWS Connect Requested",
                source: .central,
                details: """
                Triggered by: App
                \(formattedConfiguration(configuration))
                """)
    }

    func rememberConnectionConfiguration(_ configuration: ConnectionConfiguration) {
        lastConnectionConfiguration = configuration
    }

    func logAWSConnectionSucceeded() {
        logInfo(title: "AWS Connected",
                source: .peripheral,
                details: """
                Successfully connected to AWS IoT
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

    // MARK: - Configuration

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

    func logTopicsConfigured(subscribeTopic: String, publishTopic: String) {
        logInfo(title: "Topics Configured",
                source: .central,
                details: """
                Triggered by: App
                Subscribe Topic: \(subscribeTopic)
                Publish Topic: \(publishTopic)
                """)
    }

    func logConnectRequested() {
        logInfo(title: "MQTT Connect Requested",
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

    func logMessageReceived(topic: String, payloadSize: Int) {
        logInfo(title: "MQTT Message Received",
                source: .peripheral,
                details: "Topic: \(topic)\nPayload Size: \(payloadSize) bytes")
    }

    func logMessageDecodeFailed(error: String) {
        logError(title: "MQTT Message Decode Failed",
                 source: .system,
                 details: error)
    }

    func logSensorDataLoaded(summary: String) {
        logInfo(title: "Sensor Data Loaded",
                source: .peripheral,
                details: "Value: \(summary)")
    }

    func logMQTTPublish(topic: String, body: String) {
        logInfo(title: "MQTT Publish - LED",
                source: .central,
                details: "Triggered by: App\nTopic: \(topic)\nBody: \(body)")
    }

    func logMQTTPublishFailed(error: String) {
        logError(title: "MQTT Publish Failed",
                 source: .system,
                 details: error)
    }

    // MARK: - UI

    func logLEDControlOpened() {
        logInfo(title: "LED Control Opened",
                source: .central,
                details: "Triggered by: App")
    }

    func logLEDControlClosed() {
        logInfo(title: "LED Control Closed",
                source: .central,
                details: "Triggered by: App")
    }

    func logMotionOpened() {
        logInfo(title: "Motion Opened",
                source: .central,
                details: "Triggered by: App")
    }

    func logMotionClosed() {
        logInfo(title: "Motion Closed",
                source: .central,
                details: "Triggered by: App")
    }

    // MARK: - Formatting

    static func formatLEDValue(red: String, green: String, blue: String) -> String {
        "red=\(red), green=\(green), blue=\(blue)"
    }

    static func formatSensorSummary(from model: AWSIoTSubscribeModel) -> String {
        let temperature = stringValue(from: model.temperature)
        let humidity = stringValue(from: model.humidity)
        let ambient = stringValue(from: model.ambientLight)
        let white = stringValue(from: model.whiteLight)
        let accelX = stringValue(from: model.accelerometer.x)
        let accelY = stringValue(from: model.accelerometer.y)
        let accelZ = stringValue(from: model.accelerometer.z)
        let gyroX = stringValue(from: model.gyro.x)
        let gyroY = stringValue(from: model.gyro.y)
        let gyroZ = stringValue(from: model.gyro.z)
        return """
        Temperature: \(temperature) °C, Humidity: \(humidity) %, Ambient Light: \(ambient) lx, White Light: \(white) lx, Accelerometer: X=\(accelX), Y=\(accelY), Z=\(accelZ), Orientation: X=\(gyroX), Y=\(gyroY), Z=\(gyroZ)
        """
    }

    private static func stringValue(from value: ValueTypeForSensorData) -> String {
        switch value {
        case .intValue(let intV): return "\(intV)"
        case .doubleValue(let doubleV): return "\(doubleV)"
        case .stringValue(let stringV): return stringV
        }
    }
}
