//
//  SILMatterDemoConfiguration.swift
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//

import Foundation

enum SILMatterDemoConfiguration {
    static let demoName = "Matter Demo"
    static let demoLabel = "Matter"

    private static let transportPattern = #" \((Wi-Fi|Thread)\)$"#

    /// Strips whitespace and any surrounding parentheses, e.g. "(Wi-Fi)" -> "Wi-Fi".
    static func sanitizedTransportLabel(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while value.hasPrefix("(") {
            value = String(value.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        while value.hasSuffix(")") {
            value = String(value.dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return value
    }

    /// Session label stored in Realm, e.g. "Matter Air Quality Demo (Wi-Fi)".
    static func sessionLabel(transportLabel: String, deviceType: String) -> String {
        let transport = sanitizedTransportLabel(transportLabel)
        let subDemoName = subDemoName(forDeviceType: deviceType)
        guard !transport.isEmpty, transport != "Unknown" else {
            return label(forDeviceType: deviceType)
        }
        guard !subDemoName.isEmpty else { return "\(demoLabel) Demo (\(transport))" }
        return "\(demoLabel) \(subDemoName) Demo (\(transport))"
    }

    /// Session label when commissioning did not complete, e.g. "Matter Commissioning (Wi-Fi)".
    static func commissioningSessionLabel(transportLabel: String) -> String {
        let transport = sanitizedTransportLabel(transportLabel)
        guard !transport.isEmpty else { return "\(demoLabel) Commissioning" }
        return "\(demoLabel) Commissioning (\(transport))"
    }

    /// Session label without transport, e.g. "Matter Light Demo".
    static func label(forDeviceType typeId: String) -> String {
        let subDemoName = subDemoName(forDeviceType: typeId)
        guard !subDemoName.isEmpty else { return demoLabel }
        return "\(demoLabel) \(subDemoName) Demo"
    }

    /// Converts legacy stored session titles to the current display format.
    static func normalizedDisplayLabel(_ storedLabel: String) -> String {
        let trimmed = storedLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return trimmed }

        if trimmed.localizedCaseInsensitiveContains("commission") {
            if let transport = transportFromLabel(trimmed) {
                return commissioningSessionLabel(transportLabel: transport)
            }
            if trimmed.localizedCaseInsensitiveContains("commission failed")
                || trimmed.localizedCaseInsensitiveContains("commission demo")
                || trimmed.localizedCaseInsensitiveContains("commissioning") {
                return "\(demoLabel) Commissioning"
            }
        }

        if let transport = transportFromLabel(trimmed),
           let transportRange = trimmed.range(of: transportPattern, options: .regularExpression) {
            let prefix = String(trimmed[..<transportRange.lowerBound])

            if prefix.hasPrefix("\(demoLabel) - ") {
                let subDemo = String(prefix.dropFirst("\(demoLabel) - ".count))
                guard !subDemo.isEmpty else { return "\(demoLabel) Demo (\(transport))" }
                return "\(demoLabel) \(subDemo) Demo (\(transport))"
            }

            if prefix.hasSuffix(" Demo"), !prefix.localizedCaseInsensitiveContains("commission") {
                let subDemo = String(prefix.dropFirst("\(demoLabel) ".count).dropLast(" Demo".count))
                guard !subDemo.isEmpty else { return "\(demoLabel) Demo (\(transport))" }
                return "\(demoLabel) \(subDemo) Demo (\(transport))"
            }
        }

        if trimmed.contains(" Demo ("), trimmed.hasSuffix(" Demo") {
            return trimmed
        }

        if trimmed.hasPrefix("\(demoLabel) ("), trimmed.hasSuffix(")") {
            let subDemo = String(trimmed.dropFirst("\(demoLabel) (".count).dropLast())
            guard !subDemo.isEmpty else { return demoLabel }
            return "\(demoLabel) \(subDemo) Demo"
        }

        return trimmed
    }

    private static func transportFromLabel(_ label: String) -> String? {
        if let range = label.range(of: transportPattern, options: .regularExpression) {
            let wrapped = String(label[range]).trimmingCharacters(in: .whitespacesAndNewlines)
            let transport = sanitizedTransportLabel(wrapped)
            return transport.isEmpty ? nil : transport
        }

        if let match = label.range(of: #"(Wi-Fi|Thread)"#, options: .regularExpression) {
            return String(label[match])
        }

        return nil
    }

    static func controlScreenTitle(forDeviceType typeId: String) -> String {
        let subDemo = subDemoName(forDeviceType: typeId)
        guard !subDemo.isEmpty else { return "Device Control" }
        return "\(subDemo) Control"
    }

    static func subDemoName(forDeviceType typeId: String) -> String {
        switch typeId {
        case "514": return "Window"
        case "10": return "Door Lock"
        case "256", "257", "268", "269": return "Light"
        case "769": return "Thermostat"
        case "267": return "Plug"
        case "770": return "Temperature Sensor"
        case "263": return "Multiple Sensor"
        case "21": return "Contact Sensor"
        case "259", "260": return "Switch"
        case "117": return "Dishwasher"
        case "44": return "Air Quality"
        case "1292", "1293": return "EVSE"
        case "122": return "Range Hood"
        case "123": return "Oven"
        default:
            let trimmed = typeId.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "" : "Type \(trimmed)"
        }
    }
}
