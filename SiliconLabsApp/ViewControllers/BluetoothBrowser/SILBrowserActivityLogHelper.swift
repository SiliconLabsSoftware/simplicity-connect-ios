//
//  SILBrowserActivityLogHelper.swift
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//

import CoreBluetooth
import Foundation
import UIKit

/// Structured GATT/OTA activity logging for Bluetooth Browser.
/// Dual-writes to Demo-tab Realm (`SILDemoLogger`) and live Browser log (`SILBrowserLogViewModel`).
@objcMembers
final class SILBrowserActivityLogHelper: NSObject {

    static let shared = SILBrowserActivityLogHelper()

    private var logger: SILDemoLogger?
    private(set) var isSessionActive = false
    private(set) var isOTAInProgress = false
    private var deviceName = "Unknown"
    private var deviceAddress = ""
    private var loggedNotificationCharacteristicUUIDs = Set<String>()
    private var didLogServicesDiscovered = false
    private var loggedCharacteristicServiceUUIDs = Set<String>()
    private var lastLoggedTransferPercent = -1
    private var currentOTAFileName: String?
    private var currentOTAFileSize: Int = 0
    private var currentOTAFileType: String?
    private var currentOTAUploadMode: String?
    private var didLogOTAFailure = false

    private override init() {
        super.init()
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(persistBrowserSessionForAppLifecycle),
                                               name: UIApplication.didEnterBackgroundNotification,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(persistBrowserSessionForAppLifecycle),
                                               name: UIApplication.willTerminateNotification,
                                               object: nil)
    }

    @objc private func persistBrowserSessionForAppLifecycle() {
        guard isSessionActive else { return }
        SILDemoActivityLogService.shared.flushLiveSessionToRealmNow()
    }

    // MARK: - Session lifecycle

    @objc(startSessionWithDeviceName:deviceAddress:)
    func startSession(deviceName: String, deviceAddress: String) {
        let trimmedName = deviceName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.deviceName = trimmedName.isEmpty ? "Unknown" : trimmedName
        self.deviceAddress = deviceAddress

        if isSessionActive {
            endSession(reason: "Restarting browser session")
        }

        let label = SILBrowserDemoConfiguration.sessionLabel(forDeviceName: self.deviceName)
        logger = SILDemoActivityLogService.shared.startSession(
            demoName: SILBrowserDemoConfiguration.demoName,
            demoLabel: label
        )
        SILDemoActivityLogService.shared.updateCurrentSessionDemoLabel(label)
        isSessionActive = true
        isOTAInProgress = false
        loggedNotificationCharacteristicUUIDs.removeAll()
        didLogServicesDiscovered = false
        loggedCharacteristicServiceUUIDs.removeAll()
        lastLoggedTransferPercent = -1
        currentOTAFileName = nil
        currentOTAFileSize = 0
        currentOTAFileType = nil
        currentOTAUploadMode = nil
        didLogOTAFailure = false

        SILBrowserLogViewModel.sharedInstance().clearLogs()
        logConnected(deviceName: displayDeviceLabel())
    }

    @objc(endSessionWithReason:)
    func endSession(reason: String) {
        guard isSessionActive else { return }
        isSessionActive = false
        isOTAInProgress = false
        SILDemoActivityLogService.shared.flushLiveSessionToRealmNow()
        logger = nil
        SILDemoActivityLogService.shared.endCurrentSession(reason: reason)
    }

    @objc(setOTAInProgress:)
    func setOTAInProgress(_ inProgress: Bool) {
        isOTAInProgress = inProgress
    }

    // MARK: - Connection

    func logConnected(deviceName: String) {
        logInfo(title: "Connected",
                source: .central,
                details: "Triggered by: App\nDevice: \(deviceName)")
    }

    func logConnectionFailed(deviceName: String, error: Error?) {
        var details = "Device: \(deviceName)"
        if let error = error {
            details += "\nError code: \(errorCodeString(error))"
        }
        logError(title: "Connection Failed", source: .system, details: details)
    }

    func logDisconnected() {
        logWarning(title: "Disconnected",
                   source: .system,
                   details: "Device connection ended")
    }

    // MARK: - Discovery

    func logDiscoverServicesRequest() {
        logInfo(title: "Discover Services Request",
                source: .central,
                details: "Central requested available GATT services from the peripheral")
    }

    @objc(logDiscoverCharacteristicsRequestWithServices:)
    func logDiscoverCharacteristicsRequest(services: [CBService]) {
        logInfo(title: "Discover Characteristics Request",
                source: .central,
                details: "Central requested characteristics for:\n\(serviceList(for: services))")
    }

    @objc(peripheral:didDiscoverServices:)
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard isSessionActive else { return }
        if let error = error {
            logError(title: "Discover Services Failed",
                     source: .peripheral,
                     details: "Error code: \(errorCodeString(error))")
            return
        }
        guard !didLogServicesDiscovered else { return }
        didLogServicesDiscovered = true
        logInfo(title: "Services Discovered",
                source: .peripheral,
                details: "Peripheral returned the GATT service list")
    }

    @objc(peripheral:didDiscoverCharacteristicsForService:error:)
    func peripheral(_ peripheral: CBPeripheral,
                    didDiscoverCharacteristicsFor service: CBService,
                    error: Error?) {
        guard isSessionActive else { return }
        let serviceUUID = service.uuid.uuidString
        guard !loggedCharacteristicServiceUUIDs.contains(serviceUUID) else { return }
        loggedCharacteristicServiceUUIDs.insert(serviceUUID)
        let serviceName = serviceDisplayName(for: service.uuid)
        logInfo(title: "Characteristics Discovered - \(serviceName)",
                source: .peripheral,
                details: "Service UUID: \(service.uuid.uuidString)\nCharacteristics:\n\(characteristicList(for: service))")
        if let error = error {
            logError(title: "Discover Characteristics Failed",
                     source: .peripheral,
                     details: "Service UUID: \(service.uuid.uuidString)\nError code: \(errorCodeString(error))")
        }
    }

    // MARK: - GATT read / write / notify

    @objc(logReadRequestForCharacteristic:)
    func logReadRequest(for characteristic: CBCharacteristic) {
        logInfo(title: "Read Request",
                source: .central,
                details: characteristicDetails(for: characteristic))
    }

    @objc(logWriteRequestForCharacteristic:data:)
    func logWriteRequest(for characteristic: CBCharacteristic, data: Data) {
        // Avoid logging late OTA write traffic after a failure has already been recorded.
        guard !didLogOTAFailure else { return }
        logInfo(title: "Write Request \(hexValueString(for: data))",
                source: .central,
                details: "\(characteristicDetails(for: characteristic))\ndata: \(hexValueString(for: data)) (hex)")
    }

    @objc(logNotificationsRequestForCharacteristic:enabled:)
    func logNotificationsRequest(for characteristic: CBCharacteristic, enabled: Bool) {
        let title = enabled ? "Enable Notifications Request" : "Disable Notifications Request"
        logInfo(title: title,
                source: .central,
                details: characteristicDetails(for: characteristic))
    }

    @objc(peripheral:didUpdateNotificationStateForCharacteristic:error:)
    func peripheral(_ peripheral: CBPeripheral,
                    didUpdateNotificationStateFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard isSessionActive else { return }
        let technicalDetails = characteristicDetails(for: characteristic)
        if let error = error as NSError? {
            logError(title: "Notifications Enable Failed",
                     source: .peripheral,
                     details: "\(technicalDetails)\nError code: \(error.code)")
            return
        }
        guard characteristic.isNotifying else { return }
        let uuidKey = characteristic.uuid.uuidString
        guard !loggedNotificationCharacteristicUUIDs.contains(uuidKey) else { return }
        loggedNotificationCharacteristicUUIDs.insert(uuidKey)
        logInfo(title: "Notifications Enabled",
                source: .peripheral,
                details: "\(technicalDetails)\nPeripheral confirmed CCCD notifications are active")
    }

    @objc(peripheral:didUpdateValueForCharacteristic:error:)
    func peripheral(_ peripheral: CBPeripheral,
                    didUpdateValueFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard isSessionActive else { return }
        let technicalDetails = characteristicDetails(for: characteristic)
        if let error = error as NSError? {
            logError(title: "Read Failed",
                     source: .peripheral,
                     details: "\(technicalDetails)\nError code: \(error.code)")
            return
        }
        let value = characteristic.value ?? Data()
        let hex = hexValueString(for: value.isEmpty ? nil : value)
        let title = characteristic.isNotifying ? "Notify Response \(hex)" : "Read Response \(hex)"
        logInfo(title: title,
                source: .peripheral,
                details: "\(technicalDetails)\ndata: \(hex) (hex)")
    }

    @objc(peripheral:didWriteValueForCharacteristic:error:)
    func peripheral(_ peripheral: CBPeripheral,
                    didWriteValueFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard isSessionActive, !didLogOTAFailure else { return }
        let technicalDetails = characteristicDetails(for: characteristic)
        if let error = error as NSError? {
            logError(title: "Write Failed",
                     source: .peripheral,
                     details: "\(technicalDetails)\nError code: \(error.code)")
            return
        }
        let value = characteristic.value
        let hex = hexValueString(for: value)
        let title = value == nil || value?.isEmpty == true ? "Write Confirmed" : "Write Confirmed \(hex)"
        var details = technicalDetails
        if let value = value, !value.isEmpty {
            details += "\ndata: \(hex) (hex)"
        }
        logInfo(title: title, source: .peripheral, details: details)
    }

    // MARK: - Descriptors

    @objc(logDiscoverDescriptorsRequestForCharacteristic:)
    func logDiscoverDescriptorsRequest(for characteristic: CBCharacteristic) {
        logInfo(title: "Discover Descriptors Request",
                source: .central,
                details: characteristicDetails(for: characteristic))
    }

    @objc(logDiscoverDescriptorsRequestForCharacteristics:)
    func logDiscoverDescriptorsRequest(for characteristics: [CBCharacteristic]) {
        guard !characteristics.isEmpty else { return }
        let list = characteristics.map { characteristic in
            "- \(characteristicDisplayName(for: characteristic.uuid)) (\(characteristic.uuid.uuidString))"
        }.joined(separator: "\n")
        logInfo(title: "Discover Descriptors Request",
                source: .central,
                details: "Central requested descriptors for:\n\(list)")
    }

    @objc(peripheral:didDiscoverDescriptorsForCharacteristic:error:)
    func peripheral(_ peripheral: CBPeripheral,
                    didDiscoverDescriptorsFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard isSessionActive else { return }
        let technicalDetails = characteristicDetails(for: characteristic)
        if let error = error {
            logError(title: "Discover Descriptors Failed",
                     source: .peripheral,
                     details: "\(technicalDetails)\nError code: \(errorCodeString(error))")
            return
        }
        logInfo(title: "Descriptors Discovered",
                source: .peripheral,
                details: "\(technicalDetails)\nDescriptors:\n\(descriptorList(for: characteristic))")
    }

    @objc(logReadDescriptorRequest:)
    func logReadDescriptorRequest(_ descriptor: CBDescriptor) {
        logInfo(title: "Read Descriptor Request",
                source: .central,
                details: descriptorDetails(for: descriptor))
    }

    @objc(peripheral:didUpdateValueForDescriptor:error:)
    func peripheral(_ peripheral: CBPeripheral,
                    didUpdateValueFor descriptor: CBDescriptor,
                    error: Error?) {
        guard isSessionActive else { return }
        let technicalDetails = descriptorDetails(for: descriptor)
        if let error = error as NSError? {
            logError(title: "Read Descriptor Failed",
                     source: .peripheral,
                     details: "\(technicalDetails)\nError code: \(error.code)")
            return
        }
        let valueSummary = descriptorValueSummary(for: descriptor)
        logInfo(title: "Read Descriptor Response",
                source: .peripheral,
                details: "\(technicalDetails)\n\(valueSummary)")
    }

    // MARK: - Rename

    @objc(logServiceRenamedWithUUID:oldName:newName:)
    func logServiceRenamed(uuid: String, oldName: String, newName: String) {
        logInfo(title: "Service Renamed",
                source: .central,
                details: """
                Triggered by: App
                UUID: \(uuid)
                Old name: \(oldName)
                New name: \(newName)
                """)
    }

    @objc(logCharacteristicRenamedWithUUID:oldName:newName:)
    func logCharacteristicRenamed(uuid: String, oldName: String, newName: String) {
        logInfo(title: "Characteristic Renamed",
                source: .central,
                details: """
                Triggered by: App
                UUID: \(uuid)
                Old name: \(oldName)
                New name: \(newName)
                """)
    }

    // MARK: - OTA

    @objc(logOTAFirmwareFileSelectedWithFileName:fileSize:fileType:)
    func logOTAFirmwareFileSelected(fileName: String, fileSize: Int, fileType: String) {
        currentOTAFileName = fileName
        currentOTAFileSize = fileSize
        currentOTAFileType = fileType
        logInfo(title: "OTA Firmware File Selected",
                source: .central,
                details: """
                Device: \(displayDeviceLabel())
                File: \(fileName)
                File size: \(fileSize) bytes
                File type: \(fileType)
                """)
    }

    @objc(logOTAFirmwareUpdateInitiatedWithUploadMode:)
    func logOTAFirmwareUpdateInitiated(uploadMode: String) {
        isOTAInProgress = true
        currentOTAUploadMode = uploadMode
        lastLoggedTransferPercent = -1
        var details = "Device: \(displayDeviceLabel())"
        if let fileName = currentOTAFileName {
            details += "\nFile: \(fileName)"
        }
        if currentOTAFileSize > 0 {
            details += "\nFile size: \(currentOTAFileSize) bytes"
        }
        if let fileType = currentOTAFileType {
            details += "\nFile type: \(fileType)"
        }
        details += "\nUpload mode: \(uploadMode)"
        logInfo(title: "OTA Firmware Update Initiated", source: .central, details: details)
    }

    func logOTAUploadStarted() {
        isOTAInProgress = true
        var details = "Device: \(displayDeviceLabel())"
        if let fileName = currentOTAFileName {
            details += "\nFile: \(fileName)"
        }
        if currentOTAFileSize > 0 {
            details += "\nFile size: \(currentOTAFileSize) bytes"
        }
        if let uploadMode = currentOTAUploadMode {
            details += "\nUpload mode: \(uploadMode)"
        }
        if let fileType = currentOTAFileType {
            details += "\nFile type: \(fileType)"
        }
        logInfo(title: "OTA Upload Started", source: .central, details: details)
    }

    @objc(logOTAWriteRequestWithData:characteristic:)
    func logOTAWriteRequest(data: Data, characteristic: CBCharacteristic) {
        guard !didLogOTAFailure else { return }
        logInfo(title: "Write Request \(hexValueString(for: data))",
                source: .central,
                details: "\(otaCharacteristicDetails(for: characteristic))\ndata: \(hexValueString(for: data)) (hex)")
    }

    @objc(logOTAWriteConfirmedWithData:characteristic:)
    func logOTAWriteConfirmed(data: Data?, characteristic: CBCharacteristic) {
        // Async GATT confirmations can arrive after a data-write failure (e.g. 0x81).
        // Do not append success-path confirms once OTA failure is already logged.
        guard isSessionActive, !didLogOTAFailure else { return }
        let hex = hexValueString(for: data)
        let title = data == nil || data?.isEmpty == true ? "Write Confirmed" : "Write Confirmed \(hex)"
        var details = otaCharacteristicDetails(for: characteristic)
        if let data = data, !data.isEmpty {
            details += "\ndata: \(hex) (hex)"
        }
        logInfo(title: title, source: .peripheral, details: details)
    }

    @objc(logOTATransferProgressPercent:packetsSent:totalPackets:)
    func logOTATransferProgress(percent: Int, packetsSent: Int, totalPackets: Int) {
        guard isSessionActive, !didLogOTAFailure else { return }
        let clamped = max(0, min(100, percent))
        guard clamped != lastLoggedTransferPercent else { return }
        lastLoggedTransferPercent = clamped
        var details = """
        Packets: \(packetsSent) of \(totalPackets)
        Device: \(displayDeviceLabel())
        """
        if let fileName = currentOTAFileName {
            details += "\nFile: \(fileName)"
        }
        logInfo(title: "Transfer Progress \(clamped)%",
                source: .central,
                details: details,
                aggregateKey: "browser.ota.transferProgress")
    }

    func logOTAFirmwareUpdateSucceeded() {
        isOTAInProgress = false
        var details = "Device: \(displayDeviceLabel())"
        if let fileName = currentOTAFileName {
            details += "\nFile: \(fileName)"
        }
        logInfo(title: "OTA Firmware Update Succeeded", source: .peripheral, details: details)
    }

    @objc(logOTAFirmwareUpdateFailedWithStage:errorDescription:)
    func logOTAFirmwareUpdateFailed(stage: String, errorDescription: String) {
        guard isSessionActive else { return }
        guard !didLogOTAFailure else { return }
        didLogOTAFailure = true
        isOTAInProgress = false
        var details = """
        Stage: \(stage)
        Error: \(errorDescription)
        Device: \(displayDeviceLabel())
        """
        if let fileName = currentOTAFileName {
            details += "\nFile: \(fileName)"
        }
        logError(title: "OTA Firmware Update Failed", source: .system, details: details)
    }

    @objc(logOTAFirmwareUpdateFailedWithError:stage:)
    func logOTAFirmwareUpdateFailed(error: NSError?, stage: String) {
        guard isSessionActive else { return }
        guard !didLogOTAFailure else { return }
        let description = attErrorDescription(from: error)
        logOTAFirmwareUpdateFailed(stage: stage, errorDescription: description)
    }

    /// Completes and persists the Demo-tab session without requiring a BLE disconnect.
    @objc(finalizeSessionWithReason:)
    func finalizeSession(reason: String) {
        guard isSessionActive else { return }
        endSession(reason: reason)
    }

    func logOTACancelled() {
        isOTAInProgress = false
        logWarning(title: "OTA Cancelled",
                   source: .central,
                   details: "Triggered by: App\nDevice: \(displayDeviceLabel())")
    }

    // MARK: - Private logging

    private func logInfo(title: String,
                         source: SILDemoLogSource,
                         details: String,
                         aggregateKey: String? = nil) {
        guard isSessionActive else { return }
        let subtitle = SILDemoLogContext(source: source, details: details).formattedSubtitle()
        logger?.info(title, source: source, details: details, aggregateKey: aggregateKey)
        mirrorToBrowserLog(title: title, subtitle: subtitle)
    }

    private func logWarning(title: String, source: SILDemoLogSource, details: String) {
        guard isSessionActive else { return }
        let subtitle = SILDemoLogContext(source: source, details: details).formattedSubtitle()
        logger?.warning(title, source: source, details: details)
        mirrorToBrowserLog(title: title, subtitle: subtitle)
    }

    private func logError(title: String, source: SILDemoLogSource, details: String) {
        guard isSessionActive else { return }
        let subtitle = SILDemoLogContext(source: source, details: details).formattedSubtitle()
        logger?.error(title, source: source, details: details)
        mirrorToBrowserLog(title: title, subtitle: subtitle)
    }

    private func mirrorToBrowserLog(title: String, subtitle: String) {
        let apply = {
            SILBrowserLogViewModel.sharedInstance().appendLog(withTitle: title, subtitle: subtitle)
        }
        if Thread.isMainThread {
            apply()
        } else {
            DispatchQueue.main.async(execute: apply)
        }
    }

    // MARK: - Formatting helpers

    private func displayDeviceLabel() -> String {
        if deviceAddress.isEmpty {
            return deviceName
        }
        return "\(deviceName) (\(deviceAddress))"
    }

    private func hexValueString(for data: Data?) -> String {
        guard let data = data, !data.isEmpty else { return "empty" }
        return "0x" + data.map { String(format: "%02X", $0) }.joined()
    }

    private func errorCodeString(_ error: Error) -> String {
        "\((error as NSError).code)"
    }

    private func attErrorDescription(from error: NSError?) -> String {
        guard let error = error else { return "Unknown error" }
        let attError: NSError
        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError {
            attError = underlying
        } else {
            attError = error
        }
        let model = SILAttErrorModel(errorCode: attError.code)
        let details = model.errorDetails
        if details.code != "0x00" || details.name != "UNKNOWN ERROR" {
            return "\(details.code) (\(details.name)) \(details.description)"
        }
        let message = attError.localizedDescription
        if attError.code != 0 {
            return String(format: "0x%lx (%@)", attError.code, message)
        }
        return message
    }

    private func serviceDisplayName(for uuid: CBUUID) -> String {
        let uuidString = uuid.uuidString
        if let predefined = SILUUIDProvider.shared().predefinedName(forServiceUUID: uuidString.lowercased()) {
            return predefined
        }
        if let model = SILBluetoothModelManager.shared().serviceModel(forUUIDString: uuidString) {
            return model.name
        }
        switch uuidString.uppercased() {
        case "1800", "00001800-0000-1000-8000-00805F9B34FB":
            return "Generic Access"
        case "1801", "00001801-0000-1000-8000-00805F9B34FB":
            return "Generic Attribute"
        case "180A", "0000180A-0000-1000-8000-00805F9B34FB":
            return "Device Information"
        default:
            return uuidString
        }
    }

    private func characteristicDisplayName(for uuid: CBUUID) -> String {
        let uuidString = uuid.uuidString
        if let predefined = SILUUIDProvider.shared().predefinedName(forCharacteristicUUID: uuidString.lowercased()) {
            return predefined
        }
        if let model = SILBluetoothModelManager.shared().characteristicModel(forUUIDString: uuidString) {
            return model.name
        }
        switch uuidString.uppercased() {
        case "2A00", "00002A00-0000-1000-8000-00805F9B34FB":
            return "Device Name"
        case "2A01", "00002A01-0000-1000-8000-00805F9B34FB":
            return "Appearance"
        default:
            return uuidString
        }
    }

    private func shortUUIDLabel(for uuid: CBUUID) -> String {
        let full = uuid.uuidString.uppercased()
        if full.count == 4 {
            return full
        }
        if full.hasPrefix("0000"), full.hasSuffix("-0000-1000-8000-00805F9B34FB"), full.count >= 8 {
            return String(full.dropFirst(4).prefix(4))
        }
        return full
    }

    private func serviceList(for services: [CBService]) -> String {
        services.map { service in
            let name = serviceDisplayName(for: service.uuid)
            let short = shortUUIDLabel(for: service.uuid)
            if name == service.uuid.uuidString {
                return "- \(name)"
            }
            return "- \(name) (\(short))"
        }.joined(separator: "\n")
    }

    private func characteristicList(for service: CBService) -> String {
        guard let characteristics = service.characteristics, !characteristics.isEmpty else {
            return "None"
        }
        return characteristics.map { characteristic in
            let name = characteristicDisplayName(for: characteristic.uuid)
            let short = shortUUIDLabel(for: characteristic.uuid)
            if name == characteristic.uuid.uuidString {
                return "- \(characteristic.uuid.uuidString)"
            }
            return "- \(name) (\(short))"
        }.joined(separator: "\n")
    }

    private func descriptorList(for characteristic: CBCharacteristic) -> String {
        guard let descriptors = characteristic.descriptors, !descriptors.isEmpty else {
            return "None"
        }
        return descriptors.map { descriptor in
            "- \(descriptorDisplayName(for: descriptor.uuid)) (\(descriptor.uuid.uuidString))"
        }.joined(separator: "\n")
    }

    private func descriptorDisplayName(for uuid: CBUUID) -> String {
        switch uuid.uuidString.uppercased() {
        case CBUUIDCharacteristicExtendedPropertiesString.uppercased():
            return "Characteristic Extended Properties"
        case CBUUIDCharacteristicUserDescriptionString.uppercased():
            return "Characteristic User Description"
        case CBUUIDClientCharacteristicConfigurationString.uppercased():
            return "Client Characteristic Configuration"
        case CBUUIDServerCharacteristicConfigurationString.uppercased():
            return "Server Characteristic Configuration"
        case CBUUIDCharacteristicFormatString.uppercased():
            return "Characteristic Format"
        case CBUUIDCharacteristicAggregateFormatString.uppercased():
            return "Characteristic Aggregate Format"
        default:
            return uuid.uuidString
        }
    }

    private func descriptorDetails(for descriptor: CBDescriptor) -> String {
        var lines = [
            "Descriptor: \(descriptorDisplayName(for: descriptor.uuid))",
            "UUID: \(descriptor.uuid.uuidString)"
        ]
        if let characteristic = descriptor.characteristic {
            lines.insert("Characteristic UUID: \(characteristic.uuid.uuidString)", at: 0)
            if let service = characteristic.service {
                lines.insert("Service: \(serviceDisplayName(for: service.uuid))", at: 0)
            }
        }
        return lines.joined(separator: "\n")
    }

    private func descriptorValueSummary(for descriptor: CBDescriptor) -> String {
        guard let value = descriptor.value else { return "Value: empty" }
        if let string = value as? String {
            return "Value: \(string)"
        }
        if let number = value as? NSNumber {
            return "Value: \(number)"
        }
        if let data = value as? Data {
            return "data: \(hexValueString(for: data)) (hex)"
        }
        return "Value: \(String(describing: value))"
    }

    private func characteristicPropertiesLabel(for characteristic: CBCharacteristic) -> String {
        let properties = characteristic.properties
        var parts: [String] = []
        if properties.contains(.broadcast) { parts.append("Broadcast") }
        if properties.contains(.read) { parts.append("Read") }
        if properties.contains(.writeWithoutResponse) { parts.append("Write Without Response") }
        if properties.contains(.write) { parts.append("Write") }
        if properties.contains(.notify) { parts.append("Notify") }
        if properties.contains(.indicate) { parts.append("Indicate") }
        if properties.contains(.authenticatedSignedWrites) { parts.append("Authenticated Signed Writes") }
        if properties.contains(.extendedProperties) { parts.append("Extended Properties") }
        return parts.isEmpty ? "None" : parts.joined(separator: ", ")
    }

    private func characteristicDetails(for characteristic: CBCharacteristic) -> String {
        var lines = [
            "Properties: \(characteristicPropertiesLabel(for: characteristic))",
            "UUID: \(characteristic.uuid.uuidString)"
        ]
        if let service = characteristic.service {
            let serviceName = serviceDisplayName(for: service.uuid)
            lines.insert("Service: \(serviceName)", at: 0)
        }
        return lines.joined(separator: "\n")
    }

    private func otaCharacteristicDetails(for characteristic: CBCharacteristic) -> String {
        var lines = [
            "Service: OTA Service",
            "Properties: \(characteristicPropertiesLabel(for: characteristic))",
            "UUID: \(characteristic.uuid.uuidString)"
        ]
        if let service = characteristic.service {
            lines[0] = "Service: \(serviceDisplayName(for: service.uuid))"
        }
        return lines.joined(separator: "\n")
    }
}
