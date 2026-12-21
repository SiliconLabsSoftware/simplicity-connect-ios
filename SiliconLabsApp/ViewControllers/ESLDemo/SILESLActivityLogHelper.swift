//
//  SILESLActivityLogHelper.swift
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//

import CoreBluetooth
import Foundation

final class SILESLActivityLogHelper: NSObject {

    private var logger: SILDemoLogger?
    private var isSessionActive = false
    private var didLogSessionStart = false
    private var didLogServicesDiscovered = false
    private var loggedNotificationCharacteristicUUIDs = Set<String>()
    private var loggedActivityLogServiceUUIDs = Set<String>()
    private var lastProgressLogDateByPartition: [String: Date] = [:]
    private let progressLogInterval: TimeInterval = 0.2

    private let accessPointPartition = SILESLDemoConfiguration.partition(for: .accessPoint)

    func startSession() {
        logger = SILDemoActivityLogService.shared.startSession(
            demoName: SILESLDemoConfiguration.demoName,
            demoLabel: SILESLDemoConfiguration.demoLabel
        )
        isSessionActive = true
        didLogSessionStart = false
        didLogServicesDiscovered = false
        loggedNotificationCharacteristicUUIDs.removeAll()
        loggedActivityLogServiceUUIDs.removeAll()
        lastProgressLogDateByPartition.removeAll()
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
        logInfo(title: "Demo Started",
                source: .central,
                details: "Triggered by: App",
                partitionKey: SILESLDemoConfiguration.Partition.shared)
        logConnected(deviceName: deviceName)
    }

    func logConnected(deviceName: String) {
        logInfo(title: "Connected",
                source: .central,
                details: "Triggered by: App\nDevice: \(deviceName)",
                partitionKey: accessPointPartition)
    }

    func logDisconnected() {
        logWarning(title: "Disconnected",
                   source: .system,
                   details: "Device connection ended",
                   partitionKey: accessPointPartition)
    }

    func logDemoStopped(deviceName: String) {
        logInfo(title: "Demo Stopped",
                source: .central,
                details: "Disconnecting from \(deviceName)",
                partitionKey: SILESLDemoConfiguration.Partition.shared)
    }

    func logBluetoothDisabled() {
        logError(title: "Bluetooth Disabled",
                 source: .system,
                 details: "Bluetooth was turned off on the host",
                 partitionKey: SILESLDemoConfiguration.Partition.shared)
    }

    func logGATTSetupFailed(reason: String) {
        logError(title: "GATT Setup Failed",
                 source: .peripheral,
                 details: reason,
                 partitionKey: accessPointPartition)
    }

    // MARK: - UX events

    func logRefreshTags() {
        logInfo(title: "Refresh Tags",
                source: .central,
                details: "Triggered by: App",
                partitionKey: accessPointPartition)
    }

    func logQRScanStarted() {
        logInfo(title: "QR Scan Started",
                source: .central,
                details: "Triggered by: App",
                partitionKey: accessPointPartition)
    }

    func logQRScanResult(success: Bool, message: String) {
        let title = success ? "QR Scan Succeeded" : "QR Scan Failed"
        logInfo(title: title,
                source: .central,
                details: message,
                partitionKey: accessPointPartition)
    }

    func logProvisionStarted() {
        logInfo(title: "Provisioning Started",
                source: .central,
                details: "Triggered by: App\nQR code scanned",
                partitionKey: SILESLDemoConfiguration.partition(for: .tag))
    }

    func logProvisionPopupChoice(configure: Bool) {
        logInfo(title: "Provisioning Choice",
                source: .central,
                details: configure ? "User chose to configure connected tag" : "User chose to disconnect tag",
                partitionKey: SILESLDemoConfiguration.partition(for: .tag))
    }

    func logTabSelected(_ tab: SILESLDemoTab) {
        let name = tab == .oneToOne ? "One to One" : "Group"
        logInfo(title: "Tab Selected",
                source: .central,
                details: "Triggered by: App\nTab: \(name)",
                partitionKey: accessPointPartition)
    }

    func logGroupSelected(groupId: UInt, groupName: String?) {
        var details = "Triggered by: App\nGroup ID: \(groupId)"
        if let groupName, !groupName.isEmpty {
            details += "\nGroup: \(groupName)"
        }
        logInfo(title: "Group Selected",
                source: .central,
                details: details,
                partitionKey: accessPointPartition)
    }

    func logLed(ledState: SILESLLedState,
                address: SILESLIdAddress,
                groupId: UInt?,
                index: UInt,
                schedule: SILESLCommandSchedule) {
        logInfo(title: "LED Command",
                source: .central,
                details: """
                Triggered by: App
                State: \(ledState.rawValue)
                Target: \(targetDescription(address: address, groupId: groupId))
                Index: \(index)
                Schedule: \(schedule.activityLogDescription)
                """,
                partitionKey: accessPointPartition)
    }

    func logDisplayImage(address: SILESLIdAddress,
                         groupId: UInt?,
                         imageIndex: UInt,
                         displayIndex: UInt,
                         schedule: SILESLCommandSchedule) {
        logInfo(title: "Display Image",
                source: .central,
                details: """
                Triggered by: App
                Target: \(targetDescription(address: address, groupId: groupId))
                Image index: \(imageIndex)
                Display index: \(displayIndex)
                Schedule: \(schedule.activityLogDescription)
                """,
                partitionKey: accessPointPartition)
    }

    func logMoveTag(eslId: String,
                    btAddress: String,
                    fromGroupId: UInt,
                    toGroupId: UInt) {
        logInfo(title: "Move Tag",
                source: .central,
                details: """
                Triggered by: App
                ESL ID: \(eslId)
                BT Address: \(btAddress)
                From group: \(fromGroupId)
                To group: \(toGroupId)
                """,
                partitionKey: SILESLDemoConfiguration.partition(for: .tag))
    }

    func logPing(address: SILESLIdAddress, groupId: UInt?) {
        logInfo(title: "Ping Tag",
                source: .central,
                details: """
                Triggered by: App
                Target: \(targetDescription(address: address, groupId: groupId))
                """,
                partitionKey: accessPointPartition)
    }

    func logDelete(address: SILESLIdAddress, groupId: UInt?) {
        logInfo(title: "Delete Tag",
                source: .central,
                details: """
                Triggered by: App
                Target: \(targetDescription(address: address, groupId: groupId))
                """,
                partitionKey: accessPointPartition)
    }

    func logImageUpload(address: SILESLIdAddress,
                        groupId: UInt?,
                        uploads: [(UInt, URL)],
                        showImageAfterUpdate: Bool) {
        let slots = uploads.map { "\($0.0)" }.joined(separator: ", ")
        let names = uploads.map { $0.1.lastPathComponent }.joined(separator: ", ")
        logInfo(title: "Image Upload",
                source: .central,
                details: """
                Triggered by: App
                Target: \(targetDescription(address: address, groupId: groupId))
                Slots: \(slots.isEmpty ? "none" : slots)
                Files: \(names.isEmpty ? "none" : names)
                Show after update: \(showImageAfterUpdate ? "yes" : "no")
                """,
                partitionKey: SILESLDemoConfiguration.partition(for: .tag))
    }

    func logImageUploadCancelled() {
        logInfo(title: "Image Upload Cancelled",
                source: .central,
                details: "Triggered by: App",
                partitionKey: SILESLDemoConfiguration.partition(for: .tag))
    }

    func logProvisionState(_ description: String) {
        logInfo(title: "Provisioning State",
                source: .central,
                details: description,
                partitionKey: SILESLDemoConfiguration.partition(for: .tag))
    }

    func logTagSessionState(_ description: String) {
        logInfo(title: "Tag Session",
                source: .central,
                details: description,
                partitionKey: SILESLDemoConfiguration.partition(for: .tag))
    }

    func logCommandFailed(name: String, error: SILESLCommandGenericError, partitionKey: String? = nil) {
        logError(title: "Command Failed",
                 source: .peripheral,
                 details: "Command: \(name)\nError: \(error.localizedDescription)",
                 partitionKey: partitionKey ?? accessPointPartition)
    }

    func logTimedScheduleBlocked(pendingDescription: String?) {
        var details = "Triggered by: App\nTimed commands are queued on the Access Point"
        if let pendingDescription, !pendingDescription.isEmpty {
            details += " (\(pendingDescription))"
        }
        logWarning(title: "Timed Schedule Blocked",
                   source: .central,
                   details: details,
                   partitionKey: accessPointPartition)
    }

    private func targetDescription(address: SILESLIdAddress, groupId: UInt?) -> String {
        switch address {
        case .broadcast:
            if let groupId {
                return "Group \(groupId) (broadcast)"
            }
            return "All tags (broadcast)"
        case .unicast(let id):
            if let groupId, groupId != SILESLDemoGroupManager.defaultGroupId {
                return "ESL \(id), group \(groupId)"
            }
            return "ESL \(id)"
        }
    }

    // MARK: - GATT init (Access Point)

    func logDiscoverServicesRequest() {
        logInfo(title: "Discover Services Request",
                source: .central,
                details: "Central requested ESL Demo GATT services",
                partitionKey: accessPointPartition)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard isSessionActive else { return }
        if let error = error {
            logError(title: "Discover Services Failed",
                     source: .peripheral,
                     details: "Error code: \(errorCodeString(error))",
                     partitionKey: accessPointPartition)
            return
        }
        guard !didLogServicesDiscovered else { return }
        didLogServicesDiscovered = true
        logInfo(title: "Services Discovered",
                source: .peripheral,
                details: "Peripheral returned the GATT service list",
                partitionKey: accessPointPartition)
    }

    func logDiscoverCharacteristicsRequest() {
        logInfo(title: "Discover Characteristics Request",
                source: .central,
                details: "Service: ESL Demo (\(SILESLPeripheralGATTDatabase.ESLDemoService.uuid))",
                partitionKey: accessPointPartition)
    }

    func logCharacteristicsDiscovered(error: Error?) {
        guard isSessionActive else { return }
        let serviceUUID = SILESLPeripheralGATTDatabase.ESLDemoService.uuid
        guard !loggedActivityLogServiceUUIDs.contains(serviceUUID) else { return }
        loggedActivityLogServiceUUIDs.insert(serviceUUID)

        logInfo(title: "Characteristics Discovered - ESL Demo",
                source: .peripheral,
                details: """
                Service UUID: \(serviceUUID)
                Characteristics:
                - ESL Control Point (\(SILESLPeripheralGATTDatabase.ESLDemoService.ESLControlPoint.uuid))
                - ESL Image Transfer (\(SILESLPeripheralGATTDatabase.ESLDemoService.ESLTransferImage.uuid))
                """,
                partitionKey: accessPointPartition)
        if let error = error {
            logError(title: "Discover Characteristics Failed",
                     source: .peripheral,
                     details: "Service UUID: \(serviceUUID)\nError code: \(errorCodeString(error))",
                     partitionKey: accessPointPartition)
        }
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didUpdateNotificationStateFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard isSessionActive else { return }
        let uuidKey = characteristic.uuid.uuidString
        guard !loggedNotificationCharacteristicUUIDs.contains(uuidKey) else { return }

        let technicalDetails = characteristicDetails(for: characteristic)
        if let error = error {
            logError(title: "Notifications Enable Failed",
                     source: .peripheral,
                     details: "\(technicalDetails)\nError code: \(errorCodeString(error))",
                     partitionKey: accessPointPartition)
            return
        }
        guard characteristic.isNotifying else { return }
        loggedNotificationCharacteristicUUIDs.insert(uuidKey)
        logInfo(title: "Notifications Enabled",
                source: .peripheral,
                details: "\(technicalDetails)\nPeripheral confirmed CCCD notifications are active",
                partitionKey: accessPointPartition)
    }

    // MARK: - ESL command GATT logging

    func logCommandWrite(command: SILESLCommand, characteristic: CBCharacteristic, partitionKey: String) {
        guard isSessionActive else { return }
        let commandText = command.getFullCommand()
        let displayCommand = commandText.isEmpty ? command.name : commandText
        logInfo(title: "Write Request: \(displayCommand)",
                source: .central,
                details: """
                Characteristic: \(shortCharacteristicName(for: characteristic.uuid))
                data: \(hexBytes(command.dataToSend))
                """,
                partitionKey: partitionKey)
    }

    func logChunkWrite(data: Data,
                       characteristic: CBCharacteristic,
                       partitionKey: String,
                       label: String = "Image Chunk",
                       transferredBytes: Int? = nil,
                       totalBytes: Int? = nil) {
        guard isSessionActive else { return }
        let previewBytes = Array(data.prefix(min(8, data.count)))
        var dataLine = hexBytes(previewBytes)
        if data.count > previewBytes.count {
            dataLine += " ..."
        }
        dataLine += " (\(data.count) bytes)"

        var title = "Write Request: \(label)"
        var details = """
        Characteristic: \(shortCharacteristicName(for: characteristic.uuid))
        data: \(dataLine)
        """
        if let transferredBytes, let totalBytes, totalBytes > 0 {
            let percent = min(100.0, Double(transferredBytes) / Double(totalBytes) * 100.0)
            let percentText = String(format: "%.1f%%", percent)
            title = "Image Transfer \(percentText)"
            details = """
            Transferred: \(formatByteCount(transferredBytes)) / \(formatByteCount(totalBytes))
            Progress: \(percentText)
            Characteristic: \(shortCharacteristicName(for: characteristic.uuid))
            data: \(dataLine)
            """
        }
        logInfo(title: title,
                source: .central,
                details: details,
                partitionKey: partitionKey)
    }

    func logWriteResponse(commandName: String,
                          for characteristic: CBCharacteristic,
                          error: Error?,
                          partitionKey: String) {
        guard isSessionActive else { return }
        let charName = shortCharacteristicName(for: characteristic.uuid)
        if let error = error {
            logError(title: "Write Failed: \(commandName)",
                     source: .peripheral,
                     details: """
                     Characteristic: \(charName)
                     Error: \(error.localizedDescription)
                     """,
                     partitionKey: partitionKey)
            return
        }
        logInfo(title: "Write Confirmed: \(commandName)",
                source: .peripheral,
                details: "Characteristic: \(charName)",
                partitionKey: partitionKey)
    }

    func logControlPointNotify(commandName: String,
                               opcode: UInt8,
                               bytes: [UInt8],
                               partitionKey: String) {
        guard isSessionActive else { return }
        let status = bytes.count > 1 ? bytes[1] : 0
        logInfo(title: "Notify Response",
                source: .peripheral,
                details: """
                Command: \(commandName)
                Opcode: \(opcode)
                Status: \(status)
                data: \(hexBytes(bytes))
                """,
                partitionKey: partitionKey)
    }

    func logTransferImageNotify(bytes: [UInt8], partitionKey: String) {
        guard isSessionActive else { return }
        logInfo(title: "Notify Response",
                source: .peripheral,
                details: """
                Characteristic: ESL Image Transfer
                data: \(hexBytes(bytes))
                """,
                partitionKey: partitionKey)
    }

    func logCommandTimeout(commandName: String, partitionKey: String) {
        logError(title: "Command Timeout",
                 source: .system,
                 details: "Command: \(commandName)",
                 partitionKey: partitionKey)
    }

    func logAccessPointError(commandName: String, status: UInt8, partitionKey: String) {
        logError(title: "Access Point Error",
                 source: .peripheral,
                 details: "Command: \(commandName)\nStatus: \(status)",
                 partitionKey: partitionKey)
    }

    func logListTagsCompleted(count: Int, partitionKey: String) {
        logInfo(title: "List Tags Completed",
                source: .peripheral,
                details: "Tags found: \(count)",
                partitionKey: partitionKey)
    }

    func logImageChunkProgress(percent: String,
                               transferredBytes: Int? = nil,
                               totalBytes: Int? = nil,
                               partitionKey: String) {
        guard shouldLogProgress(for: partitionKey) else { return }
        let displayPercent = percent.hasSuffix("%") ? percent : "\(percent)%"
        var details = "Progress: \(displayPercent)"
        if let transferredBytes, let totalBytes, totalBytes > 0 {
            details = """
            Transferred: \(formatByteCount(transferredBytes)) / \(formatByteCount(totalBytes))
            Progress: \(displayPercent)
            """
        }
        logInfo(title: "Image Transfer \(displayPercent)",
                source: .peripheral,
                details: details,
                partitionKey: partitionKey)
    }

    func logImageUploadCompleted(partitionKey: String, totalBytes: Int? = nil) {
        var details = "Image transfer finished successfully"
        if let totalBytes, totalBytes > 0 {
            details = """
            Transferred: \(formatByteCount(totalBytes)) / \(formatByteCount(totalBytes))
            Progress: 100%
            """
        }
        logInfo(title: "Image Transfer 100%",
                source: .peripheral,
                details: details,
                partitionKey: partitionKey)
    }

    // MARK: - Private

    private func shouldLogProgress(for partitionKey: String) -> Bool {
        let now = Date()
        if let last = lastProgressLogDateByPartition[partitionKey],
           now.timeIntervalSince(last) < progressLogInterval {
            return false
        }
        lastProgressLogDateByPartition[partitionKey] = now
        return true
    }

    private func logInfo(title: String,
                         source: SILDemoLogSource,
                         details: String,
                         aggregateKey: String? = nil,
                         partitionKey: String) {
        logger?.info(title, source: source, details: details, aggregateKey: aggregateKey, partitionKey: partitionKey)
    }

    private func logWarning(title: String, source: SILDemoLogSource, details: String, partitionKey: String) {
        logger?.warning(title, source: source, details: details, partitionKey: partitionKey)
    }

    private func logError(title: String, source: SILDemoLogSource, details: String, partitionKey: String) {
        logger?.error(title, source: source, details: details, partitionKey: partitionKey)
    }

    private func hexBytes(_ bytes: [UInt8]) -> String {
        guard !bytes.isEmpty else { return "empty" }
        return bytes.map { String(format: "%02X", $0) }.joined(separator: " ")
    }

    private func formatByteCount(_ bytes: Int) -> String {
        ByteCountFormatter().string(fromByteCount: Int64(bytes))
    }

    private func errorCodeString(_ error: Error) -> String {
        "\((error as NSError).code)"
    }

    private func characteristicDisplayName(for uuid: CBUUID) -> String {
        switch uuid.uuidString.uppercased() {
        case SILESLPeripheralGATTDatabase.ESLDemoService.ESLControlPoint.uuid.uppercased():
            return "ESL Control Point (\(SILESLPeripheralGATTDatabase.ESLDemoService.ESLControlPoint.uuid))"
        case SILESLPeripheralGATTDatabase.ESLDemoService.ESLTransferImage.uuid.uppercased():
            return "ESL Image Transfer (\(SILESLPeripheralGATTDatabase.ESLDemoService.ESLTransferImage.uuid))"
        default:
            return uuid.uuidString
        }
    }

    private func shortCharacteristicName(for uuid: CBUUID) -> String {
        switch uuid.uuidString.uppercased() {
        case SILESLPeripheralGATTDatabase.ESLDemoService.ESLControlPoint.uuid.uppercased():
            return "ESL Control Point"
        case SILESLPeripheralGATTDatabase.ESLDemoService.ESLTransferImage.uuid.uppercased():
            return "ESL Image Transfer"
        default:
            return uuid.uuidString
        }
    }

    private func characteristicDetails(for characteristic: CBCharacteristic) -> String {
        var lines = [
            "Characteristic: \(characteristicDisplayName(for: characteristic.uuid))",
            "UUID: \(characteristic.uuid.uuidString)"
        ]
        if let service = characteristic.service {
            lines.insert("Service: ESL Demo (\(service.uuid.uuidString))", at: 0)
        }
        return lines.joined(separator: "\n")
    }
}
