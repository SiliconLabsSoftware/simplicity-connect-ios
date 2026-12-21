//
//  SILBrowserDemoConfiguration.swift
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//

import Foundation

@objcMembers
final class SILBrowserDemoConfiguration: NSObject {
    static let demoName = "BLE device"

    static func sessionLabel(forDeviceName deviceName: String) -> String {
        let trimmed = deviceName.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmed.isEmpty ? "Unknown" : trimmed
        return "BLE device (\(name))"
    }
}
