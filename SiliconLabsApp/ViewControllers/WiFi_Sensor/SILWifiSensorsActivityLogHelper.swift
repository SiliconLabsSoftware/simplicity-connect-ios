//
//  SILWifiSensorsActivityLogHelper.swift
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//

import Foundation

final class SILWifiSensorsActivityLogHelper: SILWifiCommissioningActivityLogHelper {

    private var didLogSensorConnected = false

    override func startSession() {
        startSession(demoName: SILWifiSensorsDemoConfiguration.demoName,
                     demoLabel: SILWifiSensorsDemoConfiguration.demoLabel)
    }

    override func logDemoStopped(deviceName: String) {
        logInfo(title: "Demo Stopped",
                source: .central,
                details: "Session ended with Wi-Fi Sensors")
    }

    // MARK: - Session / connectivity

    func logSensorConnected(ipAddress: String) {
        guard isSessionActive, !didLogSensorConnected else { return }
        didLogSensorConnected = true
        logInfo(title: "Sensor Connected",
                source: .central,
                details: "Triggered by: App\nIP Address: \(ipAddress)")
    }

    func logGatewayIPMissing() {
        logError(title: "Gateway IP Missing",
                 source: .system,
                 details: "access_point_IPA is not set; commissioning may have failed")
    }

    func logLocalNetworkDenied() {
        logError(title: "Local Network Denied",
                 source: .system,
                 details: "Please enable local network access in Settings > Privacy & Security")
    }

    func logSessionDisconnected() {
        logWarning(title: "Disconnected", source: .system, details: "Device connection ended")
    }

    // MARK: - HTTP

    static func httpLabel(for endpoint: String) -> String {
        switch endpoint {
        case "all_sensors": return "All Sensors"
        case "temperature": return "Temperature"
        case "humidity": return "Humidity"
        case "light": return "Ambient Light"
        case "gyroscope": return "Orientation"
        case "accelerometer": return "Accelerometer"
        case "led": return "LED"
        default: return endpoint.capitalized
        }
    }

    func logHTTPGet(endpoint: String, url: String) {
        let label = Self.httpLabel(for: endpoint)
        logInfo(title: "HTTP GET - \(label)",
                source: .central,
                details: "Triggered by: App\nEndpoint: \(url)")
    }

    func logHTTPResponse(endpoint: String, url: String, value: String, status: Int = 200) {
        let label = Self.httpLabel(for: endpoint)
        logInfo(title: "HTTP Response - \(label)",
                source: .peripheral,
                details: "Endpoint: \(url)\nStatus: \(status)\nValue: \(value)")
    }

    func logHTTPPost(endpoint: String, url: String, body: String) {
        let label = Self.httpLabel(for: endpoint)
        logInfo(title: "HTTP POST - \(label)",
                source: .central,
                details: "Triggered by: App\nEndpoint: \(url)\nBody: \(body)")
    }

    func logHTTPFailed(endpoint: String, url: String, error: String) {
        let label = Self.httpLabel(for: endpoint)
        logError(title: "HTTP Failed - \(label)",
                 source: .system,
                 details: "Endpoint: \(url)\nError: \(error)")
    }

    func logAllSensorsLoaded(summary: String) {
        logInfo(title: "All Sensors Loaded",
                source: .peripheral,
                details: "Value: \(summary)")
    }

    func logNoSensorData() {
        logWarning(title: "No Sensor Data",
                   source: .system,
                   details: "Gateway returned empty sensor list")
    }

    // MARK: - Value formatting

    static func formatAllSensorsSummary(temperature: String, humidity: String, ambientLux: String) -> String {
        "Temperature: \(temperature) °C, Humidity: \(humidity) %, Ambient Light: \(ambientLux) lx"
    }

    static func formatTemperatureValue(_ value: String) -> String {
        "\(value) °C"
    }

    static func formatHumidityValue(_ value: String) -> String {
        "\(value) %"
    }

    static func formatAmbientValue(_ value: String) -> String {
        "\(value) lx"
    }

    static func formatAxisValue(x: String, y: String, z: String) -> String {
        "X=\(x), Y=\(y), Z=\(z)"
    }

    static func formatLEDValue(from dictionary: [String: Any]) -> String {
        let red = "\(dictionary["red"] ?? "")"
        let green = "\(dictionary["green"] ?? "")"
        let blue = "\(dictionary["blue"] ?? "")"
        return "red=\(red), green=\(green), blue=\(blue)"
    }

    static func formatLEDBody(from jsonPayload: String) -> String {
        guard let data = jsonPayload.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data),
              let object = json as? [String: Any] else {
            return jsonPayload.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return formatLEDValue(from: object)
    }
}
