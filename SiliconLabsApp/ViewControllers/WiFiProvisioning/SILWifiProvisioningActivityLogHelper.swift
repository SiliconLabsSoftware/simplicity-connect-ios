//
//  SILWifiProvisioningActivityLogHelper.swift
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//

import Foundation

final class SILWifiProvisioningActivityLogHelper: NSObject {

    private var logger: SILDemoLogger?
    private(set) var isSessionActive = false
    private var didLogSessionStart = false
    private var didLogDeviceConnected = false

    func startSession() {
        logger = SILDemoActivityLogService.shared.startSession(
            demoName: SILWifiProvisioningDemoConfiguration.demoName,
            demoLabel: SILWifiProvisioningDemoConfiguration.demoLabel
        )
        isSessionActive = true
        didLogSessionStart = false
        didLogDeviceConnected = false
    }

    func endSession(reason: String) {
        guard isSessionActive else { return }
        isSessionActive = false
        logger = nil
        SILDemoActivityLogService.shared.endCurrentSession(reason: reason)
    }

    // MARK: - Session lifecycle

    func logDemoStarted() {
        guard isSessionActive, !didLogSessionStart else { return }
        didLogSessionStart = true
        logInfo(title: "Demo Started", source: .central, details: "Triggered by: App")
    }

    func logDemoStopped() {
        logInfo(title: "Demo Stopped",
                source: .central,
                details: "Session ended with Wi-Fi Provisioning")
    }

    func logSessionDisconnected() {
        logWarning(title: "Disconnected", source: .system, details: "Device connection ended")
    }

    func logDeviceConnected(ipAddress: String) {
        guard isSessionActive, !didLogDeviceConnected else { return }
        didLogDeviceConnected = true
        logInfo(title: "Device Connected",
                source: .central,
                details: "Triggered by: App\nIP Address: \(ipAddress)")
    }

    // MARK: - HTTP

    static func httpLabel(for endpoint: String) -> String {
        switch endpoint {
        case "status_led": return "Status LED"
        case "scan": return "Scan"
        case "connect": return "Connect"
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

    // MARK: - Semantic events

    func logNetworksLoaded(count: Int) {
        logInfo(title: "Networks Loaded",
                source: .peripheral,
                details: "Value: \(Self.formatScanSummary(count: count))")
    }

    func logNoNetworksFound() {
        logWarning(title: "No Networks Found",
                   source: .system,
                   details: "Scan returned no access points")
    }

    func logNetworkSelected(ssid: String, securityType: String, bssid: String, rssi: String) {
        logInfo(title: "Network Selected",
                source: .central,
                details: """
                Triggered by: App
                SSID: \(ssid)
                Security: \(securityType)
                BSSID: \(bssid)
                RSSI: \(rssi)
                """)
    }

    func logProvisioningCancelled() {
        logInfo(title: "Provisioning Cancelled",
                source: .central,
                details: "Triggered by: App")
    }

    func logInvalidPassword() {
        logWarning(title: "Invalid Password",
                   source: .central,
                   details: "Triggered by: App\nPlease enter the Wi-Fi password correctly")
    }

    func logProvisioningComplete() {
        logInfo(title: "Provisioning Complete",
                source: .central,
                details: "Triggered by: App\nProvisioning data sent successfully")
    }

    // MARK: - Value formatting

    static func formatScanSummary(count: Int) -> String {
        "\(count) network\(count == 1 ? "" : "s") found"
    }

    static func formatConnectBody(ssid: String, securityType: String) -> String {
        "ssid=\(ssid), security_type=\(securityType), passphrase=****"
    }

    static func formatStatusLEDBody(from jsonPayload: String) -> String {
        guard let data = jsonPayload.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data),
              let object = json as? [String: Any],
              let status = object["status_led"] else {
            return jsonPayload.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return "status_led=\(status)"
    }

    // MARK: - Private helpers

    private func logInfo(title: String, source: SILDemoLogSource, details: String) {
        guard isSessionActive else { return }
        logger?.info(title, source: source, details: details)
    }

    private func logWarning(title: String, source: SILDemoLogSource, details: String) {
        guard isSessionActive else { return }
        logger?.warning(title, source: source, details: details)
    }

    private func logError(title: String, source: SILDemoLogSource, details: String) {
        guard isSessionActive else { return }
        logger?.error(title, source: source, details: details)
    }
}
