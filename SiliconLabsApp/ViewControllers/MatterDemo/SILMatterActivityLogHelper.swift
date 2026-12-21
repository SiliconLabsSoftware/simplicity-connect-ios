//
//  SILMatterActivityLogHelper.swift
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//

import Foundation

@objcMembers
final class SILMatterActivityLogHelper: NSObject {

    @objc(SILMatterCommissioningTransport)
    enum CommissioningTransport: Int {
        case wifi = 0
        case thread = 1
        case unknown = 2

        var label: String {
            switch self {
            case .wifi: return "Wi-Fi"
            case .thread: return "Thread"
            case .unknown: return "Unknown"
            }
        }

        static func from(label: String?) -> CommissioningTransport {
            guard let label else { return .unknown }
            switch SILMatterDemoConfiguration.sanitizedTransportLabel(label) {
            case "Wi-Fi": return .wifi
            case "Thread": return .thread
            default: return .unknown
            }
        }
    }

    @objc(commissioningTransportFromLabel:)
    static func commissioningTransport(fromLabel label: String?) -> CommissioningTransport {
        CommissioningTransport.from(label: label)
    }

    private var logger: SILDemoLogger?
    private var isSessionActive = false
    private var didLogSessionStart = false
    private var loggedCommissioningGuideSteps = Set<Int>()
    private var loggedCommissioningGuideStepFailures = Set<Int>()
    private var pendingCommissioningGuideStepDetails: [Int: String] = [:]
    private var lastCommittedCommissioningGuideStep = 0
    private var didLogQRPayloadParsed = false
    private var activeSubDemoLabel = ""
    private var activeCommissioningTransport: CommissioningTransport = .unknown
    private var activeDeviceType = ""
    private var lastPersistedAirQualityValue = -1
    private var lastLiveAirQualityLogTime = Date.distantPast
    private let liveAirQualityLogInterval: TimeInterval = 5.0
    private static let liveAirQualityAggregateKey = "matter_air_quality_live"

    // Multiple Sensor (device type 263) live tracking
    private var lastLoggedOccupancyRaw = -1
    private var lastLoggedTemperatureHundredths = Int.min
    private var lastLoggedHumidityHundredths = Int.min
    private var lastLoggedTemperatureMinHundredths = Int.min
    private var lastLoggedTemperatureMaxHundredths = Int.min
    private var lastLoggedHumidityMinHundredths = Int.min
    private var lastLoggedHumidityMaxHundredths = Int.min
    private var lastLiveTemperatureLogTime = Date.distantPast
    private var lastLiveHumidityLogTime = Date.distantPast
    private let liveMultipleSensorLogInterval: TimeInterval = 5.0
    private static let liveMultipleSensorTempAggregateKey = "matter_multiple_sensor_temp"
    private static let liveMultipleSensorHumidityAggregateKey = "matter_multiple_sensor_humidity"
    private static let liveOccupancyAggregateKey = "matter_multiple_sensor_occupancy"

    func startSession() {
        logger = SILDemoActivityLogService.shared.startSession(
            demoName: SILMatterDemoConfiguration.demoName,
            demoLabel: SILMatterDemoConfiguration.demoLabel
        )
        isSessionActive = true
        didLogSessionStart = false
        activeSubDemoLabel = SILMatterDemoConfiguration.demoLabel
        activeCommissioningTransport = .unknown
        activeDeviceType = ""
        resetCommissioningGuideStepTracking()
    }

    func resetCommissioningGuideStepTracking() {
        loggedCommissioningGuideSteps.removeAll()
        loggedCommissioningGuideStepFailures.removeAll()
        pendingCommissioningGuideStepDetails.removeAll()
        lastCommittedCommissioningGuideStep = 0
        didLogQRPayloadParsed = false
    }

    func updateSubDemoLabel(deviceType: String, transport: CommissioningTransport? = nil) {
        if !deviceType.isEmpty {
            activeDeviceType = deviceType
        }
        let resolvedTransport = transport ?? activeCommissioningTransport
        let label: String
        if resolvedTransport != .unknown {
            label = SILMatterDemoConfiguration.sessionLabel(transportLabel: resolvedTransport.label,
                                                            deviceType: deviceType)
        } else {
            label = SILMatterDemoConfiguration.label(forDeviceType: deviceType)
        }
        applySessionLabel(label)
    }

    @objc(updateSubDemoLabelWithDeviceType:commissioningTransport:)
    func updateSubDemoLabel(deviceType: String, commissioningTransport: String?) {
        let transport = Self.commissioningTransport(fromLabel: commissioningTransport)
        if transport != .unknown {
            activeCommissioningTransport = transport
        }
        updateSubDemoLabel(deviceType: deviceType, transport: transport != .unknown ? transport : nil)
    }

    @objc(updateCommissioningSessionLabelWithTransport:)
    func updateCommissioningSessionLabel(transport: CommissioningTransport) {
        activeCommissioningTransport = transport
        let label = SILMatterDemoConfiguration.commissioningSessionLabel(transportLabel: transport.label)
        applySessionLabel(label)
    }

    private func applySessionLabel(_ label: String, force: Bool = false) {
        guard force || label != activeSubDemoLabel else { return }
        activeSubDemoLabel = label
        SILDemoActivityLogService.shared.updateCurrentSessionDemoLabel(label)
    }

    private func finalizeSessionLabelBeforeEnd() {
        var transport = activeCommissioningTransport
        if transport == .unknown {
            transport = inferredTransportFromActivityLogs() ?? .unknown
        }

        let deviceType = activeDeviceType.isEmpty ? (inferredDeviceTypeFromActivityLogs() ?? "") : activeDeviceType

        if transport != .unknown, !deviceType.isEmpty {
            applySessionLabel(
                SILMatterDemoConfiguration.sessionLabel(transportLabel: transport.label, deviceType: deviceType),
                force: true
            )
            return
        }

        if transport != .unknown, activeSubDemoLabel.localizedCaseInsensitiveContains("commission") {
            applySessionLabel(
                SILMatterDemoConfiguration.commissioningSessionLabel(transportLabel: transport.label),
                force: true
            )
        }
    }

    private func inferredTransportFromActivityLogs() -> CommissioningTransport? {
        guard let sessionId = SILDemoActivityLogService.shared.currentSessionId else { return nil }
        let entries = SILDemoActivityLogService.shared.entries(forSession: sessionId)
        for entry in entries.reversed() {
            let blob = [entry.logTitle, entry.logSubtitle, entry.logDescription]
                .compactMap { $0 }
                .joined(separator: "\n")
            if blob.contains("Commissioned via: Wi-Fi") || blob.contains("Transport: Wi-Fi") {
                return .wifi
            }
            if blob.contains("Commissioned via: Thread") || blob.contains("Transport: Thread") {
                return .thread
            }
        }
        return nil
    }

    private func inferredDeviceTypeFromActivityLogs() -> String? {
        guard let sessionId = SILDemoActivityLogService.shared.currentSessionId else { return nil }
        let entries = SILDemoActivityLogService.shared.entries(forSession: sessionId)
        for entry in entries.reversed() {
            let blob = [entry.logTitle, entry.logSubtitle, entry.logDescription]
                .compactMap { $0 }
                .joined(separator: "\n")
            if let deviceType = extractDeviceTypeID(from: blob) {
                return deviceType
            }
        }
        return nil
    }

    private func extractDeviceTypeID(from text: String) -> String? {
        let pattern = #"Device Type: (\d+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.numberOfRanges > 1,
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }

    private func markCommissioningFailedIfNeeded() {
        guard activeCommissioningTransport != .unknown else { return }
        updateCommissioningSessionLabel(transport: activeCommissioningTransport)
    }

    func endSession(reason: String) {
        guard isSessionActive else { return }
        SILDemoActivityLogService.shared.flushLiveSessionToRealmNow()
        finalizeSessionLabelBeforeEnd()
        isSessionActive = false
        logger = nil
        SILDemoActivityLogService.shared.endCurrentSession(reason: reason)
    }

    // MARK: - Session

    func logDemoStarted() {
        guard isSessionActive else { return }
        if didLogSessionStart { return }
        didLogSessionStart = true
        logInfo(title: "Demo Started", source: .central, details: "Triggered by: App")
    }

    func logDemoStopped() {
        logInfo(title: "Demo Stopped",
                source: .central,
                details: "Session ended with Matter Demo")
    }

    func logIOSVersionBelowMinimum(requiredVersion: String) {
        logWarning(title: "iOS Version Below Minimum",
                   source: .system,
                   details: "QR scanner requires iOS >= \(requiredVersion)")
    }

    // MARK: - QR scanning

    func logCommissioningScreenOpened() {
        logInfo(title: "Commissioning Screen Opened",
                source: .central,
                details: "Triggered by: App")
    }

    func logQRScannerStarted() {
        logInfo(title: "QR Scanner Started",
                source: .central,
                details: """
                Triggered by: App
                Input method: Camera
                Metadata type: QR Code
                """)
    }

    func logQRScannerFailed(reason: String) {
        logError(title: "QR Scanner Failed",
                 source: .system,
                 details: reason)
    }

    func logQRCodeDetected(rawPayload: String) {
        logInfo(title: "QR Code Detected",
                source: .central,
                details: """
                Triggered by: App
                Raw payload: \(rawPayload)
                Payload length: \(rawPayload.count)
                """)
    }

    func logQRScannerStopped(reason: String) {
        logInfo(title: "QR Scanner Stopped",
                source: .central,
                details: "Reason: \(reason)")
    }

    func logQRScannerRestarted() {
        logInfo(title: "QR Scanner Restarted",
                source: .central,
                details: "Reason: Retry after error or cancel")
    }

    func logQRPayloadParseStarted(inputMethod: String) {
        logInfo(title: "QR Payload Parse Started",
                source: .central,
                details: "Input method: \(inputMethod)")
    }

    func logQRPayloadParsed(inputMethod: String,
                            rawPayload: String,
                            version: String,
                            vendorID: String,
                            productID: String,
                            discriminator: String,
                            setupPIN: String,
                            discoveryCapabilities: String,
                            commissioningFlow: String) {
        guard !didLogQRPayloadParsed else { return }
        didLogQRPayloadParsed = true

        logInfo(title: "\(inputMethod) QR Payload Parsed",
                source: .central,
                details: """
                Triggered by: App
                Input method: \(inputMethod)
                Raw payload: \(rawPayload)
                Version: \(version)
                Vendor ID: \(vendorID)
                Product ID: \(productID)
                Discriminator: \(discriminator)
                Setup PIN: \(Self.maskedSetupPIN(setupPIN))
                Discovery Capabilities: \(discoveryCapabilities)
                Commissioning Flow: \(commissioningFlow)
                """)
    }

    func logQRPayloadParseFailed(inputMethod: String, reason: String) {
        logError(title: "QR Payload Parse Failed",
                 source: .system,
                 details: """
                 Input method: \(inputMethod)
                 Reason: \(reason)
                 """)
    }

    func logQRInfoConfirmed() {
        logInfo(title: "QR Info Confirmed",
                source: .central,
                details: "Triggered by: App")
    }

    func logQRInfoCancelled() {
        logInfo(title: "QR Info Cancelled",
                source: .central,
                details: "Triggered by: App")
    }

    func logSoftAPRendezvousDetected(ssid: String) {
        logInfo(title: "SoftAP Wi-Fi Network Detected",
                source: .peripheral,
                details: """
                Discovery: SoftAP
                SSID: \(ssid)
                """)
    }

    // MARK: - Network mode / credentials

    func logNetworkModeSelected(transport: CommissioningTransport) {
        updateCommissioningSessionLabel(transport: transport)
        logInfo(title: "Network Mode Selected",
                source: .central,
                details: """
                Triggered by: App
                Transport: \(transport.label)
                """)
    }

    func logNetworkModeSelectionCancelled() {
        logInfo(title: "Network Mode Selection Cancelled",
                source: .central,
                details: "Triggered by: App")
    }

    func logWiFiCredentialsSubmitted(ssid: String, passwordProvided: Bool) {
        logInfo(title: "Wi-Fi Credentials Submitted",
                source: .central,
                details: """
                Triggered by: App
                Transport: Wi-Fi
                SSID: \(ssid)
                Password: \(passwordProvided ? "*******" : "Not provided")
                """)
    }

    func logWiFiCredentialsCancelled() {
        logInfo(title: "Wi-Fi Credentials Cancelled",
                source: .central,
                details: "Triggered by: App")
    }

    func logThreadDatasetSubmitted(byteCount: Int, hexPreview: String) {
        logInfo(title: "Thread Dataset Submitted",
                source: .central,
                details: """
                Triggered by: App
                Transport: Thread
                Dataset length: \(byteCount) bytes
                Hex preview: \(hexPreview)
                """)
    }

    func logThreadDatasetCancelled() {
        logInfo(title: "Thread Dataset Cancelled",
                source: .central,
                details: "Triggered by: App")
    }

    // MARK: - Silicon Labs commissioning guide steps
    // Reference: https://siliconlabs.github.io/matter/2.1.0-1.1/general/COMMISSIONING.html#overview

    @objc(SILMatterCommissioningGuideStep)
    enum CommissioningGuideStep: Int {
        case deviceInCommissioningMode = 1
        case scanQRCode = 2
        case bleConnectionSetup = 3
        case paseSessionEstablished = 4
        case deviceAttestationAndCompliance = 5
        case operationalCertificateAndACL = 6
        case operationalNetworkConfiguration = 7
        case deviceJoinsOperationalNetwork = 8
        case deviceDiscoveredViaSRP = 9
        case caseSessionCommissioningComplete = 10

        var title: String {
            switch self {
            case .deviceInCommissioningMode: return "Device in Commissioning Mode"
            case .scanQRCode: return "Scan QR Code"
            case .bleConnectionSetup: return "BLE Connection Setup"
            case .paseSessionEstablished: return "PASE Session Established"
            case .deviceAttestationAndCompliance: return "Device Attestation and Compliance"
            case .operationalCertificateAndACL: return "Operational Certificate and ACL"
            case .operationalNetworkConfiguration: return "Operational Network Configuration"
            case .deviceJoinsOperationalNetwork: return "Device Joins Operational Network"
            case .deviceDiscoveredViaSRP: return "Device Discovered via SRP"
            case .caseSessionCommissioningComplete: return "CASE Session / Commissioning Complete"
            }
        }

        var summary: String {
            switch self {
            case .deviceInCommissioningMode:
                return "The Matter device enters commissioning mode (Standard on power-up or User-Directed by the user)."
            case .scanQRCode:
                return "The administrator scans the device QR code. The QR payload acts as the passcode for a secured BLE connection."
            case .bleConnectionSetup:
                return "BLE beaconing and connection are established between the phone and the Matter device for commissioning data exchange."
            case .paseSessionEstablished:
                return "Password-Authenticated Session Establishment (PASE) secures the commissioning channel using the setup passcode."
            case .deviceAttestationAndCompliance:
                return "The administrator validates the device manufacturer certificate and compliance status (Distributed Compliance Ledger / attestation)."
            case .operationalCertificateAndACL:
                return "The operational certificate is installed on the device and the Access Control List (ACL) is configured."
            case .operationalNetworkConfiguration:
                return "Operational network credentials are configured (Wi-Fi SSID/password or Thread operational dataset)."
            case .deviceJoinsOperationalNetwork:
                return "The device joins the operational network using the configured Wi-Fi or Thread parameters."
            case .deviceDiscoveredViaSRP:
                return "After joining the network, the device becomes discoverable through Service Registration Protocol (SRP)."
            case .caseSessionCommissioningComplete:
                return "Certification Authorized Session Establishment (CASE) completes and the device is commissioned on the Matter fabric."
            }
        }
    }

    @objc(commissioningFlowLabelFor:)
    static func commissioningFlowLabel(for value: Int) -> String {
        switch value {
        case 0: return "Standard (commissioning on power-up)"
        case 1: return "User-Directed (commissioning initiated by user)"
        case 2: return "Custom"
        default: return "Flow \(value)"
        }
    }

    func logCommissioningGuideStep(_ step: CommissioningGuideStep, details: String) {
        let stepValue = step.rawValue
        guard !loggedCommissioningGuideSteps.contains(stepValue) else { return }

        pendingCommissioningGuideStepDetails[stepValue] = details
        flushPendingCommissioningGuideSteps()
    }

    func logCommissioningGuideStepFailed(_ step: CommissioningGuideStep, reason: String) {
        let stepValue = step.rawValue
        guard !loggedCommissioningGuideStepFailures.contains(stepValue) else { return }

        loggedCommissioningGuideStepFailures.insert(stepValue)
        pendingCommissioningGuideStepDetails.removeValue(forKey: stepValue)
        commitCommissioningGuideStepFailure(step, reason: reason)
    }

    private func flushPendingCommissioningGuideSteps() {
        while true {
            let nextStepValue = lastCommittedCommissioningGuideStep + 1
            guard let nextStep = CommissioningGuideStep(rawValue: nextStepValue),
                  let nextDetails = pendingCommissioningGuideStepDetails[nextStepValue] else {
                break
            }
            pendingCommissioningGuideStepDetails.removeValue(forKey: nextStepValue)
            commitCommissioningGuideStep(nextStep, details: nextDetails)
        }
    }

    private func commitCommissioningGuideStep(_ step: CommissioningGuideStep, details: String) {
        loggedCommissioningGuideSteps.insert(step.rawValue)
        lastCommittedCommissioningGuideStep = max(lastCommittedCommissioningGuideStep, step.rawValue)

        let title = "Commissioning Step \(step.rawValue) — \(step.title)"
        NSLog("[Matter Activity Log] %@", title)
        NSLog("[Matter Activity Log] %@", step.summary)
        if !details.isEmpty {
            NSLog("[Matter Activity Log] %@", details)
        }
        logInfo(title: title,
                source: .central,
                details: """
                Step summary: \(step.summary)
                \(details)
                """)
    }

    private func commitCommissioningGuideStepFailure(_ step: CommissioningGuideStep, reason: String) {
        let title = "Commissioning Step \(step.rawValue) Failed — \(step.title)"
        NSLog("[Matter Activity Log] %@", title)
        NSLog("[Matter Activity Log] %@", step.summary)
        NSLog("[Matter Activity Log] Reason: %@", reason)
        logError(title: title,
                 source: .system,
                 details: """
                 Step summary: \(step.summary)
                 Reason: \(reason)
                 """)
        markCommissioningFailedIfNeeded()
    }

    // MARK: - Commissioning

    func logBLEPairingStarted(deviceId: UInt64) {
        logInfo(title: "BLE Pairing Started",
                source: .central,
                details: """
                Triggered by: App
                Device ID: \(deviceId)
                Connection: BLE
                """)
    }

    func logBLEPairingFailed(reason: String) {
        markCommissioningFailedIfNeeded()
        logError(title: "BLE Pairing Failed",
                 source: .system,
                 details: reason)
    }

    func logCommissioningSessionEstablished(sessionTransport: String) {
        logInfo(title: "Commissioning Session Established",
                source: .peripheral,
                details: "Session transport: \(sessionTransport)")
    }

    func logCommissioningSessionFailed(reason: String) {
        markCommissioningFailedIfNeeded()
        logError(title: "Commissioning Session Failed",
                 source: .system,
                 details: reason)
    }

    func logNetworkCredentialsSent(transport: CommissioningTransport, ssid: String?, datasetByteCount: Int) {
        var details = """
        Triggered by: App
        Transport: \(transport.label)
        """
        if let ssid, !ssid.isEmpty {
            details += "\nSSID: \(ssid)"
        }
        if datasetByteCount > 0 {
            details += "\nDataset length: \(datasetByteCount) bytes"
        }
        logInfo(title: "Network Credentials Sent",
                source: .central,
                details: details)
    }

    func logNetworkCommissionFailed(deviceId: UInt64, reason: String) {
        markCommissioningFailedIfNeeded()
        logError(title: "Network Commission Failed",
                 source: .system,
                 details: """
                 Device ID: \(deviceId)
                 Reason: \(reason)
                 """)
    }

    func logCommissioningStatus(_ status: Int) {
        logInfo(title: "Commissioning Status Update",
                source: .peripheral,
                details: "Status: \(Self.commissioningStatusLabel(status)) (\(status))")
    }

    func logCommissioningStatusUpdate(status: Int,
                                      phase: String,
                                      transport: CommissioningTransport,
                                      deviceId: UInt64,
                                      vendorId: String?,
                                      productId: String?,
                                      discriminator: String?,
                                      ssid: String?,
                                      threadDatasetBytes: Int,
                                      networkCredentialsSent: Bool,
                                      attestationFailed: Bool,
                                      lastErrorDomain: String?,
                                      lastErrorCode: Int,
                                      lastErrorDescription: String?) {
        let details = Self.commissioningStatusDetails(
            status: status,
            phase: phase,
            transport: transport,
            deviceId: deviceId,
            vendorId: vendorId,
            productId: productId,
            discriminator: discriminator,
            ssid: ssid,
            threadDatasetBytes: threadDatasetBytes,
            networkCredentialsSent: networkCredentialsSent,
            attestationFailed: attestationFailed,
            lastErrorDomain: lastErrorDomain,
            lastErrorCode: lastErrorCode,
            lastErrorDescription: lastErrorDescription
        )

        switch status {
        case 1:
            logInfo(title: "Commissioning Status Update", source: .peripheral, details: details)
        case 2, 0:
            markCommissioningFailedIfNeeded()
            logError(title: "Commissioning Failed", source: .system, details: details)
        default:
            logWarning(title: "Commissioning Status Update", source: .peripheral, details: details)
        }
    }

    func logCommissioningFailed(reason: String) {
        markCommissioningFailedIfNeeded()
        logError(title: "Commissioning Failed",
                 source: .system,
                 details: reason)
    }

    func logDeviceAttestationFailed(reason: String) {
        logWarning(title: "Device Attestation Failed",
                   source: .peripheral,
                   details: reason)
    }

    func logDeviceAttestationUserChoice(continuePairing: Bool) {
        logInfo(title: "Device Attestation User Choice",
                source: .central,
                details: "Continue pairing: \(continuePairing ? "Yes" : "No")")
    }

    func logCommissioningComplete(nodeId: UInt64) {
        logInfo(title: "Commissioning Complete",
                source: .peripheral,
                details: "Node ID: \(nodeId)")
    }

    func logCommissioningCompleteFailed(reason: String) {
        markCommissioningFailedIfNeeded()
        logError(title: "Commissioning Complete Failed",
                 source: .system,
                 details: reason)
    }

    func logProductIdentityRead(vendorID: String, productID: String) {
        logInfo(title: "Product Identity Read",
                source: .peripheral,
                details: "Vendor ID: \(vendorID)\nProduct ID: \(productID)")
    }

    func logProductIdentityFailed() {
        logError(title: "Product Identity Failed",
                 source: .system,
                 details: "Vendor ID and Product ID are zero")
    }

    func logDescriptorReadStarted(nodeId: UInt64) {
        logInfo(title: "Descriptor Read Started",
                source: .central,
                details: "Node ID: \(nodeId)")
    }

    func logDescriptorReadFailed(reason: String) {
        logError(title: "Descriptor Read Failed",
                 source: .system,
                 details: reason)
    }

    func logDeviceTypeDiscovered(deviceType: String, deviceTypeName: String) {
        updateSubDemoLabel(deviceType: deviceType,
                           transport: activeCommissioningTransport != .unknown ? activeCommissioningTransport : nil)
        logInfo(title: "Device Type Discovered",
                source: .peripheral,
                details: """
                Device Type: \(deviceType)
                Name: \(deviceTypeName)
                """)
    }

    func logDeviceConnectionFailed(reason: String) {
        logError(title: "Device Connection Failed",
                 source: .system,
                 details: reason)
    }

    func logDeviceSaved(nodeId: UInt64, title: String, deviceType: String, transport: CommissioningTransport) {
        activeCommissioningTransport = transport
        updateSubDemoLabel(deviceType: deviceType, transport: transport)
        logInfo(title: "Device Saved",
                source: .central,
                details: """
                Triggered by: App
                Node ID: \(nodeId)
                Title: \(title)
                Device Type: \(deviceType)
                Commissioned via: \(transport.label)
                """)
    }

    func logCommissioningCancelled() {
        logInfo(title: "Commissioning Cancelled",
                source: .central,
                details: "Triggered by: App")
    }

    // MARK: - Cluster control (all Matter sub-demos)

    @objc(controlScreenTitleForDeviceType:)
    static func controlScreenTitle(forDeviceType typeId: String) -> String {
        SILMatterDemoConfiguration.controlScreenTitle(forDeviceType: typeId)
    }

    func logClusterControlOpened(screenTitle: String,
                                 deviceName: String,
                                 nodeId: UInt64,
                                 deviceType: String,
                                 transport: CommissioningTransport) {
        activeCommissioningTransport = transport
        updateSubDemoLabel(deviceType: deviceType, transport: transport)
        logInfo(title: "\(screenTitle) Opened",
                source: .central,
                details: """
                Triggered by: App
                Device: \(deviceName)
                Node ID: \(nodeId)
                Device Type: \(deviceType) (\(Self.deviceTypeName(for: deviceType)))
                Commissioned via: \(transport.label)
                """)
    }

    func logClusterControlClosed(screenTitle: String) {
        logInfo(title: "\(screenTitle) Closed",
                source: .central,
                details: "Triggered by: App")
    }

    func logMatterDeviceDisconnected(nodeId: UInt64, reason: String) {
        logWarning(title: "Matter Device Disconnected",
                   source: .peripheral,
                   details: """
                   Node ID: \(nodeId)
                   Reason: \(reason)
                   """)
    }

    func logClusterAttributeRead(cluster: String,
                               attribute: String,
                               value: String,
                               endpoint: Int,
                               error: String?) {
        if let error, !error.isEmpty {
            logError(title: "\(cluster) Read Failed",
                     source: .system,
                     details: """
                     Attribute: \(attribute)
                     Endpoint: \(endpoint)
                     Error: \(error)
                     """)
            return
        }
        logInfo(title: "\(cluster) State Received",
                source: .peripheral,
                details: """
                Source: Read
                Attribute: \(attribute)
                Value: \(value)
                Endpoint: \(endpoint)
                """)
    }

    func logClusterCommandSent(cluster: String, command: String, endpoint: Int, details: String?) {
        var body = """
        Triggered by: App
        Cluster: \(cluster)
        Command: \(command)
        Endpoint: \(endpoint)
        """
        if let details, !details.isEmpty {
            body += "\n\(details)"
        }
        logInfo(title: "\(cluster) Command Sent", source: .central, details: body)
    }

    func logClusterCommandResponse(cluster: String, command: String, success: Bool, error: String?) {
        logClusterCommandResponse(cluster: cluster, command: command, success: success, error: error, details: nil)
    }

    @objc(logClusterCommandResponseWithCluster:command:success:error:details:)
    func logClusterCommandResponse(cluster: String, command: String, success: Bool, error: String?, details: String?) {
        if success {
            var body = """
            Command: \(command)
            Result: Success
            """
            if let details, !details.isEmpty {
                body += "\n\(details)"
            }
            logInfo(title: "\(cluster) Command Response",
                    source: .peripheral,
                    details: body)
            return
        }
        var body = """
        Command: \(command)
        Error: \(error ?? "Unknown")
        """
        if let details, !details.isEmpty {
            body += "\n\(details)"
        }
        logError(title: "\(cluster) Command Failed",
                 source: .system,
                 details: body)
    }

    func logClusterSubscriptionStarted(cluster: String, attribute: String, endpoint: Int) {
        logInfo(title: "\(cluster) Subscription Started",
                source: .central,
                details: """
                Attribute: \(attribute)
                Endpoint: \(endpoint)
                """)
    }

    func logClusterSubscriptionReport(cluster: String, attribute: String, value: String, endpoint: Int) {
        logInfo(title: "\(cluster) State Received",
                source: .peripheral,
                details: """
                Source: Subscription
                Attribute: \(attribute)
                Value: \(value)
                Endpoint: \(endpoint)
                """)
    }

    /// Range Hood fan state from FanControl subscription (matches demo activity log format).
    @objc(logRangeHoodFanStateReceivedWithState:endpoint:)
    func logRangeHoodFanStateReceived(state: String, endpoint: Int) {
        logInfo(title: "Fan State Received",
                source: .peripheral,
                details: """
                Source: Subscription
                State: \(state)
                Cluster: Fan Control
                Endpoint: \(endpoint)
                """)
    }

    func logClusterUserAction(title: String, details: String) {
        logInfo(title: title, source: .central, details: details)
    }

    private func ovenModeDisplayName(name: String, modeId: NSNumber) -> String {
        let modeName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if modeName.isEmpty {
            return "Mode \(modeId)"
        }
        return "\(modeName) (\(modeId))"
    }

    /// User-selected OvenMode, including the human-readable mode name.
    @objc(logOvenModeChangedWithName:modeId:)
    func logOvenModeChanged(name: String, modeId: NSNumber) {
        let displayName = ovenModeDisplayName(name: name, modeId: modeId)
        logInfo(title: "Oven Mode: \(displayName)",
                source: .central,
                details: """
                Triggered by: App
                Cluster: OvenMode
                Command: ChangeToMode
                Mode: \(displayName)
                """)
    }

    /// Current OvenMode reported by the device.
    @objc(logOvenCurrentModeWithName:modeId:)
    func logOvenCurrentMode(name: String, modeId: NSNumber) {
        let displayName = ovenModeDisplayName(name: name, modeId: modeId)
        logInfo(title: "Oven Mode: \(displayName)",
                source: .peripheral,
                details: """
                Cluster: OvenMode
                Attribute: CurrentMode
                Mode: \(displayName)
                """)
    }

    /// Oven ↔ Range Hood binding / unbinding (ACL + Binding cluster).
    @objc(logOvenRangeHoodBindingWithBound:ovenNodeId:rangeHoodNodeId:success:error:)
    func logOvenRangeHoodBinding(bound: Bool,
                                 ovenNodeId: UInt64,
                                 rangeHoodNodeId: UInt64,
                                 success: Bool,
                                 error: String?) {
        let action = bound ? "Bind" : "Unbind"
        if success {
            logInfo(title: bound ? "Oven Bound to Range Hood" : "Oven Unbound from Range Hood",
                    source: .central,
                    details: """
                    Triggered by: App
                    Action: \(action)
                    Oven Node ID: \(ovenNodeId)
                    Range Hood Node ID: \(rangeHoodNodeId)
                    Result: Success
                    """)
            return
        }
        logError(title: bound ? "Oven Bind to Range Hood Failed" : "Oven Unbind from Range Hood Failed",
                 source: .system,
                 details: """
                 Action: \(action)
                 Oven Node ID: \(ovenNodeId)
                 Range Hood Node ID: \(rangeHoodNodeId)
                 Error: \(error ?? "Unknown")
                 """)
    }

    /// Automatic fan/light control of a bound Range Hood when Oven turns on/off.
    @objc(logBoundRangeHoodControlWithOvenOn:rangeHoodNodeId:)
    func logBoundRangeHoodControl(ovenOn: Bool, rangeHoodNodeId: UInt64) {
        let state = ovenOn ? "ON" : "OFF"
        logInfo(title: "Bound Range Hood Control \(state)",
                source: .central,
                details: """
                Triggered by: Oven OnOff
                Range Hood Node ID: \(rangeHoodNodeId)
                Fan: \(state)
                Light: \(state)
                """)
    }

    @objc(airQualityLabelForValue:)
    static func airQualityLabel(forValue value: Int) -> String {
        switch value {
        case 1: return "Good Quality"
        case 2: return "Poor Quality"
        case 3: return "Fair Quality"
        case 4: return "Moderate Quality"
        case 5: return "Very Poor Quality"
        case 6: return "Extremely Poor Quality"
        default: return "Unknown Quality"
        }
    }

    @objc(resetLiveAirQualityTracking)
    func resetLiveAirQualityTracking() {
        lastPersistedAirQualityValue = -1
        lastLiveAirQualityLogTime = .distantPast
    }

    @objc(logLiveAirQualityWithValue:endpoint:nodeId:)
    func logLiveAirQuality(value: Int, endpoint: Int, nodeId: UInt64) {
        guard isSessionActive else { return }

        let label = Self.airQualityLabel(forValue: value)
        let title = "\(label) - \(value)"
        let details = """
        Source: Subscription
        Cluster: AirQuality
        Attribute: AirQuality
        Quality: \(label)
        Raw Value: \(value)
        Endpoint: \(endpoint)
        Node ID: \(nodeId)
        """

        let now = Date()
        let valueChanged = value != lastPersistedAirQualityValue
        let intervalElapsed = now.timeIntervalSince(lastLiveAirQualityLogTime) >= liveAirQualityLogInterval
        guard valueChanged || intervalElapsed else { return }

        lastLiveAirQualityLogTime = now
        logInfo(title: title,
                source: .peripheral,
                details: details,
                aggregateKey: Self.liveAirQualityAggregateKey)

        if valueChanged {
            if lastPersistedAirQualityValue != -1 {
                logInfo(title: title, source: .peripheral, details: details)
            }
            lastPersistedAirQualityValue = value
        }
    }

    // MARK: - Multiple Sensor (Occupancy + Temperature + Humidity)

    @objc(resetLiveMultipleSensorTracking)
    func resetLiveMultipleSensorTracking() {
        lastLoggedOccupancyRaw = -1
        lastLoggedTemperatureHundredths = Int.min
        lastLoggedHumidityHundredths = Int.min
        lastLoggedTemperatureMinHundredths = Int.min
        lastLoggedTemperatureMaxHundredths = Int.min
        lastLoggedHumidityMinHundredths = Int.min
        lastLoggedHumidityMaxHundredths = Int.min
        lastLiveTemperatureLogTime = .distantPast
        lastLiveHumidityLogTime = .distantPast
    }

    @objc(logMultipleSensorConnectingWithNodeId:endpoint:)
    func logMultipleSensorConnecting(nodeId: UInt64, endpoint: Int) {
        logInfo(title: "Connecting to Matter Device",
                source: .central,
                details: """
                Triggered by: App
                Action: Descriptor DeviceList read
                Node ID: \(nodeId)
                Endpoint: \(endpoint)
                Device Type: 263 (Multiple Sensor)
                """)
    }

    @objc(logMultipleSensorSubscriptionStartedWithEndpoint:nodeId:minInterval:maxInterval:)
    func logMultipleSensorSubscriptionStarted(endpoint: Int,
                                              nodeId: UInt64,
                                              minInterval: Int,
                                              maxInterval: Int) {
        logInfo(title: "Multiple Sensor Subscription Started",
                source: .central,
                details: """
                Triggered by: App
                Node ID: \(nodeId)
                Endpoint: \(endpoint)
                Min Interval: \(minInterval)s
                Max Interval: \(maxInterval)s
                Clusters:
                - OccupancySensing (0x0406) / Occupancy
                - TemperatureMeasurement (0x0402) / MeasuredValue, MinMeasuredValue, MaxMeasuredValue
                - RelativeHumidityMeasurement (0x0405) / MeasuredValue, MinMeasuredValue, MaxMeasuredValue
                Units: Temperature & Humidity raw values are hundredths (°C / %RH)
                """)
    }

    @objc(logMultipleSensorOccupancyWithRawValue:endpoint:nodeId:isSubscription:error:)
    func logMultipleSensorOccupancy(rawValue: Int,
                                    endpoint: Int,
                                    nodeId: UInt64,
                                    isSubscription: Bool,
                                    error: String?) {
        guard isSessionActive else { return }
        if let error, !error.isEmpty {
            logError(title: "Occupancy Read Failed",
                     source: .system,
                     details: """
                     Cluster: OccupancySensing (0x0406)
                     Attribute: Occupancy
                     Endpoint: \(endpoint)
                     Node ID: \(nodeId)
                     Error: \(error)
                     """)
            return
        }
        // Real-time Occupied / Unoccupied tracking (live + change history).
        logLiveOccupancyStatus(rawValue: rawValue, endpoint: endpoint, nodeId: nodeId, source: isSubscription ? "Subscription" : "Read")
    }

    /// Real-time occupancy status for Activity Log (mirrors Air Quality live tracking).
    @objc(logLiveOccupancyStatusWithRawValue:endpoint:nodeId:source:)
    func logLiveOccupancyStatus(rawValue: Int, endpoint: Int, nodeId: UInt64, source: String) {
        guard isSessionActive else { return }

        let occupied = (rawValue & 0x1) != 0
        let state = occupied ? "Occupied" : "Unoccupied"
        let previousOccupied: Bool? = lastLoggedOccupancyRaw == -1 ? nil : ((lastLoggedOccupancyRaw & 0x1) != 0)
        let previousState = previousOccupied.map { $0 ? "Occupied" : "Unoccupied" }
        let valueChanged = rawValue != lastLoggedOccupancyRaw

        var details = """
        Source: \(source)
        Cluster: OccupancySensing (0x0406)
        Attribute: Occupancy
        Status: \(state)
        Raw Bitmap: \(rawValue) (0x\(String(format: "%02X", rawValue & 0xFF)))
        Occupied Bit: \(occupied ? 1 : 0)
        Endpoint: \(endpoint)
        Node ID: \(nodeId)
        """
        if let previousState, previousState != state {
            details += "\nTransition: \(previousState) → \(state)"
        }

        let liveTitle = "Occupancy Status: \(state)"
        logInfo(title: liveTitle,
                source: .peripheral,
                details: details,
                aggregateKey: Self.liveOccupancyAggregateKey)

        guard valueChanged else { return }

        if let previousState, previousState != state {
            logInfo(title: "Occupancy Changed: \(previousState) → \(state)",
                    source: .peripheral,
                    details: details)
        } else {
            logInfo(title: liveTitle,
                    source: .peripheral,
                    details: details)
        }
        lastLoggedOccupancyRaw = rawValue
    }

    @objc(logLiveOccupancyStatusWithRawValue:endpoint:nodeId:)
    func logLiveOccupancyStatus(rawValue: Int, endpoint: Int, nodeId: UInt64) {
        logLiveOccupancyStatus(rawValue: rawValue, endpoint: endpoint, nodeId: nodeId, source: "Subscription")
    }

    @objc(logMultipleSensorTemperatureWithHundredths:endpoint:nodeId:isSubscription:error:)
    func logMultipleSensorTemperature(hundredths: Int,
                                      endpoint: Int,
                                      nodeId: UInt64,
                                      isSubscription: Bool,
                                      error: String?) {
        guard isSessionActive else { return }
        if let error, !error.isEmpty {
            logError(title: "Temperature Read Failed",
                     source: .system,
                     details: """
                     Cluster: TemperatureMeasurement (0x0402)
                     Attribute: MeasuredValue
                     Endpoint: \(endpoint)
                     Node ID: \(nodeId)
                     Error: \(error)
                     """)
            return
        }

        let celsius = Double(hundredths) / 100.0
        let display = String(format: "%.2f °C", celsius)
        let details = """
        Source: \(isSubscription ? "Subscription" : "Read")
        Cluster: TemperatureMeasurement (0x0402)
        Attribute: MeasuredValue
        Value: \(display)
        Raw (hundredths °C): \(hundredths)
        Endpoint: \(endpoint)
        Node ID: \(nodeId)
        """

        if !isSubscription {
            lastLoggedTemperatureHundredths = hundredths
            lastLiveTemperatureLogTime = Date()
            logInfo(title: "Temperature: \(display)", source: .peripheral, details: details)
            return
        }

        let now = Date()
        let valueChanged = hundredths != lastLoggedTemperatureHundredths
        let intervalElapsed = now.timeIntervalSince(lastLiveTemperatureLogTime) >= liveMultipleSensorLogInterval
        guard valueChanged || intervalElapsed else { return }

        lastLiveTemperatureLogTime = now
        logInfo(title: "Temperature: \(display)",
                source: .peripheral,
                details: details,
                aggregateKey: Self.liveMultipleSensorTempAggregateKey)
        if valueChanged {
            lastLoggedTemperatureHundredths = hundredths
        }
    }

    @objc(logMultipleSensorHumidityWithHundredths:endpoint:nodeId:isSubscription:error:)
    func logMultipleSensorHumidity(hundredths: Int,
                                   endpoint: Int,
                                   nodeId: UInt64,
                                   isSubscription: Bool,
                                   error: String?) {
        guard isSessionActive else { return }
        if let error, !error.isEmpty {
            logError(title: "Humidity Read Failed",
                     source: .system,
                     details: """
                     Cluster: RelativeHumidityMeasurement (0x0405)
                     Attribute: MeasuredValue
                     Endpoint: \(endpoint)
                     Node ID: \(nodeId)
                     Error: \(error)
                     """)
            return
        }

        let percent = Double(hundredths) / 100.0
        let display = String(format: "%.1f%%", percent)
        let details = """
        Source: \(isSubscription ? "Subscription" : "Read")
        Cluster: RelativeHumidityMeasurement (0x0405)
        Attribute: MeasuredValue
        Value: \(display)
        Raw (hundredths %RH): \(hundredths)
        Endpoint: \(endpoint)
        Node ID: \(nodeId)
        """

        if !isSubscription {
            lastLoggedHumidityHundredths = hundredths
            lastLiveHumidityLogTime = Date()
            logInfo(title: "Humidity: \(display)", source: .peripheral, details: details)
            return
        }

        let now = Date()
        let valueChanged = hundredths != lastLoggedHumidityHundredths
        let intervalElapsed = now.timeIntervalSince(lastLiveHumidityLogTime) >= liveMultipleSensorLogInterval
        guard valueChanged || intervalElapsed else { return }

        lastLiveHumidityLogTime = now
        logInfo(title: "Humidity: \(display)",
                source: .peripheral,
                details: details,
                aggregateKey: Self.liveMultipleSensorHumidityAggregateKey)
        if valueChanged {
            lastLoggedHumidityHundredths = hundredths
        }
    }

    @objc(logMultipleSensorTemperatureLimitsWithMinHundredths:maxHundredths:endpoint:nodeId:)
    func logMultipleSensorTemperatureLimits(minHundredths: NSNumber?,
                                            maxHundredths: NSNumber?,
                                            endpoint: Int,
                                            nodeId: UInt64) {
        guard isSessionActive else { return }
        var minChanged = false
        var maxChanged = false
        if let minHundredths {
            let value = minHundredths.intValue
            minChanged = value != lastLoggedTemperatureMinHundredths
            if minChanged { lastLoggedTemperatureMinHundredths = value }
        }
        if let maxHundredths {
            let value = maxHundredths.intValue
            maxChanged = value != lastLoggedTemperatureMaxHundredths
            if maxChanged { lastLoggedTemperatureMaxHundredths = value }
        }
        guard minChanged || maxChanged else { return }

        let minText = lastLoggedTemperatureMinHundredths == Int.min
            ? "--"
            : String(format: "%.1f °C (raw %d)", Double(lastLoggedTemperatureMinHundredths) / 100.0, lastLoggedTemperatureMinHundredths)
        let maxText = lastLoggedTemperatureMaxHundredths == Int.min
            ? "--"
            : String(format: "%.1f °C (raw %d)", Double(lastLoggedTemperatureMaxHundredths) / 100.0, lastLoggedTemperatureMaxHundredths)
        logInfo(title: "Temperature Limits Received",
                source: .peripheral,
                details: """
                Cluster: TemperatureMeasurement (0x0402)
                Attributes: MinMeasuredValue, MaxMeasuredValue
                Min Temp: \(minText)
                Max Temp: \(maxText)
                Endpoint: \(endpoint)
                Node ID: \(nodeId)
                """)
    }

    @objc(logMultipleSensorHumidityLimitsWithMinHundredths:maxHundredths:endpoint:nodeId:)
    func logMultipleSensorHumidityLimits(minHundredths: NSNumber?,
                                         maxHundredths: NSNumber?,
                                         endpoint: Int,
                                         nodeId: UInt64) {
        guard isSessionActive else { return }
        var minChanged = false
        var maxChanged = false
        if let minHundredths {
            let value = minHundredths.intValue
            minChanged = value != lastLoggedHumidityMinHundredths
            if minChanged { lastLoggedHumidityMinHundredths = value }
        }
        if let maxHundredths {
            let value = maxHundredths.intValue
            maxChanged = value != lastLoggedHumidityMaxHundredths
            if maxChanged { lastLoggedHumidityMaxHundredths = value }
        }
        guard minChanged || maxChanged else { return }

        let minText = lastLoggedHumidityMinHundredths == Int.min
            ? "--"
            : String(format: "%.1f%% (raw %d)", Double(lastLoggedHumidityMinHundredths) / 100.0, lastLoggedHumidityMinHundredths)
        let maxText = lastLoggedHumidityMaxHundredths == Int.min
            ? "--"
            : String(format: "%.1f%% (raw %d)", Double(lastLoggedHumidityMaxHundredths) / 100.0, lastLoggedHumidityMaxHundredths)
        logInfo(title: "Humidity Limits Received",
                source: .peripheral,
                details: """
                Cluster: RelativeHumidityMeasurement (0x0405)
                Attributes: MinMeasuredValue, MaxMeasuredValue
                Min Hum: \(minText)
                Max Hum: \(maxText)
                Endpoint: \(endpoint)
                Node ID: \(nodeId)
                """)
    }

    // MARK: - Light control (OnOff cluster)

    func logLightControlOpened(deviceName: String,
                               nodeId: UInt64,
                               deviceType: String,
                               transport: CommissioningTransport) {
        logClusterControlOpened(screenTitle: "Light Control",
                                deviceName: deviceName,
                                nodeId: nodeId,
                                deviceType: deviceType,
                                transport: transport)
    }

    func logLightControlClosed() {
        logClusterControlClosed(screenTitle: "Light Control")
    }

    func logMatterDeviceConnected() {
        logInfo(title: "Matter Device Connected",
                source: .peripheral,
                details: "Descriptor read succeeded")
    }

    func logMatterDeviceConnectionFailed(reason: String) {
        logError(title: "Matter Device Connection Failed",
                 source: .system,
                 details: reason)
    }

    func logOnOffReadResponse(state: String, error: String?) {
        if let error, !error.isEmpty {
            logError(title: "OnOff Read Failed",
                     source: .system,
                     details: error)
            return
        }
        logInfo(title: "OnOff State Received",
                source: .peripheral,
                details: """
                Source: Read
                State: \(state)
                Cluster: OnOff
                Endpoint: 1
                """)
    }

    func logOnOffCommandSent(command: String) {
        logInfo(title: "OnOff Command Sent",
                source: .central,
                details: """
                Triggered by: App
                Command: \(command)
                Cluster: OnOff
                Endpoint: 1
                """)
    }

    func logOnOffCommandResponse(command: String, success: Bool, errorCode: String?) {
        if success {
            logInfo(title: "OnOff Command Response",
                    source: .peripheral,
                    details: """
                    Command: \(command)
                    Result: Success
                    State: \(command)
                    """)
            return
        }
        logError(title: "OnOff Command Failed",
                 source: .system,
                 details: """
                 Command: \(command)
                 Error: \(errorCode ?? "Unknown")
                 """)
    }

    func logOnOffSubscriptionStarted() {
        logInfo(title: "OnOff Subscription Started",
                source: .central,
                details: "Cluster: OnOff\nEndpoint: 1")
    }

    func logOnOffSubscriptionReport(state: String) {
        logInfo(title: "OnOff State Received",
                source: .peripheral,
                details: """
                Source: Subscription
                State: \(state)
                Cluster: OnOff
                Endpoint: 1
                """)
    }

    // MARK: - Helpers

    @objc(deviceTypeNameFor:)
    static func deviceTypeName(for typeId: String) -> String {
        let name = SILMatterDemoConfiguration.subDemoName(forDeviceType: typeId)
        if name.isEmpty || name.hasPrefix("Type ") {
            return name.isEmpty ? "Unknown Device" : name
        }
        return name
    }

    static func commissioningStatusLabel(_ status: Int) -> String {
        switch status {
        case 0: return "Unknown"
        case 1: return "Success"
        case 2: return "Failed"
        case 3: return "Discovering More Devices"
        default: return "Status \(status)"
        }
    }

    private static func commissioningStatusDetails(status: Int,
                                                   phase: String,
                                                   transport: CommissioningTransport,
                                                   deviceId: UInt64,
                                                   vendorId: String?,
                                                   productId: String?,
                                                   discriminator: String?,
                                                   ssid: String?,
                                                   threadDatasetBytes: Int,
                                                   networkCredentialsSent: Bool,
                                                   attestationFailed: Bool,
                                                   lastErrorDomain: String?,
                                                   lastErrorCode: Int,
                                                   lastErrorDescription: String?) -> String {
        var lines: [String] = [
            "Status: \(commissioningStatusLabel(status)) (\(status))",
            "Phase: \(phase)",
            "Transport: \(transport.label)"
        ]

        if deviceId > 0 {
            lines.append("Device ID: \(deviceId)")
        }
        if let vendorId, !vendorId.isEmpty {
            lines.append("Vendor ID: \(vendorId)")
        }
        if let productId, !productId.isEmpty {
            lines.append("Product ID: \(productId)")
        }
        if let discriminator, !discriminator.isEmpty {
            lines.append("Discriminator: \(discriminator)")
        }
        if transport == .wifi, let ssid, !ssid.isEmpty {
            lines.append("Wi-Fi SSID: \(ssid)")
        }
        if transport == .thread, threadDatasetBytes > 0 {
            lines.append("Thread dataset length: \(threadDatasetBytes) bytes")
        }
        lines.append("Network credentials sent: \(networkCredentialsSent ? "Yes" : "No")")
        if attestationFailed {
            lines.append("Device attestation failed earlier: Yes")
        }

        if let lastErrorDescription, !lastErrorDescription.isEmpty {
            lines.append("Last error: \(lastErrorDescription)")
        }
        if let lastErrorDomain, !lastErrorDomain.isEmpty, lastErrorCode != 0 {
            lines.append("Last error code: \(lastErrorDomain) \(lastErrorCode)")
        }

        if let analysis = failureAnalysis(
            status: status,
            phase: phase,
            transport: transport,
            networkCredentialsSent: networkCredentialsSent,
            attestationFailed: attestationFailed,
            lastErrorDescription: lastErrorDescription
        ) {
            lines.append("")
            lines.append("Likely cause:")
            lines.append(analysis)
        }

        return lines.joined(separator: "\n")
    }

    private static func failureAnalysis(status: Int,
                                        phase: String,
                                        transport: CommissioningTransport,
                                        networkCredentialsSent: Bool,
                                        attestationFailed: Bool,
                                        lastErrorDescription: String?) -> String? {
        guard status == 0 || status == 2 else { return nil }

        var causes: [String] = []

        if status == 0 {
            causes.append("Matter commissioning ended in an unknown state before completion.")
            causes.append("Retry commissioning after resetting the device to pairing mode.")
            return causes.joined(separator: "\n")
        }

        causes.append("Matter stack reported commissioning failure (status code 2).")

        switch phase {
        case "Setup payload ready", "Network mode selected", "Network credentials collected", "BLE pairing":
            causes.append("Failure occurred during BLE discovery or PASE session setup.")
            causes.append("The device may be out of range, not in commissioning mode, or the QR/manual code may not match the accessory.")
        case "BLE session established":
            if !networkCredentialsSent {
                causes.append("BLE session was established, but commissioning failed before network credentials were applied.")
                causes.append("Verify the selected transport (Wi-Fi/Thread) and credential prompts were completed.")
            }
        case "Network credentials sent":
            if transport == .wifi {
                causes.append("Failure occurred while joining the device to Wi-Fi.")
                causes.append("Verify SSID/password, 2.4 GHz support, router reachability, and that the phone is connected to the same network.")
            } else if transport == .thread {
                causes.append("Failure occurred while joining the device to the Thread network.")
                causes.append("Verify the OTBR operational dataset, border router availability, and Thread network credentials.")
            } else {
                causes.append("Failure occurred after sending network credentials.")
            }
        default:
            causes.append("Failure occurred during commissioning.")
        }

        if attestationFailed {
            causes.append("Device attestation previously failed; commissioning may have been rejected if pairing was not continued.")
        }

        if let lastErrorDescription,
           !lastErrorDescription.isEmpty,
           !causes.contains(where: { $0.contains(lastErrorDescription) }) {
            causes.append("Reported detail: \(lastErrorDescription)")
        }

        causes.append("Suggested action: Reset the accessory, confirm it is in commissioning mode, and retry with the correct Wi-Fi or Thread credentials.")

        return causes.joined(separator: "\n")
    }

    static func maskedSetupPIN(_ pin: String) -> String {
        guard pin.count > 2 else { return pin }
        let suffix = pin.suffix(2)
        return String(repeating: "*", count: max(pin.count - 2, 4)) + suffix
    }

    @objc(hexPreviewFrom:maxLength:)
    static func hexPreview(from data: Data, maxLength: Int = 32) -> String {
        let hex = data.map { String(format: "%02x", $0) }.joined()
        guard hex.count > maxLength else { return hex }
        return String(hex.prefix(maxLength)) + "..."
    }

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
}
