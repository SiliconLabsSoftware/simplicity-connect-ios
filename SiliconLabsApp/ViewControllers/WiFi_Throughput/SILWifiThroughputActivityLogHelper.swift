//
//  SILWifiThroughputActivityLogHelper.swift
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//

import Foundation
import UIKit

final class SILWifiThroughputActivityLogHelper: NSObject {

    private var logger: SILDemoLogger?
    private var isSessionActive = false
    private var didLogSessionStart = false
    private var activeSubDemo: SILWifiThroughputDemoConfiguration.SubDemo?
    private var didLogTestStartedForSubDemo = false

    func startSession() {
        logger = SILDemoActivityLogService.shared.startSession(
            demoName: SILWifiThroughputDemoConfiguration.demoName,
            demoLabel: SILWifiThroughputDemoConfiguration.demoLabel
        )
        isSessionActive = true
        didLogSessionStart = false
        activeSubDemo = nil
        didLogTestStartedForSubDemo = false
    }

    func endSession(reason: String) {
        guard isSessionActive else { return }
        isSessionActive = false
        logger = nil
        SILDemoActivityLogService.shared.endCurrentSession(reason: reason)
    }

    func resetTestTracking() {
        didLogTestStartedForSubDemo = false
    }

    // MARK: - Session lifecycle

    func logDemoStarted() {
        guard isSessionActive else { return }
        guard !didLogSessionStart else { return }
        didLogSessionStart = true
        logInfo(title: "Demo Started", source: .central, details: "Triggered by: App")
    }

    func logDemoStopped() {
        logInfo(title: "Demo Stopped",
                source: .central,
                details: "Session ended with Wi-Fi Throughput")
    }

    func updateSubDemoLabel(_ subDemo: SILWifiThroughputDemoConfiguration.SubDemo) {
        activeSubDemo = subDemo
        didLogTestStartedForSubDemo = false
        SILDemoActivityLogService.shared.updateCurrentSessionDemoLabel(
            SILWifiThroughputDemoConfiguration.sessionLabel(subDemo: subDemo)
        )
    }

    // MARK: - Sub-demo selection & server config

    func logSubDemoSelected(_ subDemo: SILWifiThroughputDemoConfiguration.SubDemo) {
        activeSubDemo = subDemo
        logInfo(title: "Sub-demo Selected",
                source: .central,
                details: "Sub-demo: \(subDemo.rawValue)")
    }

    func logServerConfigSubmitted(subDemo: SILWifiThroughputDemoConfiguration.SubDemo,
                                  ip: String,
                                  port: String,
                                  role: SILWifiThroughputDemoConfiguration.ServerRole) {
        updateSubDemoLabel(subDemo)
        logInfo(title: "Server Config Submitted",
                source: .central,
                details: """
                Sub-demo: \(subDemo.rawValue)
                Role: \(role.rawValue)
                IP Address: \(ip)
                Server Port: \(port)
                """)
    }

    func logServerConfigValidationFailed(reason: String) {
        logError(title: "Server Config Validation Failed",
                 source: .system,
                 details: reason)
    }

    func logServerConfigCancelled(subDemo: SILWifiThroughputDemoConfiguration.SubDemo) {
        logInfo(title: "Server Config Cancelled",
                source: .central,
                details: "Sub-demo: \(subDemo.rawValue)")
    }

    // MARK: - Connection & test lifecycle

    func logConnectionStarted(subDemo: SILWifiThroughputDemoConfiguration.SubDemo,
                              transport: String,
                              ip: String,
                              port: String,
                              direction: String) {
        logInfo(title: "Connection Started",
                source: .central,
                details: """
                Sub-demo: \(subDemo.rawValue)
                Transport: \(transport)
                Direction: \(direction)
                IP Address: \(ip)
                Server Port: \(port)
                """)
    }

    func logConnectionEstablished(subDemo: SILWifiThroughputDemoConfiguration.SubDemo,
                                  transport: String,
                                  ip: String? = nil,
                                  port: String? = nil) {
        var details = """
        Sub-demo: \(subDemo.rawValue)
        Transport: \(transport)
        """
        if let ip, !ip.isEmpty {
            details += "\nIP Address: \(ip)"
        }
        if let port, !port.isEmpty {
            details += "\nServer Port: \(port)"
        }
        logInfo(title: "Connection Established", source: .peripheral, details: details)
    }

    func logConnectionFailed(error: String, retryOffered: Bool) {
        logError(title: "Connection Failed",
                 source: .system,
                 details: """
                 Reason: \(error)
                 Retry offered: \(retryOffered ? "Yes" : "No")
                 """)
    }

    func logClientConnected(host: String, port: UInt16) {
        logInfo(title: "Client Connected",
                source: .peripheral,
                details: """
                Client IP: \(host)
                Client Port: \(port)
                """)
    }

    func logTestStarted(subDemo: SILWifiThroughputDemoConfiguration.SubDemo,
                        ip: String,
                        port: String) {
        guard !didLogTestStartedForSubDemo else { return }
        didLogTestStartedForSubDemo = true
        logInfo(title: "Test Started",
                source: .central,
                details: """
                Sub-demo: \(subDemo.rawValue)
                IP Address: \(ip)
                Server Port: \(port)
                """)
    }

    func logTestCompleted(subDemo: SILWifiThroughputDemoConfiguration.SubDemo,
                          totalBytes: Int,
                          durationSec: Int,
                          avgMbps: Float) {
        logInfo(title: "Test Completed",
                source: .peripheral,
                details: """
                Sub-demo: \(subDemo.rawValue)
                Total Data: \(formatByteCount(totalBytes))
                Duration: \(durationSec) sec
                Average Throughput: \(formatMbps(avgMbps)) Mbps
                """)
    }

    func logTestStopped(subDemo: SILWifiThroughputDemoConfiguration.SubDemo, reason: String) {
        logInfo(title: "Test Stopped",
                source: .central,
                details: """
                Sub-demo: \(subDemo.rawValue)
                Reason: \(reason)
                """)
        resetTestTracking()
    }

    func logRetrySelected() {
        logInfo(title: "Retry Selected", source: .central, details: "Triggered by: App")
    }

    func logRetryCancelled() {
        logInfo(title: "Retry Cancelled", source: .central, details: "Triggered by: App")
    }

    func logTestAutoStopped(subDemo: SILWifiThroughputDemoConfiguration.SubDemo, reason: String) {
        logWarning(title: "Test Auto-Stopped",
                   source: .system,
                   details: """
                   Sub-demo: \(subDemo.rawValue)
                   Reason: \(reason)
                   """)
    }

    // MARK: - Live throughput

    /// Logs each interval as a discrete entry, matching BLE Throughput `Data Transfer` rows.
    func logLiveThroughput(subDemo: SILWifiThroughputDemoConfiguration.SubDemo,
                           intervalSec: Int,
                           intervalBytes: Int,
                           bandwidthMbps: Float,
                           totalBytes: Int,
                           progressPercent: Int? = nil) {
        guard isSessionActive else { return }

        let intervalLabel = intervalSec > 0 ? "\(intervalSec - 1) - \(intervalSec) Sec" : "0 - 1 Sec"
        let clampedPercent = progressPercent.map { min(100, max(0, $0)) }
        let title = clampedPercent.map { "Data Transfer \($0)%" } ?? "Data Transfer"
        var details = """
        Sub-demo: \(subDemo.rawValue)
        Interval: \(intervalLabel)
        Transfer: \(formatByteCount(intervalBytes))
        Bandwidth: \(formatMbps(bandwidthMbps)) Mbits/sec
        Total Data: \(formatByteCount(totalBytes))
        Throughput: \(formatMbps(bandwidthMbps)) Mbps
        """
        if let clampedPercent {
            details += "\nProgress: \(clampedPercent)%"
        }
        logInfo(title: title,
                source: .peripheral,
                details: details)
    }

    // MARK: - TLS

    func logTLSServerStarted(ip: String, port: String, mode: String) {
        logInfo(title: "TLS Server Started",
                source: .central,
                details: """
                Mode: \(mode)
                IP Address: \(ip)
                Server Port: \(port)
                """)
    }

    // MARK: - Private

    private func logInfo(title: String, source: SILDemoLogSource, details: String, aggregateKey: String? = nil) {
        guard isSessionActive else { return }
        logger?.info(title, source: source, details: details, aggregateKey: aggregateKey)
    }

    private func logWarning(title: String, source: SILDemoLogSource, details: String) {
        guard isSessionActive else { return }
        logger?.warning(title, source: source, details: details)
    }

    private func logError(title: String, source: SILDemoLogSource, details: String) {
        guard isSessionActive else { return }
        logger?.error(title, source: source, details: details)
    }

    private func formatByteCount(_ bytes: Int) -> String {
        ByteCountFormatter().string(fromByteCount: Int64(bytes))
    }

    private func formatMbps(_ value: Float) -> String {
        String(format: "%.2f", value)
    }
}

enum SILWifiThroughputActivityLogUI {
    static func configureBarButton(on viewController: UIViewController, action: Selector) {
        let image = UIImage(named: "logsIcon")?.withRenderingMode(.alwaysTemplate)
        let barButton = UIBarButtonItem(image: image,
                                        style: .plain,
                                        target: viewController,
                                        action: action)
        barButton.tintColor = .white
        SILNavBarChrome.hideSharedBackground(on: barButton)
        viewController.navigationItem.rightBarButtonItem = barButton
        viewController.navigationController?.navigationBar.tintColor = .white
    }

    static func openActivityLog(from viewController: UIViewController) {
        let logViewController = SILDemoActivityLogViewController(source: .currentSession)
        viewController.navigationController?.pushViewController(logViewController, animated: true)
    }
}
