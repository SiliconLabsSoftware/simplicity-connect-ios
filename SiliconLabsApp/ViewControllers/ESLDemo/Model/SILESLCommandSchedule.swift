//
//  SILESLCommandSchedule.swift
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//

import Foundation

/// When an ESL LED / display command should execute on the Access Point.
enum SILESLCommandSchedule: Equatable {
    case immediate
    case delay(milliseconds: UInt32)
    case atTime(hour: Int, minute: Int, second: Int)
    /// Clears a pending timed LED on the AP (`led … --absolute=0`, same as CLI `delete_timed led`).
    case cancelTimed
    
    static let maxDelayMilliseconds: UInt32 = 86_400_000 // 24h
    
    /// CLI suffix appended to `led` / `display_image` commands.
    var cliSuffix: String {
        switch self {
        case .immediate:
            return ""
        case .delay(let milliseconds):
            return " --delay=\(milliseconds)"
        case .atTime(let hour, let minute, let second):
            return String(format: " --time=%02d:%02d:%02d", hour, minute, second)
        case .cancelTimed:
            return " --absolute=0"
        }
    }
    
    var isImmediate: Bool {
        if case .immediate = self { return true }
        return false
    }
    
    var isCancelTimed: Bool {
        if case .cancelTimed = self { return true }
        return false
    }
    
    /// Seconds until a delayed / at-time command should apply on the AP clock (nil if N/A).
    var secondsUntilApply: TimeInterval? {
        switch self {
        case .delay(let milliseconds):
            return TimeInterval(milliseconds) / 1000.0
        case .atTime(let hour, let minute, let second):
            var components = Calendar.current.dateComponents([.year, .month, .day], from: Date())
            components.hour = hour
            components.minute = minute
            components.second = second
            guard var date = Calendar.current.date(from: components) else { return nil }
            if date <= Date() {
                date = Calendar.current.date(byAdding: .day, value: 1, to: date) ?? date
            }
            return max(0, date.timeIntervalSinceNow)
        case .immediate, .cancelTimed:
            return nil
        }
    }
    
    /// Short label for success UI (nil when immediate / cancel).
    var scheduledDescription: String? {
        switch self {
        case .immediate, .cancelTimed:
            return nil
        case .delay(let milliseconds):
            let seconds = max(1, Int((Double(milliseconds) / 1000.0).rounded()))
            if seconds < 60 {
                return "for \(seconds) seconds"
            }
            let minutes = seconds / 60
            let rem = seconds % 60
            if rem == 0 {
                return minutes == 1 ? "for 1 minute" : "for \(minutes) minutes"
            }
            return "for \(minutes)m \(rem)s"
        case .atTime(let hour, let minute, let second):
            return String(format: "at %02d:%02d:%02d", hour, minute, second)
        }
    }

    /// Human-readable schedule for activity logs.
    var activityLogDescription: String {
        switch self {
        case .immediate:
            return "Now"
        case .delay:
            if let when = scheduledDescription {
                return "Delay \(when)"
            }
            return "Delay"
        case .atTime:
            if let when = scheduledDescription {
                return "At time \(when)"
            }
            return "At time"
        case .cancelTimed:
            return "Reset timed LED"
        }
    }
    
    static func delay(seconds: UInt32) -> SILESLCommandSchedule? {
        let ms = seconds.multipliedReportingOverflow(by: 1000)
        guard !ms.overflow, ms.partialValue <= maxDelayMilliseconds, seconds > 0 else {
            return nil
        }
        // Typed binding avoids colliding with a same-named static factory.
        let value: SILESLCommandSchedule = .delay(milliseconds: ms.partialValue)
        return value
    }
    
    /// Builds an `.atTime` schedule. Named differently from the enum case to avoid
    /// infinite recursion (`return .atTime(...)` inside `static func atTime` stack-overflows).
    static func makeAtTime(hour: Int, minute: Int, second: Int) -> SILESLCommandSchedule? {
        guard (0...23).contains(hour),
              (0...59).contains(minute),
              (0...59).contains(second) else {
            return nil
        }
        let value: SILESLCommandSchedule = .atTime(hour: hour, minute: minute, second: second)
        return value
    }
    
    /// Convenience that clamps out-of-range components instead of returning nil.
    static func clampedAtTime(hour: Int, minute: Int, second: Int) -> SILESLCommandSchedule {
        let h = min(max(hour, 0), 23)
        let m = min(max(minute, 0), 59)
        let s = min(max(second, 0), 59)
        let value: SILESLCommandSchedule = .atTime(hour: h, minute: m, second: s)
        return value
    }
}
