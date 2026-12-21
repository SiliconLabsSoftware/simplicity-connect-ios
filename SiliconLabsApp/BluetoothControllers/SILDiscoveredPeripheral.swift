//
//  SILDiscoveredPeripheral.swift
//  BlueGecko
//
//  Created by Grzegorz Janosz on 09/03/2022.
//  Copyright © 2022 SiliconLabs. All rights reserved.
//

import Foundation
import CoreBluetooth

protocol SILDiscoveredPeripheralDelegate: class {
    func peripheral(_ peripheral: SILDiscoveredPeripheral, didUpdateWithAdvertisementData dictionary: [String: Any]?, andRSSI: NSNumber)
}

@objcMembers
class SILDiscoveredPeripheral: NSObject {
    
    fileprivate let RSSIAppendingString = " RSSI"
    fileprivate let EddystoneService = "FEAA"
    
    var identityKey: String
    var uuid: UUID
    var beacon: SILBeacon!
    var peripheral: CBPeripheral?
    var rssiMeasurementTable = SILRSSIMeasurementTable()
    
    var advertisedLocalName: String?
    var advertisedServiceUUIDs: [CBUUID]?
    var txPowerLevel: NSNumber?
    var manufacturerData: NSData?
    var solicitedServiceUUIDs: [CBUUID]?
    var dataServiceData: [CBUUID : NSData]?
    var advertisingInterval = 0.0
    weak var delegate: SILDiscoveredPeripheralDelegate?
    
    var isFavourite = false
    var isConnectable = false
    var hasTimedOut = false
    
    /// Retains Find My / Find Hub classification across companion ads that omit tracker payloads.
    private var stickyFindMyGoogleBeacon: SILBeacon?
    private var stickyFindMyAppleBeacon: SILBeacon?
    
    private var lastTimestamp = 0.0
    private var packetReceivedCount: Int64 = 0
    
    var isDMPConnectedDeviceConnect: Bool {
        return isContainService(SILServiceNumberConnectedDeviceConnect)
    }

    var isDMPConnectedDeviceProprietary: Bool {
        return isContainService(SILServiceNumberConnectedDeviceProprietary)
    }
    
    var isDMPConnectedDeviceThread: Bool {
        return isContainService(SILServiceNumberConnectedDeviceThread)
    }
    
    var isDMPConnectedDeviceZigbee: Bool {
        return isContainService(SILServiceNumberConnectedDeviceZigbee)
    }
    var isDMPConnectedDeviceSidewalk: Bool {
        return isContainService(SILServiceNumberConnectedDeviceSideWalk)
    }
    var isDMPConnectedDeviceAWSIoT: Bool {
        return isContainService(SILServiceNumberConnectedDeviceAWSIoT)
    }
    
    var isRangeTest: Bool {
        return isContainService(SILServiceNumberRangeTest)
    }
    
    var hasEddystoneService: Bool {
        return isContainService(EddystoneService)
    }
    
    @objc(initWithPeripheral:advertisementData:RSSI:andDiscoveringTimestamp:)
    init(peripheral: CBPeripheral, advertisementData: [String : Any], rssi RSSI: NSNumber, andDiscoveringTimestamp timestamp: Double
    ) {
        identityKey = SILDiscoveredPeripheralIdentifierProvider.provideKeyForCBPeripheral(peripheral)
        uuid = peripheral.identifier
        super.init()
        self.peripheral = peripheral
        commonInit(timestamp: timestamp)
        update(withAdvertisementData: advertisementData, rssi: RSSI, andDiscoveringTimestamp: timestamp)
    }
    
    init(iBeacon: CLBeacon, andDiscoveringTimestamp timestamp: Double) {
        identityKey = SILDiscoveredPeripheralIdentifierProvider.provideKeyForCLBeacon(iBeacon)
        if #available(iOS 13.0, *) {
            uuid = iBeacon.uuid
        } else {
            uuid = iBeacon.proximityUUID
        }
        beacon = SILBeacon(iBeacon: iBeacon)
        beacon.name = SILBeaconIBeacon
        super.init()
        peripheral = nil
        commonInit(timestamp: timestamp)
        update(withIBeacon: iBeacon, andDiscoveringTimestamp: timestamp)
    }
    
    private func commonInit(timestamp: Double) {
        rssiMeasurementTable = SILRSSIMeasurementTable()
        advertisingInterval = 0
        packetReceivedCount = 0
        isConnectable = false
        lastTimestamp = timestamp
        advertisedLocalName = DefaultDeviceName
    }
    
    @objc(updateWithAdvertisementData:RSSI:andDiscoveringTimestamp:)
    func update(withAdvertisementData advertisementData: [String : Any],
        rssi RSSI: NSNumber,
        andDiscoveringTimestamp timestamp: Double
    ) {
        hasTimedOut = false
        let previousName = advertisedLocalName
        let previousBeacon = beacon
        let incomingName = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral!.name
        advertisedLocalName = preferredAdvertisedLocalName(incoming: incomingName, previous: previousName)
        advertisedServiceUUIDs = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]
        txPowerLevel = advertisementData[CBAdvertisementDataTxPowerLevelKey] as? NSNumber
        if !isConnectable, let isConnectable = advertisementData[CBAdvertisementDataIsConnectable] as? NSNumber {
            self.isConnectable = isConnectable.boolValue
        }
        manufacturerData = advertisementData[CBAdvertisementDataManufacturerDataKey] as? NSData
        solicitedServiceUUIDs = advertisementData[CBAdvertisementDataSolicitedServiceUUIDsKey] as? [CBUUID]
        dataServiceData = advertisementData[CBAdvertisementDataServiceDataKey] as? [CBUUID: NSData]
        let parsedBeacon = parseBeaconData(advertisementData)
        beacon = mergeBeacon(previous: previousBeacon, parsed: parsedBeacon)
        if isCorrectAdvertisingPacket(timestamp) {
            packetReceivedCount += 1
            calculateAdvertisingInterval(with: timestamp)
            lastTimestamp = timestamp
        }
        rssiMeasurementTable.addRSSIMeasurement(RSSI)
        delegate?.peripheral(self, didUpdateWithAdvertisementData: advertisementData, andRSSI: RSSI)
    }

    private func preferredAdvertisedLocalName(incoming: String?, previous: String?) -> String? {
        if isUsefulDeviceName(incoming) {
            return incoming
        }
        if isUsefulDeviceName(previous) {
            return previous
        }
        return incoming ?? previous ?? DefaultDeviceName
    }

    private func isUsefulDeviceName(_ name: String?) -> Bool {
        guard let name else { return false }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return trimmed.caseInsensitiveCompare(DefaultDeviceName) != .orderedSame
    }

    /// Prefer Find My / Find Hub classifications over Unspecified so companion ads don't drop tracker type.
    private func mergeBeacon(previous: SILBeacon?, parsed: SILBeacon) -> SILBeacon {
        if parsed.type == .findMyGoogle {
            stickyFindMyGoogleBeacon = parsed
            return parsed
        }
        if parsed.type == .findMyApple {
            // Keep a more specific sticky subtype (e.g. GATT tag) over a weaker
            // Path C "Find My Accessory" rewrite triggered by our own display name.
            if let sticky = stickyFindMyAppleBeacon,
               Self.isMoreSpecificFindMySubtype(sticky.findMySubtype, than: parsed.findMySubtype) {
                return sticky
            }
            stickyFindMyAppleBeacon = parsed
            return parsed
        }
        if let sticky = stickyFindMyAppleBeacon, sticky.type == .findMyApple {
            return sticky
        }
        if let sticky = stickyFindMyGoogleBeacon, sticky.type == .findMyGoogle {
            return sticky
        }
        if let previous, previous.type == .findMyGoogle || previous.type == .findMyApple {
            return previous
        }
        return parsed
    }

    /// AirTag / unpaired > concrete Find My Device > broad Find My Accessory.
    private static func isMoreSpecificFindMySubtype(_ existing: String?, than incoming: String?) -> Bool {
        rankFindMySubtype(existing) > rankFindMySubtype(incoming)
    }

    private static func rankFindMySubtype(_ subtype: String?) -> Int {
        let value = (subtype ?? "").lowercased()
        if value.contains("airtag") || value.contains("unpaired") { return 3 }
        if value.contains("find my device") { return 2 }
        if value.contains("accessory") { return 1 }
        return value.isEmpty ? 0 : 2
    }

    var isFindMyAppleIdentified: Bool {
        beacon?.type == .findMyApple || stickyFindMyAppleBeacon?.type == .findMyApple
    }

    /// Apply Find My classification discovered via GATT probe (FindMyTAg Path B).
    @objc(applyFindMyGATTClassificationWithSubtype:)
    func applyFindMyGATTClassification(subtype: String) {
        applyFindMyGATTClassification(subtype: subtype, displayName: nil)
    }

    /// Apply Find My classification with an optional GATT product display name
    /// (product string from the Find My info service).
    @objc(applyFindMyGATTClassificationWithSubtype:displayName:)
    func applyFindMyGATTClassification(subtype: String, displayName: String?) {
        let classified = SILBeacon()
        classified.type = .findMyApple
        classified.name = SILBeaconFindMyApple
        classified.findMySubtype = subtype
        classified.manufacturerID = String(format: "0x%04X", SILFindMyAdvertisementDecoder.appleCompanyID)
        classified.findMyRawPayloadHex = "Detected via GATT Probe"
        stickyFindMyAppleBeacon = classified
        beacon = classified

        if let displayName, isUsefulDeviceName(displayName) {
            advertisedLocalName = displayName
        } else if subtype.caseInsensitiveCompare("AirTag") == .orderedSame {
            advertisedLocalName = "AirTag"
        } else if !isUsefulDeviceName(advertisedLocalName) {
            advertisedLocalName = subtype
        }
    }

    private func isCorrectAdvertisingPacket(_ currentTimestamp: Double) -> Bool {
        let currentInterval = currentTimestamp - lastTimestamp
        return currentInterval >= 0.005
    }
    
    private func calculateAdvertisingInterval(with currentTimestamp: Double) {
        let add3MsToInterval: Double = 0.003
        let multiplierForBegginingCalculating: Double = 0.0007
        let multiplierForAverageInterval: Double = 0.0014
        let reliableForCalculatingPacketAmount: Int64 = 29
        let minimumCount: Int64 = 10

        let currentInterval = currentTimestamp - lastTimestamp
        
        if currentInterval <= 0 {
            return
        }

        if advertisingInterval == 0 {
            advertisingInterval = currentInterval
        } else if (currentInterval < advertisingInterval * multiplierForBegginingCalculating) && packetReceivedCount < minimumCount {
            advertisingInterval = currentInterval
        } else if currentInterval < advertisingInterval + add3MsToInterval {
            let limitedCount = min(packetReceivedCount, minimumCount)
            advertisingInterval = (advertisingInterval * Double(limitedCount - 1) + currentInterval) / Double(limitedCount)
        } else if currentInterval < advertisingInterval * multiplierForAverageInterval {
            advertisingInterval = Double(advertisingInterval * Double(reliableForCalculatingPacketAmount) + currentInterval) / Double(reliableForCalculatingPacketAmount + 1)
        }
    }
    
    private func parseBeaconData(_ advertisement: [String : Any]?) -> SILBeacon {
        // Apple Find My — same discovery order as FindMyTag sample:
        // manufacturer offline-finding → Find My service UUIDs → name contains "find my".
        if let findMyApple = SILFindMyAdvertisementDecoder.appleFindMyBeacon(
            fromAdvertisement: advertisement,
            peripheralName: advertisedLocalName ?? peripheral?.name,
            manufacturerData: manufacturerData as Data?,
            serviceUUIDs: advertisedServiceUUIDs,
            txPower: txPowerLevel
        ) {
            return findMyApple
        }

        // Google Find Hub tags only: Fast Pair + beacon-actions / companion, or brand allowlist.
        // Bare FEAA FMDN frames (buds / other non-tag FHN advertisers) are not Find Hub.
        if let findMyGoogle = SILFindMyAdvertisementDecoder.googleFindMyBeacon(
            fromAdvertisement: advertisement,
            peripheralName: advertisedLocalName ?? peripheral?.name,
            manufacturerData: manufacturerData as Data?,
            serviceUUIDs: advertisedServiceUUIDs,
            serviceData: dataServiceData
        ) {
            return findMyGoogle
        }

        let feaaUUID = CBUUID(string: EddystoneService)
        if let _ = manufacturerData, let beacon = try? SILBeacon(advertisment: advertisement, name: advertisedLocalName) {
            return beacon
        } else if let dataServiceData = dataServiceData,
                  let data = dataServiceData[feaaUUID] as Data? {
            // Classic Eddystone frames on the same FEAA UUID.
            return SILBeacon(eddystone: data)
        }

        let unknownBeacon = SILBeacon()
        unknownBeacon.name = "Unspecified"
        unknownBeacon.type = .unspecified

        return unknownBeacon
    }
    
    func resetLastTimestampValue() {
        lastTimestamp = 0.0
    }

    func update(withIBeacon iBeacon: CLBeacon, andDiscoveringTimestamp timestamp: Double) {
        advertisedServiceUUIDs = nil
        txPowerLevel = nil
        isConnectable = false
        manufacturerData = nil
        if isCorrectAdvertisingPacket(timestamp) {
            packetReceivedCount += 1
            calculateAdvertisingInterval(with: timestamp)
            lastTimestamp = timestamp
        }
        let rssi = NSNumber(value: iBeacon.rssi)
        rssiMeasurementTable.addRSSIMeasurement(rssi)
        delegate?.peripheral(self, didUpdateWithAdvertisementData: nil, andRSSI: rssi)
    }
        
    private func isContainService(_ serviceUUID: String) -> Bool {
        let service = CBUUID(string: serviceUUID)
        guard let advertisedServiceUUIDs = advertisedServiceUUIDs else {
            return false
        }
        return advertisedServiceUUIDs.contains(service)
    }
    
    func rssiDescription() -> String {
        if let lastMeasurement = rssiMeasurementTable.lastRSSIMeasurement()?.stringValue {
            return lastMeasurement + RSSIAppendingString
        } else {
            return "N/A"
        }
    }

    func rssiValue() -> NSNumber? {
        return rssiMeasurementTable.lastRSSIMeasurement()
    }
}
