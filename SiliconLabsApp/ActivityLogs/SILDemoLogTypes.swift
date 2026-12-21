//
//  SILDemoLogTypes.swift
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//
//  Shared, demo-agnostic types for the Activity Log framework. Demos supply
//  human-readable messages via SILDemoLogger; these types define the shape
//  passed to SILDemoActivityLogService.append(_:).
//
//  SILDemoLogSource — who triggered the event (e.g. app, peripheral, system).
//  SILDemoLogContext — source plus optional multi-line details for the subtitle.
//  SILDemoLogRecord — immutable title/subtitle/demoName sent to persistence.
//

import Foundation

/// Origin of a logged event (demo-agnostic; map to your demo's terminology).
enum SILDemoLogSource: String {
    case central = "Central (App)"
    case peripheral = "Peripheral"
    case system = "System"
}

/// Structured context attached to each log entry.
struct SILDemoLogContext {
    let source: SILDemoLogSource
    var details: String?

    func formattedSubtitle() -> String {
        var lines = ["Source: \(source.rawValue)"]
        if let details = details?.trimmingCharacters(in: .whitespacesAndNewlines), !details.isEmpty {
            lines.append(details)
        }
        return lines.joined(separator: "\n")
    }
}

/// Immutable record passed from SILDemoLogger to the persistence layer.
struct SILDemoLogRecord {
    let title: String
    let subtitle: String
    let demoName: String
    let partitionKey: String
}
