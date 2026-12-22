//
//  SILBlinkyPeripheralDelegate.swift
//  BlueGecko
//
//  Created by Vasyl Haievyi on 08/06/2021.
//  Copyright © 2021 SiliconLabs. All rights reserved.
//

import Foundation
import CoreBluetooth

enum SILBlinkyPeripheralDelegateState {
    case initiated
    case failure(reason: String)
    case unknown
}

enum SILBlinkyCharacteristicState: Equatable {
    case unknown
    case updateValue(data: Data)
}

class SILBlinkyPeripheralDelegate: NSObject, CBPeripheralDelegate {
    var state: SILObservable<SILBlinkyPeripheralDelegateState> = SILObservable(initialValue: .unknown)
    var lightCharacteristicState: SILObservable<SILBlinkyCharacteristicState> = SILObservable(initialValue: .unknown)
    var reportButtonCharacteristicState: SILObservable<SILBlinkyCharacteristicState> = SILObservable(initialValue: .unknown)
    
    var powerSourceState: SILObservable<PowerSource?> = SILObservable(initialValue: nil)
    var firmwareVersion: String = "N/A"
    private var powerSource: PowerSource = .unknown
    
    private var peripheral: CBPeripheral
    private var lightCharacteristic: CBCharacteristic?
    private var reportButtonCharacteristic: CBCharacteristic?
    
    private var isThunderboard: Bool = false
    
    private var serviceUUID: CBUUID!
    private var lightUUID: CBUUID!
    private var reportUUID: CBUUID!
        
    private var turnOnData: Data!
    private var turnOffData: Data!
        
    private var lightProperties: CBCharacteristicProperties?
    private var reportProperties: CBCharacteristicProperties?
    
    /// True after the board confirms notify is enabled on the Report Button characteristic.
    private var reportButtonNotifyReady = false
    /// Last button value seen; button logs are emitted only on change after notify is ready.
    private var lastKnownButtonValue: Data?
    private var hasLoggedNotificationsEnabled = false
    private var didLogServicesDiscovered = false
    private var loggedCharacteristicServiceUUIDs = Set<String>()
    private var pendingWriteValueByCharacteristicUUID: [String: Data] = [:]
    private let logger: SILDemoLogger
    private var isSessionActive = true

    init(peripheral: CBPeripheral, name: String, logger: SILDemoLogger) {
        self.peripheral = peripheral
        self.logger = logger
        super.init()
        initDevice(name: name)
        self.peripheral.delegate = self
    }
    
    private func initDevice(name: String) {
        if (name.contains("Blinky") == true) {
            self.isThunderboard = false
            self.serviceUUID = SILBlinkyPeripheralGATTDatabase.BlinkyService.cbUUID
                
            self.lightUUID = SILBlinkyPeripheralGATTDatabase.BlinkyService.LightCharacteristic.cbUUID
            self.reportUUID = SILBlinkyPeripheralGATTDatabase.BlinkyService.ReportButtonCharacteristic.cbUUID
                
            self.turnOnData = SILBlinkyPeripheralGATTDatabase.BlinkyService.LightCharacteristic.WriteValues.TurnOn
            self.turnOffData = SILBlinkyPeripheralGATTDatabase.BlinkyService.LightCharacteristic.WriteValues.TurnOff
                
            self.lightProperties = nil
            self.reportProperties = nil
        } else if (name.contains("Thunder") == true) {
            self.isThunderboard = true
            
            self.serviceUUID = SILThunderboardPeripheralGATTDatabase.ThunderboardService.cbUUID
            self.lightUUID = SILThunderboardPeripheralGATTDatabase.ThunderboardService.LightCharacteristic.cbUUID
            self.reportUUID = SILThunderboardPeripheralGATTDatabase.ThunderboardService.ReportButtonCharacteristic.cbUUID
                
            self.turnOnData = SILThunderboardPeripheralGATTDatabase.ThunderboardService.LightCharacteristic.WriteValues.TurnOn
            self.turnOffData = SILThunderboardPeripheralGATTDatabase.ThunderboardService.LightCharacteristic.WriteValues.TurnOff
                
            self.lightProperties = SILThunderboardPeripheralGATTDatabase.ThunderboardService.LightCharacteristic.properties
            self.reportProperties = SILThunderboardPeripheralGATTDatabase.ThunderboardService.ReportButtonCharacteristic.properties
        }
    }

    
    func newState() -> SILObservable<SILBlinkyPeripheralDelegateState> {
        state = SILObservable(initialValue: .unknown)
       
        return state
    }
    
    func newLightCharacteristicState() -> SILObservable<SILBlinkyCharacteristicState> {
        lightCharacteristicState = SILObservable(initialValue: .unknown)
        
        return lightCharacteristicState
    }
    
    func newReportButtonCharacteristicState() -> SILObservable<SILBlinkyCharacteristicState> {
        reportButtonCharacteristicState = SILObservable(initialValue: .unknown)
        
        return reportButtonCharacteristicState;
    }
    
    // MARK: - Session lifecycle
    
    func stopSession() {
        isSessionActive = false
        if peripheral.delegate === self {
            peripheral.delegate = nil
        }
    }
    
    private var canPerformGATT: Bool {
        isSessionActive && peripheral.state == .connected
    }
    
    // MARK: - Activity Log
    
    private func logBLE(title: String, source: SILDemoLogSource, details: String) {
        logger.info(title, source: source, details: details)
    }
    
    private func logBLEError(title: String, source: SILDemoLogSource, details: String) {
        logger.error(title, source: source, details: details)
    }
    
    private func hexValueString(for data: Data?) -> String {
        guard let data = data, !data.isEmpty else { return "empty" }
        return "0x" + data.map { String(format: "%02x", $0) }.joined()
    }
    
    private func characteristicPropertiesLabel(for characteristic: CBCharacteristic) -> String {
        let properties = characteristic.properties
        var parts: [String] = []
        if properties.contains(.broadcast) { parts.append("Broadcast") }
        if properties.contains(.read) { parts.append("Read") }
        if properties.contains(.writeWithoutResponse) { parts.append("Write Without Response") }
        if properties.contains(.write) { parts.append("Write") }
        if properties.contains(.notify) { parts.append("Notify") }
        if properties.contains(.indicate) { parts.append("Indicate") }
        if properties.contains(.authenticatedSignedWrites) { parts.append("Authenticated Signed Writes") }
        if properties.contains(.extendedProperties) { parts.append("Extended Properties") }
        return parts.isEmpty ? "None" : parts.joined(separator: ", ")
    }
    
    private func characteristicDetails(for characteristic: CBCharacteristic) -> String {
        var lines = ["Properties: \(characteristicPropertiesLabel(for: characteristic))",
                     "UUID: \(characteristic.uuid.uuidString)"]
        if let service = characteristic.service {
            let serviceName = serviceDisplayName(for: service.uuid)
            if serviceName == service.uuid.uuidString {
                lines.insert("Service: \(serviceName)", at: 0)
            } else {
                lines.insert("Service: \(serviceName) (\(service.uuid.uuidString))", at: 0)
            }
        }
        return lines.joined(separator: "\n")
    }
    
    private func logWriteRequest(data: Data, characteristic: CBCharacteristic) {
        pendingWriteValueByCharacteristicUUID[characteristic.uuid.uuidString] = data
        logBLE(
               title: "Write Request \(hexValueString(for: data))",
               source: .central,
               details: "\(characteristicDetails(for: characteristic))\n\(describe(data))")
    }
    
    private func logReadRequest(characteristic: CBCharacteristic) {
        logBLE(
               title: "Read Request",
               source: .central,
               details: characteristicDetails(for: characteristic))
    }
    
    private func logReadResponse(value: Data?, characteristic: CBCharacteristic, source: SILDemoLogSource) {
        let technicalDetails = characteristicDetails(for: characteristic)
        let hex = hexValueString(for: value)
        let title = characteristic.isNotifying
            ? "Notify Response \(hex)"
            : "Read Response \(hex)"
        logBLE(
               title: title,
               source: source,
               details: "\(technicalDetails)\n\(describe(value))")
    }
    
    private func logReportButtonValueIfNeeded(value: Data, characteristic: CBCharacteristic) {
        let technicalDetails = characteristicDetails(for: characteristic)
        let hex = hexValueString(for: value)
        let isPressed = value == SILBlinkyPeripheralGATTDatabase.BlinkyService.ReportButtonCharacteristic.ReadValues.Pressed
        let stateLabel = isPressed ? "Pressed" : "Released"
        let valueDetails = "\(technicalDetails)\nValue: \(stateLabel)\n\(describe(value))"
        let title = characteristic.isNotifying
            ? "Notify Response \(hex)"
            : "Read Response \(hex)"

        if characteristic.isNotifying, let lastKnownButtonValue, lastKnownButtonValue == value {
            return
        }

        logBLE(title: title, source: .peripheral, details: valueDetails)
        lastKnownButtonValue = value
    }
    
    private func serviceDisplayName(for uuid: CBUUID) -> String {
        switch uuid.uuidString.uppercased() {
        case "180A", "0000180A-0000-1000-8000-00805F9B34FB":
            return "Device Information"
        case "180F", "0000180F-0000-1000-8000-00805F9B34FB":
            return "Battery"
        default:
            return uuid.uuidString
        }
    }
    
    private func serviceList(for services: [CBService]) -> String {
        services.map { service in
            let name = serviceDisplayName(for: service.uuid)
            if name == service.uuid.uuidString {
                return "• \(name)"
            }
            return "• \(name) (\(service.uuid.uuidString))"
        }.joined(separator: "\n")
    }
    
    private func characteristicList(for service: CBService) -> String {
        guard let characteristics = service.characteristics, !characteristics.isEmpty else {
            return "No characteristics found"
        }
        return characteristics.map { "• \($0.uuid.uuidString)" }.joined(separator: "\n")
    }
    
    private func describe(_ data: Data?) -> String {
        guard let data = data, !data.isEmpty else { return "empty data" }
        let hex = data.map { String(format: "%02x", $0) }.joined()
        let ascii = (String(data: data, encoding: .ascii) ?? "").replacingOccurrences(of: "\0", with: "")
        let dec = data.map { "\($0)" }.joined(separator: " ")
        return "data: 0x\(hex) (hex), \(ascii) (ascii), \(dec) (dec)"
    }
    
    private func errorCodeString(_ error: Error?) -> String {
        guard let error = error as NSError? else { return "n/a" }
        return "\(error.code)"
    }
    
    // MARK: - Setup environment
    
    func discoverBlinkyService() {
        guard canPerformGATT else { return }
        debugPrint("Discover Light service")
        
        logBLE(
               title: "Discover Services Request",
               source: .central,
               details: "Central requested available GATT services from the peripheral")
        self.peripheral.discoverServices(nil)
    }
    
    // MARK: - access to Light characteristics
    
    public func writeOnValueToLightCharacteristic() {
        guard canPerformGATT, let lightCharacteristic = self.lightCharacteristic else {
            return
        }
        logWriteRequest(data: turnOnData, characteristic: lightCharacteristic)
        peripheral.writeValue(turnOnData, for: lightCharacteristic, type: .withResponse)
    }
    
    public func writeOffValueToLightCharacteristic() {
        guard canPerformGATT, let lightCharacteristic = self.lightCharacteristic else {
            return
        }
        logWriteRequest(data: turnOffData, characteristic: lightCharacteristic)
        peripheral.writeValue(turnOffData, for: lightCharacteristic, type: .withResponse)
    }
    
    // MARK: - Bluetooth delegate's methods
    
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard canPerformGATT else { return }
        debugPrint("Blinky peripheral(:didDiscoverServices:error)")
        
        guard error == nil else {
            logBLEError(
                   title: "Discover Services Failed",
                   source: .peripheral,
                   details: "Error code: \(errorCodeString(error))")
            state.value = .failure(reason: "Failure discovering blinky service: \(String(describing: error?.localizedDescription))")
            return
        }
        if !didLogServicesDiscovered {
            didLogServicesDiscovered = true
            logBLE(
                   title: "Services Discovered",
                   source: .peripheral,
                   details: "Peripheral returned the GATT service list")
        }
        
        guard let services = peripheral.services,
              !services.isEmpty,
              services.contains(where: { $0.uuid == self.serviceUUID }) else {
            state.value = .failure(reason: "No Blinky service discovered")
            return
        }
        
        logBLE(
               title: "Discover Characteristics Request",
               source: .central,
               details: "Central requested characteristics for:\n\(serviceList(for: services))")
        services.forEach { peripheral.discoverCharacteristics(nil, for: $0) }
    }
    
    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard canPerformGATT else { return }
        debugPrint("Blinky peripheral(:didDiscoverCharacteristicsFor:service:error)")
        
        let serviceUUID = service.uuid.uuidString
        if !loggedCharacteristicServiceUUIDs.contains(serviceUUID) {
            loggedCharacteristicServiceUUIDs.insert(serviceUUID)
            let serviceName = serviceDisplayName(for: service.uuid)
            logBLE(
                   title: "Characteristics Discovered - \(serviceName)",
                   source: .peripheral,
                   details: "Service UUID: \(service.uuid.uuidString)\nCharacteristics:\n\(characteristicList(for: service))")
        }
        
        if service.uuid == self.serviceUUID {
            guard error == nil else {
                logBLEError(
                       title: "Discover Characteristics Failed",
                       source: .peripheral,
                       details: "Service UUID: \(service.uuid.uuidString)\nError code: \(errorCodeString(error))")
                state.value = .failure(reason: "Failure discovering Blinky service characteristics: \(String(describing: error?.localizedDescription))")
                return
            }
            
            guard let lightCharacteristic = findCharacteristic(characteristics: service.characteristics,
                                                               withUUID: self.lightUUID, withProperties: self.lightProperties)
            else {
                state.value = .failure(reason: "Blinky light characteristic not discovered")
                return
            }
            self.lightCharacteristic = lightCharacteristic
            
            guard let reportButtonCharacteristic = findCharacteristic(characteristics: service.characteristics,
                                                                      withUUID: self.reportUUID, withProperties: self.reportProperties)
            else {
                state.value = .failure(reason: "Blinky report button characteristic not discovered")
                return
            }
            self.reportButtonCharacteristic = reportButtonCharacteristic
            
            subscribeToReportButton()
            readCharacteristicsInitialValues()
        } else if isThunderboard {
            if service.uuid == SILThunderboardPeripheralGATTDatabase.BatteryService.cbUUID {
                guard let batteryCharacteristic = findCharacteristic(characteristics: service.characteristics,
                                                                     withUUID: SILThunderboardPeripheralGATTDatabase.BatteryService
                                                                        .BatteryLevelCharacteristic.cbUUID,
                                                                     withProperties: nil) else {
                    state.value = .failure(reason: "Battery Characteristic not discovered")
                    return
                }
                peripheral.setNotifyValue(true, for: batteryCharacteristic)
                
            } else if service.uuid == SILThunderboardPeripheralGATTDatabase.PowerSourceCustomService.cbUUID {
                guard let powerSourceCharacteristic = findCharacteristic(characteristics: service.characteristics,
                                                                         withUUID: SILThunderboardPeripheralGATTDatabase.PowerSourceCustomService
                                                                            .PowerSourceCustomCharacteristic.cbUUID,
                                                                         withProperties: nil) else {
                    state.value = .failure(reason: "Power Source Characteristic not discovered")
                    return
                }
                peripheral.readValue(for: powerSourceCharacteristic)
            } else if service.uuid == SILThunderboardPeripheralGATTDatabase.DeviceInformationService.cbUUID {
                guard let firmwareRevisionCharacteristic = findCharacteristic(characteristics: service.characteristics,
                                                                         withUUID: SILThunderboardPeripheralGATTDatabase.DeviceInformationService
                                                                         .FirmwareRevisionCharacteristic.cbUUID,
                                                                         withProperties: nil) else {
                    state.value = .failure(reason: "Firmware Revision not discovered")
                    return
                }
                peripheral.readValue(for: firmwareRevisionCharacteristic)
            }
        }
    }
    
    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard canPerformGATT else { return }
        debugPrint("Blinky peripheral(:didUpdateValueFor:characteristic:error)")
        
        let technicalDetails = characteristicDetails(for: characteristic)
        
        if let error = error as NSError? {
            logBLEError(
                   title: "Characteristic Update Failed",
                   source: .peripheral,
                   details: "\(technicalDetails)\nError code: \(error.code)")
        } else if checkIsReportButtonCharacteristic(characteristic), let value = characteristic.value {
            logReportButtonValueIfNeeded(value: value, characteristic: characteristic)
        } else if checkIsLightCharacteristic(characteristic) {
            logReadResponse(value: characteristic.value,
                            characteristic: characteristic,
                            source: .peripheral)
        } else if characteristic.value != nil {
            logReadResponse(value: characteristic.value,
                            characteristic: characteristic,
                            source: .peripheral)
        }
        
        if (checkIsReportButtonCharacteristic(characteristic))  {
            debugPrint("Notification from report button characteristic")
            
            guard error == nil else {
                state.value = .failure(reason: "Failure on receiving notification from report button characteristic: \(String(describing: error?.localizedDescription))")
                return
            }
            
            guard let value = characteristic.value else {
                state.value = .failure(reason: "Missing report button characteristic value")
                return
            }
            
            self.reportButtonCharacteristicState.value = .updateValue(data: value)
            updateStateIfIsInitiated()
            return
        }
        
        if (checkIsLightCharacteristic(characteristic)) {
            debugPrint("Response from light characteristic for initial value request")
            
            switch self.state.value {
            case .unknown:
                guard error == nil else {
                    state.value = .failure(reason: "Failure on receiving response from light characteristic: \(String(describing: error?.localizedDescription))")
                    return
                }
                
                guard let value = characteristic.value else {
                    state.value = .failure(reason: "Missing light characteristic value")
                    return
                }
                
                self.lightCharacteristicState.value = .updateValue(data: value)
                updateStateIfIsInitiated()
            default:
                break;
            }
            return
        }
        
        if (characteristic.uuid == SILThunderboardPeripheralGATTDatabase.DeviceInformationService.FirmwareRevisionCharacteristic.cbUUID) {
            debugPrint("Response from firmware revision characteristic for initial value request")
            
            guard error == nil else {
                state.value = .failure(reason: "Failure on receiving response from firmware revision characteristic: \(String(describing: error?.localizedDescription))")
                return
            }
            
            guard let firmwareVersion = characteristic.tb_stringValue() else {
                state.value = .failure(reason: "Missing firmware revision characteristic value")
                return
            }
            
            self.firmwareVersion = firmwareVersion
            updateStateIfIsInitiated()
            return
        }
        
        if (characteristic.uuid == SILThunderboardPeripheralGATTDatabase.PowerSourceCustomService.PowerSourceCustomCharacteristic.cbUUID) {
            debugPrint("Response from light characteristic for initial value request")
 
            guard error == nil else {
                state.value = .failure(reason: "Failure on receiving response from power source characteristic: \(String(describing: error?.localizedDescription))")
                return
            }
            
            guard let value = characteristic.tb_int8Value() else {
                state.value = .failure(reason: "Missing power source characteristic value")
                return
            }
            updatePowerSource(with: value)
            updateStateIfIsInitiated()
            return
        }
        
        if (characteristic.uuid == SILThunderboardPeripheralGATTDatabase.BatteryService.BatteryLevelCharacteristic.cbUUID) {
            debugPrint("Response from battery level characteristic for initial value request")

            guard error == nil else {
                state.value = .failure(reason: "Failure on receiving response from battery level characteristic: \(String(describing: error?.localizedDescription))")
                return
            }
            
            guard let value = characteristic.tb_int8Value() else {
                state.value = .failure(reason: "Missing battery level characteristic value")
                return
            }
            // battery level
            UserDefaults.standard.set(Int(value), forKey: "initialBatteryLevel")
            self.updatePower(batteryLevel: Int(value))
            updateStateIfIsInitiated()
        }
    }
    
    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard canPerformGATT else { return }
        guard checkIsReportButtonCharacteristic(characteristic) else { return }
        
        let technicalDetails = characteristicDetails(for: characteristic)
        
        if let error = error as NSError? {
            logBLEError(
                   title: "Notifications Enable Failed",
                   source: .peripheral,
                   details: "\(technicalDetails)\nError code: \(error.code)")
            return
        }
        
        guard characteristic.isNotifying else { return }
        
        reportButtonNotifyReady = true
        
        guard !hasLoggedNotificationsEnabled else { return }
        hasLoggedNotificationsEnabled = true
        
        logBLE(
               title: "Notifications Enabled",
               source: .peripheral,
               details: "\(technicalDetails)\nPeripheral confirmed CCCD notifications are active")
    }
    
    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        guard canPerformGATT else { return }
        let technicalDetails = characteristicDetails(for: characteristic)
        let writtenHex = hexValueString(for: pendingWriteValueByCharacteristicUUID[characteristic.uuid.uuidString])
        
        if let error = error as NSError? {
            logBLEError(
                   title: "Write Failed \(writtenHex)",
                   source: .peripheral,
                   details: "\(technicalDetails)\nError code: \(error.code)")
        } else {
            logBLE(
                   title: "Write Confirmed \(writtenHex)",
                   source: .peripheral,
                   details: technicalDetails)
        }
        pendingWriteValueByCharacteristicUUID.removeValue(forKey: characteristic.uuid.uuidString)
    }
    
    private func checkIsLightCharacteristic(_ characteristic: CBCharacteristic) -> Bool {
        if let properties = self.lightProperties {
            return characteristic.uuid == self.lightCharacteristic?.uuid && characteristic.properties.rawValue == properties.rawValue
        }
        return characteristic.uuid == self.lightCharacteristic?.uuid
    }
    
    private func checkIsReportButtonCharacteristic(_ characteristic: CBCharacteristic) -> Bool {
        if let properties = self.reportProperties {
            return characteristic.uuid == self.reportButtonCharacteristic?.uuid && characteristic.properties.rawValue == properties.rawValue
        }
        return characteristic.uuid == self.reportButtonCharacteristic?.uuid
    }
    
    private func checkIsInitiated() -> Bool {
        var result = true
        if isThunderboard {
            result = result && self.powerSourceState.value != nil
        }

        return result && lightCharacteristicState.value != .unknown && reportButtonCharacteristicState.value != .unknown
    }
    
    private func updateStateIfIsInitiated() {
        if checkIsInitiated() {
            self.state.value = .initiated
        }
    }
    
    //MARK: - Helper methods
    func findCharacteristic(characteristics: [CBCharacteristic]?, withUUID uuid: CBUUID, withProperties properties: CBCharacteristicProperties?) -> CBCharacteristic? {
        if let properties = properties {
            return characteristics?.first(where: {characteristic in
                characteristic.uuid == uuid && characteristic.properties.rawValue == properties.rawValue
            })
        } else {
            return characteristics?.first(where: {characteristic in
                characteristic.uuid == uuid
            })
        }
    }
    
    private func updatePowerSource(with characteristicValue: Int8) {
        var knownPowerSource: PowerSource = .unknown
        switch characteristicValue {
        case 1:
            knownPowerSource = .usb
        case 2, 3:
            knownPowerSource = .aa(0)
        case 4:
            knownPowerSource = .coinCell(0)
        default:
            break
        }
        self.powerSource = knownPowerSource
        self.powerSourceState.value = knownPowerSource
    }
    
    private func updatePower(batteryLevel: Int) {
        switch powerSource {
        case .unknown:
            break
        case .usb:
            self.powerSourceState.value = .usb
        case .genericBattery:
            self.powerSourceState.value = .genericBattery(batteryLevel)
        case .aa:
            self.powerSourceState.value = .aa(batteryLevel)
        case .coinCell:
            self.powerSourceState.value = .coinCell(batteryLevel)
        }
    }
    
    private func readCharacteristicsInitialValues() {
        guard canPerformGATT,
              let lightCharacteristic = lightCharacteristic,
              let reportButtonCharacteristic = reportButtonCharacteristic else { return }
        
        logReadRequest(characteristic: lightCharacteristic)
        logReadRequest(characteristic: reportButtonCharacteristic)
        peripheral.readValue(for: lightCharacteristic)
        peripheral.readValue(for: reportButtonCharacteristic)
    }
    
    private func subscribeToReportButton() {
        guard canPerformGATT, let reportButtonCharacteristic = reportButtonCharacteristic else { return }
        
        let technicalDetails = characteristicDetails(for: reportButtonCharacteristic)
        logBLE(
               title: "Enable Notifications Request",
               source: .central,
               details: "\(technicalDetails)\nCentral requested CCCD notifications on the characteristic")
        
        peripheral.setNotifyValue(true, for: reportButtonCharacteristic)
    }
}
