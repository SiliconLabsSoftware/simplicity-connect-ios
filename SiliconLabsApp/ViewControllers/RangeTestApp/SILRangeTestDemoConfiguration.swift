//
//  SILRangeTestDemoConfiguration.swift
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//

import Foundation

enum SILRangeTestDemoConfiguration {
    static let demoName = "Range Test"
    static let demoLabel = "Range Test Demo"

    enum Partition {
        static let tx = "TX"
        static let rx = "RX"
        static let shared = "shared"
    }

    static func partition(for mode: SILRangeTestMode) -> String {
        mode == .TX ? Partition.tx : Partition.rx
    }

    static func partitionKeys(for mode: SILRangeTestMode) -> [String] {
        let modeKey = partition(for: mode)
        return [modeKey, Partition.shared]
    }
}
