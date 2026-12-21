//
//  SILWifiOTAActivityLogHelper.swift
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//

import Foundation

final class SILWifiOTAActivityLogHelper: NSObject {

    private var logger: SILDemoLogger?
    private(set) var isSessionActive = false
    private var didLogSessionStart = false
    private var didLogOTAServerStarted = false
    private var didLogWaitingForClient = false

    func startSession() {
        logger = SILDemoActivityLogService.shared.startSession(
            demoName: SILWifiOTADemoConfiguration.demoName,
            demoLabel: SILWifiOTADemoConfiguration.demoLabel
        )
        isSessionActive = true
        didLogSessionStart = false
        didLogOTAServerStarted = false
        didLogWaitingForClient = false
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
                details: "Session ended with Wi-Fi OTA Demo")
    }

    func logWifiDisabled() {
        logError(title: "Wi-Fi Disabled",
                 source: .system,
                 details: "Wi-Fi connection was lost on the host")
    }

    // MARK: - Configuration

    func logFirmwareSelected(name: String, size: Int) {
        logInfo(title: "Firmware Selected",
                source: .central,
                details: "Triggered by: App\nFile Name: \(name)\nFile Size: \(size) bytes")
    }

    func logFileSelectionCancelled() {
        logInfo(title: "File Selection Cancelled",
                source: .central,
                details: "Triggered by: App")
    }

    func logFirmwareLoadFailed(message: String) {
        logError(title: "Firmware Load Failed",
                 source: .system,
                 details: message)
    }

    func logValidationFailed(reason: String) {
        logWarning(title: "Configuration Invalid",
                   source: .central,
                   details: "Triggered by: App\n\(reason)")
    }

    // MARK: - OTA server / transfer

    func logOTAServerStarted(ip: String, port: String, fileName: String, fileSize: Int) {
        guard isSessionActive, !didLogOTAServerStarted else { return }
        didLogOTAServerStarted = true
        logInfo(title: "OTA Server Started",
                source: .central,
                details: """
                Triggered by: App
                IP Address: \(ip)
                Server Port: \(port)
                File Name: \(fileName)
                File Size: \(fileSize) bytes
                """)
    }

    func logWaitingForClient() {
        guard isSessionActive, !didLogWaitingForClient else { return }
        didLogWaitingForClient = true
        logInfo(title: "Waiting for Client",
                source: .system,
                details: "Waiting for client to connect")
    }

    func logOTAServerFailed() {
        logError(title: "OTA Server Failed",
                 source: .system,
                 details: "Could not start OTA server on the configured host and port")
    }

    func logClientConnected() {
        logInfo(title: "Client Connected",
                source: .peripheral,
                details: "Firmware update in progress.")
    }

    func logClientConnectFailed() {
        logError(title: "Client Connect Failed",
                 source: .system,
                 details: "TCP client connection failed")
    }

    func logUpdateReinitiated() {
        logWarning(title: "Update Reinitiated",
                   source: .peripheral,
                   details: "Device sent re-initiate trigger (0x01)")
    }

    func logTransferProgress(percent: Int, packetsSent: Int, totalPackets: Int) {
        logInfo(title: "Transfer Progress \(percent)%",
                source: .peripheral,
                details: "Packets: \(packetsSent) of \(totalPackets)")
    }

    func logFirmwareUpdatedSuccessfully() {
        logInfo(title: "Firmware Updated Successfully",
                source: .peripheral,
                details: "Firmware updated successfully!")
    }

    func logTransferIncomplete(packetsSent: Int, totalPackets: Int) {
        logWarning(title: "Transfer Incomplete",
                   source: .system,
                   details: "Packets: \(packetsSent) of \(totalPackets)")
    }

    func logTransferTimeout() {
        logError(title: "Transfer Timeout",
                 source: .system,
                 details: "Waiting for client timed out")
    }

    func logUpdateCancelled() {
        logInfo(title: "Update Cancelled",
                source: .central,
                details: "Triggered by: App")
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
