//
//  SILGATTReliabilityActivityLogHelper.swift
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//
//  Activity Log integration for GATT Reliability — mirrors the Throughput /
//  Health Thermometer helper pattern on top of SILDemoActivityLogService (Realm).
//

import Foundation

final class SILGATTReliabilityActivityLogHelper: NSObject {

    private var logger: SILDemoLogger?
    private(set) var isSessionActive = false

    func startSession() {
        if isSessionActive {
            endSession(reason: "session_restart")
        }
        logger = SILDemoActivityLogService.shared.startSession(
            demoName: SILGATTReliabilityDemoConfiguration.demoName,
            demoLabel: SILGATTReliabilityDemoConfiguration.demoLabel
        )
        isSessionActive = true
        logInfo(
            title: "Session Started",
            source: .central,
            details: "Triggered by: App\nModule: GATT Reliability Test"
        )
    }

    func endSession(reason: String) {
        guard isSessionActive else { return }
        logInfo(
            title: "Session Ended",
            source: .central,
            details: "Reason: \(reason)"
        )
        isSessionActive = false
        logger = nil
        SILDemoActivityLogService.shared.endCurrentSession(reason: reason)
    }

    // MARK: - High-level lifecycle

    func logDeviceSelection(deviceNames: [String]) {
        logInfo(
            title: "Devices Selected",
            source: .central,
            details: "Count: \(deviceNames.count)\nDevices: \(deviceNames.joined(separator: ", "))"
        )
    }

    func logDiscoveryStarted(deviceCount: Int) {
        logInfo(
            title: "GATT Discovery Started",
            source: .central,
            details: "Discovering services on \(deviceCount) device(s)"
        )
    }

    func logDiscoveryFinished(serviceCount: Int) {
        logInfo(
            title: "GATT Discovery Finished",
            source: .peripheral,
            details: "Available custom services: \(serviceCount)"
        )
    }

    func logDiscoveryFailed(reason: String) {
        logError(
            title: "GATT Discovery Failed",
            source: .peripheral,
            details: reason
        )
    }

    func logConfigurationReady(summary: String) {
        logInfo(
            title: "Configuration Ready",
            source: .central,
            details: summary
        )
    }

    func logTestStarted(summary: String) {
        logInfo(
            title: "Test Started",
            source: .central,
            details: summary
        )
    }

    func logTestFinished(message: String, passed: Int, failed: Int, durationMs: Double) {
        logInfo(
            title: "Test Finished",
            source: .central,
            details: """
            Status: \(message)
            Passed: \(passed)
            Failed: \(failed)
            Duration: \(Int(durationMs)) ms
            """
        )
    }

    func logTestStopped() {
        logWarning(
            title: "Test Stopped",
            source: .central,
            details: "User requested stop"
        )
    }

    func logBluetoothDisabled() {
        logError(
            title: "Bluetooth Disabled",
            source: .system,
            details: "Bluetooth was turned off on the host"
        )
    }

    func logRoundSummary(
        deviceName: String,
        mainLoop: Int,
        passed: Bool,
        details: String
    ) {
        let title = passed ? "Main Loop Passed" : "Main Loop Failed"
        if passed {
            logInfo(
                title: title,
                source: .central,
                details: "Device: \(deviceName)\nMain loop: \(mainLoop)\n\(details)"
            )
        } else {
            logError(
                title: title,
                source: .central,
                details: "Device: \(deviceName)\nMain loop: \(mainLoop)\n\(details)"
            )
        }
    }

    /// Mirrors every in-memory Reliability `addLog` entry into the shared Activity Log.
    func logReliabilityEvent(_ message: String, level: GATTReliabilityLogLevel) {
        guard isSessionActive else { return }
        let title = shortTitle(from: message)
        switch level {
        case .info, .success:
            logInfo(title: title, source: .central, details: message)
        case .warning:
            logWarning(title: title, source: .system, details: message)
        case .error:
            logError(title: title, source: .peripheral, details: message)
        }
    }

    // MARK: - Private

    private func shortTitle(from message: String) -> String {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count <= 48 {
            return trimmed
        }
        let index = trimmed.index(trimmed.startIndex, offsetBy: 45)
        return String(trimmed[..<index]) + "…"
    }

    private func logInfo(title: String, source: SILDemoLogSource, details: String?) {
        guard isSessionActive else { return }
        logger?.info(title, source: source, details: details)
    }

    private func logWarning(title: String, source: SILDemoLogSource, details: String?) {
        guard isSessionActive else { return }
        logger?.warning(title, source: source, details: details)
    }

    private func logError(title: String, source: SILDemoLogSource, details: String?) {
        guard isSessionActive else { return }
        logger?.error(title, source: source, details: details)
    }
}
