//
//  SILFindMyProbeManager.swift
//  BlueGecko
//
//  GATT-based Find My / AirTag identification adapted from FindMyTAg / AirGuard.
//  Reuses SILCentralManager's CBCentralManager (no second central / scan).
//  After services are found, reads Find My info product characteristics
//  (6AA50003 / 6AA50005) so tag vs non-tag product names can be distinguished.
//

import Foundation
import CoreBluetooth

/// Probes connectable empty advertisements for AirTag / Find My GATT services.
@objcMembers
final class SILFindMyProbeManager: NSObject {
    static let shared = SILFindMyProbeManager()

    private weak var browserCentralManager: SILCentralManager?

    private var identifyingIDs = Set<UUID>()
    private var ignoredIDs = Set<UUID>()
    /// Probe IDs whose upcoming didDisconnect must not run the user-disconnect path.
    private var suppressUserDisconnectIDs = Set<UUID>()
    private var pendingProbes: [UUID: Set<String>] = [:]
    private var confirmedSubtype: [UUID: String] = [:]
    private var confirmedDisplayName: [UUID: String] = [:]
    private var pendingProductReads: [UUID: Set<CBUUID>] = [:]
    private var peripheralsByID: [UUID: CBPeripheral] = [:]
    private var discoveredByID: [UUID: SILDiscoveredPeripheral] = [:]
    private var activeProbeCount = 0
    private let maxConcurrentProbes = 2
    private var waitingIDs: [UUID] = []
    private let probeTimeout: TimeInterval = 12

    private override init() {
        super.init()
    }

    private var central: CBCentralManager? {
        browserCentralManager?.centralManager
    }

    // MARK: - Public API (called from SILCentralManager)

    /// Called from Browser discovery. Starts a silent GATT probe when the ad matches
    /// FindMyTAg's connectable-empty heuristic and the peripheral is not yet Find My classified.
    @objc(considerDiscoveredPeripheral:advertisementData:centralManager:)
    func consider(discoveredPeripheral: SILDiscoveredPeripheral,
                  advertisementData: [String: Any]?,
                  centralManager browserManager: SILCentralManager) {
        browserCentralManager = browserManager

        guard let peripheral = discoveredPeripheral.peripheral else { return }
        let id = peripheral.identifier

        if ignoredIDs.contains(id) { return }
        if discoveredPeripheral.isFindMyAppleIdentified { return }

        guard SILFindMyAdvertisementDecoder.isConnectableFindMyCandidate(
            advertisement: advertisementData,
            peripheral: peripheral,
            alreadyIdentified: false
        ) else {
            return
        }

        guard !identifyingIDs.contains(id) else { return }

        discoveredByID[id] = discoveredPeripheral
        peripheralsByID[id] = peripheral
        enqueueProbe(for: id)
    }

    @objc(isProbingPeripheral:)
    func isProbing(_ peripheral: CBPeripheral) -> Bool {
        identifyingIDs.contains(peripheral.identifier)
    }

    /// True while a silent probe is active, or for the disconnect that ends a probe.
    @objc(shouldIgnoreDisconnectForPeripheral:)
    func shouldIgnoreDisconnect(for peripheral: CBPeripheral) -> Bool {
        let id = peripheral.identifier
        if identifyingIDs.contains(id) { return true }
        if suppressUserDisconnectIDs.remove(id) != nil { return true }
        return false
    }

    /// Forwarded from SILCentralManager.didConnectPeripheral for silent probes.
    @objc(handleDidConnectPeripheral:)
    func handleDidConnect(_ peripheral: CBPeripheral) {
        guard identifyingIDs.contains(peripheral.identifier) else { return }
        peripheral.delegate = self
        discoverProbeServices(on: peripheral)
    }

    /// Forwarded from SILCentralManager.didFailToConnectPeripheral for silent probes.
    @objc(handleDidFailToConnectPeripheral:)
    func handleDidFailToConnect(_ peripheral: CBPeripheral) {
        finishProbe(for: peripheral.identifier, peripheral: peripheral, cancelConnection: false)
    }

    /// User is connecting this peripheral — cancel any in-flight silent probe first.
    @objc(cancelProbeForUserConnectWithPeripheral:)
    func cancelProbeForUserConnect(with peripheral: CBPeripheral) {
        let id = peripheral.identifier
        guard identifyingIDs.contains(id) else { return }
        // Drop probe state without canceling the connection the user is about to use.
        identifyingIDs.remove(id)
        pendingProbes.removeValue(forKey: id)
        pendingProductReads.removeValue(forKey: id)
        confirmedSubtype.removeValue(forKey: id)
        confirmedDisplayName.removeValue(forKey: id)
        suppressUserDisconnectIDs.remove(id)
        waitingIDs.removeAll { $0 == id }
        activeProbeCount = max(0, activeProbeCount - 1)
        drainWaitQueue()
    }

    // MARK: - Probe queue

    private func enqueueProbe(for id: UUID) {
        if activeProbeCount >= maxConcurrentProbes {
            if !waitingIDs.contains(id) {
                waitingIDs.append(id)
            }
            return
        }
        beginProbe(for: id)
    }

    private func beginProbe(for id: UUID) {
        guard let central, central.state == .poweredOn else { return }
        guard let peripheral = peripheralsByID[id] else { return }
        guard !identifyingIDs.contains(id) else { return }

        identifyingIDs.insert(id)
        confirmedSubtype.removeValue(forKey: id)
        confirmedDisplayName.removeValue(forKey: id)
        pendingProductReads.removeValue(forKey: id)
        pendingProbes[id] = Set(SILFindMyAdvertisementDecoder.findMyProbeServiceUUIDs.map { $0.uppercased() })
        activeProbeCount += 1

        peripheral.delegate = self

        if peripheral.state == .connected {
            discoverProbeServices(on: peripheral)
        } else {
            // Raw connect — do not go through SILCentralManager.connectPeripheral: (stops scan / UI).
            central.connect(peripheral, options: nil)
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + probeTimeout) { [weak self] in
            self?.handleProbeTimeout(for: id)
        }
    }

    private func discoverProbeServices(on peripheral: CBPeripheral) {
        let uuids = SILFindMyAdvertisementDecoder.findMyProbeServiceUUIDs.map { CBUUID(string: $0) }
        peripheral.discoverServices(uuids)
    }

    private func handleDiscoveredServices(peripheral: CBPeripheral, error: Error?) {
        let id = peripheral.identifier
        guard identifyingIDs.contains(id) else { return }

        // Prefer CBUUID equality so 16-bit (FD43) and 128-bit forms both match.
        for serviceID in SILFindMyAdvertisementDecoder.findMyProbeServiceUUIDs {
            let uuid = CBUUID(string: serviceID)
            guard (peripheral.services ?? []).contains(where: { $0.uuid == uuid }) else { continue }

            let subtype = SILFindMyAdvertisementDecoder.subtype(forProbedServiceUUID: serviceID)
            if subtype == "AirTag" || confirmedSubtype[id] == nil {
                confirmedSubtype[id] = subtype
            } else if confirmedSubtype[id] != "AirTag" {
                confirmedSubtype[id] = subtype
            }
        }

        pendingProbes[id] = []

        // Read product name from Find My info service when present (tag vs non-tag).
        let infoUUID = CBUUID(string: SILFindMyAdvertisementDecoder.findMyInfoServiceUUID)
        if let infoService = (peripheral.services ?? []).first(where: { $0.uuid == infoUUID }) {
            let charUUIDs = SILFindMyAdvertisementDecoder.findMyProbeProductCharacteristicUUIDs.map {
                CBUUID(string: $0)
            }
            pendingProductReads[id] = Set(charUUIDs)
            peripheral.discoverCharacteristics(charUUIDs, for: infoService)
            return
        }

        finishProbe(for: id, peripheral: peripheral, cancelConnection: true)
    }

    private func handleDiscoveredCharacteristics(peripheral: CBPeripheral,
                                                 service: CBService,
                                                 error: Error?) {
        let id = peripheral.identifier
        guard identifyingIDs.contains(id) else { return }
        guard pendingProductReads[id] != nil else {
            finishProbe(for: id, peripheral: peripheral, cancelConnection: true)
            return
        }

        let wanted = SILFindMyAdvertisementDecoder.findMyProbeProductCharacteristicUUIDs.map {
            CBUUID(string: $0)
        }
        let readable = (service.characteristics ?? []).filter { char in
            wanted.contains(where: { $0 == char.uuid })
        }

        guard !readable.isEmpty else {
            pendingProductReads.removeValue(forKey: id)
            finishProbe(for: id, peripheral: peripheral, cancelConnection: true)
            return
        }

        pendingProductReads[id] = Set(readable.map(\.uuid))
        for characteristic in readable {
            peripheral.readValue(for: characteristic)
        }
    }

    private func handleCharacteristicValue(peripheral: CBPeripheral,
                                           characteristic: CBCharacteristic,
                                           error: Error?) {
        let id = peripheral.identifier
        guard identifyingIDs.contains(id) else { return }
        guard var outstanding = pendingProductReads[id] else { return }

        outstanding.remove(characteristic.uuid)
        pendingProductReads[id] = outstanding

        if let product = SILFindMyAdvertisementDecoder.sanitizedGATTString(from: characteristic.value),
           let classified = SILFindMyAdvertisementDecoder.classification(fromGATTProductName: product) {
            // Prefer AirTag over a later non-tag string if both characteristics respond.
            let override = classified.subtypeOverride
            let isAirTag = override == "AirTag"
            if isAirTag || confirmedDisplayName[id] == nil {
                if let override {
                    confirmedSubtype[id] = override
                }
                confirmedDisplayName[id] = classified.displayName
            } else if confirmedSubtype[id] != "AirTag", let override {
                confirmedSubtype[id] = override
                confirmedDisplayName[id] = classified.displayName
            } else if confirmedSubtype[id] != "AirTag", confirmedDisplayName[id] == nil {
                confirmedDisplayName[id] = classified.displayName
            }
        }

        if outstanding.isEmpty {
            pendingProductReads.removeValue(forKey: id)
            finishProbe(for: id, peripheral: peripheral, cancelConnection: true)
        }
    }

    private func handleProbeTimeout(for id: UUID) {
        guard identifyingIDs.contains(id) else { return }
        finishProbe(for: id, peripheral: peripheralsByID[id], cancelConnection: true)
    }

    private func finishProbe(for id: UUID, peripheral: CBPeripheral?, cancelConnection: Bool) {
        guard identifyingIDs.contains(id) else { return }

        identifyingIDs.remove(id)
        pendingProbes.removeValue(forKey: id)
        pendingProductReads.removeValue(forKey: id)
        activeProbeCount = max(0, activeProbeCount - 1)

        if cancelConnection,
           let peripheral,
           let central,
           peripheral.state == .connected || peripheral.state == .connecting {
            // Mark before cancel so didDisconnect is not treated as a user disconnect.
            suppressUserDisconnectIDs.insert(id)
            central.cancelPeripheralConnection(peripheral)
        }

        if let subtype = confirmedSubtype.removeValue(forKey: id) {
            let displayName = confirmedDisplayName.removeValue(forKey: id)
            applySuccess(id: id, subtype: subtype, displayName: displayName)
        } else {
            confirmedDisplayName.removeValue(forKey: id)
            ignoredIDs.insert(id)
        }

        drainWaitQueue()
    }

    private func applySuccess(id: UUID, subtype: String, displayName: String?) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let discovered = self.discoveredByID[id]
                ?? self.browserCentralManager?.discoveredPeripherals().first(where: { $0.uuid == id })
            guard let discovered else { return }
            discovered.applyFindMyGATTClassification(subtype: subtype, displayName: displayName)
            self.browserCentralManager?.notifyDiscoveredPeripheralsDidUpdate()
        }
    }

    private func drainWaitQueue() {
        while activeProbeCount < maxConcurrentProbes, !waitingIDs.isEmpty {
            let next = waitingIDs.removeFirst()
            if ignoredIDs.contains(next) || identifyingIDs.contains(next) { continue }
            if discoveredByID[next]?.isFindMyAppleIdentified == true { continue }
            beginProbe(for: next)
        }
    }
}

// MARK: - CBPeripheralDelegate

extension SILFindMyProbeManager: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        handleDiscoveredServices(peripheral: peripheral, error: error)
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didDiscoverCharacteristicsFor service: CBService,
                    error: Error?) {
        handleDiscoveredCharacteristics(peripheral: peripheral, service: service, error: error)
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didUpdateValueFor characteristic: CBCharacteristic,
                    error: Error?) {
        handleCharacteristicValue(peripheral: peripheral, characteristic: characteristic, error: error)
    }
}
