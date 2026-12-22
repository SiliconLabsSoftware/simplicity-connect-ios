//
//  SILConnectedDeviceDemoConfiguration.swift
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//

import CoreBluetooth
import Foundation

@objc enum SILConnectedDeviceVariant: Int {
    case connectedLight = 0
    case connect = 1
    case proprietary = 2
    case zigbee = 3
    case thread = 4
    case amazonSidewalk = 5
    case awsIoTLock = 6
}

enum SILConnectedDeviceDemoConfiguration {
    static let demoName = "Connected Device"

    /// Protocol name shown in Recent Activity Logs and GATT event subtitles.
    static func protocolName(for variant: SILConnectedDeviceVariant) -> String {
        switch variant {
        case .connect: return "Connect"
        case .proprietary: return "Proprietary"
        case .zigbee: return "Zigbee"
        case .thread: return "Thread"
        case .amazonSidewalk: return "Amazon Sidewalk"
        case .awsIoTLock: return "AWS IoT Lock"
        case .connectedLight: return "Connected Device"
        }
    }

    /// Session label stored in Realm (`demoLabel`) and shown in Recent Activity Logs.
    static func label(for variant: SILConnectedDeviceVariant) -> String {
        recentActivityLogTitle(for: variant)
    }

    /// Recent Activity Log card title, e.g. "Connected Device (Proprietary)".
    static func recentActivityLogTitle(for variant: SILConnectedDeviceVariant) -> String {
        let protocolName = protocolName(for: variant)
        if variant == .connectedLight {
            return demoName
        }
        return "\(demoName) (\(protocolName))"
    }

    static func variantName(for variant: SILConnectedDeviceVariant) -> String {
        protocolName(for: variant)
    }

    /// Resolves a human-readable protocol name from an advertised / discovered service UUID.
    static func protocolName(forServiceUUID uuid: CBUUID) -> String? {
        if matchesService(uuid, constant: SILServiceNumberConnectedDeviceConnect) { return "Connect" }
        if matchesService(uuid, constant: SILServiceNumberConnectedDeviceThread) { return "Thread" }
        if matchesService(uuid, constant: SILServiceNumberConnectedDeviceZigbee) { return "Zigbee" }
        if matchesService(uuid, constant: SILServiceNumberConnectedDeviceProprietary) { return "Proprietary" }
        if matchesService(uuid, constant: SILServiceNumberConnectedDeviceSideWalk) { return "Amazon Sidewalk" }
        if matchesService(uuid, constant: SILServiceNumberConnectedDeviceAWSIoT) { return "AWS IoT Lock" }
        return nil
    }

    static func detectVariant(from peripheral: SILDiscoveredPeripheral) -> SILConnectedDeviceVariant {
        if peripheral.isDMPConnectedDeviceConnect { return .connect }
        if peripheral.isDMPConnectedDeviceThread { return .thread }
        if peripheral.isDMPConnectedDeviceZigbee { return .zigbee }
        if peripheral.isDMPConnectedDeviceAWSIoT { return .awsIoTLock }
        if peripheral.isDMPConnectedDeviceSidewalk { return .amazonSidewalk }
        if peripheral.isDMPConnectedDeviceProprietary { return .proprietary }
        return .connectedLight
    }

    /// Normalizes stored labels to Recent Activity Log title format.
    static func resolvedProtocolDisplayName(fromStoredLabel label: String) -> String {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return demoName }

        if trimmed.hasPrefix("\(demoName) (") && trimmed.hasSuffix(")") {
            return trimmed
        }

        let protocolName = normalizedProtocolName(from: trimmed)
        if protocolName == demoName || protocolName.isEmpty {
            return demoName
        }
        return "\(demoName) (\(protocolName))"
    }

    private static func normalizedProtocolName(from label: String) -> String {
        if label.hasSuffix(" Light Example") {
            return String(label.dropLast(" Light Example".count))
        }
        if label == "AWS IoT Lock Example" {
            return "AWS IoT Lock"
        }
        if label == "Connected Device Example" {
            return demoName
        }
        return label
    }

    private static func matchesService(_ uuid: CBUUID, constant: String) -> Bool {
        let discovered = uuid.uuidString.uppercased()
        let expected = constant.uppercased()
        if discovered == expected { return true }

        // 16-bit UUID advertised as full Bluetooth base UUID (e.g. FD63).
        if expected.count == 4 {
            return discovered.hasPrefix("0000\(expected)-")
        }
        return false
    }
}
