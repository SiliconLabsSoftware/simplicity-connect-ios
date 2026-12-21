//
//  SILEnergyHarvestingActivityLogHelper.swift
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//

import Foundation

final class SILEnergyHarvestingActivityLogHelper: NSObject {

    private var logger: SILDemoLogger?
    private var isSessionActive = false
    private var didLogSessionStart = false
    private var didLogScanStarted = false
    private var didLogScanStopped = false
    private var foundDeviceIds = Set<String>()

    func startSession() {
        logger = SILDemoActivityLogService.shared.startSession(
            demoName: SILEnergyHarvestingDemoConfiguration.demoName,
            demoLabel: SILEnergyHarvestingDemoConfiguration.demoLabel
        )
        isSessionActive = true
        didLogSessionStart = false
        didLogScanStarted = false
        didLogScanStopped = false
        foundDeviceIds.removeAll()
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

    func logScanStarted() {
        guard isSessionActive, !didLogScanStarted else { return }
        didLogScanStarted = true
        logInfo(title: "Scan Started",
                source: .central,
                details: """
                Triggered by: App
                Scanning for EH Sensor advertisements
                """)
    }

    func logDeviceFound(address: String) {
        guard isSessionActive else { return }
        let key = address.lowercased()
        guard !foundDeviceIds.contains(key) else { return }
        foundDeviceIds.insert(key)
        logInfo(title: "Device Found",
                source: .peripheral,
                details: """
                Triggered by: Device
                Device Address: \(address)
                """)
    }

    func logAdvertisementReceived(address: String,
                                  voltageMv: Int,
                                  rssi: Int,
                                  advIntervalMs: Int) {
        guard isSessionActive else { return }
        logInfo(title: "Advertisement Received",
                source: .peripheral,
                details: """
                Triggered by: Device
                Device Address: \(address)
                Voltage: \(voltageMv) mV
                RSSI: \(rssi) dBm
                Adv Interval: \(advIntervalMs) ms
                """)
    }

    func logScanStopped() {
        guard isSessionActive, !didLogScanStopped else { return }
        didLogScanStopped = true
        logInfo(title: "Scan Stopped", source: .central, details: "Triggered by: App")
    }

    func logDemoStopped() {
        guard isSessionActive else { return }
        logInfo(title: "Demo Stopped",
                source: .central,
                details: "Session ended with Energy Harvesting")
    }

    // MARK: - Private

    private func logInfo(title: String, source: SILDemoLogSource, details: String) {
        logger?.info(title, source: source, details: details)
    }
}
