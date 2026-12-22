//
//  GATTReliabilityEngine.swift
//  BlueGecko
//
//  GATT reliability test engine and view model.
//

import CoreBluetooth
import Foundation
import UIKit

enum GATTReliabilityScreen {
    case deviceSelection
    case configuration
    case test
}

enum GATTReliabilityTestCase: String, Codable, CaseIterable, Identifiable {
    case writeNotify = "WRITE_NOTIFY"
    case writeRead = "WRITE_READ"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .writeNotify: return "Write & receive notification"
        case .writeRead: return "Write & Read"
        }
    }
}

enum GATTReliabilityStopCondition: String, Codable, CaseIterable, Identifiable {
    case continueOnFail = "CONTINUE_ON_FAIL"
    case stopOnFirstFail = "STOP_ON_FIRST_FAIL"
    case stopAfterConsecutiveFails = "STOP_AFTER_CONSECUTIVE_FAILS"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .continueOnFail: return "Continue on fail"
        case .stopOnFirstFail: return "Stop on first fail"
        case .stopAfterConsecutiveFails: return "Stop after X consecutive fails"
        }
    }

    static func fromNameOrLabel(_ raw: String) -> GATTReliabilityStopCondition {
        if let byName = Self(rawValue: raw.uppercased()) {
            return byName
        }
        return allCases.first {
            $0.title.caseInsensitiveCompare(raw) == .orderedSame
        } ?? .continueOnFail
    }
}

/// User-selected Advanced Controls operation (radio choice).
enum GATTReliabilityOperationChoice: String, Codable, CaseIterable, Identifiable {
    case read = "READ"
    case write = "WRITE"
    case notify = "NOTIFY"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .read: return "Read"
        case .write: return "Write"
        case .notify: return "Notify"
        }
    }

    static func fromLabel(_ label: String) -> GATTReliabilityOperationChoice {
        allCases.first { $0.title.caseInsensitiveCompare(label) == .orderedSame } ?? .write
    }

    static func fromNameOrLabel(_ raw: String) -> GATTReliabilityOperationChoice {
        allCases.first { $0.rawValue.caseInsensitiveCompare(raw) == .orderedSame }
            ?? fromLabel(raw)
    }
}

/// Supported GATT operations for a characteristic in Advanced Controls, derived from its
/// properties.
enum GATTReliabilitySupportedOperations: String, Codable, CaseIterable {
    case read = "READ"
    case write = "WRITE"
    case notify = "NOTIFY"
    case readWrite = "READ_WRITE"
    case readNotify = "READ_NOTIFY"
    case writeNotify = "WRITE_NOTIFY"
    case readWriteNotify = "READ_WRITE_NOTIFY"

    var title: String {
        switch self {
        case .read: return "Read"
        case .write: return "Write"
        case .notify: return "Notify"
        case .readWrite: return "Read & Write"
        case .readNotify: return "Read & Notify"
        case .writeNotify: return "Write & Notify"
        case .readWriteNotify: return "Read, Write & Notify"
        }
    }

    var supportsRead: Bool {
        self == .read || self == .readWrite || self == .readNotify || self == .readWriteNotify
    }

    var supportsWrite: Bool {
        self == .write || self == .readWrite || self == .writeNotify || self == .readWriteNotify
    }

    var supportsNotify: Bool {
        self == .notify || self == .readNotify || self == .writeNotify || self == .readWriteNotify
    }

    var availableChoices: [GATTReliabilityOperationChoice] {
        var choices: [GATTReliabilityOperationChoice] = []
        if supportsRead { choices.append(.read) }
        if supportsWrite { choices.append(.write) }
        if supportsNotify { choices.append(.notify) }
        return choices
    }

    static func fromFlags(
        canRead: Bool,
        canWrite: Bool,
        canNotify: Bool
    ) -> GATTReliabilitySupportedOperations? {
        switch (canRead, canWrite, canNotify) {
        case (true, true, true): return .readWriteNotify
        case (true, true, false): return .readWrite
        case (true, false, true): return .readNotify
        case (false, true, true): return .writeNotify
        case (true, false, false): return .read
        case (false, true, false): return .write
        case (false, false, true): return .notify
        case (false, false, false): return nil
        }
    }

    static func fromNameOrLabel(_ raw: String) -> GATTReliabilitySupportedOperations? {
        allCases.first { $0.rawValue.caseInsensitiveCompare(raw) == .orderedSame }
            ?? allCases.first { $0.title.caseInsensitiveCompare(raw) == .orderedSame }
    }
}

/// Write request type used by an Advanced Write operation.
enum GATTReliabilityWriteMethod: String, Codable, CaseIterable, Identifiable {
    case withResponse = "WITH_RESPONSE"
    case withoutResponse = "WITHOUT_RESPONSE"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .withResponse: return "With response"
        case .withoutResponse: return "Without response"
        }
    }

    static func fromNameOrLabel(_ raw: String) -> GATTReliabilityWriteMethod {
        allCases.first { $0.rawValue.caseInsensitiveCompare(raw) == .orderedSame }
            ?? allCases.first { $0.title.caseInsensitiveCompare(raw) == .orderedSame }
            ?? .withResponse
    }
}

/// How GATT write payloads are generated.
enum GATTReliabilityPayloadMode: String, Codable, CaseIterable, Identifiable {
    case random = "RANDOM"
    case fixedHex = "FIXED_HEX"
    case randomWithFixedSeed = "RANDOM_WITH_FIXED_SEED"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .random: return "Random"
        case .fixedHex: return "Fixed hex payload"
        case .randomWithFixedSeed: return "Random with fixed seed"
        }
    }

    static func fromNameOrLabel(_ raw: String) -> GATTReliabilityPayloadMode {
        allCases.first { $0.rawValue.caseInsensitiveCompare(raw) == .orderedSame }
            ?? allCases.first { $0.title.caseInsensitiveCompare(raw) == .orderedSame }
            ?? .random
    }
}

/// Deterministic generator (SplitMix64) for `GATTReliabilityPayloadMode.randomWithFixedSeed`.
struct GATTReliabilitySeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: Int64) {
        state = UInt64(bitPattern: seed)
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Payload / numeric helpers for Advanced Controls (pure, unit-testable).
enum GATTReliabilityPayloadUtils {
    /// Accepts optional spaces / `0x` prefix / `:` / `-` separators; nil if empty or not valid hex.
    static func parseHexPayload(_ raw: String) -> Data? {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("0x") || cleaned.hasPrefix("0X") {
            cleaned = String(cleaned.dropFirst(2))
        }
        cleaned = cleaned
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: ":", with: "")
            .replacingOccurrences(of: "-", with: "")
        guard !cleaned.isEmpty, cleaned.count % 2 == 0,
              cleaned.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
        var data = Data()
        var index = cleaned.startIndex
        while index < cleaned.endIndex {
            let next = cleaned.index(index, offsetBy: 2)
            guard let byte = UInt8(cleaned[index..<next], radix: 16) else { return nil }
            data.append(byte)
            index = next
        }
        return data
    }

    static func isValidHexPayload(_ raw: String) -> Bool {
        parseHexPayload(raw) != nil
    }

    /// Characters the Fixed hex payload field accepts while typing.
    static func filterHexInput(_ raw: String) -> String {
        raw.filter { $0.isASCII && ($0.isHexDigit || "xX :-".contains($0)) }
    }

    /// Error for the Fixed hex payload field, or nil when valid.
    static func fixedHexError(_ raw: String) -> String? {
        if raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "Fixed hex payload is required"
        }
        return isValidHexPayload(raw) ? nil : "Fixed hex payload must be even-length hex"
    }

    /// Error for the Payload seed field (non-negative 64-bit integer), or nil when valid.
    static func seedError(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "Payload seed is required" }
        if trimmed.hasPrefix("-"), trimmed.dropFirst().allSatisfy(\.isNumber), trimmed.count > 1 {
            return "Payload seed cannot be negative"
        }
        guard trimmed.allSatisfy({ $0.isASCII && $0.isNumber }) else {
            return "Payload seed must be a number"
        }
        guard Int64(trimmed) != nil else {
            return "Payload seed must be at most \(Int64.max)"
        }
        return nil
    }
}

/// One selectable characteristic in Advanced controls, with the service that owns it.
struct GATTReliabilityCharOption: Hashable, Identifiable {
    let serviceUuid: String
    let charUuid: String

    var id: String { "\(normalizedUUID(serviceUuid))|\(normalizedUUID(charUuid))" }

    /// Picker label; the service UUID is added only when it disambiguates services.
    func label(multiService: Bool) -> String {
        multiService ? "\(charUuid)  [service \(serviceUuid.prefix(8))]" : charUuid
    }
}

/// Result of resolving the Advanced characteristic + operation selection.
struct GATTReliabilityCharSelection {
    let charUuid: String
    let serviceUuid: String
    let support: GATTReliabilitySupportedOperations?
    let selectedOperation: GATTReliabilityOperationChoice
}

/// Characteristic / operation resolution for Advanced controls.
enum GATTReliabilityAdvancedControls {
    /// Every characteristic discovered on the device, across all services, in discovery order.
    static func charOptions(_ services: [GATTReliabilityService]) -> [GATTReliabilityCharOption] {
        var seen = Set<String>()
        var options: [GATTReliabilityCharOption] = []
        for service in services {
            for uuid in service.allCharacteristicUuids {
                let option = GATTReliabilityCharOption(serviceUuid: service.uuid, charUuid: uuid)
                if seen.insert(option.id).inserted { options.append(option) }
            }
        }
        return options
    }

    /// True only when the same characteristic UUID appears under more than one service, i.e. when
    /// the "[service ...]" suffix is needed to keep picker labels unique.
    static func hasMultipleCharServices(_ options: [GATTReliabilityCharOption]) -> Bool {
        let byChar = Dictionary(grouping: options) { normalizedUUID($0.charUuid) }
        return byChar.values.contains { sameChar in
            Set(sameChar.map { normalizedUUID($0.serviceUuid) }).count > 1
        }
    }

    /// Supported operations for `charUuid` on `serviceUuid`, or nil when unknown.
    static func supportedOperations(
        services: [GATTReliabilityService],
        serviceUuid: String,
        charUuid: String
    ) -> GATTReliabilitySupportedOperations? {
        guard !charUuid.isEmpty else { return nil }
        let normalizedService = normalizedUUID(serviceUuid)
        let normalizedChar = normalizedUUID(charUuid)
        guard let service = services.first(where: { normalizedUUID($0.uuid) == normalizedService }) else {
            return services.lazy.compactMap { $0.operationSupport(for: normalizedChar) }.first
        }
        return service.operationSupport(for: normalizedChar)
    }

    /// Keep `current` when still supported by `support`; otherwise pick the first available choice.
    static func resolveSelectedOperation(
        support: GATTReliabilitySupportedOperations?,
        current: GATTReliabilityOperationChoice
    ) -> GATTReliabilityOperationChoice {
        let available = support?.availableChoices ?? []
        guard !available.isEmpty else { return current }
        return available.contains(current) ? current : available[0]
    }

    /// Resolves characteristic + owning service + capability set + radio selection. Keeps the
    /// current pick when it still exists; otherwise prefers a characteristic of
    /// `preferredServiceUuid`, then the first discovered one.
    static func resolveSelection(
        services: [GATTReliabilityService],
        preferredServiceUuid: String?,
        currentCharUuid: String,
        currentServiceUuid: String,
        currentSelectedOperation: GATTReliabilityOperationChoice
    ) -> GATTReliabilityCharSelection {
        let options = charOptions(services)
        let char = currentCharUuid.isEmpty ? nil : normalizedUUID(currentCharUuid)
        let service = currentServiceUuid.isEmpty ? nil : normalizedUUID(currentServiceUuid)
        let preferred = preferredServiceUuid.map(normalizedUUID)

        let chosen = options.first {
            char != nil && normalizedUUID($0.charUuid) == char
                && (service == nil || normalizedUUID($0.serviceUuid) == service)
        } ?? options.first {
            char != nil && normalizedUUID($0.charUuid) == char
        } ?? options.first {
            preferred != nil && normalizedUUID($0.serviceUuid) == preferred
        } ?? options.first

        let charUuid = chosen?.charUuid ?? ""
        let serviceUuid = chosen?.serviceUuid ?? ""
        let support = supportedOperations(
            services: services,
            serviceUuid: serviceUuid,
            charUuid: charUuid
        )
        return GATTReliabilityCharSelection(
            charUuid: charUuid,
            serviceUuid: serviceUuid,
            support: support,
            selectedOperation: resolveSelectedOperation(
                support: support,
                current: currentSelectedOperation
            )
        )
    }
}

enum GATTReliabilityTimeoutDefaults {
    static let notificationMs = 20_000
    static let scanMs = 12_000
    static let discoverMs = 10_000
    static let connectMs = 5_000
    static let disconnectMs = 5_000
    static let writeMs = 3_000
    /// Extra scan attempts after a timeout (total attempts = 1 + retries).
    static let scanRetryCount = 2
    /// Pause before each scan retry so the peripheral can resume advertising.
    static let scanRetryDelayMs = 2_000
    /// Pause after disconnect so the next loop's scan is not racing re-advertise.
    static let postDisconnectSettleMs = 2_000
}

/// Min/max limits for Reliability Test field validation.
enum GATTReliabilityFieldLimits {
    static let maxCount = 100_000
    static let maxDurationMs = 60_000
    static let maxDataSize = 512
    static let maxRetryCount = 1_000
    static let maxConsecutiveFails = 100

    static let timeoutMs = 1...maxDurationMs
    static let connectRetryCount = 0...maxRetryCount
    static let consecutiveFails = 1...maxConsecutiveFails
    static let connectionIterations = 1...maxCount
    static let mainLoopDelayMs = 0...maxDurationMs
    static let connectionDurationMs = 0...maxDurationMs
    static let gattIterations = 1...maxCount
    static let gattLoopDelayMs = 0...maxDurationMs
    static let writeDataSize = 1...maxDataSize
    static let expectedNotificationSize = 1...maxDataSize

    /// Field messages:
    /// - below min → `{label} must be at least {min}` (or `{label} cannot be negative` when min is 0)
    /// - above max → `{label} must be at most {max}`
    static func rangeError(label: String, value: String, range: ClosedRange<Int>) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            if range.lowerBound > 0 {
                return "\(label) must be at least \(range.lowerBound)"
            }
            return "\(label) is required"
        }
        if trimmed.hasPrefix("-"),
           trimmed.dropFirst().allSatisfy(\.isNumber),
           trimmed.count > 1 {
            if range.lowerBound <= 0 {
                return "\(label) cannot be negative"
            }
            return "\(label) must be at least \(range.lowerBound)"
        }
        guard trimmed.allSatisfy({ $0.isASCII && $0.isNumber }) else {
            return "\(label) must be a number"
        }
        guard let number = Int(trimmed) else {
            return "\(label) must be at most \(range.upperBound)"
        }
        if number < range.lowerBound {
            if range.lowerBound <= 0 {
                return "\(label) cannot be negative"
            }
            return "\(label) must be at least \(range.lowerBound)"
        }
        if number > range.upperBound {
            return "\(label) must be at most \(range.upperBound)"
        }
        return nil
    }
}

struct GATTReliabilityDevice: Identifiable {
    let peripheral: CBPeripheral
    var name: String
    var rssi: Int

    var id: UUID { peripheral.identifier }
}

struct GATTReliabilityCharacteristic: Hashable {
    let uuid: String
}

struct GATTReliabilityService: Hashable {
    let uuid: String
    let writeCharacteristics: [GATTReliabilityCharacteristic]
    let notifyCharacteristics: [GATTReliabilityCharacteristic]
    let readWriteCharacteristics: [GATTReliabilityCharacteristic]
    /// Every readable characteristic (Advanced controls).
    let readCharacteristics: [GATTReliabilityCharacteristic]
    /// Every characteristic on the service regardless of properties (Advanced controls).
    let allCharacteristics: [GATTReliabilityCharacteristic]

    init(
        uuid: String,
        writeCharacteristics: [GATTReliabilityCharacteristic],
        notifyCharacteristics: [GATTReliabilityCharacteristic],
        readWriteCharacteristics: [GATTReliabilityCharacteristic],
        readCharacteristics: [GATTReliabilityCharacteristic] = [],
        allCharacteristics: [GATTReliabilityCharacteristic] = []
    ) {
        self.uuid = uuid
        self.writeCharacteristics = writeCharacteristics
        self.notifyCharacteristics = notifyCharacteristics
        self.readWriteCharacteristics = readWriteCharacteristics
        self.readCharacteristics = readCharacteristics
        self.allCharacteristics = allCharacteristics
    }

    var fingerprint: String {
        let write = writeCharacteristics.map(\.uuid).sorted().joined(separator: ",")
        let notify = notifyCharacteristics.map(\.uuid).sorted().joined(separator: ",")
        let readWrite = readWriteCharacteristics.map(\.uuid).sorted().joined(separator: ",")
        let all = allCharacteristics.map { normalizedUUID($0.uuid) }.sorted().joined(separator: ",")
        return "\(normalizedUUID(uuid))|W:\(write)|N:\(notify)|RW:\(readWrite)|ALL:\(all)"
    }

    /// All unique characteristic UUIDs discovered on this service.
    var allCharacteristicUuids: [String] {
        var seen = Set<String>()
        return (allCharacteristics + readCharacteristics + writeCharacteristics
            + notifyCharacteristics + readWriteCharacteristics)
            .map(\.uuid)
            .filter { seen.insert(normalizedUUID($0)).inserted }
    }

    /// Supported operation flags for `charUuid` on this service.
    func operationSupport(for charUuid: String) -> GATTReliabilitySupportedOperations? {
        let normalized = normalizedUUID(charUuid)
        func contains(_ list: [GATTReliabilityCharacteristic]) -> Bool {
            list.contains { normalizedUUID($0.uuid) == normalized }
        }
        let canRead = contains(readCharacteristics) || contains(readWriteCharacteristics)
        let canWrite = contains(writeCharacteristics) || contains(readWriteCharacteristics)
        let canNotify = contains(notifyCharacteristics)
        return GATTReliabilitySupportedOperations.fromFlags(
            canRead: canRead,
            canWrite: canWrite,
            canNotify: canNotify
        )
    }
}

struct GATTReliabilityConfiguration: Codable {
    var version = 1
    var pairAndBond = false
    var connectionPhy = 1
    var gattDataTesting = true
    var mtuSize = "100"
    var supportedService = "CUSTOM"
    var customServiceUuid = "de8a5aac-a99b-c315-0c80-60d4cbb51224"
    var customWriteCharUuid = "5b026510-4088-c297-46d8-be6c736a087a"
    var customNotifyCharUuid = "61a885a4-41c3-60d0-9a53-6d652a70d29c"
    var testCase = GATTReliabilityTestCase.writeNotify.rawValue
    var numLoopsGattTest = "3"
    var delayBetweenGattTests = "3000"
    var writeDataSize = "5"
    var expectedNotificationsSize = "5"
    var mainLoopNumber = "5"
    var connectionDuration = "3000"
    var delayBetweenMainLoops = "1000"
    var extrasEnabled = false
    var scanTimeoutMs = "\(GATTReliabilityTimeoutDefaults.scanMs)"
    var discoverTimeoutMs = "\(GATTReliabilityTimeoutDefaults.discoverMs)"
    var connectTimeoutMs = "\(GATTReliabilityTimeoutDefaults.connectMs)"
    var disconnectTimeoutMs = "\(GATTReliabilityTimeoutDefaults.disconnectMs)"
    var stopCondition = GATTReliabilityStopCondition.continueOnFail.rawValue
    var consecutiveFailLimit = "3"
    var connectRetryCount = "0"
    var gattOperation = GATTReliabilitySupportedOperations.write.rawValue
    var selectedOperation = GATTReliabilityOperationChoice.write.rawValue
    var writeMethod = GATTReliabilityWriteMethod.withResponse.rawValue
    var operationCharUuid = ""
    var operationServiceUuid = ""
    var payloadMode = GATTReliabilityPayloadMode.random.rawValue
    var fixedHexPayload = ""
    var payloadSeed = "0"

    enum CodingKeys: String, CodingKey {
        case version
        case pairAndBond = "pair_and_bond"
        case connectionPhy = "connection_phy"
        case gattDataTesting = "gatt_data_testing"
        case mtuSize = "mtu_size"
        case supportedService = "supported_service"
        case customServiceUuid = "custom_service_uuid"
        case customWriteCharUuid = "custom_write_char_uuid"
        case customNotifyCharUuid = "custom_notify_char_uuid"
        case testCase = "test_case"
        case numLoopsGattTest = "num_loops_gatt_test"
        case delayBetweenGattTests = "delay_between_gatt_tests_ms"
        case writeDataSize = "write_data_size"
        case expectedNotificationsSize = "expected_notifications_size"
        case mainLoopNumber = "main_loop_number"
        case connectionDuration = "connection_duration_ms"
        case delayBetweenMainLoops = "delay_between_main_loops_ms"
        case extrasEnabled = "extras_enabled"
        case scanTimeoutMs = "scan_timeout_ms"
        case discoverTimeoutMs = "discover_timeout_ms"
        case connectTimeoutMs = "connect_timeout_ms"
        case disconnectTimeoutMs = "disconnect_timeout_ms"
        case stopCondition = "stop_condition"
        case consecutiveFailLimit = "consecutive_fail_limit"
        case connectRetryCount = "connect_retry_count"
        case gattOperation = "gatt_operation"
        case selectedOperation = "selected_operation"
        case writeMethod = "write_method"
        case operationCharUuid = "operation_char_uuid"
        case operationServiceUuid = "operation_service_uuid"
        case payloadMode = "payload_mode"
        case fixedHexPayload = "fixed_hex_payload"
        case payloadSeed = "payload_seed"
    }

    init(
        version: Int = 1,
        pairAndBond: Bool = false,
        connectionPhy: Int = 1,
        gattDataTesting: Bool = true,
        mtuSize: String = "100",
        supportedService: String = "CUSTOM",
        customServiceUuid: String = "de8a5aac-a99b-c315-0c80-60d4cbb51224",
        customWriteCharUuid: String = "5b026510-4088-c297-46d8-be6c736a087a",
        customNotifyCharUuid: String = "61a885a4-41c3-60d0-9a53-6d652a70d29c",
        testCase: String = GATTReliabilityTestCase.writeNotify.rawValue,
        numLoopsGattTest: String = "3",
        delayBetweenGattTests: String = "3000",
        writeDataSize: String = "5",
        expectedNotificationsSize: String = "5",
        mainLoopNumber: String = "5",
        connectionDuration: String = "3000",
        delayBetweenMainLoops: String = "1000",
        extrasEnabled: Bool = false,
        scanTimeoutMs: String = "\(GATTReliabilityTimeoutDefaults.scanMs)",
        discoverTimeoutMs: String = "\(GATTReliabilityTimeoutDefaults.discoverMs)",
        connectTimeoutMs: String = "\(GATTReliabilityTimeoutDefaults.connectMs)",
        disconnectTimeoutMs: String = "\(GATTReliabilityTimeoutDefaults.disconnectMs)",
        stopCondition: String = GATTReliabilityStopCondition.continueOnFail.rawValue,
        consecutiveFailLimit: String = "3",
        connectRetryCount: String = "0",
        gattOperation: String = GATTReliabilitySupportedOperations.write.rawValue,
        selectedOperation: String = GATTReliabilityOperationChoice.write.rawValue,
        writeMethod: String = GATTReliabilityWriteMethod.withResponse.rawValue,
        operationCharUuid: String = "",
        operationServiceUuid: String = "",
        payloadMode: String = GATTReliabilityPayloadMode.random.rawValue,
        fixedHexPayload: String = "",
        payloadSeed: String = "0"
    ) {
        self.version = version
        self.pairAndBond = pairAndBond
        self.connectionPhy = connectionPhy
        self.gattDataTesting = gattDataTesting
        self.mtuSize = mtuSize
        self.supportedService = supportedService
        self.customServiceUuid = customServiceUuid
        self.customWriteCharUuid = customWriteCharUuid
        self.customNotifyCharUuid = customNotifyCharUuid
        self.testCase = testCase
        self.numLoopsGattTest = numLoopsGattTest
        self.delayBetweenGattTests = delayBetweenGattTests
        self.writeDataSize = writeDataSize
        self.expectedNotificationsSize = expectedNotificationsSize
        self.mainLoopNumber = mainLoopNumber
        self.connectionDuration = connectionDuration
        self.delayBetweenMainLoops = delayBetweenMainLoops
        self.extrasEnabled = extrasEnabled
        self.scanTimeoutMs = scanTimeoutMs
        self.discoverTimeoutMs = discoverTimeoutMs
        self.connectTimeoutMs = connectTimeoutMs
        self.disconnectTimeoutMs = disconnectTimeoutMs
        self.stopCondition = stopCondition
        self.consecutiveFailLimit = consecutiveFailLimit
        self.connectRetryCount = connectRetryCount
        self.gattOperation = gattOperation
        self.selectedOperation = selectedOperation
        self.writeMethod = writeMethod
        self.operationCharUuid = operationCharUuid
        self.operationServiceUuid = operationServiceUuid
        self.payloadMode = payloadMode
        self.fixedHexPayload = fixedHexPayload
        self.payloadSeed = payloadSeed
    }

    /// Decode with defaults for missing advanced keys so older configs still import.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        pairAndBond = try c.decodeIfPresent(Bool.self, forKey: .pairAndBond) ?? false
        connectionPhy = try c.decodeIfPresent(Int.self, forKey: .connectionPhy) ?? 1
        gattDataTesting = try c.decodeIfPresent(Bool.self, forKey: .gattDataTesting) ?? true
        mtuSize = try c.decodeIfPresent(String.self, forKey: .mtuSize) ?? "100"
        supportedService = try c.decodeIfPresent(String.self, forKey: .supportedService) ?? "CUSTOM"
        customServiceUuid = try c.decodeIfPresent(String.self, forKey: .customServiceUuid)
            ?? "de8a5aac-a99b-c315-0c80-60d4cbb51224"
        customWriteCharUuid = try c.decodeIfPresent(String.self, forKey: .customWriteCharUuid)
            ?? "5b026510-4088-c297-46d8-be6c736a087a"
        customNotifyCharUuid = try c.decodeIfPresent(String.self, forKey: .customNotifyCharUuid)
            ?? "61a885a4-41c3-60d0-9a53-6d652a70d29c"
        testCase = try c.decodeIfPresent(String.self, forKey: .testCase)
            ?? GATTReliabilityTestCase.writeNotify.rawValue
        numLoopsGattTest = try c.decodeIfPresent(String.self, forKey: .numLoopsGattTest) ?? "3"
        delayBetweenGattTests = try c.decodeIfPresent(String.self, forKey: .delayBetweenGattTests) ?? "3000"
        writeDataSize = try c.decodeIfPresent(String.self, forKey: .writeDataSize) ?? "5"
        expectedNotificationsSize = try c.decodeIfPresent(String.self, forKey: .expectedNotificationsSize) ?? "5"
        mainLoopNumber = try c.decodeIfPresent(String.self, forKey: .mainLoopNumber) ?? "5"
        connectionDuration = try c.decodeIfPresent(String.self, forKey: .connectionDuration) ?? "3000"
        delayBetweenMainLoops = try c.decodeIfPresent(String.self, forKey: .delayBetweenMainLoops) ?? "1000"
        extrasEnabled = try c.decodeIfPresent(Bool.self, forKey: .extrasEnabled) ?? false
        scanTimeoutMs = try c.decodeIfPresent(String.self, forKey: .scanTimeoutMs)
            ?? "\(GATTReliabilityTimeoutDefaults.scanMs)"
        discoverTimeoutMs = try c.decodeIfPresent(String.self, forKey: .discoverTimeoutMs)
            ?? "\(GATTReliabilityTimeoutDefaults.discoverMs)"
        connectTimeoutMs = try c.decodeIfPresent(String.self, forKey: .connectTimeoutMs)
            ?? "\(GATTReliabilityTimeoutDefaults.connectMs)"
        disconnectTimeoutMs = try c.decodeIfPresent(String.self, forKey: .disconnectTimeoutMs)
            ?? "\(GATTReliabilityTimeoutDefaults.disconnectMs)"
        stopCondition = try c.decodeIfPresent(String.self, forKey: .stopCondition)
            ?? GATTReliabilityStopCondition.continueOnFail.rawValue
        consecutiveFailLimit = try c.decodeIfPresent(String.self, forKey: .consecutiveFailLimit) ?? "3"
        connectRetryCount = try c.decodeIfPresent(String.self, forKey: .connectRetryCount) ?? "0"
        gattOperation = try c.decodeIfPresent(String.self, forKey: .gattOperation)
            ?? GATTReliabilitySupportedOperations.write.rawValue
        selectedOperation = try c.decodeIfPresent(String.self, forKey: .selectedOperation)
            ?? GATTReliabilityOperationChoice.write.rawValue
        writeMethod = try c.decodeIfPresent(String.self, forKey: .writeMethod)
            ?? GATTReliabilityWriteMethod.withResponse.rawValue
        operationCharUuid = try c.decodeIfPresent(String.self, forKey: .operationCharUuid) ?? ""
        operationServiceUuid = try c.decodeIfPresent(String.self, forKey: .operationServiceUuid) ?? ""
        payloadMode = try c.decodeIfPresent(String.self, forKey: .payloadMode)
            ?? GATTReliabilityPayloadMode.random.rawValue
        fixedHexPayload = try c.decodeIfPresent(String.self, forKey: .fixedHexPayload) ?? ""
        payloadSeed = try c.decodeIfPresent(String.self, forKey: .payloadSeed) ?? "0"
    }
}

struct GATTReliabilityResult: Codable, Identifiable {
    let id = UUID()
    var mainLoopNumber: Int
    var deviceName: String
    var connection: Bool?
    var bonded: Bool?
    var disconnected: Bool?
    var gattTestLoopNumber: Int?
    var write: Bool?
    var gotExpectedNotification: Bool?
    var readExpectedValue: Bool?
    var read: Bool?
    var testPass: Bool
    var errorMessage: String?
    var connectionDurationMs: Double?

    enum CodingKeys: String, CodingKey {
        case mainLoopNumber
        case deviceName
        case connection
        case bonded
        case disconnected
        case gattTestLoopNumber
        case write
        case gotExpectedNotification
        case readExpectedValue
        case read
        case testPass
        case errorMessage
        case connectionDurationMs
    }

    init(mainLoopNumber: Int, deviceName: String, gattTestLoopNumber: Int? = nil) {
        self.mainLoopNumber = mainLoopNumber
        self.deviceName = deviceName
        self.gattTestLoopNumber = gattTestLoopNumber
        testPass = true
    }
}

struct GATTReliabilityTestInfo: Codable {
    var date: String
    var platform = "ios"
    var deviceModel: String
    var osVersion: String
    var appVersion: String
    var totalExecutionTimeMs: Double
}

struct GATTReliabilityParametersSnapshot: Codable {
    var devicesList: [String]
    var numOfDevices: Int
    var numOfMainLoops: Int
    var gattTestingSelected: Bool
    var testCase: String?
    var supportedProfile: String
    var numOfGattLoops: Int
    var pairAndBond: Bool
}

struct GATTReliabilityTestData: Codable {
    var info: GATTReliabilityTestInfo
    var testParameters: GATTReliabilityParametersSnapshot
    var results: [GATTReliabilityResult]
}

enum GATTReliabilityLogLevel: String {
    case info
    case success
    case warning
    case error
}

struct GATTReliabilityLogEntry: Identifiable {
    let id = UUID()
    let message: String
    let level: GATTReliabilityLogLevel
}

enum GATTReliabilityStepID: String {
    case scan
    case pairAndBond
    case connect
    case gattTesting
    case disconnect
}

struct GATTReliabilityTestStep: Identifiable, Equatable {
    let id: String
    let title: String
    let desc: String
    var progress: Float = 0
    let totalRounds: Int
    var currentRound: Int = 0
}

private func normalizedUUID(_ raw: String) -> String {
    let value = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    if value.hasPrefix("0X"), value.count == 6 {
        return "0000\(value.dropFirst(2))-0000-1000-8000-00805F9B34FB"
    }
    if value.count == 4 {
        return "0000\(value)-0000-1000-8000-00805F9B34FB"
    }
    if value.count == 8 {
        return "\(value)-0000-1000-8000-00805F9B34FB"
    }
    return value
}

final class GATTReliabilityViewModel: NSObject, ObservableObject {
    @Published var screen: GATTReliabilityScreen = .deviceSelection
    @Published var devices: [GATTReliabilityDevice] = []
    @Published var selectedDeviceIDs: Set<UUID> = []
    @Published var isScanning = false
    @Published var isDiscovering = false
    @Published var isRunning = false
    @Published var status = "Select devices to begin"
    @Published var validationError: String?
    @Published var showGattMismatch = false
    @Published var availableServices: [GATTReliabilityService] = []
    @Published var results: [GATTReliabilityResult] = []
    @Published var logs: [GATTReliabilityLogEntry] = []
    @Published var currentDeviceName = ""
    @Published var currentDeviceIndex = 0
    @Published var currentMainLoop = 0
    @Published var steps: [GATTReliabilityTestStep] = []
    @Published var lastTestData: GATTReliabilityTestData?
    @Published var isActivityLogSessionActive = false

    @Published var gattDataTesting = true
    @Published var pairAndBond = false
    @Published var connectionPhy = 1
    @Published var mtuSize = "100"
    @Published var selectedServiceUUID = ""
    @Published var selectedWriteUUID = ""
    @Published var selectedNotifyUUID = ""
    @Published var testCase = GATTReliabilityTestCase.writeNotify
    @Published var gattLoopCount = "3"
    @Published var gattLoopDelay = "3000"
    @Published var writeDataSize = "5"
    @Published var expectedNotificationSize = "5"
    @Published var mainLoopCount = "5"
    @Published var connectionDuration = "3000"
    @Published var mainLoopDelay = "1000"

    // Advanced controls (Extras) — collapsed / off by default.
    @Published var extrasEnabled = false
    @Published var scanTimeoutMs = "\(GATTReliabilityTimeoutDefaults.scanMs)"
    @Published var discoverTimeoutMs = "\(GATTReliabilityTimeoutDefaults.discoverMs)"
    @Published var connectTimeoutMs = "\(GATTReliabilityTimeoutDefaults.connectMs)"
    @Published var disconnectTimeoutMs = "\(GATTReliabilityTimeoutDefaults.disconnectMs)"
    @Published var stopCondition = GATTReliabilityStopCondition.continueOnFail
    @Published var consecutiveFailLimit = "3"
    @Published var connectRetryCount = "0"

    // Advanced controls — Selected Configuration + Operations.
    /// Capability set derived from `operationCharUUID`.
    @Published var supportedOperation = GATTReliabilitySupportedOperations.write
    /// User-selected operation among those supported by `operationCharUUID`.
    @Published var selectedOperation = GATTReliabilityOperationChoice.write
    @Published var writeMethod = GATTReliabilityWriteMethod.withResponse
    @Published var operationCharUUID = ""
    /// Service that owns `operationCharUUID`; empty until a characteristic is picked.
    @Published var operationServiceUUID = ""
    @Published var payloadMode = GATTReliabilityPayloadMode.random
    @Published var fixedHexPayload = ""
    @Published var payloadSeed = "0"

    var selectedDevices: [GATTReliabilityDevice] {
        devices.filter { selectedDeviceIDs.contains($0.id) }
    }

    var selectedService: GATTReliabilityService? {
        availableServices.first { normalizedUUID($0.uuid) == normalizedUUID(selectedServiceUUID) }
    }

    var passedCount: Int { results.filter(\.testPass).count }

    private enum Workflow {
        case idle
        case browsing
        case discoveryConnecting
        case discoveryServices
        case discoveryDisconnecting
        case testScanning
        case testConnecting
        case testServices
        /// Connected and holding for connection-duration when GATT data testing is off.
        case holdingConnection
        case enablingNotifications
        case writingNotify
        case waitingNotification
        case writingRead
        case reading
        /// Advanced Write: waiting for the write response on the advanced characteristic.
        case writingAdvanced
        /// Advanced Read: waiting for the read value of the advanced characteristic.
        case readingAdvanced
        /// Advanced Notify: waiting for the first notification on the advanced characteristic.
        case waitingAdvancedNotification
        /// Advanced mode: writing the GATT data testing characteristic alongside.
        case writingBase
        /// Advanced mode + Write & Read: reading the GATT data testing characteristic back.
        case readingBase
        case testDisconnecting
    }

    private let writeTimeout: TimeInterval =
        TimeInterval(GATTReliabilityTimeoutDefaults.writeMs) / 1000
    private let notificationTimeout: TimeInterval =
        TimeInterval(GATTReliabilityTimeoutDefaults.notificationMs) / 1000
    private let readTimeout: TimeInterval = 5

    private lazy var central = CBCentralManager(delegate: self, queue: .main)
    private var workflow: Workflow = .idle
    private var timeoutWorkItem: DispatchWorkItem?
    private var delayWorkItem: DispatchWorkItem?
    private var characteristicDiscoveriesRemaining = 0
    private var discoveryQueue: [GATTReliabilityDevice] = []
    private var discoveryProfiles: [[GATTReliabilityService]] = []
    private var activePeripheral: CBPeripheral?
    private var activeTarget: GATTReliabilityDevice?
    private var testTargets: [GATTReliabilityDevice] = []
    private var testDeviceIndex = 0
    private var testMainLoop = 1
    private var testGattLoop = 1
    private var runStartedAt: Date?
    private var connectionStartedAt: Date?
    private var pendingResult: GATTReliabilityResult?
    private var writtenPayload = Data()
    private var notificationByteCount = 0
    private var notificationCompletedBeforeWriteResponse = false
    private var stopRequested = false
    private var consecutiveFails = 0
    private var resultsBeforeCurrentMainLoop = 0
    private var scanAttempt = 1
    private var connectAttempt = 1
    private var activeStopCondition = GATTReliabilityStopCondition.continueOnFail
    private var activeConsecutiveFailLimit = 3
    private var activeConnectRetryCount = 0
    private var activeScanTimeoutMs = GATTReliabilityTimeoutDefaults.scanMs
    private var activeDiscoverTimeoutMs = GATTReliabilityTimeoutDefaults.discoverMs
    private var activeConnectTimeoutMs = GATTReliabilityTimeoutDefaults.connectMs
    private var activeDisconnectTimeoutMs = GATTReliabilityTimeoutDefaults.disconnectMs
    /// Non-nil only when Advanced controls + GATT data testing are on and a characteristic is picked.
    private var activeAdvancedOperation: GATTReliabilityOperationChoice?
    private var activeAdvancedServiceUUID = ""
    private var activeAdvancedCharUUID = ""
    private var pendingNotifyCharacteristics: [CBCharacteristic] = []
    private var activeWriteMethod = GATTReliabilityWriteMethod.withResponse
    private var activePayloadMode = GATTReliabilityPayloadMode.random
    private var activeFixedPayload: Data?
    private var payloadGenerator = GATTReliabilitySeededGenerator(seed: 0)
    private let activityLogHelper = SILGATTReliabilityActivityLogHelper()

    override init() {
        super.init()
        _ = central
    }

    deinit {
        activityLogHelper.endSession(reason: "view_model_deallocated")
        timeoutWorkItem?.cancel()
        delayWorkItem?.cancel()
        central.stopScan()
        if let activePeripheral {
            central.cancelPeripheralConnection(activePeripheral)
        }
    }

    /// Starts (or keeps) the shared Realm Activity Log session used by Live Activity Log.
    func ensureActivityLogSession() {
        if !activityLogHelper.isSessionActive {
            activityLogHelper.startSession()
        }
        isActivityLogSessionActive = activityLogHelper.isSessionActive
    }

    /// Ends the Activity Log session so it appears under Demo → LOGS history.
    func endActivityLogSession(reason: String) {
        activityLogHelper.endSession(reason: reason)
        isActivityLogSessionActive = false
    }

    func startScanning() {
        guard !isDiscovering, !isRunning else { return }
        validationError = nil
        guard central.state == .poweredOn else {
            isScanning = false
            status = bluetoothStateMessage
            return
        }
        workflow = .browsing
        devices.removeAll()
        isScanning = true
        central.scanForPeripherals(
            withServices: nil,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]
        )
    }

    func stopScanning() {
        central.stopScan()
        isScanning = false
        if workflow == .browsing {
            workflow = .idle
        }
    }

    func toggleSelection(_ device: GATTReliabilityDevice) {
        if !selectedDeviceIDs.insert(device.id).inserted {
            selectedDeviceIDs.remove(device.id)
        }
    }

    func discoverSelectedDevices() {
        let selection = selectedDevices
        guard !selection.isEmpty else {
            validationError = "Select at least one device"
            return
        }
        stopScanning()
        stopRequested = false
        validationError = nil
        showGattMismatch = false
        isDiscovering = true
        status = "Discovering GATT on \(selection.count) device(s)…"
        discoveryQueue = selection
        discoveryProfiles = []
        ensureActivityLogSession()
        activityLogHelper.logDeviceSelection(deviceNames: selection.map(\.name))
        activityLogHelper.logDiscoveryStarted(deviceCount: selection.count)
        discoverNextDevice()
    }

    func selectService(_ uuid: String) {
        selectedServiceUUID = uuid
        guard let service = selectedService else { return }
        switch testCase {
        case .writeNotify:
            selectedWriteUUID = service.writeCharacteristics.first?.uuid ?? ""
            selectedNotifyUUID = service.notifyCharacteristics.first?.uuid ?? ""
            if !selectedWriteUUID.isEmpty,
               normalizedUUID(selectedWriteUUID) == normalizedUUID(selectedNotifyUUID) {
                testCase = .writeRead
                selectedWriteUUID = (service.readWriteCharacteristics.first
                    ?? service.writeCharacteristics.first)?.uuid ?? ""
            }
        case .writeRead:
            selectedWriteUUID = (service.readWriteCharacteristics.first
                ?? service.writeCharacteristics.first)?.uuid ?? ""
        }
        resolveAdvancedChar()
    }

    func testCaseChanged() {
        selectService(selectedServiceUUID)
    }

    // MARK: - Advanced controls: Selected Configuration + Operations

    /// Every characteristic on the device, across all services (not only the selected service).
    var advancedCharOptions: [GATTReliabilityCharOption] {
        GATTReliabilityAdvancedControls.charOptions(availableServices)
    }

    /// True when the same characteristic UUID appears under several services.
    var advancedHasMultipleCharServices: Bool {
        GATTReliabilityAdvancedControls.hasMultipleCharServices(advancedCharOptions)
    }

    var advancedSelectedCharOption: GATTReliabilityCharOption? {
        let char = normalizedUUID(operationCharUUID)
        let service = operationServiceUUID.isEmpty ? nil : normalizedUUID(operationServiceUUID)
        return advancedCharOptions.first {
            normalizedUUID($0.charUuid) == char
                && (service == nil || normalizedUUID($0.serviceUuid) == service)
        }
    }

    /// Operations the selected characteristic supports (radios shown in the UI).
    var availableOperationChoices: [GATTReliabilityOperationChoice] {
        guard !operationCharUUID.isEmpty else { return [] }
        let support = GATTReliabilityAdvancedControls.supportedOperations(
            services: availableServices,
            serviceUuid: advancedSelectedCharOption?.serviceUuid ?? operationServiceUUID,
            charUuid: operationCharUUID
        ) ?? supportedOperation
        return support.availableChoices
    }

    /// Selected operation, constrained to what the characteristic supports.
    var effectiveSelectedOperation: GATTReliabilityOperationChoice {
        let available = availableOperationChoices
        if available.contains(selectedOperation) { return selectedOperation }
        return available.first ?? selectedOperation
    }

    /// User picked a characteristic in "Selected configuration"; operations follow its properties.
    func selectAdvancedChar(_ option: GATTReliabilityCharOption) {
        let support = GATTReliabilityAdvancedControls.supportedOperations(
            services: availableServices,
            serviceUuid: option.serviceUuid,
            charUuid: option.charUuid
        )
        operationCharUUID = option.charUuid
        operationServiceUUID = option.serviceUuid
        supportedOperation = support ?? supportedOperation
        selectedOperation = GATTReliabilityAdvancedControls.resolveSelectedOperation(
            support: support,
            current: selectedOperation
        )
    }

    /// Re-resolves the characteristic, owning service, capability set and operation radio.
    func resolveAdvancedChar() {
        let resolved = GATTReliabilityAdvancedControls.resolveSelection(
            services: availableServices,
            preferredServiceUuid: selectedServiceUUID.isEmpty ? nil : selectedServiceUUID,
            currentCharUuid: operationCharUUID,
            currentServiceUuid: operationServiceUUID,
            currentSelectedOperation: selectedOperation
        )
        operationCharUUID = resolved.charUuid
        operationServiceUUID = resolved.serviceUuid
        supportedOperation = resolved.support ?? supportedOperation
        selectedOperation = resolved.selectedOperation
    }

    /// Called when the Advanced controls switch is turned on.
    func advancedControlsToggled() {
        if extrasEnabled { resolveAdvancedChar() }
    }

    var fixedHexPayloadError: String? {
        GATTReliabilityPayloadUtils.fixedHexError(fixedHexPayload)
    }

    var payloadSeedError: String? {
        GATTReliabilityPayloadUtils.seedError(payloadSeed)
    }

    /// The engine runs the Advanced operation on the selected characteristic, so it must support it.
    private func advancedOperationError() -> String? {
        guard !operationCharUUID.isEmpty, !operationServiceUUID.isEmpty else {
            return "Select a characteristic UUID in advanced controls"
        }
        let support = GATTReliabilityAdvancedControls.supportedOperations(
            services: availableServices,
            serviceUuid: operationServiceUUID,
            charUuid: operationCharUUID
        )
        let choices = support?.availableChoices ?? []
        return choices.contains(selectedOperation)
            ? nil
            : "Selected characteristic does not support \(selectedOperation.title)"
    }

    func continueToTest() {
        guard validateConfiguration() else { return }
        validationError = nil
        results = []
        logs = []
        steps = []
        lastTestData = nil
        currentDeviceName = ""
        currentDeviceIndex = 0
        currentMainLoop = 0
        status = "Ready to start"
        ensureActivityLogSession()
        activityLogHelper.logConfigurationReady(summary: configurationActivityLogSummary())
        screen = .test
    }

    func backToConfiguration() {
        guard !isRunning else { return }
        // Reset all in-run progress UI (Scan / Connect / GATT / Disconnect bars,
        // rounds, and last-run snapshot) when leaving the test screen.
        results = []
        logs = []
        steps = []
        lastTestData = nil
        currentDeviceName = ""
        currentDeviceIndex = 0
        currentMainLoop = 0
        testTargets = []
        testDeviceIndex = 0
        testMainLoop = 1
        testGattLoop = 1
        runStartedAt = nil
        consecutiveFails = 0
        pendingResult = nil
        activePeripheral = nil
        activeTarget = nil
        workflow = .idle
        validationError = nil
        status = "Ready to start"
        screen = .configuration
    }

    func backToDeviceSelection() {
        stopTest()
        endActivityLogSession(reason: "user_back_to_device_selection")
        availableServices = []
        results = []
        logs = []
        steps = []
        lastTestData = nil
        screen = .deviceSelection
        startScanning()
    }

    func startTest() {
        guard !isRunning, validateConfiguration() else { return }
        stopScanning()
        stopRequested = false
        results = []
        logs = []
        steps = []
        lastTestData = nil
        consecutiveFails = 0
        captureActiveAdvancedSettings()
        testTargets = selectedDevices
        testDeviceIndex = 0
        testMainLoop = 1
        testGattLoop = 1
        runStartedAt = Date()
        isRunning = true
        status = "Starting…"
        ensureActivityLogSession()
        let startSummary =
            "Devices: \(testTargets.count) (\(testTargets.map(\.name).joined(separator: ", ")))\n"
                + "Main loops: \(intValue(mainLoopCount, fallback: 5))\n"
                + "GATT testing: \(gattDataTesting)\n"
                + "Test case: \(testCase.title)\n"
                + configurationActivityLogSummary()
        activityLogHelper.logTestStarted(summary: startSummary)
        addLog(
            "Start Running Test Scenario on \(testTargets.count) device(s), "
                + "\(intValue(mainLoopCount, fallback: 5)) main loops each",
            level: .info
        )
        if extrasEnabled {
            addLog(
                "Advanced timeouts ms — scan:\(activeScanTimeoutMs) discover:\(activeDiscoverTimeoutMs) "
                    + "connect:\(activeConnectTimeoutMs) disconnect:\(activeDisconnectTimeoutMs); "
                    + "stop:\(activeStopCondition.title); connectRetries:\(activeConnectRetryCount)",
                level: .info
            )
        }
        if let operation = activeAdvancedOperation {
            addLog(
                "Advanced operation — \(operation.title) on \(activeAdvancedCharUUID) "
                    + "(service \(activeAdvancedServiceUUID))"
                    + (operation == .write
                        ? "; method: \(activeWriteMethod.title); payload: \(activePayloadMode.title)"
                        : ""),
                level: .info
            )
        }
        beginCurrentMainLoop()
    }

    func stopTest() {
        guard isRunning || isDiscovering else { return }
        stopRequested = true
        cancelPendingWork()
        central.stopScan()
        if let activePeripheral {
            central.cancelPeripheralConnection(activePeripheral)
        }
        if isDiscovering && !isRunning {
            discoveryQueue.removeAll()
            discoveryProfiles.removeAll()
            activePeripheral = nil
            isDiscovering = false
            workflow = .idle
            status = "GATT discovery cancelled"
            activityLogHelper.logDiscoveryFailed(reason: "GATT discovery cancelled")
            return
        }
        activityLogHelper.logTestStopped()
        finishRun(message: "Test stopped!")
    }

    func configurationData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(configurationSnapshot())
    }

    func importConfiguration(from url: URL) {
        do {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let config = try JSONDecoder().decode(
                GATTReliabilityConfiguration.self,
                from: Data(contentsOf: url)
            )
            apply(config)
            validationError = nil
            status = "Configuration imported"
        } catch {
            validationError = "Failed to import configuration: \(error.localizedDescription)"
        }
    }

    func exportConfigurationURL() -> URL? {
        writeTemporaryFile(
            prefix: "gatt_stability_config",
            extension: "json",
            contents: try? configurationData()
        )
    }

    func exportResultsURL() -> URL? {
        guard let lastTestData else { return nil }
        return writeTemporaryFile(
            prefix: "test_results",
            extension: "json",
            contents: try? makeEncoder().encode(lastTestData)
        )
    }

    func exportLogsURL() -> URL? {
        let text = logs.map(\.message).joined(separator: "\n")
        guard !text.isEmpty else { return nil }
        return writeTemporaryFile(
            prefix: "logs",
            extension: "txt",
            contents: text.data(using: .utf8)
        )
    }

    private func discoverNextDevice() {
        guard !stopRequested else { return }
        guard !discoveryQueue.isEmpty else {
            finishDiscovery()
            return
        }
        activeTarget = discoveryQueue.removeFirst()
        activePeripheral = activeTarget?.peripheral
        activePeripheral?.delegate = self
        workflow = .discoveryConnecting
        guard let activePeripheral else {
            failDiscovery("Unable to access selected peripheral")
            return
        }
        central.connect(activePeripheral, options: nil)
        let connectSeconds = TimeInterval(GATTReliabilityTimeoutDefaults.connectMs) / 1000
        scheduleTimeout(after: connectSeconds) { [weak self] in
            self?.failDiscovery("Connection timed out while discovering GATT")
        }
    }

    private func finishDiscovery() {
        isDiscovering = false
        workflow = .idle
        guard let first = discoveryProfiles.first else {
            let message = "No custom GATT services discovered on selected device(s)"
            validationError = message
            activityLogHelper.logDiscoveryFailed(reason: message)
            return
        }
        let firstFingerprint = deviceFingerprint(first)
        if discoveryProfiles.dropFirst().contains(where: { deviceFingerprint($0) != firstFingerprint }) {
            showGattMismatch = true
            selectedDeviceIDs.removeAll()
            status = "Selected devices have different GATT layouts"
            activityLogHelper.logDiscoveryFailed(
                reason: "Selected devices have different GATT services or characteristics"
            )
            return
        }
        availableServices = first
        // Services may include read-only ones; prefer one the Custom test can write to.
        let defaultService = first.first {
            !$0.writeCharacteristics.isEmpty || !$0.readWriteCharacteristics.isEmpty
        } ?? first.first
        if let service = defaultService {
            selectService(service.uuid)
        } else {
            selectedServiceUUID = ""
            selectedWriteUUID = ""
            selectedNotifyUUID = ""
        }
        screen = .configuration
        status = "GATT discovery complete"
        activityLogHelper.logDiscoveryFinished(serviceCount: first.count)
    }

    private func failDiscovery(_ message: String) {
        cancelPendingWork()
        if let activePeripheral {
            central.cancelPeripheralConnection(activePeripheral)
        }
        activePeripheral = nil
        isDiscovering = false
        workflow = .idle
        validationError = message
        activityLogHelper.logDiscoveryFailed(reason: message)
    }

    private func beginCurrentMainLoop() {
        guard isRunning, !stopRequested else { return }
        guard testDeviceIndex < testTargets.count else {
            finishRun(message: "Test Finished!")
            return
        }
        if testMainLoop > intValue(mainLoopCount, fallback: 5) {
            addLog("Finished Main Loops for \(testTargets[testDeviceIndex].name)", level: .success)
            testDeviceIndex += 1
            testMainLoop = 1
            // Give the controller / prior peripheral time before switching targets.
            let delay = milliseconds(mainLoopDelay, fallback: 1000)
            if delay > 0, testDeviceIndex < testTargets.count {
                addLog(
                    "Sleeping before next device for \(Int(delay * 1000)) ms",
                    level: .warning
                )
                scheduleDelay(after: delay) { [weak self] in
                    self?.beginCurrentMainLoop()
                }
            } else {
                beginCurrentMainLoop()
            }
            return
        }

        activeTarget = testTargets[testDeviceIndex]
        currentDeviceName = activeTarget?.name ?? ""
        currentDeviceIndex = testDeviceIndex + 1
        currentMainLoop = testMainLoop
        testGattLoop = 1
        scanAttempt = 1
        connectAttempt = 1
        resultsBeforeCurrentMainLoop = results.count
        if testMainLoop == 1 {
            buildSteps(for: currentDeviceName)
        } else {
            resetStepProgress()
        }
        pendingResult = GATTReliabilityResult(
            mainLoopNumber: testMainLoop,
            deviceName: currentDeviceName
        )
        addLog(
            "Main Loop \(testMainLoop) / \(intValue(mainLoopCount, fallback: 5)) "
                + "on \(currentDeviceName)",
            level: .info
        )

        let delay = testMainLoop > 1 ? milliseconds(mainLoopDelay, fallback: 1000) : 0
        scheduleDelay(after: delay) { [weak self] in
            self?.scanForCurrentTarget()
        }
    }

    private func scanForCurrentTarget() {
        guard isRunning, let target = activeTarget else { return }
        workflow = .testScanning
        if scanAttempt == 1 {
            bumpRound(.scan)
            setStepProgress(.scan, 0.15)
        }
        status = "Scanning for \(target.name)…"
        let totalScanAttempts = 1 + GATTReliabilityTimeoutDefaults.scanRetryCount
        if scanAttempt > 1 {
            addLog(
                "Scan attempt \(scanAttempt)/\(totalScanAttempts) after "
                    + "\(GATTReliabilityTimeoutDefaults.scanRetryDelayMs) ms",
                level: .warning
            )
        }
        addLog(
            "Scanning… search for peripheral \(target.name) (\(target.id.uuidString))",
            level: .info
        )
        central.scanForPeripherals(
            withServices: nil,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]
        )
        let timeoutSeconds = TimeInterval(activeScanTimeoutMs) / 1000
        scheduleTimeout(after: timeoutSeconds) { [weak self] in
            guard let self, self.workflow == .testScanning else { return }
            self.central.stopScan()
            let totalAttempts = 1 + GATTReliabilityTimeoutDefaults.scanRetryCount
            if self.scanAttempt < totalAttempts {
                self.addLog(
                    "Scan attempt \(self.scanAttempt)/\(totalAttempts) timed out, will retry",
                    level: .warning
                )
                self.scanAttempt += 1
                let retryDelay = TimeInterval(GATTReliabilityTimeoutDefaults.scanRetryDelayMs) / 1000
                self.scheduleDelay(after: retryDelay) { [weak self] in
                    self?.scanForCurrentTarget()
                }
            } else {
                self.failCurrentMainLoop(
                    "Scanning timed out after \(self.activeScanTimeoutMs) ms, device not found"
                )
            }
        }
    }

    private func connectForTest(_ peripheral: CBPeripheral) {
        cancelTimeout()
        central.stopScan()
        setStepProgress(.scan, 1)
        if pairAndBond {
            bumpRound(.pairAndBond)
            setStepProgress(.pairAndBond, 0.2)
            setStepProgress(.pairAndBond, 1)
        }
        if connectAttempt == 1 {
            bumpRound(.connect)
            setStepProgress(.connect, 0.1)
            addLog("Found requested peripheral!", level: .success)
        } else {
            let totalAttempts = 1 + activeConnectRetryCount
            addLog(
                "Retry connect attempt \(connectAttempt)/\(totalAttempts)",
                level: .warning
            )
            pendingResult?.connection = nil
            pendingResult?.testPass = true
            pendingResult?.errorMessage = nil
        }
        activePeripheral = peripheral
        peripheral.delegate = self
        workflow = .testConnecting
        connectionStartedAt = Date()
        status = "Connecting to \(currentDeviceName)…"
        central.connect(peripheral, options: nil)
        let timeoutSeconds = TimeInterval(activeConnectTimeoutMs) / 1000
        scheduleTimeout(after: timeoutSeconds) { [weak self] in
            guard let self, self.workflow == .testConnecting else { return }
            self.handleConnectFailure("Peripheral connection timeout")
        }
    }

    private func handleConnectFailure(_ message: String) {
        let totalAttempts = 1 + activeConnectRetryCount
        if connectAttempt < totalAttempts,
           let peripheral = activePeripheral ?? activeTarget?.peripheral {
            connectAttempt += 1
            cancelTimeout()
            // Leave connecting state so a cancel-triggered disconnect is ignored.
            workflow = .idle
            if peripheral.state != .disconnected {
                central.cancelPeripheralConnection(peripheral)
            }
            settleAfterDisconnect { [weak self] in
                guard let self, self.isRunning, !self.stopRequested else { return }
                self.connectForTest(peripheral)
            }
            return
        }
        failCurrentMainLoop(message)
    }

    private func prepareGattTest() {
        setStepProgress(.connect, 1)
        guard gattDataTesting || activeAdvancedOperation != nil else {
            // Connection-only mode: no GATT ops, so do not keep waiting on discovery.
            workflow = .holdingConnection
            addLog(
                "Sleeping before disconnect for "
                    + "\(intValue(connectionDuration, fallback: 3000)) ms",
                level: .warning
            )
            scheduleDelay(after: milliseconds(connectionDuration, fallback: 3000)) { [weak self] in
                guard let self, self.workflow == .holdingConnection else { return }
                self.appendConnectionOnlyResult()
                self.disconnectAfterTest()
            }
            return
        }

        if gattDataTesting, selectedCharacteristic(selectedWriteUUID) == nil {
            failCurrentMainLoop("Write characteristic not found: \(selectedWriteUUID)")
            return
        }
        setStepProgress(.gattTesting, 0.1)
        addLog(
            "CoreBluetooth negotiated maximum write length: "
                + "\(activePeripheral?.maximumWriteValueLength(for: .withResponse) ?? 0)",
            level: .info
        )
        pendingNotifyCharacteristics = []
        if activeAdvancedOperation != nil {
            guard let advancedCharacteristic = advancedCharacteristic() else {
                failCurrentMainLoop("Advanced characteristic not found: \(activeAdvancedCharUUID)")
                return
            }
            if activeAdvancedOperation == .notify {
                pendingNotifyCharacteristics.append(advancedCharacteristic)
            }
        }
        if gattDataTesting && testCase == .writeNotify {
            guard let characteristic = selectedCharacteristic(selectedNotifyUUID) else {
                failCurrentMainLoop("Notify characteristic not found: \(selectedNotifyUUID)")
                return
            }
            let alreadyQueued = pendingNotifyCharacteristics.contains {
                normalizedUUID($0.uuid.uuidString) == normalizedUUID(characteristic.uuid.uuidString)
            }
            if !alreadyQueued {
                pendingNotifyCharacteristics.append(characteristic)
            }
        }
        enableNextNotification()
    }

    private func enableNextNotification() {
        guard !pendingNotifyCharacteristics.isEmpty else {
            startGattIteration()
            return
        }
        let characteristic = pendingNotifyCharacteristics.removeFirst()
        workflow = .enablingNotifications
        setStepProgress(.gattTesting, 0.2)
        activePeripheral?.setNotifyValue(true, for: characteristic)
        scheduleTimeout(after: 5) { [weak self] in
            guard let self, self.workflow == .enablingNotifications else { return }
            self.failCurrentMainLoop("Timeout enabling notifications")
        }
    }

    private func startGattIteration() {
        guard isRunning, !stopRequested else { return }
        let total = max(1, intValue(gattLoopCount, fallback: 3))
        guard testGattLoop <= total else {
            if activeAdvancedOperation == .notify, let characteristic = advancedCharacteristic() {
                activePeripheral?.setNotifyValue(false, for: characteristic)
            }
            if gattDataTesting && testCase == .writeNotify,
               let characteristic = selectedCharacteristic(selectedNotifyUUID) {
                activePeripheral?.setNotifyValue(false, for: characteristic)
            }
            setStepProgress(.gattTesting, 1)
            addLog("Finished GATT loops for \(currentDeviceName)", level: .success)
            disconnectAfterTest()
            return
        }
        workflow = .idle
        let delay = testGattLoop > 1 ? milliseconds(gattLoopDelay, fallback: 3000) : 0
        scheduleDelay(after: delay) { [weak self] in
            self?.performGattIteration()
        }
    }

    private func performGattIteration() {
        guard isRunning, !stopRequested, workflow == .idle else { return }
        guard let peripheral = activePeripheral else {
            failCurrentMainLoop("Peripheral not connected")
            return
        }
        if activeAdvancedOperation == nil, selectedCharacteristic(selectedWriteUUID) == nil {
            failCurrentMainLoop("Write characteristic not found")
            return
        }
        bumpRound(.gattTesting)
        let totalGatt = max(1, intValue(gattLoopCount, fallback: 3))
        let mainLoops = max(1, intValue(mainLoopCount, fallback: 5))
        let completed = (testMainLoop - 1) * totalGatt + (testGattLoop - 1)
        let total = max(1, mainLoops * totalGatt)
        setStepProgress(.gattTesting, 0.2 + 0.7 * Float(completed) / Float(total))
        addLog(
            "GATT Loop \(testGattLoop) / \(totalGatt)",
            level: .info
        )
        pendingResult = GATTReliabilityResult(
            mainLoopNumber: testMainLoop,
            deviceName: currentDeviceName,
            gattTestLoopNumber: testGattLoop
        )
        pendingResult?.connection = true
        notificationByteCount = 0
        notificationCompletedBeforeWriteResponse = false
        if let operation = activeAdvancedOperation {
            performAdvancedOperation(operation, on: peripheral)
            return
        }
        guard let characteristic = selectedCharacteristic(selectedWriteUUID) else {
            failCurrentMainLoop("Write characteristic not found")
            return
        }
        writtenPayload = testCase == .writeNotify
            ? Data([0x01])
            : randomData(count: max(1, intValue(writeDataSize, fallback: 5)))
        notificationByteCount = 0
        notificationCompletedBeforeWriteResponse = false
        workflow = testCase == .writeNotify ? .writingNotify : .writingRead
        peripheral.writeValue(writtenPayload, for: characteristic, type: .withResponse)
        scheduleTimeout(after: writeTimeout) { [weak self] in
            self?.failGattIteration("Write timeout")
        }
    }

    // MARK: Advanced operations

    /// Runs the selected Advanced operation on the advanced characteristic. The GATT data testing
    /// write characteristic is then written alongside (`beginBaseWriteAlongsideAdvanced`).
    private func performAdvancedOperation(
        _ operation: GATTReliabilityOperationChoice,
        on peripheral: CBPeripheral
    ) {
        guard let characteristic = advancedCharacteristic() else {
            completeAdvancedOperation(failure: "Advanced characteristic not found")
            return
        }
        switch operation {
        case .write:
            let withResponse = activeWriteMethod == .withResponse
            let properties = characteristic.properties
            let supported = withResponse
                ? properties.contains(.write)
                : properties.contains(.writeWithoutResponse)
            guard supported else {
                pendingResult?.write = false
                completeAdvancedOperation(
                    failure: "Characteristic does not support \(activeWriteMethod.title) writes"
                )
                return
            }
            guard let payload = nextWritePayload() else {
                pendingResult?.write = false
                completeAdvancedOperation(failure: "Invalid fixed hex payload")
                return
            }
            writtenPayload = payload
            addLog(
                "Trying to write \(payload.map { $0 }) (\(payload.count) size) to service: "
                    + "\(activeAdvancedServiceUUID), char: \(activeAdvancedCharUUID)",
                level: .warning
            )
            if withResponse {
                workflow = .writingAdvanced
                peripheral.writeValue(payload, for: characteristic, type: .withResponse)
                scheduleTimeout(after: writeTimeout) { [weak self] in
                    guard let self, self.workflow == .writingAdvanced else { return }
                    self.pendingResult?.write = false
                    self.completeAdvancedOperation(
                        failure: "Failed Writing: timeout or status failure"
                    )
                }
            } else {
                // Write-without-response has no ATT acknowledgement; the stack accepting the
                // request is the success criterion.
                peripheral.writeValue(payload, for: characteristic, type: .withoutResponse)
                addLog("Written without response: \(payload.map { $0 })", level: .success)
                pendingResult?.write = true
                completeAdvancedOperation(failure: nil)
            }
        case .read:
            workflow = .readingAdvanced
            peripheral.readValue(for: characteristic)
            scheduleTimeout(after: readTimeout) { [weak self] in
                guard let self, self.workflow == .readingAdvanced else { return }
                self.pendingResult?.read = false
                self.completeAdvancedOperation(
                    failure: "Failed Reading from Characteristic \(self.activeAdvancedCharUUID)"
                )
            }
        case .notify:
            workflow = .waitingAdvancedNotification
            scheduleTimeout(after: notificationTimeout) { [weak self] in
                guard let self, self.workflow == .waitingAdvancedNotification else { return }
                self.pendingResult?.gotExpectedNotification = false
                self.completeAdvancedOperation(
                    failure: "Notification timeout after "
                        + "\(GATTReliabilityTimeoutDefaults.notificationMs) ms"
                )
            }
        }
    }

    /// Records the Advanced operation outcome, then runs GATT data testing if enabled.
    private func completeAdvancedOperation(failure: String?) {
        cancelTimeout()
        if let failure {
            pendingResult?.testPass = false
            pendingResult?.errorMessage = failure
            addLog(failure, level: .error)
        }
        guard isRunning, !stopRequested else { return }
        if gattDataTesting {
            beginBaseWriteAlongsideAdvanced()
        } else {
            finishGattIteration()
        }
    }

    /// With Advanced controls enabled, also write to the GATT data testing write characteristic
    /// (and read it back for the Write & Read test case). Any failure is merged into the result.
    private func beginBaseWriteAlongsideAdvanced() {
        guard let peripheral = activePeripheral,
              let characteristic = selectedCharacteristic(selectedWriteUUID) else {
            mergeBaseFailure("Write characteristic not found")
            return
        }
        addLog(
            "Writing to GATT data testing characteristic: \(selectedWriteUUID)",
            level: .info
        )
        // If the advanced operation is a Write on this same characteristic, reuse its write type.
        let sameAsAdvancedWrite = activeAdvancedOperation == .write
            && normalizedUUID(selectedServiceUUID) == normalizedUUID(activeAdvancedServiceUUID)
            && normalizedUUID(selectedWriteUUID) == normalizedUUID(activeAdvancedCharUUID)
        var writeType: CBCharacteristicWriteType =
            sameAsAdvancedWrite && activeWriteMethod == .withoutResponse
            ? .withoutResponse : .withResponse
        // Fall back to the only write type the characteristic offers.
        if writeType == .withResponse, !characteristic.properties.contains(.write),
           characteristic.properties.contains(.writeWithoutResponse) {
            writeType = .withoutResponse
        }
        guard let payload = testCase == .writeNotify ? Data([0x01]) : nextWritePayload() else {
            mergeBaseFailure("Invalid fixed hex payload")
            return
        }
        writtenPayload = payload
        notificationByteCount = 0
        notificationCompletedBeforeWriteResponse = false
        addLog(
            "Trying to write \(payload.map { $0 }) (\(payload.count) size) to service: "
                + "\(selectedServiceUUID), char: \(selectedWriteUUID)",
            level: .warning
        )
        if writeType == .withResponse {
            workflow = .writingBase
            peripheral.writeValue(payload, for: characteristic, type: .withResponse)
            scheduleTimeout(after: writeTimeout) { [weak self] in
                guard let self, self.workflow == .writingBase else { return }
                self.mergeBaseFailure("Failed Writing: timeout or status failure")
            }
        } else {
            peripheral.writeValue(payload, for: characteristic, type: .withoutResponse)
            addLog("Written without response: \(payload.map { $0 })", level: .success)
            baseWriteCompleted()
        }
    }

    /// After the base write: wait for notification for Write & Notify, read back for Write & Read.
    private func baseWriteCompleted() {
        if testCase == .writeNotify {
            if notificationCompletedBeforeWriteResponse {
                finishNotificationIteration()
            } else {
                workflow = .waitingNotification
                scheduleTimeout(after: notificationTimeout) { [weak self] in
                    self?.pendingResult?.gotExpectedNotification = false
                    self?.mergeBaseFailure("Notification timeout after 20000 ms")
                }
            }
            return
        }
        guard testCase == .writeRead else {
            finishGattIteration()
            return
        }
        guard let peripheral = activePeripheral,
              let characteristic = selectedCharacteristic(selectedWriteUUID) else {
            mergeBaseFailure("Read characteristic not found")
            return
        }
        workflow = .readingBase
        peripheral.readValue(for: characteristic)
        scheduleTimeout(after: readTimeout) { [weak self] in
            guard let self, self.workflow == .readingBase else { return }
            self.mergeBaseFailure("Failed Reading from Characteristic \(self.selectedWriteUUID)")
        }
    }

    private func mergeBaseFailure(_ message: String) {
        cancelTimeout()
        let merged = "GATT data testing characteristic \(selectedWriteUUID): \(message)"
        let existing = pendingResult?.errorMessage
        pendingResult?.testPass = false
        pendingResult?.write = false
        pendingResult?.errorMessage = [existing, merged]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: "; ")
        addLog(merged, level: .error)
        finishGattIteration()
    }

    /// Next write payload for the active payload mode; nil for an unparsable Fixed hex payload.
    private func nextWritePayload() -> Data? {
        let size = max(1, intValue(writeDataSize, fallback: 5))
        switch activePayloadMode {
        case .random:
            return randomData(count: size)
        case .randomWithFixedSeed:
            return Data((0..<size).map { _ in
                UInt8.random(in: .min ... .max, using: &payloadGenerator)
            })
        case .fixedHex:
            return activeFixedPayload
        }
    }

    private func advancedCharacteristic() -> CBCharacteristic? {
        characteristic(inService: activeAdvancedServiceUUID, uuid: activeAdvancedCharUUID)
    }

    private func finishGattIteration() {
        cancelTimeout()
        workflow = .idle
        notificationByteCount = 0
        notificationCompletedBeforeWriteResponse = false
        if let pendingResult {
            results.append(pendingResult)
        }
        pendingResult = nil
        testGattLoop += 1
        startGattIteration()
    }

    private func failGattIteration(_ message: String) {
        cancelTimeout()
        pendingResult?.testPass = false
        pendingResult?.errorMessage = message
        addLog(message, level: .error)
        finishGattIteration()
    }

    private func appendConnectionOnlyResult() {
        pendingResult?.connection = true
        if let pendingResult {
            results.append(pendingResult)
        }
        pendingResult = nil
    }

    private func disconnectAfterTest() {
        bumpRound(.disconnect)
        setStepProgress(.disconnect, 0.3)
        guard let peripheral = activePeripheral else {
            completeMainLoop(disconnected: true)
            return
        }
        workflow = .testDisconnecting
        status = "Disconnecting \(currentDeviceName)…"
        central.cancelPeripheralConnection(peripheral)
        let timeoutSeconds = TimeInterval(activeDisconnectTimeoutMs) / 1000
        scheduleTimeout(after: timeoutSeconds) { [weak self] in
            guard let self, self.workflow == .testDisconnecting else { return }
            self.completeMainLoop(disconnected: false)
        }
    }

    private func completeMainLoop(disconnected: Bool) {
        cancelPendingWork()
        setStepProgress(.disconnect, 1)
        let duration = connectionStartedAt.map { Date().timeIntervalSince($0) * 1000 }
        for index in results.indices where
            results[index].deviceName == currentDeviceName
                && results[index].mainLoopNumber == testMainLoop
                && results[index].disconnected == nil {
            results[index].disconnected = disconnected
            results[index].connectionDurationMs = duration
            if !disconnected {
                results[index].testPass = false
                results[index].errorMessage = [
                    results[index].errorMessage,
                    "Disconnect failed"
                ].compactMap { $0 }.joined(separator: " ")
            }
        }
        activePeripheral = nil
        pendingResult = nil
        workflow = .idle
        let iterationResults = Array(results.dropFirst(resultsBeforeCurrentMainLoop))
        let iterationPassed = iterationResults.isEmpty || iterationResults.allSatisfy(\.testPass)
        testMainLoop += 1
        settleAfterDisconnect { [weak self] in
            guard let self else { return }
            if self.shouldStopAfterIteration(iterationPassed) {
                self.addLog(
                    "Stop condition met (\(self.activeStopCondition.title)); ending test early",
                    level: .warning
                )
                self.finishRun(message: "Test Finished!")
                return
            }
            self.beginCurrentMainLoop()
        }
    }

    private func failCurrentMainLoop(_ message: String) {
        cancelPendingWork()
        central.stopScan()
        if pendingResult?.connection != true {
            pendingResult?.connection = false
        }
        pendingResult?.testPass = false
        pendingResult?.errorMessage = message
        if let pendingResult {
            results.append(pendingResult)
        }
        pendingResult = nil
        addLog(message, level: .error)
        if let activePeripheral, activePeripheral.state != .disconnected {
            workflow = .testDisconnecting
            central.cancelPeripheralConnection(activePeripheral)
            let timeoutSeconds = TimeInterval(activeDisconnectTimeoutMs) / 1000
            scheduleTimeout(after: timeoutSeconds) { [weak self] in
                self?.completeMainLoop(disconnected: false)
            }
        } else {
            activePeripheral = nil
            let iterationResults = Array(results.dropFirst(resultsBeforeCurrentMainLoop))
            let iterationPassed = iterationResults.isEmpty || iterationResults.allSatisfy(\.testPass)
            testMainLoop += 1
            settleAfterDisconnect { [weak self] in
                guard let self else { return }
                if self.shouldStopAfterIteration(iterationPassed) {
                    self.addLog(
                        "Stop condition met (\(self.activeStopCondition.title)); ending test early",
                        level: .warning
                    )
                    self.finishRun(message: "Test Finished!")
                    return
                }
                self.beginCurrentMainLoop()
            }
        }
    }

    private func finishRun(message: String) {
        cancelPendingWork()
        central.stopScan()
        isRunning = false
        isDiscovering = false
        workflow = .idle
        status = message
        addLog(message, level: message == "Test Finished!" ? .success : .info)
        let elapsed = runStartedAt.map { Date().timeIntervalSince($0) * 1000 } ?? 0
        let failedCount = results.count - passedCount
        activityLogHelper.logTestFinished(
            message: message,
            passed: passedCount,
            failed: failedCount,
            durationMs: elapsed
        )
        lastTestData = GATTReliabilityTestData(
            info: GATTReliabilityTestInfo(
                date: Self.fileTimestamp.string(from: Date()),
                deviceModel: UIDevice.current.model,
                osVersion: UIDevice.current.systemVersion,
                appVersion: Bundle.main.object(
                    forInfoDictionaryKey: "CFBundleShortVersionString"
                ) as? String ?? "Unknown",
                totalExecutionTimeMs: elapsed
            ),
            testParameters: GATTReliabilityParametersSnapshot(
                devicesList: testTargets.map(\.name),
                numOfDevices: testTargets.count,
                numOfMainLoops: intValue(mainLoopCount, fallback: 5),
                gattTestingSelected: gattDataTesting,
                testCase: testCase.title,
                supportedProfile: "Custom",
                numOfGattLoops: intValue(gattLoopCount, fallback: 3),
                pairAndBond: pairAndBond
            ),
            results: results
        )
        // Keep the Live Activity Log session open until the user leaves Reliability
        // so they can review the finished run without landing on an empty screen.
    }

    private func validateConfiguration() -> Bool {
        guard !selectedDevices.isEmpty else {
            validationError = "Select at least one device"
            return false
        }
        if let error = GATTReliabilityFieldLimits.rangeError(
            label: "Number of connection iterations",
            value: mainLoopCount,
            range: GATTReliabilityFieldLimits.connectionIterations
        ) {
            validationError = error
            return false
        }
        if let error = GATTReliabilityFieldLimits.rangeError(
            label: "Delay between main loops",
            value: mainLoopDelay,
            range: GATTReliabilityFieldLimits.mainLoopDelayMs
        ) {
            validationError = error
            return false
        }
        if !gattDataTesting && !extrasEnabled {
            if let error = GATTReliabilityFieldLimits.rangeError(
                label: "Connection duration",
                value: connectionDuration,
                range: GATTReliabilityFieldLimits.connectionDurationMs
            ) {
                validationError = error
                return false
            }
        }
        if gattDataTesting {
            guard !availableServices.isEmpty else {
                validationError = "No custom GATT services discovered on selected device(s)"
                return false
            }
            guard !selectedServiceUUID.isEmpty else {
                validationError = "Service UUID is required"
                return false
            }
            guard !selectedWriteUUID.isEmpty else {
                validationError = "Write characteristic UUID is required"
                return false
            }
            if testCase == .writeNotify && selectedNotifyUUID.isEmpty {
                validationError = "Notify characteristic UUID is required"
                return false
            }
            if let error = GATTReliabilityFieldLimits.rangeError(
                label: "Number of GATT iterations",
                value: gattLoopCount,
                range: GATTReliabilityFieldLimits.gattIterations
            ) {
                validationError = error
                return false
            }
            if let error = GATTReliabilityFieldLimits.rangeError(
                label: "Delay between GATT iterations",
                value: gattLoopDelay,
                range: GATTReliabilityFieldLimits.gattLoopDelayMs
            ) {
                validationError = error
                return false
            }
            if let error = GATTReliabilityFieldLimits.rangeError(
                label: "Write data size",
                value: writeDataSize,
                range: GATTReliabilityFieldLimits.writeDataSize
            ) {
                validationError = error
                return false
            }
            if testCase == .writeNotify,
               let error = GATTReliabilityFieldLimits.rangeError(
                label: "Expected notification size",
                value: expectedNotificationSize,
                range: GATTReliabilityFieldLimits.expectedNotificationSize
               ) {
                validationError = error
                return false
            }
        }
        guard let mtu = Int(mtuSize), (27...251).contains(mtu) else {
            validationError = "MTU size must be between 27 and 251"
            return false
        }
        if extrasEnabled {
            guard !availableServices.isEmpty else {
                validationError = "No custom GATT services discovered on selected device(s)"
                return false
            }
            if let error = advancedOperationError() {
                validationError = error
                return false
            }
            let timeoutChecks: [(String, String)] = [
                ("Scan timeout", scanTimeoutMs),
                ("Discover timeout", discoverTimeoutMs),
                ("Connect timeout", connectTimeoutMs),
                ("Disconnect timeout", disconnectTimeoutMs)
            ]
            for (label, value) in timeoutChecks {
                if let error = GATTReliabilityFieldLimits.rangeError(
                    label: label,
                    value: value,
                    range: GATTReliabilityFieldLimits.timeoutMs
                ) {
                    validationError = error
                    return false
                }
            }
            if stopCondition == .stopAfterConsecutiveFails,
               let error = GATTReliabilityFieldLimits.rangeError(
                label: "Consecutive fails (X)",
                value: consecutiveFailLimit,
                range: GATTReliabilityFieldLimits.consecutiveFails
               ) {
                validationError = error
                return false
            }
            if let error = GATTReliabilityFieldLimits.rangeError(
                label: "Connect retry count",
                value: connectRetryCount,
                range: GATTReliabilityFieldLimits.connectRetryCount
            ) {
                validationError = error
                return false
            }
            if selectedOperation == .write {
                switch payloadMode {
                case .fixedHex:
                    if let error = fixedHexPayloadError {
                        validationError = error
                        return false
                    }
                case .randomWithFixedSeed:
                    if let error = payloadSeedError {
                        validationError = error
                        return false
                    }
                case .random:
                    break
                }
            }
        }
        return true
    }

    private func configurationSnapshot() -> GATTReliabilityConfiguration {
        GATTReliabilityConfiguration(
            pairAndBond: pairAndBond,
            connectionPhy: connectionPhy,
            gattDataTesting: gattDataTesting,
            mtuSize: mtuSize,
            customServiceUuid: selectedServiceUUID,
            customWriteCharUuid: selectedWriteUUID,
            customNotifyCharUuid: selectedNotifyUUID,
            testCase: testCase.rawValue,
            numLoopsGattTest: gattLoopCount,
            delayBetweenGattTests: gattLoopDelay,
            writeDataSize: writeDataSize,
            expectedNotificationsSize: expectedNotificationSize,
            mainLoopNumber: mainLoopCount,
            connectionDuration: connectionDuration,
            delayBetweenMainLoops: mainLoopDelay,
            extrasEnabled: extrasEnabled,
            scanTimeoutMs: scanTimeoutMs,
            discoverTimeoutMs: discoverTimeoutMs,
            connectTimeoutMs: connectTimeoutMs,
            disconnectTimeoutMs: disconnectTimeoutMs,
            stopCondition: stopCondition.rawValue,
            consecutiveFailLimit: consecutiveFailLimit,
            connectRetryCount: connectRetryCount,
            gattOperation: supportedOperation.rawValue,
            selectedOperation: selectedOperation.rawValue,
            writeMethod: writeMethod.rawValue,
            operationCharUuid: operationCharUUID,
            operationServiceUuid: operationServiceUUID,
            payloadMode: payloadMode.rawValue,
            fixedHexPayload: fixedHexPayload,
            payloadSeed: payloadSeed
        )
    }

    private func apply(_ config: GATTReliabilityConfiguration) {
        pairAndBond = config.pairAndBond
        connectionPhy = config.connectionPhy
        gattDataTesting = config.gattDataTesting
        mtuSize = config.mtuSize
        testCase = GATTReliabilityTestCase(rawValue: config.testCase)
            ?? GATTReliabilityTestCase.allCases.first {
                $0.title.caseInsensitiveCompare(config.testCase) == .orderedSame
            }
            ?? .writeNotify
        gattLoopCount = config.numLoopsGattTest
        gattLoopDelay = config.delayBetweenGattTests
        writeDataSize = config.writeDataSize
        expectedNotificationSize = config.expectedNotificationsSize
        mainLoopCount = config.mainLoopNumber
        connectionDuration = config.connectionDuration
        mainLoopDelay = config.delayBetweenMainLoops
        extrasEnabled = config.extrasEnabled
        scanTimeoutMs = config.scanTimeoutMs
        discoverTimeoutMs = config.discoverTimeoutMs
        connectTimeoutMs = config.connectTimeoutMs
        disconnectTimeoutMs = config.disconnectTimeoutMs
        stopCondition = GATTReliabilityStopCondition.fromNameOrLabel(config.stopCondition)
        consecutiveFailLimit = config.consecutiveFailLimit
        connectRetryCount = config.connectRetryCount
        supportedOperation = GATTReliabilitySupportedOperations
            .fromNameOrLabel(config.gattOperation) ?? .write
        selectedOperation = GATTReliabilityOperationChoice.fromNameOrLabel(config.selectedOperation)
        writeMethod = GATTReliabilityWriteMethod.fromNameOrLabel(config.writeMethod)
        operationCharUUID = config.operationCharUuid
        operationServiceUUID = config.operationServiceUuid
        payloadMode = GATTReliabilityPayloadMode.fromNameOrLabel(config.payloadMode)
        fixedHexPayload = config.fixedHexPayload
        payloadSeed = config.payloadSeed
        defer {
            // Ensure Advanced Controls UUID + derived Operations are populated.
            resolveAdvancedChar()
        }
        if let service = availableServices.first(where: {
            normalizedUUID($0.uuid) == normalizedUUID(config.customServiceUuid)
        }) {
            selectedServiceUUID = service.uuid
            let writeCandidates = testCase == .writeRead
                ? service.readWriteCharacteristics + service.writeCharacteristics
                : service.writeCharacteristics
            selectedWriteUUID = writeCandidates.first(where: {
                normalizedUUID($0.uuid) == normalizedUUID(config.customWriteCharUuid)
            })?.uuid ?? writeCandidates.first?.uuid ?? ""
            selectedNotifyUUID = service.notifyCharacteristics.first(where: {
                normalizedUUID($0.uuid) == normalizedUUID(config.customNotifyCharUuid)
            })?.uuid ?? service.notifyCharacteristics.first?.uuid ?? ""
            if normalizedUUID(selectedWriteUUID) == normalizedUUID(selectedNotifyUUID) {
                testCase = .writeRead
                selectService(service.uuid)
            }
        }
    }

    private func captureActiveAdvancedSettings() {
        if extrasEnabled {
            // Floor timeouts so tiny/glitched UI values cannot fail the run instantly.
            // Discover must cover service + characteristic discovery for the selected service.
            activeScanTimeoutMs = max(
                1_000,
                intValue(scanTimeoutMs, fallback: GATTReliabilityTimeoutDefaults.scanMs)
            )
            activeDiscoverTimeoutMs = max(
                1_000,
                intValue(discoverTimeoutMs, fallback: GATTReliabilityTimeoutDefaults.discoverMs)
            )
            activeConnectTimeoutMs = max(
                1_000,
                intValue(connectTimeoutMs, fallback: GATTReliabilityTimeoutDefaults.connectMs)
            )
            activeDisconnectTimeoutMs = max(
                1_000,
                intValue(disconnectTimeoutMs, fallback: GATTReliabilityTimeoutDefaults.disconnectMs)
            )
            activeStopCondition = stopCondition
            activeConsecutiveFailLimit = max(1, intValue(consecutiveFailLimit, fallback: 3))
            activeConnectRetryCount = max(0, intValue(connectRetryCount, fallback: 0))
        } else {
            activeScanTimeoutMs = GATTReliabilityTimeoutDefaults.scanMs
            activeDiscoverTimeoutMs = GATTReliabilityTimeoutDefaults.discoverMs
            activeConnectTimeoutMs = GATTReliabilityTimeoutDefaults.connectMs
            activeDisconnectTimeoutMs = GATTReliabilityTimeoutDefaults.disconnectMs
            activeStopCondition = .continueOnFail
            activeConsecutiveFailLimit = 3
            activeConnectRetryCount = 0
        }
        captureActiveOperationSettings()
    }

    /// Freezes the Advanced operation + payload settings for the run.
    private func captureActiveOperationSettings() {
        let hasAdvanced = extrasEnabled
            && !operationServiceUUID.isEmpty && !operationCharUUID.isEmpty
        activeAdvancedOperation = hasAdvanced ? selectedOperation : nil
        activeAdvancedServiceUUID = hasAdvanced ? operationServiceUUID : ""
        activeAdvancedCharUUID = hasAdvanced ? operationCharUUID : ""
        activeWriteMethod = extrasEnabled ? writeMethod : .withResponse
        // Extras off → Random. Extras + Write operation → validated payload.
        let usesPayloadSettings = extrasEnabled && selectedOperation == .write
        activePayloadMode = usesPayloadSettings ? payloadMode : .random
        activeFixedPayload = activePayloadMode == .fixedHex
            ? GATTReliabilityPayloadUtils.parseHexPayload(fixedHexPayload)
            : nil
        let seed = activePayloadMode == .randomWithFixedSeed
            ? (Int64(payloadSeed.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0)
            : 0
        payloadGenerator = GATTReliabilitySeededGenerator(seed: seed)
    }

    /// Services to discover during a test run: the GATT data testing service (when enabled),
    /// plus the Advanced operation's service (when enabled and different).
    private var testServiceUUIDs: [String] {
        var uuids: [String] = []
        if gattDataTesting, !selectedServiceUUID.isEmpty {
            uuids.append(selectedServiceUUID)
        }
        if activeAdvancedOperation != nil,
           !activeAdvancedServiceUUID.isEmpty,
           !uuids.contains(where: { normalizedUUID($0) == normalizedUUID(activeAdvancedServiceUUID) }) {
            uuids.append(activeAdvancedServiceUUID)
        }
        return uuids
    }

    /// CBUUID for a stored service/characteristic string (supports 16/32/128-bit forms).
    private func cbUUID(from raw: String) -> CBUUID? {
        let normalized = normalizedUUID(raw)
        guard !normalized.isEmpty else { return nil }
        return CBUUID(string: normalized)
    }

    private func shouldStopAfterIteration(_ iterationPassed: Bool) -> Bool {
        if iterationPassed {
            consecutiveFails = 0
            return false
        }
        consecutiveFails += 1
        switch activeStopCondition {
        case .continueOnFail:
            return false
        case .stopOnFirstFail:
            return true
        case .stopAfterConsecutiveFails:
            return consecutiveFails >= activeConsecutiveFailLimit
        }
    }

    private func settleAfterDisconnect(then action: @escaping () -> Void) {
        guard isRunning, !stopRequested else {
            action()
            return
        }
        let settle = TimeInterval(GATTReliabilityTimeoutDefaults.postDisconnectSettleMs) / 1000
        addLog(
            "Settling after disconnect for \(GATTReliabilityTimeoutDefaults.postDisconnectSettleMs) ms",
            level: .warning
        )
        scheduleDelay(after: settle, action: action)
    }

    private func selectedCharacteristic(_ uuid: String) -> CBCharacteristic? {
        characteristic(inService: selectedServiceUUID, uuid: uuid)
    }

    private func characteristic(inService serviceUUID: String, uuid: String) -> CBCharacteristic? {
        guard let peripheral = activePeripheral else { return nil }
        return peripheral.services?
            .first(where: { normalizedUUID($0.uuid.uuidString) == normalizedUUID(serviceUUID) })?
            .characteristics?
            .first(where: { normalizedUUID($0.uuid.uuidString) == normalizedUUID(uuid) })
    }

    private func profile(for peripheral: CBPeripheral) -> [GATTReliabilityService] {
        let excluded = Set([
            normalizedUUID("1800"),
            normalizedUUID("1801"),
            // Device Information: read-only standard characteristics, not valid stress-test targets.
            normalizedUUID("180A"),
            normalizedUUID("FFF0"),
            normalizedUUID("F000C0C0-0451-4000-B000-000000000000")
        ])
        return (peripheral.services ?? []).compactMap { service in
            let serviceUUID = normalizedUUID(service.uuid.uuidString)
            guard !excluded.contains(serviceUUID) else { return nil }
            let characteristics = service.characteristics ?? []
            let write = characteristics.filter {
                $0.properties.contains(.write) || $0.properties.contains(.writeWithoutResponse)
            }.map { GATTReliabilityCharacteristic(uuid: normalizedUUID($0.uuid.uuidString)) }
            let notify = characteristics.filter {
                $0.properties.contains(.notify) || $0.properties.contains(.indicate)
            }.map { GATTReliabilityCharacteristic(uuid: normalizedUUID($0.uuid.uuidString)) }
            let readWrite = characteristics.filter {
                $0.properties.contains(.read)
                    && ($0.properties.contains(.write) || $0.properties.contains(.writeWithoutResponse))
            }.map { GATTReliabilityCharacteristic(uuid: normalizedUUID($0.uuid.uuidString)) }
            let read = characteristics.filter { $0.properties.contains(.read) }
                .map { GATTReliabilityCharacteristic(uuid: normalizedUUID($0.uuid.uuidString)) }
            let all = characteristics
                .map { GATTReliabilityCharacteristic(uuid: normalizedUUID($0.uuid.uuidString)) }
            // Keep every service that exposes characteristics (read-only ones included) so the
            // Advanced controls can show the whole layout.
            guard !all.isEmpty else { return nil }
            func ordered(_ list: [GATTReliabilityCharacteristic]) -> [GATTReliabilityCharacteristic] {
                Array(Set(list)).sorted { $0.uuid < $1.uuid }
            }
            return GATTReliabilityService(
                uuid: serviceUUID,
                writeCharacteristics: ordered(write),
                notifyCharacteristics: ordered(notify),
                readWriteCharacteristics: ordered(readWrite),
                readCharacteristics: ordered(read),
                allCharacteristics: ordered(all)
            )
        }
    }

    private func deviceFingerprint(_ services: [GATTReliabilityService]) -> String {
        services.map(\.fingerprint).sorted().joined(separator: ";")
    }

    private func buildSteps(for deviceName: String) {
        let mainLoops = max(1, intValue(mainLoopCount, fallback: 5))
        var list: [GATTReliabilityTestStep] = [
            GATTReliabilityTestStep(
                id: GATTReliabilityStepID.scan.rawValue,
                title: "Scan and Discover Device",
                desc: "Start scanning and look for \(deviceName) device",
                totalRounds: mainLoops
            )
        ]
        if pairAndBond {
            list.append(
                GATTReliabilityTestStep(
                    id: GATTReliabilityStepID.pairAndBond.rawValue,
                    title: "Pair and Bond",
                    desc: "Create bond with discovered device",
                    totalRounds: mainLoops
                )
            )
        }
        list.append(
            GATTReliabilityTestStep(
                id: GATTReliabilityStepID.connect.rawValue,
                title: "Connect to the Device",
                desc: "Establish connection and discover services",
                totalRounds: mainLoops
            )
        )
        if gattDataTesting || activeAdvancedOperation != nil {
            let gattLoops = max(1, intValue(gattLoopCount, fallback: 3))
            let desc: String
            if let operation = activeAdvancedOperation {
                let payloadDesc: String
                switch activePayloadMode {
                case .fixedHex: payloadDesc = "fixed hex payload (\(fixedHexPayload))"
                case .randomWithFixedSeed:
                    payloadDesc = "\(writeDataSize) seeded-random bytes (seed=\(payloadSeed))"
                case .random: payloadDesc = "\(writeDataSize) random bytes"
                }
                let advancedDesc: String
                switch operation {
                case .write:
                    advancedDesc = "Write \(payloadDesc) (\(activeWriteMethod.title.lowercased())) to "
                        + "\(activeAdvancedCharUUID), \(gattLoops) times."
                case .read:
                    advancedDesc = "Read \(activeAdvancedCharUUID), \(gattLoops) times."
                case .notify:
                    advancedDesc = "Enable notifications on \(activeAdvancedCharUUID) and wait for a "
                        + "notification, \(gattLoops) times."
                }
                if gattDataTesting {
                    let baseSuffix = testCase == .writeRead
                        ? " and read it back."
                        : " and wait for notification of size \(expectedNotificationSize)."
                    desc = "\(advancedDesc) Also write \(payloadDesc) to \(selectedWriteUUID)\(baseSuffix)"
                } else {
                    desc = advancedDesc
                }
            } else if testCase == .writeNotify {
                desc = "Write \(writeDataSize) bytes and wait for notification "
                    + "of size \(expectedNotificationSize), \(gattLoops) times."
            } else {
                desc = "Write \(writeDataSize) bytes and read its value, \(gattLoops) times."
            }
            list.append(
                GATTReliabilityTestStep(
                    id: GATTReliabilityStepID.gattTesting.rawValue,
                    title: "Execute GATT Testing",
                    desc: desc,
                    totalRounds: mainLoops * gattLoops
                )
            )
        }
        list.append(
            GATTReliabilityTestStep(
                id: GATTReliabilityStepID.disconnect.rawValue,
                title: "Disconnect",
                desc: "Disconnecting from \(deviceName)",
                totalRounds: mainLoops
            )
        )
        steps = list
    }

    private func setStepProgress(_ stepID: GATTReliabilityStepID, _ progress: Float) {
        guard let index = steps.firstIndex(where: { $0.id == stepID.rawValue }) else { return }
        steps[index].progress = min(max(progress, 0), 1)
    }

    private func bumpRound(_ stepID: GATTReliabilityStepID) {
        guard let index = steps.firstIndex(where: { $0.id == stepID.rawValue }) else { return }
        steps[index].currentRound += 1
    }

    private func resetStepProgress() {
        for index in steps.indices {
            steps[index].progress = 0
        }
    }

    private func addLog(_ message: String, level: GATTReliabilityLogLevel) {
        let entry = GATTReliabilityLogEntry(
            message: "[\(Self.logTimestamp.string(from: Date()))] \(message)",
            level: level
        )
        logs.append(entry)
        if level != .info {
            status = message
        }
        activityLogHelper.logReliabilityEvent(message, level: level)
    }

    private func configurationActivityLogSummary() -> String {
        var lines = [
            "Service: \(selectedServiceUUID.isEmpty ? "—" : selectedServiceUUID)",
            "Write characteristic: \(selectedWriteUUID.isEmpty ? "—" : selectedWriteUUID)",
            "Notify characteristic: \(selectedNotifyUUID.isEmpty ? "—" : selectedNotifyUUID)",
            "Test case: \(testCase.title)",
            "GATT loops: \(gattLoopCount)",
            "GATT loop delay (ms): \(gattLoopDelay)",
            "Write size (bytes): \(writeDataSize)",
            "Expected notification size: \(expectedNotificationSize)",
            "Main loops: \(mainLoopCount)",
            "Main loop delay (ms): \(mainLoopDelay)",
            "Connection duration (ms): \(connectionDuration)",
            "Pair and bond: \(pairAndBond)",
            "MTU: \(mtuSize)",
            "PHY: \(connectionPhy)"
        ]
        if extrasEnabled {
            lines.append(contentsOf: [
                "Advanced controls: on",
                "Scan timeout (ms): \(scanTimeoutMs)",
                "Discover timeout (ms): \(discoverTimeoutMs)",
                "Connect timeout (ms): \(connectTimeoutMs)",
                "Disconnect timeout (ms): \(disconnectTimeoutMs)",
                "Stop condition: \(stopCondition.title)",
                "Consecutive fail limit: \(consecutiveFailLimit)",
                "Connect retries: \(connectRetryCount)",
                "Advanced characteristic UUID: \(operationCharUUID.isEmpty ? "—" : operationCharUUID)",
                "Advanced service UUID: \(operationServiceUUID.isEmpty ? "—" : operationServiceUUID)",
                "Advanced operation: \(selectedOperation.title)"
            ])
            if selectedOperation == .write {
                lines.append("Write method: \(writeMethod.title)")
                lines.append("Payload mode: \(payloadMode.title)")
                switch payloadMode {
                case .fixedHex: lines.append("Fixed hex payload: \(fixedHexPayload)")
                case .randomWithFixedSeed: lines.append("Payload seed: \(payloadSeed)")
                case .random: break
                }
            }
        } else {
            lines.append("Advanced controls: off")
        }
        return lines.joined(separator: "\n")
    }

    private func scheduleTimeout(after seconds: TimeInterval, action: @escaping () -> Void) {
        cancelTimeout()
        let work = DispatchWorkItem(block: action)
        timeoutWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func scheduleDelay(after seconds: TimeInterval, action: @escaping () -> Void) {
        delayWorkItem?.cancel()
        let work = DispatchWorkItem(block: action)
        delayWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func cancelTimeout() {
        timeoutWorkItem?.cancel()
        timeoutWorkItem = nil
    }

    private func cancelPendingWork() {
        cancelTimeout()
        delayWorkItem?.cancel()
        delayWorkItem = nil
    }

    private func intValue(_ string: String, fallback: Int) -> Int {
        Int(string.trimmingCharacters(in: .whitespacesAndNewlines)) ?? fallback
    }

    private func positiveInteger(_ string: String) -> Int? {
        guard let value = Int(string.trimmingCharacters(in: .whitespacesAndNewlines)),
              value > 0 else { return nil }
        return value
    }

    private func nonNegativeInteger(_ string: String) -> Int? {
        guard let value = Int(string.trimmingCharacters(in: .whitespacesAndNewlines)),
              value >= 0 else { return nil }
        return value
    }

    private func isIntegerOverflow(_ string: String) -> Bool {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed.allSatisfy(\.isNumber) && Int(trimmed) == nil
    }

    private func milliseconds(_ string: String, fallback: Int) -> TimeInterval {
        TimeInterval(max(0, intValue(string, fallback: fallback))) / 1000
    }

    private func randomData(count: Int) -> Data {
        Data((0..<count).map { _ in UInt8.random(in: .min ... .max) })
    }

    private func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.keyEncodingStrategy = .convertToSnakeCase
        return encoder
    }

    private func writeTemporaryFile(
        prefix: String,
        extension fileExtension: String,
        contents: Data?
    ) -> URL? {
        guard let contents else { return nil }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)_\(Self.fileTimestamp.string(from: Date())).\(fileExtension)")
        do {
            try contents.write(to: url, options: .atomic)
            return url
        } catch {
            validationError = "Could not create export file: \(error.localizedDescription)"
            return nil
        }
    }

    private var bluetoothStateMessage: String {
        switch central.state {
        case .poweredOff: return "Bluetooth is turned off"
        case .unauthorized: return "Bluetooth permission is required"
        case .unsupported: return "Bluetooth LE is not supported"
        case .resetting: return "Bluetooth is resetting"
        default: return "Bluetooth is not ready"
        }
    }

    private static let logTimestamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    private static let fileTimestamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "MM-dd-yyyy_HH_mm_ss"
        return formatter
    }()
}

extension GATTReliabilityViewModel: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central.state == .poweredOn else {
            isScanning = false
            if central.state == .poweredOff {
                activityLogHelper.logBluetoothDisabled()
            }
            if isRunning || isDiscovering {
                stopTest()
            }
            status = bluetoothStateMessage
            return
        }
        if screen == .deviceSelection && !isDiscovering && !isRunning {
            startScanning()
        }
    }

    func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        if workflow == .testScanning {
            guard peripheral.identifier == activeTarget?.id else { return }
            connectForTest(peripheral)
            return
        }
        guard workflow == .browsing else { return }
        let advertisedName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        guard let name = peripheral.name ?? advertisedName, !name.isEmpty else { return }
        let device = GATTReliabilityDevice(
            peripheral: peripheral,
            name: name,
            rssi: RSSI.intValue
        )
        if let index = devices.firstIndex(where: { $0.id == device.id }) {
            devices[index] = device
        } else {
            devices.append(device)
        }
        devices.sort {
            $0.rssi == $1.rssi ? $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
                : $0.rssi > $1.rssi
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        cancelTimeout()
        switch workflow {
        case .discoveryConnecting:
            workflow = .discoveryServices
            peripheral.discoverServices(nil)
            let discoverySeconds =
                TimeInterval(GATTReliabilityTimeoutDefaults.discoverMs) / 1000
            scheduleTimeout(after: discoverySeconds) { [weak self] in
                self?.failDiscovery("Service discovery timed out")
            }
        case .testConnecting:
            pendingResult?.connection = true
            setStepProgress(.connect, 0.5)
            addLog("Device Connected", level: .success)
            if !gattDataTesting && activeAdvancedOperation == nil {
                // Connection-only reliability: skip service/characteristic discovery so a
                // modified Discover Timeout cannot fail runs that do not perform GATT I/O.
                prepareGattTest()
                return
            }
            workflow = .testServices
            // Only discover the selected service — discovering every service's
            // characteristics often exceeds a tightened Discover Timeout.
            let targetUUIDs = testServiceUUIDs.compactMap { cbUUID(from: $0) }
            if !targetUUIDs.isEmpty {
                peripheral.discoverServices(targetUUIDs)
            } else {
                peripheral.discoverServices(nil)
            }
            let discoverySeconds = TimeInterval(activeDiscoverTimeoutMs) / 1000
            scheduleTimeout(after: discoverySeconds) { [weak self] in
                guard let self, self.workflow == .testServices else { return }
                self.failCurrentMainLoop("Service discovery timeout")
            }
        default:
            break
        }
    }

    func centralManager(
        _ central: CBCentralManager,
        didFailToConnect peripheral: CBPeripheral,
        error: Error?
    ) {
        let message = "Failed to connect: \(error?.localizedDescription ?? "unknown error")"
        if isDiscovering {
            failDiscovery(message)
        } else if isRunning {
            handleConnectFailure(message)
        }
    }

    func centralManager(
        _ central: CBCentralManager,
        didDisconnectPeripheral peripheral: CBPeripheral,
        error: Error?
    ) {
        cancelTimeout()
        switch workflow {
        case .discoveryDisconnecting:
            activePeripheral = nil
            discoverNextDevice()
        case .testDisconnecting:
            addLog(
                error == nil ? "Peripheral disconnected!" : "Disconnected: \(error!.localizedDescription)",
                level: error == nil ? .success : .error
            )
            completeMainLoop(disconnected: error == nil)
        case .testConnecting, .testServices, .holdingConnection, .enablingNotifications,
             .writingNotify, .waitingNotification, .writingRead, .reading,
             .writingAdvanced, .readingAdvanced, .waitingAdvancedNotification,
             .writingBase, .readingBase:
            failCurrentMainLoop(
                "Peripheral disconnected unexpectedly"
                    + (error.map { ": \($0.localizedDescription)" } ?? "")
            )
        default:
            break
        }
    }
}

extension GATTReliabilityViewModel: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard error == nil else {
            handleDiscoveryFailure("Service discovery failed: \(error!.localizedDescription)")
            return
        }
        let services = peripheral.services ?? []
        guard !services.isEmpty else {
            handleDiscoveryFailure("Peripheral has no GATT services")
            return
        }

        if workflow == .testServices {
            var targets: [CBService] = []
            for serviceUUID in testServiceUUIDs {
                guard let target = services.first(where: {
                    normalizedUUID($0.uuid.uuidString) == normalizedUUID(serviceUUID)
                }) else {
                    failCurrentMainLoop(
                        "Selected service \(serviceUUID) was not found on the peripheral"
                    )
                    return
                }
                targets.append(target)
            }
            characteristicDiscoveriesRemaining = targets.count
            targets.forEach { peripheral.discoverCharacteristics(nil, for: $0) }
            return
        }

        // Pre-test GATT profile discovery: walk every service.
        characteristicDiscoveriesRemaining = services.count
        services.forEach { peripheral.discoverCharacteristics(nil, for: $0) }
    }

    func peripheral(
        _ peripheral: CBPeripheral,
        didDiscoverCharacteristicsFor service: CBService,
        error: Error?
    ) {
        if let error {
            handleDiscoveryFailure("Characteristic discovery failed: \(error.localizedDescription)")
            return
        }
        characteristicDiscoveriesRemaining -= 1
        guard characteristicDiscoveriesRemaining == 0 else { return }
        cancelTimeout()
        if workflow == .discoveryServices {
            discoveryProfiles.append(profile(for: peripheral))
            workflow = .discoveryDisconnecting
            central.cancelPeripheralConnection(peripheral)
            let disconnectSeconds =
                TimeInterval(GATTReliabilityTimeoutDefaults.disconnectMs) / 1000
            scheduleTimeout(after: disconnectSeconds) { [weak self] in
                guard let self else { return }
                self.activePeripheral = nil
                self.discoverNextDevice()
            }
        } else if workflow == .testServices {
            addLog("Services discovered", level: .success)
            prepareGattTest()
        }
    }

    func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateNotificationStateFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        guard workflow == .enablingNotifications else { return }
        cancelTimeout()
        guard error == nil, characteristic.isNotifying else {
            failCurrentMainLoop(
                "Failed enabling notifications: \(error?.localizedDescription ?? "not enabled")"
            )
            return
        }
        workflow = .idle
        addLog("Notifications enabled", level: .success)
        enableNextNotification()
    }

    func peripheral(
        _ peripheral: CBPeripheral,
        didWriteValueFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        if workflow == .writingAdvanced {
            cancelTimeout()
            if let error {
                pendingResult?.write = false
                completeAdvancedOperation(failure: "Failed Writing: \(error.localizedDescription)")
            } else {
                pendingResult?.write = true
                addLog("Written: \(writtenPayload.map { $0 })", level: .success)
                completeAdvancedOperation(failure: nil)
            }
            return
        }
        if workflow == .writingBase {
            cancelTimeout()
            if let error {
                mergeBaseFailure("Failed Writing: \(error.localizedDescription)")
            } else {
                addLog("Written: \(writtenPayload.map { $0 })", level: .success)
                baseWriteCompleted()
            }
            return
        }
        guard workflow == .writingNotify || workflow == .writingRead else { return }
        cancelTimeout()
        guard error == nil else {
            pendingResult?.write = false
            failGattIteration("Write failed: \(error!.localizedDescription)")
            return
        }
        pendingResult?.write = true
        addLog("Written: \(writtenPayload.map { $0 })", level: .success)
        if workflow == .writingNotify {
            if notificationCompletedBeforeWriteResponse {
                finishNotificationIteration()
            } else {
                workflow = .waitingNotification
                scheduleTimeout(after: notificationTimeout) { [weak self] in
                    self?.pendingResult?.gotExpectedNotification = false
                    self?.failGattIteration("Notification timeout after 20000 ms")
                }
            }
        } else {
            guard let readCharacteristic = selectedCharacteristic(selectedWriteUUID) else {
                failGattIteration("Read characteristic not found")
                return
            }
            workflow = .reading
            peripheral.readValue(for: readCharacteristic)
            scheduleTimeout(after: readTimeout) { [weak self] in
                self?.pendingResult?.read = false
                self?.failGattIteration("Read timeout")
            }
        }
    }

    func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateValueFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        if workflow == .reading {
            cancelTimeout()
            guard error == nil, let value = characteristic.value else {
                pendingResult?.read = false
                failGattIteration("Read failed: \(error?.localizedDescription ?? "no value")")
                return
            }
            pendingResult?.read = true
            pendingResult?.readExpectedValue = value == writtenPayload
            if value != writtenPayload {
                pendingResult?.testPass = false
                pendingResult?.errorMessage = "Read value does not match the written value"
            }
            addLog("Read: \(value.map { $0 })", level: .success)
            finishGattIteration()
            return
        }

        if workflow == .readingAdvanced {
            cancelTimeout()
            guard error == nil, let value = characteristic.value else {
                pendingResult?.read = false
                completeAdvancedOperation(
                    failure: "Failed Reading from Characteristic \(activeAdvancedCharUUID)"
                )
                return
            }
            pendingResult?.read = true
            addLog("Read: \(value.map { $0 })", level: .success)
            completeAdvancedOperation(failure: nil)
            return
        }

        if workflow == .readingBase {
            cancelTimeout()
            guard error == nil, let value = characteristic.value else {
                mergeBaseFailure("Failed Reading from Characteristic \(selectedWriteUUID)")
                return
            }
            addLog("Read: \(value.map { $0 })", level: .success)
            if value == writtenPayload {
                finishGattIteration()
            } else {
                mergeBaseFailure("Read value does not match to the write value")
            }
            return
        }

        if workflow == .waitingAdvancedNotification {
            guard error == nil, let value = characteristic.value,
                  normalizedUUID(characteristic.uuid.uuidString)
                    == normalizedUUID(activeAdvancedCharUUID) else { return }
            addLog("First Notification Received: \(value.map { $0 })", level: .success)
            pendingResult?.gotExpectedNotification = true
            completeAdvancedOperation(failure: nil)
            return
        }

        guard workflow == .writingNotify || workflow == .waitingNotification
              || (workflow == .writingBase && testCase == .writeNotify),
              pendingResult?.gattTestLoopNumber != nil,
              normalizedUUID(characteristic.uuid.uuidString)
                == normalizedUUID(selectedNotifyUUID),
              error == nil,
              let value = characteristic.value else { return }
        notificationByteCount += value.count
        addLog("Got notification with size: \(value.count)", level: .success)
        let expected = max(1, intValue(expectedNotificationSize, fallback: 5))
        guard notificationByteCount >= expected else { return }
        if workflow == .writingNotify || workflow == .writingBase {
            notificationCompletedBeforeWriteResponse = true
        } else {
            finishNotificationIteration()
        }
    }

    private func finishNotificationIteration() {
        let expected = max(1, intValue(expectedNotificationSize, fallback: 5))
        pendingResult?.gotExpectedNotification = notificationByteCount == expected
        if notificationByteCount != expected {
            pendingResult?.testPass = false
            pendingResult?.errorMessage = "Notification size \(notificationByteCount) "
                + "does not match expected size \(expected)"
        }
        finishGattIteration()
    }

    private func handleDiscoveryFailure(_ message: String) {
        if isDiscovering {
            failDiscovery(message)
        } else {
            failCurrentMainLoop(message)
        }
    }
}
