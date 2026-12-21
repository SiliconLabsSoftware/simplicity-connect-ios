//
//  SILFindMyAdvertisementDecoder.swift
//  BlueGecko
//
//  Apple Find My detection aligned with FindMyTAg.
//  Google Find Hub (FMDN) — tracker tags only (not buds / other bare FHN advertisers):
//    1. Find Hub tag accessories — Fast Pair (0xFE2C) + beacon-actions UUID, or companion signature
//       (FEAA 0x40 / 0x41 enriches detail when present alongside a tag signature; never alone)
//    2. Brand-name heuristic — known tracker brand substrings (not bare "find hub")
//  Intentionally excludes bare FEAA FMDN frames and network-participant ads (3E1D50CD / 0xFCF1).
//

import Foundation
import CoreBluetooth

@objcMembers
final class SILFindMyAdvertisementDecoder: NSObject {

    static let appleCompanyID: UInt16 = 0x004C
    static let googleFMDNServiceUUID = "FEAA"

    /// Find My offered service (16-bit) — present on many Find My Device / accessory ads.
    static let findMyOfferedServiceUUID = "FD43"
    static let findMysoundServiceUUID = "FD44"

    /// AirTag sound / control service (128-bit).
    static let airTagSoundServiceUUID = "7DFC9000-7D1C-4951-86AA-8D9728F8D66C"
    static let airTagSoundCharacteristic = "7DFC9001-7D1C-4951-86AA-8D9728F8D66C"

    /// Find My info service (128-bit) — manufacturer / product strings live here.
    static let findMyInfoServiceUUID = "87290102-3C51-43B1-A1A9-11B9DC38478B"
    /// Manufacturer name characteristic on the Find My info service.
    static let findMyManufacturerCharacteristic = "6AA50002-6352-4D57-A7B4-003A416FBB0B"
    /// Product / model name characteristic on the Find My info service.
    static let findMyNameCharacteristic = "6AA50003-6352-4D57-A7B4-003A416FBB0B"
    /// Alternate product string seen on some accessories.
    static let findMyModelCharacteristic = "6AA50005-6352-4D57-A7B4-003A416FBB0B"
    
    /// Classic Offline Finding type (paired).
    private static let offlineFindingPayloadType: UInt8 = 0x12
    /// Unpaired AirTag Offline Finding type.
    private static let unpairedAirTagPayloadType: UInt8 = 0x07
    /// Nearby length under type 0x12.
    private static let nearbyPayloadLength: UInt8 = 0x02
    /// Extended Find My type (also appears as length under 0x12 Separated frames).
    private static let findMyExtendedPayloadType: UInt8 = 0x19
    /// Nearby Interaction / extended Find My type (also appears as length under 0x12).
    private static let findMyNearbyInteractionType: UInt8 = 0x1E
    /// Minimum declared length for extended OF types 0x19 / 0x1E (FindMyTAg).
    private static let extendedFindMyMinLength: UInt8 = 0x10

    // MARK: Google Find Hub constants

    /// Fast Pair service UUID (0xFE2C) advertised by Find Hub tag accessories.
    static let fastPairServiceUUID = "FE2C"
    /// Beacon-actions GATT UUID exposed by some Find Hub tags.
    static let findHubTagServiceUUID = "FE2C1238-8366-4814-8EB0-01DE32100BEA"
    /// Link Loss service UUID seen on Find Hub tag companion advertisements.
    static let linkLossServiceUUID = "1803"
    /// Device Information service UUID carrying tag identity in companion advertisements.
    static let deviceInfoServiceUUID = "180A"

    private static let findHubTagCompanionManufacturerID: UInt16 = 0x0059
    private static let findHubTagCompanionTypeByte: UInt8 = 0x5A
    private static let frameTypeNormal: UInt8 = 0x40
    private static let frameTypeUTP: UInt8 = 0x41
    private static let eidLength160 = 20
    private static let eidLength256 = 32


    // MARK: - Apple Find My

    /// Classifies Apple Find My from manufacturer data,
    /// Find My service UUIDs, or name ("find my" / "findmy" / "airtag").
    @objc(appleFindMyBeaconFromAdvertisement:peripheralName:manufacturerData:serviceUUIDs:txPower:)
    static func appleFindMyBeacon(fromAdvertisement advertisement: [String: Any]?,
                                  peripheralName: String?,
                                  manufacturerData: Data?,
                                  serviceUUIDs: [CBUUID]?,
                                  txPower: NSNumber?) -> SILBeacon? {
        // Path A — Apple Offline Finding manufacturer payload (FindMyTAg-aligned):
        // ofType 0x12 / 0x07, or extended 0x19 / 0x1E with length >= 0x10.
        if let manufacturerData,
           let parsed = parseAppleManufacturerDataFinding(manufacturerData: manufacturerData) {
            return makeAppleBeacon(from: parsed, txPower: txPower, detection: "Manufacturer Data")
        }

        // Path B — advertised Find My / AirTag service UUIDs.
        if let services = serviceUUIDs, containsFindMyService(services) {
            let subtype = containsAirTagService(services) ? "AirTag" : "Find My Device"
            return makeAppleBeacon(subtype: subtype,
                                   statusByte: nil,
                                   stateLabel: nil,
                                   manufacturerData: manufacturerData,
                                   txPower: txPower,
                                   detection: "Service UUID")
        }

        // Path C — name heuristic (covers "FindMy", "Find My", "Accessory-Find My", AirTag).
        if nameIndicatesFindMy(peripheralName: peripheralName, advertisement: advertisement) {
            return makeAppleBeacon(subtype: "Find My Accessory",
                                   statusByte: nil,
                                   stateLabel: nil,
                                   manufacturerData: manufacturerData,
                                   txPower: txPower,
                                   detection: "Device Name")
        }

        return nil
    }

    @objc(isAppleFindMyManufacturerData:)
    static func isAppleFindMyManufacturerData(_ data: Data?) -> Bool {
        guard let data else { return false }
        return parseAppleManufacturerDataFinding(manufacturerData: data) != nil
    }

    /// Known Apple product names that use Find My but are not tracker tags.
    private static let findMyNonTagDeviceNameTokens: [String] = [
        "airpods", "iphone", "ipad", "macbook", "imac", "mac mini", "mac pro",
        "apple watch", "watch", "homepod", "appletv", "apple tv"
    ]

    /// Find My *tags* only (tracker / third-party accessory).
    /// Excludes Find My Device subtypes and known non-tag product names.
    @objc(isFindMyTagBeacon:deviceName:)
    static func isFindMyTagBeacon(_ beacon: SILBeacon, deviceName: String?) -> Bool {
        guard beacon.type == .findMyApple else { return false }

        // Explicit product-name exclusion (covers non-tag devices even if subtype is missing/wrong).
        if deviceNameIndicatesFindMyNonTag(deviceName) {
            return false
        }
        if deviceNameIndicatesFindMyNonTag(beacon.findMySubtype) {
            return false
        }

        let subtype = (beacon.findMySubtype ?? "").lowercased()
        if subtype.contains("find my device") {
            return false
        }

        // Whitelist tag subtypes only — empty/unknown subtypes are not treated as tags.
        return subtype.contains("airtag")
            || subtype.contains("accessory")
            || subtype.contains("unpaired")
    }

    private static func deviceNameIndicatesFindMyNonTag(_ deviceName: String?) -> Bool {
        guard let deviceName else { return false }
        let lower = deviceName.lowercased()
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "_", with: " ")
        return findMyNonTagDeviceNameTokens.contains { lower.contains($0) }
    }

    /// True when the selected filter label is Find My (including legacy "Find My Apple").
    @objc(isFindMyFilterName:)
    static func isFindMyFilterName(_ filterName: String?) -> Bool {
        let filter = (filterName ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return filter == "find my" || filter == "find my apple"
    }

    /// FindMyTAg / AirGuard heuristic: connectable peripheral with a completely empty
    /// advertisement (typical after iOS strips Apple 0x004C manufacturer data).
    /// These candidates require a short GATT probe to confirm AirTag / Find My.
    @objc(isConnectableFindMyCandidateWithAdvertisement:peripheral:alreadyIdentified:)
    static func isConnectableFindMyCandidate(advertisement: [String: Any]?,
                                             peripheral: CBPeripheral?,
                                             alreadyIdentified: Bool) -> Bool {
        guard !alreadyIdentified else { return false }
        guard let advertisement else { return false }

        let connectable = (advertisement[CBAdvertisementDataIsConnectable] as? NSNumber)?.boolValue == true
        let noName = {
            let local = (advertisement[CBAdvertisementDataLocalNameKey] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let peripheralName = peripheral?.name?.trimmingCharacters(in: .whitespacesAndNewlines)
            let hasLocal = !(local?.isEmpty ?? true)
            let hasPeripheral = !(peripheralName?.isEmpty ?? true)
            return !hasLocal && !hasPeripheral
        }()
        let noServices = advertisement[CBAdvertisementDataServiceUUIDsKey] == nil
        let noServiceData = advertisement[CBAdvertisementDataServiceDataKey] == nil
        let noManufacturer = advertisement[CBAdvertisementDataManufacturerDataKey] == nil

        return connectable && noName && noServices && noServiceData && noManufacturer
    }

    /// Ordered GATT services to probe (AirTag first), matching FindMyTAg.
    @objc static var findMyProbeServiceUUIDs: [String] {
        [
            airTagSoundServiceUUID,
            findMyOfferedServiceUUID,
            findMyInfoServiceUUID
        ]
    }

    @objc(subtypeForProbedServiceUUID:)
    static func subtype(forProbedServiceUUID uuidString: String) -> String {
        if uuidString.caseInsensitiveCompare(airTagSoundServiceUUID) == .orderedSame {
            return "AirTag"
        }
        return "Find My Device"
    }

    /// GATT characteristics to read on the Find My info service for product naming.
    @objc static var findMyProbeProductCharacteristicUUIDs: [String] {
        [findMyNameCharacteristic, findMyModelCharacteristic]
    }

    /// Maps a GATT product string to an optional subtype override + display name.
    /// Tag product → tag subtype; non-tag product → Find My Device (excluded from tags-only filter).
    /// Other strings only supply a display name (service-based subtype is kept).
    static func classification(fromGATTProductName raw: String?) -> (subtypeOverride: String?, displayName: String)? {
        guard let product = sanitizedGATTString(raw), !product.isEmpty else { return nil }
        let lower = product.lowercased()
        if lower.contains("airtag") {
            return ("AirTag", "AirTag")
        }
        if deviceNameIndicatesFindMyNonTag(product) {
            return ("Find My Device", product)
        }
        return (nil, product)
    }

    /// Decode null-terminated UTF-8/ASCII from a Find My info characteristic value.
    static func sanitizedGATTString(from data: Data?) -> String? {
        guard let data, !data.isEmpty else { return nil }
        let terminated = data.prefix { $0 != 0 }
        guard !terminated.isEmpty else { return nil }
        return sanitizedGATTString(String(bytes: terminated, encoding: .utf8)
            ?? String(bytes: terminated, encoding: .ascii))
    }

    private static func sanitizedGATTString(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\0"))
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Display names we assign after classification — must not re-trigger Path C.
    private static let syntheticFindMyDisplayLabels: Set<String> = [
        "find my device",
        "find my accessory",
        "airtag",
        "find my",
        "find my apple"
    ]

    @objc(appleFindMyBeaconFromManufacturerData:txPower:)
    static func appleFindMyBeacon(fromManufacturerData data: Data?, txPower: NSNumber?) -> SILBeacon? {
        appleFindMyBeacon(fromAdvertisement: nil,
                          peripheralName: nil,
                          manufacturerData: data,
                          serviceUUIDs: nil,
                          txPower: txPower)
    }

    // MARK: - Google Find Hub / FMDN

    @objc(isGoogleFindMyServiceData:)
    static func isGoogleFindMyServiceData(_ data: Data?) -> Bool {
        // Frame + at least a 160-bit EID (standard FMDN tag payload).
        guard let data, data.count >= 1 + eidLength160 else { return false }
        let frameType = data[0]
        return frameType == frameTypeNormal || frameType == frameTypeUTP
    }

    /// Find Hub tags only: tag accessory / companion signatures, or brand allowlist.
    /// Bare FEAA FMDN frames (buds / other non-tag FHN advertisers) are not classified.
    @objc(googleFindMyBeaconFromAdvertisement:peripheralName:manufacturerData:serviceUUIDs:serviceData:)
    static func googleFindMyBeacon(fromAdvertisement advertisement: [String: Any]?,
                                   peripheralName: String?,
                                   manufacturerData: Data?,
                                   serviceUUIDs: [CBUUID]?,
                                   serviceData: [CBUUID: NSData]?) -> SILBeacon? {
        // Path 1 — Fast Pair + beacon-actions, or companion manufacturer signature.
        // FEAA 0x40 / 0x41 may enrich detail when present; it is never enough alone.
        if let beacon = decodeFromFindHubTagSignature(manufacturerData: manufacturerData,
                                                      serviceUUIDs: serviceUUIDs,
                                                      serviceData: serviceData) {
            return beacon
        }
        // Path 2 — tracker brand-name heuristic when FEAA / companion payloads are omitted.
        // Brand allowlist only — do not match bare "find hub" (phone risk).
        if nameIndicatesFindHub(peripheralName: peripheralName, advertisement: advertisement) {
            return makeFindHubNameBeacon(peripheralName: peripheralName, advertisement: advertisement)
        }
        return nil
    }

    /// Backwards-compatible entry used by older call sites that only pass service data + name.
    @objc(googleFindMyBeaconFromAdvertisement:peripheralName:serviceData:)
    static func googleFindMyBeacon(fromAdvertisement advertisement: [String: Any]?,
                                   peripheralName: String?,
                                   serviceData: [CBUUID: NSData]?) -> SILBeacon? {
        googleFindMyBeacon(fromAdvertisement: advertisement,
                           peripheralName: peripheralName,
                           manufacturerData: advertisement?[CBAdvertisementDataManufacturerDataKey] as? Data,
                           serviceUUIDs: advertisement?[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID],
                           serviceData: serviceData)
    }

    /// FEAA-only service data is not enough for tags-only Find Hub classification.
    @objc(googleFindMyBeaconFromServiceData:)
    static func googleFindMyBeacon(fromServiceData data: Data?) -> SILBeacon? {
        _ = data
        return nil
    }

    // MARK: FEAA FMDN frame helpers (enrichment only — not a standalone Find Hub path)

    private static func decodeFeaaPayload(_ serviceData: Data) -> SILBeacon? {
        guard let parsed = parseCurveAndEid(serviceData) else { return nil }

        let frameTypeValue = serviceData[0]
        let isUTPFrame = frameTypeValue == frameTypeUTP
        let utpFromHashedFlags = parsed.hashedFlags.map { ($0 & 0x80) != 0 } ?? false
        let isUTP = isUTPFrame || utpFromHashedFlags

        let beacon = SILBeacon()
        beacon.type = .findMyGoogle
        beacon.name = SILBeaconFindMyG
        beacon.findHubServiceUUID = "0xFEAA"
        beacon.findMyFrameType = NSNumber(value: frameTypeValue)
        beacon.findMySubtype = isUTP ? "Separated (UTP)" : "Normal"
        beacon.findHubUnwantedTrackingProtection = NSNumber(value: isUTP)
        beacon.findHubCurve = parsed.curveLabel
        beacon.findMyEIDLength = NSNumber(value: parsed.eid.count)
        beacon.findHubEphemeralIdentifier = hexString(from: parsed.eid)
        if let hashedFlags = parsed.hashedFlags {
            beacon.findHubHashedFlags = String(format: "0x%02X", hashedFlags)
            beacon.findHubBatteryState = findHubBatteryLabel(for: hashedFlags)
        }
        beacon.findMyRawPayloadHex = hexString(from: serviceData)
        beacon.eddystoneData = serviceData
        return beacon
    }

    // MARK: Path 1 — Find Hub tag accessories (Fast Pair + beacon-actions, or companion)

    private static func decodeFromFindHubTagSignature(manufacturerData: Data?,
                                                      serviceUUIDs: [CBUUID]?,
                                                      serviceData: [CBUUID: NSData]?) -> SILBeacon? {
        guard hasFindHubTagSignature(manufacturerData: manufacturerData,
                                     serviceUUIDs: serviceUUIDs,
                                     serviceData: serviceData) else {
            return nil
        }

        let feaaData = feaaServiceData(from: serviceData)
        let fastPairData = serviceDataValue(serviceData, uuid: fastPairServiceUUID)
        let companionMfg = manufacturerPayload(forCompanyID: findHubTagCompanionManufacturerID,
                                               manufacturerData: manufacturerData)
        let deviceInfoData = serviceDataValue(serviceData, uuid: deviceInfoServiceUUID)

        let matchedServiceUUID: String
        if containsServiceUUID(serviceUUIDs, uuid: findHubTagServiceUUID) {
            matchedServiceUUID = findHubTagServiceUUID.uppercased()
        } else if containsServiceUUID(serviceUUIDs, uuid: fastPairServiceUUID)
                    || serviceDataValue(serviceData, uuid: fastPairServiceUUID) != nil {
            matchedServiceUUID = "0xFE2C"
        } else if hasFindHubTagCompanionSignature(manufacturerData: manufacturerData,
                                                  serviceUUIDs: serviceUUIDs,
                                                  serviceData: serviceData) {
            matchedServiceUUID = "0x1803/0x180A"
        } else {
            matchedServiceUUID = findHubTagServiceUUID.uppercased()
        }

        // Prefer rich FEAA frame detail when the tag also advertises FMDN service data.
        if let feaaData,
           isGoogleFindMyServiceData(feaaData),
           let enriched = decodeFeaaPayload(feaaData) {
            let isUTP = enriched.findHubUnwantedTrackingProtection?.boolValue == true
            enriched.findHubServiceUUID = matchedServiceUUID
            enriched.findMySubtype = isUTP ? "Find Hub Tag (UTP)" : "Find Hub Tag (Normal)"
            return enriched
        }

        let frameTypeValue = feaaData?.first
        let isUTP = frameTypeValue == frameTypeUTP
        let rawPayload = feaaData ?? fastPairData ?? companionMfg ?? deviceInfoData

        let beacon = SILBeacon()
        beacon.type = .findMyGoogle
        beacon.name = SILBeaconFindMyG
        beacon.findHubServiceUUID = matchedServiceUUID
        beacon.findMySubtype = "Find Hub Tag"
        beacon.findHubCurve = "Unknown"
        beacon.findHubUnwantedTrackingProtection = NSNumber(value: isUTP)
        if let frameTypeValue {
            beacon.findMyFrameType = NSNumber(value: frameTypeValue)
            beacon.findMySubtype = isUTP ? "Find Hub Tag (UTP)" : "Find Hub Tag (Normal)"
        }
        if let feaaData {
            beacon.findMyEIDLength = NSNumber(value: max(feaaData.count - 1, 0))
            beacon.eddystoneData = feaaData
        }
        if let rawPayload {
            beacon.findMyRawPayloadHex = hexString(from: rawPayload)
        } else {
            beacon.findMyRawPayloadHex = "Detected via Find Hub Tag Signature"
        }
        return beacon
    }

    /// Fast Pair + beacon-actions UUID together, OR companion manufacturer signature.
    private static func hasFindHubTagSignature(manufacturerData: Data?,
                                               serviceUUIDs: [CBUUID]?,
                                               serviceData: [CBUUID: NSData]?) -> Bool {
        if hasFindHubTagServiceUuid(serviceUUIDs: serviceUUIDs, serviceData: serviceData) {
            return true
        }
        return hasFindHubTagCompanionSignature(manufacturerData: manufacturerData,
                                               serviceUUIDs: serviceUUIDs,
                                               serviceData: serviceData)
    }

    /// Matches: FIND_HUB_TAG_SERVICE_UUID && (Fast Pair UUID or Fast Pair service data).
    private static func hasFindHubTagServiceUuid(serviceUUIDs: [CBUUID]?,
                                                 serviceData: [CBUUID: NSData]?) -> Bool {
        guard containsServiceUUID(serviceUUIDs, uuid: findHubTagServiceUUID) else {
            return false
        }
        return containsServiceUUID(serviceUUIDs, uuid: fastPairServiceUUID)
            || serviceDataValue(serviceData, uuid: fastPairServiceUUID) != nil
    }

    /// Companion advertisement: manufacturer 0x0059 type 0x5A + Link Loss + Device Info service data.
    private static func hasFindHubTagCompanionSignature(manufacturerData: Data?,
                                                        serviceUUIDs: [CBUUID]?,
                                                        serviceData: [CBUUID: NSData]?) -> Bool {
        guard let payload = manufacturerPayload(forCompanyID: findHubTagCompanionManufacturerID,
                                                manufacturerData: manufacturerData),
              payload.count >= 2,
              payload[1] == findHubTagCompanionTypeByte else {
            return false
        }
        return containsServiceUUID(serviceUUIDs, uuid: linkLossServiceUUID)
            && serviceDataValue(serviceData, uuid: deviceInfoServiceUUID) != nil
    }

    // MARK: Path 2 — Find Hub brand-name heuristic

    /// Allowlisted tracker brand substrings only.
    /// Intentionally excludes bare "find hub" / network-participant phone ads.
    private static let findHubBrandNameTokens: [String] = [
        "chipolo",
        "motorola",
        "moto",
        "jiotaggo",
        "jiotag",
        "pebblebee",
        "mosa"
    ]

    private static func nameIndicatesFindHub(peripheralName: String?, advertisement: [String: Any]?) -> Bool {
        let localName = advertisement?[CBAdvertisementDataLocalNameKey] as? String
        let candidates = [peripheralName, localName]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        for name in candidates {
            let lower = name.lowercased()
                .replacingOccurrences(of: " ", with: "")
                .replacingOccurrences(of: "-", with: "")
                .replacingOccurrences(of: "_", with: "")
            if findHubBrandNameTokens.contains(where: { lower.contains($0) }) {
                return true
            }
        }
        return false
    }

    private static func makeFindHubNameBeacon(peripheralName: String?,
                                              advertisement: [String: Any]?) -> SILBeacon {
        let localName = advertisement?[CBAdvertisementDataLocalNameKey] as? String
        let display = [peripheralName, localName]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }

        let beacon = SILBeacon()
        beacon.type = .findMyGoogle
        beacon.name = SILBeaconFindMyG
        beacon.findMySubtype = "Find Hub Tag"
        beacon.findHubServiceUUID = "Name"
        beacon.findHubCurve = "Unknown"
        if let display {
            beacon.findMyRawPayloadHex = "Detected via Device Name (\(display))"
        } else {
            beacon.findMyRawPayloadHex = "Detected via Device Name"
        }
        return beacon
    }

    // MARK: - Detail strings

    @objc(detailStringForBeacon:)
    static func detailString(for beacon: SILBeacon) -> String {
        switch beacon.type {
        case .findMyApple:
            return appleDetailString(for: beacon)
        case .findMyGoogle:
            return googleDetailString(for: beacon)
        default:
            return ""
        }
    }

    private static func appleDetailString(for beacon: SILBeacon) -> String {
        var lines = [
            "Network: Apple Find My",
            "Beacon Type: \(SILBeaconFindMyApple)",
            "Company ID: \(beacon.manufacturerID ?? "0x004C")"
        ]
        if let subtype = beacon.findMySubtype, !subtype.isEmpty {
            lines.append("Kind: \(subtype)")
        }
        if let status = beacon.findMyStatusByte {
            let statusValue = status.uint8Value
            lines.append(String(format: "Status Byte: 0x%02X", statusValue))
            lines.append("Battery: \(batteryLabel(forStatus: statusValue))")
            lines.append("Owner recently connected: \((statusValue & 0x04) != 0 ? "Yes" : "No")")
        }
        if let raw = beacon.findMyRawPayloadHex, !raw.isEmpty {
            if raw.hasPrefix("Detected via") {
                lines.append(raw)
            } else {
                lines.append("Raw Payload: 0x\(raw)")
                lines.append("Payload Length: \(raw.count / 2) bytes")
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func googleDetailString(for beacon: SILBeacon) -> String {
        var lines = [
            "Network: Google Find Hub",
            "Beacon Type: \(SILBeaconFindMyG)"
        ]
        if let serviceUUID = beacon.findHubServiceUUID, !serviceUUID.isEmpty {
            lines.append("Service UUID: \(serviceUUID)")
        }
        if let frame = beacon.findMyFrameType {
            lines.append(String(format: "Frame Type: 0x%02X", frame.uint8Value))
        }
        if let subtype = beacon.findMySubtype, !subtype.isEmpty {
            lines.append("Tracking Mode: \(subtype)")
        }
        if let curve = beacon.findHubCurve, !curve.isEmpty {
            lines.append("Curve: \(curve)")
        }
        if let eidLength = beacon.findMyEIDLength {
            lines.append("EID Length: \(eidLength) bytes")
        }
        if let eid = beacon.findHubEphemeralIdentifier, !eid.isEmpty {
            lines.append("Ephemeral ID: 0x\(eid)")
        }
        if let utp = beacon.findHubUnwantedTrackingProtection {
            lines.append("Unwanted Tracking Protection: \(utp.boolValue ? "Yes" : "No")")
        }
        if let hashedFlags = beacon.findHubHashedFlags, !hashedFlags.isEmpty {
            lines.append("Hashed Flags: \(hashedFlags)")
        }
        if let battery = beacon.findHubBatteryState, !battery.isEmpty {
            lines.append("Battery: \(battery)")
        }
        if let raw = beacon.findMyRawPayloadHex, !raw.isEmpty {
            if raw.hasPrefix("Detected via") {
                lines.append(raw)
            } else {
                lines.append("Raw Payload: 0x\(raw)")
                lines.append("Payload Length: \(raw.count / 2) bytes")
            }
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - FEAA curve / EID parsing (parseCurveAndEid)

    private struct ParsedFindHubPayload {
        let curveLabel: String
        let eid: Data
        let hashedFlags: UInt8?
    }

    private static func parseCurveAndEid(_ serviceData: Data) -> ParsedFindHubPayload? {
        guard serviceData.count > 1 else { return nil }
        let payloadLength = serviceData.count - 1

        switch payloadLength {
        case eidLength160, eidLength160 + 1:
            let eidEnd = 1 + eidLength160
            let eid = serviceData.subdata(in: 1..<eidEnd)
            let hashedFlags = eidEnd < serviceData.count ? serviceData[eidEnd] : nil
            return ParsedFindHubPayload(curveLabel: "SECP160R1", eid: eid, hashedFlags: hashedFlags)

        case eidLength256, eidLength256 + 1:
            let eidEnd = 1 + eidLength256
            let eid = serviceData.subdata(in: 1..<eidEnd)
            let hashedFlags = eidEnd < serviceData.count ? serviceData[eidEnd] : nil
            return ParsedFindHubPayload(curveLabel: "SECP256R1", eid: eid, hashedFlags: hashedFlags)

        default:
            return parseUnknownCurvePayload(serviceData)
        }
    }

    /// Accept non-standard FEAA Find Hub payload lengths seen on some trackers,
    /// but require at least a 160-bit EID so non-tag FEAA ads are not classified as Find Hub.
    private static func parseUnknownCurvePayload(_ serviceData: Data) -> ParsedFindHubPayload? {
        guard serviceData.count > 1 else { return nil }
        let payloadWithoutFrame = serviceData.subdata(in: 1..<serviceData.count)
        guard payloadWithoutFrame.count >= eidLength160 else { return nil }

        if payloadWithoutFrame.count == eidLength160 {
            return ParsedFindHubPayload(curveLabel: "Unknown",
                                        eid: payloadWithoutFrame,
                                        hashedFlags: nil)
        }

        let eid = payloadWithoutFrame.subdata(in: 0..<eidLength160)
        let hashedFlags = payloadWithoutFrame.count == eidLength160 + 1
            ? payloadWithoutFrame[eidLength160]
            : payloadWithoutFrame.last
        return ParsedFindHubPayload(curveLabel: "Unknown",
                                    eid: eid,
                                    hashedFlags: hashedFlags)
    }

    private static func findHubBatteryLabel(for hashedFlags: UInt8) -> String {
        switch (hashedFlags >> 5) & 0x03 {
        case 0: return "Unsupported"
        case 1: return "Normal"
        case 2: return "Low"
        default: return "Critically Low"
        }
    }

    // MARK: - Advertisement helpers

    private static func feaaServiceData(from serviceData: [CBUUID: NSData]?) -> Data? {
        serviceDataValue(serviceData, uuid: googleFMDNServiceUUID)
    }

    private static func serviceDataValue(_ serviceData: [CBUUID: NSData]?, uuid: String) -> Data? {
        guard let serviceData else { return nil }
        let target = CBUUID(string: uuid)
        if let data = serviceData[target] as Data? {
            return data
        }
        // Match 16-bit vs 128-bit UUID forms (CoreBluetooth CBUUID equality).
        for (key, value) in serviceData {
            if key == target {
                return value as Data
            }
        }
        return nil
    }

    private static func containsServiceUUID(_ serviceUUIDs: [CBUUID]?, uuid: String) -> Bool {
        guard let serviceUUIDs else { return false }
        let target = CBUUID(string: uuid)
        return serviceUUIDs.contains(target)
    }

    /// CoreBluetooth manufacturer data is company ID (2 LE bytes) + payload.
    private static func manufacturerPayload(forCompanyID companyID: UInt16,
                                            manufacturerData: Data?) -> Data? {
        guard let manufacturerData, manufacturerData.count >= 2 else { return nil }
        let idLE = UInt16(manufacturerData[0]) | (UInt16(manufacturerData[1]) << 8)
        if idLE == companyID {
            return manufacturerData.count > 2
                ? manufacturerData.subdata(in: 2..<manufacturerData.count)
                : Data()
        }
        let idBE = (UInt16(manufacturerData[0]) << 8) | UInt16(manufacturerData[1])
        if idBE == companyID, manufacturerData.count > 2 {
            return manufacturerData.subdata(in: 2..<manufacturerData.count)
        }
        return nil
    }

    // MARK: - Private Apple Offline Finding

    private struct AppleOfflineFindingParse {
        let subtype: String
        let stateLabel: String
        let statusByte: UInt8
        let declaredLength: UInt8
        let payloadWithoutCompanyID: Data
        let rawManufacturerData: Data
    }
    /// Accepts CoreBluetooth manufacturer data (company ID + payload) or payload-only bytes.
    /// Type gates match FindMyTAg: 0x12 / 0x07, or extended 0x19 / 0x1E with length >= 0x10.
    private static func parseAppleManufacturerDataFinding(manufacturerData data: Data) -> AppleOfflineFindingParse? {
        guard let payload = applePayloadBytes(fromManufacturerData: data) else { return nil }
        // Need type + length + status (FindMyTAg requires full mfr data.count >= 5 with company ID).
        guard payload.count >= 3 else { return nil }

        // Exclude classic iBeacon manufacturer payload (type 0x02, length 0x15).
        if payload.count >= 2, payload[0] == 0x02, payload[1] == 0x15 {
            return nil
        }

        let ofType = payload[0]
        let declaredLength = payload[1]
        let isKnownFindMyType = ofType == offlineFindingPayloadType || ofType == unpairedAirTagPayloadType
        let isExtendedFindMyType = (ofType == findMyExtendedPayloadType || ofType == findMyNearbyInteractionType)
            && declaredLength >= extendedFindMyMinLength

        guard isKnownFindMyType || isExtendedFindMyType else { return nil }

        let status = payload[2]
        let subtype = trackerKind(statusByte: status, ofType: ofType)
        let label = offlineFindingStateLabel(forOfType: ofType, declaredLength: declaredLength)

        return AppleOfflineFindingParse(subtype: subtype,
                                        stateLabel: label,
                                        statusByte: status,
                                        declaredLength: declaredLength,
                                        payloadWithoutCompanyID: payload,
                                        rawManufacturerData: data)
    }

    private static func applePayloadBytes(fromManufacturerData data: Data) -> Data? {
        guard data.count >= 2 else { return nil }

        let companyID = UInt16(data[0]) | (UInt16(data[1]) << 8)
        if companyID == appleCompanyID {
            // CoreBluetooth: company ID (2 LE bytes) + Apple payload.
            return data.count > 2 ? data.subdata(in: 2..<data.count) : nil
        }

        // Already payload-only (OF type at byte 0).
        if isOfflineFindingTypeByte(data[0]) {
            return data
        }

        // Some stacks may report company ID as big-endian 0x004C.
        let companyIDBE = (UInt16(data[0]) << 8) | UInt16(data[1])
        if companyIDBE == appleCompanyID, data.count > 2 {
            return data.subdata(in: 2..<data.count)
        }

        return nil
    }

    private static func isOfflineFindingTypeByte(_ byte: UInt8) -> Bool {
        byte == offlineFindingPayloadType
            || byte == unpairedAirTagPayloadType
            || byte == findMyExtendedPayloadType
            || byte == findMyNearbyInteractionType
    }

    /// Status byte: bits 6–7 = battery; AirTags commonly use the 0x10 family across battery levels.
    /// Matches FindMyTAg `trackerKind(statusByte:ofType:)`.
    private static func trackerKind(statusByte: UInt8, ofType: UInt8) -> String {
        // Unpaired AirTag OF type.
        if ofType == unpairedAirTagPayloadType {
            return "AirTag"
        }

        // `(status & 0x1F) == 0x10` matches AirTag across battery + maintained variants.
        if (statusByte & 0x1F) == 0x10 {
            return "AirTag"
        }

        let deviceType = statusByte & 0x0F
        // Known non-zero device types seen for phones / other non-tag Find My devices.
        if [0x01, 0x02, 0x03, 0x05, 0x06].contains(deviceType) {
            return "Find My Device"
        }

        return "Find My Accessory"
    }

    private static func offlineFindingStateLabel(forOfType ofType: UInt8, declaredLength: UInt8) -> String {
        if ofType == unpairedAirTagPayloadType {
            return "Unpaired"
        }
        if ofType == findMyExtendedPayloadType || ofType == findMyNearbyInteractionType {
            return ofType == findMyNearbyInteractionType ? "Nearby Interaction" : "Extended"
        }
        // Classic 0x12 — use declared length for Nearby / Separated hints when present.
        switch declaredLength {
        case nearbyPayloadLength:
            return "Nearby"
        case findMyExtendedPayloadType:
            return "Separated"
        case findMyNearbyInteractionType:
            return "Nearby Interaction"
        default:
            return "Offline Finding"
        }
    }

    private static func batteryLabel(forStatus status: UInt8) -> String {
        switch (status >> 6) & 0x03 {
        case 0: return "Full"
        case 1: return "Medium"
        case 2: return "Low"
        default: return "Critically Low"
        }
    }

    private static func makeAppleBeacon(from parsed: AppleOfflineFindingParse,
                                        txPower: NSNumber?,
                                        detection: String) -> SILBeacon {
        let beacon = SILBeacon()
        beacon.type = .findMyApple
        beacon.name = SILBeaconFindMyApple
        beacon.txPower = txPower
        beacon.manufacturerID = String(format: "0x%04X", appleCompanyID)
        beacon.findMyStatusByte = NSNumber(value: parsed.statusByte)
        if let stateLabel = Optional.some(parsed.stateLabel), !stateLabel.isEmpty {
            beacon.findMySubtype = "\(parsed.subtype) (\(stateLabel))"
        } else {
            beacon.findMySubtype = parsed.subtype
        }
        beacon.findMyRawPayloadHex = hexString(from: parsed.payloadWithoutCompanyID)
        return beacon
    }

    private static func makeAppleBeacon(subtype: String,
                                        statusByte: NSNumber?,
                                        stateLabel: String?,
                                        manufacturerData: Data?,
                                        txPower: NSNumber?,
                                        detection: String) -> SILBeacon {
        let beacon = SILBeacon()
        beacon.type = .findMyApple
        beacon.name = SILBeaconFindMyApple
        beacon.txPower = txPower
        beacon.manufacturerID = String(format: "0x%04X", appleCompanyID)
        beacon.findMyStatusByte = statusByte
        if let stateLabel, !stateLabel.isEmpty {
            beacon.findMySubtype = "\(subtype) (\(stateLabel))"
        } else {
            beacon.findMySubtype = subtype
        }
        if let manufacturerData, let payload = applePayloadBytes(fromManufacturerData: manufacturerData) {
            beacon.findMyRawPayloadHex = hexString(from: payload)
            if statusByte == nil, payload.count >= 3 {
                beacon.findMyStatusByte = NSNumber(value: payload[2])
            }
        } else {
            beacon.findMyRawPayloadHex = "Detected via \(detection)"
        }
        return beacon
    }

    private static func nameIndicatesFindMy(peripheralName: String?, advertisement: [String: Any]?) -> Bool {
        let localName = advertisement?[CBAdvertisementDataLocalNameKey] as? String
        let candidates = [peripheralName, localName]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        for name in candidates {
            // Skip labels we assign ourselves (e.g. GATT "Find My Device") so Path C
            // does not rewrite a specific subtype into the broad "Find My Accessory".
            let normalizedLabel = name.lowercased()
            if syntheticFindMyDisplayLabels.contains(normalizedLabel) {
                continue
            }
            if deviceNameIndicatesFindMyNonTag(name) {
                continue
            }
            // Normalize spaces / hyphens / underscores so "Accessory-Find My" → "accessoryfindmy".
            let lower = normalizedLabel
                .replacingOccurrences(of: " ", with: "")
                .replacingOccurrences(of: "-", with: "")
                .replacingOccurrences(of: "_", with: "")
            if lower.contains("findmy") || lower.contains("airtag") {
                return true
            }
        }
        return false
    }

    private static func containsFindMyService(_ services: [CBUUID]) -> Bool {
        let targets: Set<String> = [
            findMyOfferedServiceUUID.uppercased(),
            airTagSoundServiceUUID.uppercased(),
            findMysoundServiceUUID.uppercased(),
            findMyInfoServiceUUID.uppercased()
        ]
        return services.contains { targets.contains($0.uuidString.uppercased()) }
    }
//    (airTagSoundService, .airTag),
//    (findMyOfferedService, .findMyDevice),
//    (findMyInfoService, .findMyDevice),
    private static func containsAirTagService(_ services: [CBUUID]) -> Bool {
        services.contains { $0.uuidString.uppercased() == airTagSoundServiceUUID.uppercased() }
    }

    private static func hexString(from data: Data) -> String {
        data.map { String(format: "%02X", $0) }.joined()
    }
}
