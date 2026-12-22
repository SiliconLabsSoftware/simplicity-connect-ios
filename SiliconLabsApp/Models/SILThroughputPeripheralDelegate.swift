//
//  SILThroughputPeripheralDelegate.swift
//  BlueGeckoTests
//
//  Created by Kamil Czajka on 26.4.2021.
//  Copyright © 2021 SiliconLabs. All rights reserved.
//

import Foundation

enum SILThroughputPeripheralDelegateState {
    case initiated
    case updateValue(data: Data, for: CBCharacteristic)
    case failure(reason: String)
    case unknown
}

protocol SILThroughputPeripheralDelegateType: class {
    var state: SILObservable<SILThroughputPeripheralDelegateState> { get }
    var throughputResult: SILObservable<SILThroughputResult> { get }
    var currentTestDirection: SILObservable<SILThroughputTestDirection> { get }
    
    func discoverThroughputGATTServices()
    func subscribeGATT()
    func readConnectionParameters()
    func stopTesting()
    func phoneToEFRStatusChanged(isTesting: Bool)
}

class SILThroughputPeripheralDelegate : NSObject, SILThroughputPeripheralDelegateType, CBPeripheralDelegate {
    var state: SILObservable<SILThroughputPeripheralDelegateState> = SILObservable(initialValue: .unknown)
    var throughputResult: SILObservable<SILThroughputResult> = SILObservable(initialValue: SILThroughputResult(sender: .none, testType: .none, valueInBits: 0))
    var currentTestDirection: SILObservable<SILThroughputTestDirection> = SILObservable(initialValue: .none)
    
    private var throughputCountInBits = 0
    private var currentTestType = SILThroughputTestType.none
    private var throughputReleaseTimer: Timer?
    private var packetReceivedCount = 0
    
    private var peripheral: CBPeripheral
    private var throughputPeripheralReferences: SILThroughputPeripheralGATTReferences
    private weak var activityLogHelper: SILThroughputActivityLogHelper?
    private var lastEFRThroughputBits = 0
    private var didLogEFRToPhoneTestStart = false
    private var didSubscribeGATT = false

    init(peripheral: CBPeripheral, activityLogHelper: SILThroughputActivityLogHelper? = nil) {
        self.peripheral = peripheral
        self.throughputPeripheralReferences = SILThroughputPeripheralGATTReferences()
        self.activityLogHelper = activityLogHelper
        super.init()
        self.peripheral.delegate = self
    }
    
    func newState() -> SILObservable<SILThroughputPeripheralDelegateState> {
        state = SILObservable(initialValue: .unknown)
        return state
    }
    
    // MARK: - Setup environment
    
    func discoverThroughputGATTServices() {
        debugPrint("Discover Throughput GATT")
        activityLogHelper?.logDiscoverServicesRequest()
        peripheral.discoverServices(nil)
    }
    
    func subscribeGATT() {
        debugPrint("Subscribe Throughput GATT")
        guard let services = peripheral.services else { return }
        for service in services {
            guard let characteristics = service.characteristics else { continue }
            for characteristic in characteristics {
                peripheral.setNotifyValue(true, for: characteristic)
            }
        }
        
        _ = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: false, block: { timer in
            timer.invalidate()
            guard let throughputService = self.throughputPeripheralReferences.throughputService else {
                self.state.value = .failure(reason: "Throughput Service didn't find.")
                return
            }
            
            guard let characteristics = throughputService.characteristics, characteristics.count == 4 else {
                self.state.value = .failure(reason: "Throughput Service's characteristics didn't find.")
                return
            }
            
            for characteristic in characteristics {
                if !characteristic.isNotifying {
                    self.state.value = .failure(reason: "At least one of Throughput Service's characteristic isn't notifying.")
                    return
                }
            }
            
            self.state.value = .initiated
        })
    }
    
    func readConnectionParameters() {
        for characteristic in throughputPeripheralReferences.throughputInformationService!.characteristics ?? [] {
            activityLogHelper?.logReadRequest(for: characteristic)
            peripheral.readValue(for: characteristic)
        }
    }
        
    func stopTesting() {
        throughputReleaseTimer?.invalidate()
        throughputReleaseTimer = nil
    }
    
    func phoneToEFRStatusChanged(isTesting: Bool) {
        debugPrint("UPDATE PHONE TO EFR TEST STATUS \(isTesting)")
        
        if isTesting {
            currentTestDirection.value = .phoneToEFR
        } else {
            currentTestDirection.value = .none
        }
    }
    
    // MARK: - Bluetooth delegate's methods
    
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        activityLogHelper?.peripheral(peripheral, didDiscoverServices: error)
        guard error == nil else {
            state.value = .failure(reason: "Discovering Throughput Service with error \(String(describing: error?.localizedDescription))")
            return
        }
        
        let throughputService = peripheral.services?.first(where: { service in service.uuid == SILThroughputPeripheralGATTDatabase.ThroughputService.cbUUID })
        
        guard throughputService != nil else {
            state.value = .failure(reason: "Did not found Throughput Service.")
            return
        }
        
        throughputPeripheralReferences.throughputService = throughputService
        
        let throughputInformationService = peripheral.services?.first(where: { service in service.uuid == SILThroughputPeripheralGATTDatabase.ThroughputInformationService.cbUUID })
        
        guard throughputInformationService != nil else {
            state.value = .failure(reason: "Did not found Throughput Information Service.")
            return
        }
        
        throughputPeripheralReferences.throughputInformationService = throughputInformationService

        guard let services = peripheral.services, !services.isEmpty else {
            state.value = .failure(reason: "No services discovered.")
            return
        }

        activityLogHelper?.logDiscoverCharacteristicsRequest(services: services)
        services.forEach { peripheral.discoverCharacteristics(nil, for: $0) }
    }
    
    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        activityLogHelper?.peripheral(peripheral, didDiscoverCharacteristicsFor: service, error: error)

        let isThroughputService = service.uuid == SILThroughputPeripheralGATTDatabase.ThroughputService.cbUUID
            || service.uuid == SILThroughputPeripheralGATTDatabase.ThroughputInformationService.cbUUID
        guard isThroughputService else { return }

        guard error == nil else {
            state.value = .failure(reason: "Discovering Throughput Service characteristics with error \(String(describing: error?.localizedDescription))")
            return
        }
        
        let characteritics = service.characteristics
        
        guard characteritics != nil else {
            state.value = .failure(reason: "Did not found any Throughput Service characteristic.")
            return
        }
        
        if service.uuid == SILThroughputPeripheralGATTDatabase.ThroughputService.cbUUID {
            guard let indicationsCharacteristic =   findCharacteristic(SILThroughputPeripheralGATTDatabase.ThroughputService.ThroughputIndications.cbUUID, in: characteritics!) else {
                state.value = .failure(reason: "Did not found Throughput Indiciations.")
                return
            }
            
            throughputPeripheralReferences.throughputIndications = indicationsCharacteristic
            
            guard let notificationsCharacteristic =  findCharacteristic(SILThroughputPeripheralGATTDatabase.ThroughputService.ThroughputNotifications.cbUUID, in: characteritics!) else {
                state.value = .failure(reason: "Did not found Throughput Notifications.")
                return
            }
            
            throughputPeripheralReferences.throughputNotifications = notificationsCharacteristic
            
            guard let transmissionOnCharacteristic = findCharacteristic(SILThroughputPeripheralGATTDatabase.ThroughputService.TransmissionOn.cbUUID, in: characteritics!) else {
                state.value = .failure(reason: "Did not found Transmission On.")
                return
            }
            
            throughputPeripheralReferences.throughputTransmissionOn = transmissionOnCharacteristic
            
            guard let throughputResult = findCharacteristic(SILThroughputPeripheralGATTDatabase.ThroughputService.ThroughputResult.cbUUID, in: characteritics!) else {
                state.value = .failure(reason: "Did not found Throughput Result.")
                return
            }
            
            throughputPeripheralReferences.throughputResult = throughputResult
            
            debugPrint("Discovered Throughput Service!")
            subscribeGATTIfReady()
        } else if service.uuid == SILThroughputPeripheralGATTDatabase.ThroughputInformationService.cbUUID {
            guard let phyStatusCharacteristic =   findCharacteristic(SILThroughputPeripheralGATTDatabase.ThroughputInformationService.PHYStatus.cbUUID, in: characteritics!) else {
                state.value = .failure(reason: "Did not found PHY Status.")
                return
            }
            
            throughputPeripheralReferences.phyStatus = phyStatusCharacteristic
            
            guard let connectionInterval =  findCharacteristic(SILThroughputPeripheralGATTDatabase.ThroughputInformationService.ConnectionInterval .cbUUID, in: characteritics!) else {
                state.value = .failure(reason: "Did not found Connection Interval.")
                return
            }
            
            throughputPeripheralReferences.connectionInterval = connectionInterval
            
            guard let slaveLatencyCharacteristic = findCharacteristic(SILThroughputPeripheralGATTDatabase.ThroughputInformationService.SlaveLatency.cbUUID, in: characteritics!) else {
                state.value = .failure(reason: "Did not found Slave Latency.")
                return
            }
            
            throughputPeripheralReferences.slaveLatency = slaveLatencyCharacteristic
            
            guard let supervisionTimeoutCharacteristic = findCharacteristic(SILThroughputPeripheralGATTDatabase.ThroughputInformationService.SupervisionTimeout.cbUUID, in: characteritics!) else {
                state.value = .failure(reason: "Did not found Supervision Timeout.")
                return
            }
            
            throughputPeripheralReferences.supervisionTimeout = supervisionTimeoutCharacteristic
            
            guard let mtuSizeCharacteristic = findCharacteristic(SILThroughputPeripheralGATTDatabase.ThroughputInformationService.MTUSize.cbUUID, in: characteritics!) else {
                state.value = .failure(reason: "Did not found MTU Size.")
                return
            }
            
            throughputPeripheralReferences.mtuSize = mtuSizeCharacteristic
            
            guard let pduSizeCharacteristic = findCharacteristic(SILThroughputPeripheralGATTDatabase.ThroughputInformationService.PDUSize.cbUUID, in: characteritics!) else {
                state.value = .failure(reason: "Did not found PDU Size.")
                return
            }
            
            throughputPeripheralReferences.pduSize = pduSizeCharacteristic
            
            debugPrint("Discovered Throughput Information Service!")
            subscribeGATTIfReady()
        }
    }

    private func subscribeGATTIfReady() {
        guard !didSubscribeGATT else { return }
        guard throughputPeripheralReferences.throughputIndications != nil,
              throughputPeripheralReferences.throughputNotifications != nil,
              throughputPeripheralReferences.throughputTransmissionOn != nil,
              throughputPeripheralReferences.throughputResult != nil,
              throughputPeripheralReferences.phyStatus != nil,
              throughputPeripheralReferences.connectionInterval != nil,
              throughputPeripheralReferences.slaveLatency != nil,
              throughputPeripheralReferences.supervisionTimeout != nil,
              throughputPeripheralReferences.mtuSize != nil,
              throughputPeripheralReferences.pduSize != nil else {
            return
        }
        didSubscribeGATT = true
        subscribeGATT()
    }
    
    private func findCharacteristic(_ characteristicUUID: CBUUID, in characteristics: [CBCharacteristic]) -> CBCharacteristic? {
        return characteristics.first(where: { characteristic in characteristic.uuid == characteristicUUID })
    }
    
    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        debugPrint("DID UPDATE NOTIFICATION STATE FOR \(characteristic.uuid) \(characteristic.isNotifying) \(String(describing: characteristic.value?.hexa()))")
        activityLogHelper?.peripheral(peripheral, didUpdateNotificationStateFor: characteristic, error: error)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        if characteristic.uuid.uuidString != SILThroughputPeripheralGATTDatabase.ThroughputService.ThroughputNotifications.uuid
            && characteristic.uuid.uuidString != SILThroughputPeripheralGATTDatabase.ThroughputService.ThroughputIndications.uuid {
            activityLogHelper?.peripheral(peripheral, didUpdateValueFor: characteristic, error: error)
        }
        if let error = error {
            debugPrint(error.localizedDescription)
            return
        }
        
        if characteristic.uuid.uuidString == SILThroughputPeripheralGATTDatabase.ThroughputService.TransmissionOn.uuid {
            didUpdateTransmissionOn(value: characteristic.value)
            return
        }
        
        if currentTestDirection.value == .EFRToPhone {
            if characteristic.uuid.uuidString == SILThroughputPeripheralGATTDatabase.ThroughputService.ThroughputNotifications.uuid || characteristic.uuid.uuidString == SILThroughputPeripheralGATTDatabase.ThroughputService.ThroughputIndications.uuid {
                if let value = characteristic.value {
                    throughputCountInBits += value.count * 8
                    packetReceivedCount += 1
                    
                    if currentTestType == .none {
                        if characteristic.uuid.uuidString == SILThroughputPeripheralGATTDatabase.ThroughputService.ThroughputNotifications.uuid {
                            currentTestType = .notifications
                        } else {
                            currentTestType = .indications
                        }
                        
                        debugPrint("SET TEST TYPE")
                        self.throughputResult.value = SILThroughputResult(sender: .EFRToPhone, testType: currentTestType, valueInBits: 0)
                        if !self.didLogEFRToPhoneTestStart {
                            self.didLogEFRToPhoneTestStart = true
                            self.activityLogHelper?.logEFRToPhoneTestStarted(type: self.currentTestType)
                        }
                    }
                }
                
                return
            }
        } else if characteristic.uuid.uuidString == SILThroughputPeripheralGATTDatabase.ThroughputService.ThroughputResult.uuid {
            didUpdateThroughputResult(value: characteristic.value)
            return
        }
        
        if let value = characteristic.value {
            state.value = .updateValue(data: value, for: characteristic)
        }
    }
    
    private func didUpdateTransmissionOn(value: Data?) {
        if value?.hexa() == "0x00" {
            debugPrint("TEST INACTIVE")
            if didLogEFRToPhoneTestStart {
                activityLogHelper?.logEFRToPhoneTestStopped(packetCount: packetReceivedCount,
                                                            throughputBits: lastEFRThroughputBits)
                didLogEFRToPhoneTestStart = false
            }
            activityLogHelper?.logTransmissionOnStateChange(isActive: false)
            currentTestType = .none
            currentTestDirection.value = .none
            throughputReleaseTimer?.invalidate()
            throughputReleaseTimer = nil
            throughputCountInBits = 0
            packetReceivedCount = 0
            lastEFRThroughputBits = 0
        } else if currentTestDirection.value != .phoneToEFR {
            debugPrint("TEST ACTIVE")
            activityLogHelper?.logTransmissionOnStateChange(isActive: true)
            currentTestDirection.value = .EFRToPhone
            if throughputReleaseTimer == nil {
                throughputReleaseTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true, block: { timer in
                    debugPrint("RELEASE FROM EFR \(self.throughputCountInBits)")
                    let bits = self.throughputCountInBits * 5
                    self.lastEFRThroughputBits = bits
                    self.throughputResult.value = SILThroughputResult(sender: .EFRToPhone, testType: self.currentTestType, valueInBits: bits)
                    self.activityLogHelper?.logLiveTransferProgress(direction: .EFRToPhone,
                                                                    testType: self.currentTestType,
                                                                    packetCount: self.packetReceivedCount,
                                                                    intervalThroughputBits: bits)
                    self.throughputCountInBits = 0
                })
            }
        }
    }

    private func didUpdateThroughputResult(value: Data?) {
        if didLogEFRToPhoneTestStart {
            activityLogHelper?.logEFRToPhoneTestStopped(packetCount: packetReceivedCount,
                                                        throughputBits: lastEFRThroughputBits)
            didLogEFRToPhoneTestStart = false
        }
        activityLogHelper?.logThroughputResultReceived(value: value)
        self.throughputResult.value = SILThroughputResult(sender: .none, testType: self.currentTestType, valueInBits: 0)
        debugPrint("RELEASE FROM EFR \(self.throughputResult.value.valueInBits)")
        debugPrint("CNT: \(packetReceivedCount)")
        self.packetReceivedCount = 0
        self.throughputCountInBits = 0
        self.currentTestType = .none
        self.lastEFRThroughputBits = 0
    }
}
