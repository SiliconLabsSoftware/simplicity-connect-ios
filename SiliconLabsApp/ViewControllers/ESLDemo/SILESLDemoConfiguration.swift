//
//  SILESLDemoConfiguration.swift
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//

import Foundation

enum SILESLDemoConfiguration {
    static let demoName = "ESL Demo"
    static let demoLabel = "ESL Demo"

    enum Partition {
        static let accessPoint = "accessPoint"
        static let tag = "tag"
        static let shared = "shared"
    }

    enum Device {
        case accessPoint
        case tag
    }

    static func partition(for device: Device) -> String {
        switch device {
        case .accessPoint:
            return Partition.accessPoint
        case .tag:
            return Partition.tag
        }
    }
}
