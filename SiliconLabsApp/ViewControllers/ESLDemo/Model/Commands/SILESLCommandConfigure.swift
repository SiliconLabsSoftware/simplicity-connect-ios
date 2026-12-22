//
//  SILESLCommandConfigure.swift
//  BlueGecko
//
//  Created by Kamil Czajka on 21.3.2023.
//  Copyright © 2023 SiliconLabs. All rights reserved.
//

import Foundation
import CoreBluetooth
import RxSwift
import RxCocoa

class SILESLCommandConfigure: SILESLCommand {
    let name = "config"
    let opcode: UInt8 = 1
    
    private let configFull = "full"

    init() { }
    
    func getFullCommand() -> String {
        var command = name
        command.append(" ")
        command.append(configFull)
        
        return command
    }
}

/// Assigns ESL ID + group ID on a connected tag (`config -i <id> -g <group>`).
class SILESLCommandAssignGroup: SILESLCommand {
    let name = "config"
    let opcode: UInt8 = 1
    
    private let eslId: UInt
    private let groupId: UInt
    
    init(eslId: UInt, groupId: UInt) {
        self.eslId = eslId
        self.groupId = groupId
    }
    
    func getFullCommand() -> String {
        return "\(name) -i \(eslId) -g \(groupId)"
    }
}

class SILESLCommandConfigureRunner: NSObject, SILESLCommandRunner, CBPeripheralDelegate {
    typealias T = SILESLTag
    typealias W = SILESLCommandGenericError
    typealias S = SILESLCommandConfigure
    
    var commandResult: PublishRelay<Result<SILESLTag, SILESLCommandGenericError>> = PublishRelay()
    var logContext: SILESLCommandRunnerLogContext?
    private let command: SILESLCommandConfigure
    private let peripheral: CBPeripheral
    private let peripheralReferences: SILESLPeripheralGATTReferences
    private let session: SILESLGattCommandSession
    
    init(peripheral: CBPeripheral,
         peripheralReferences: SILESLPeripheralGATTReferences,
         command: SILESLCommandConfigure) {
        self.peripheral = peripheral
        self.peripheralReferences = peripheralReferences
        self.command = command
        self.session = SILESLGattCommandSession(peripheral: peripheral)
        super.init()
        self.session.attach(owner: self)
    }
    
    func perform(timeout: TimeInterval) {
        guard let eslControlPoint = peripheralReferences.eslControlPoint else {
            finish(.failure(.missingCharacteristic))
            return
        }
        
        guard eslControlPoint.isNotifying else {
            finish(.failure(.characteristicIsntNotifying))
            return
        }
        
        session.startTimeout(timeout) { [weak self] in
            debugPrint("ESL Command Configure: Timeout")
            self?.logContext?.logTimeout()
            self?.finish(.failure(.timeout))
        }
        
        logContext?.logWrite(to: eslControlPoint)
        self.peripheral.writeValue(Data(bytes: command.dataToSend), for: eslControlPoint, type: .withResponse)
    }
    
    private func finish(_ result: Result<SILESLTag, SILESLCommandGenericError>) {
        guard session.complete() else { return }
        commandResult.accept(result)
    }
    
    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic == peripheralReferences.eslControlPoint else {
            return
        }
        
        logContext?.logWriteResponse(for: characteristic, error: error)
        guard error == nil else {
            finish(.failure(.errorFromCharacteristic(error: error!)))
            return
        }
        
        debugPrint("ESL Command Configure: Did write value for characteristic")
    }
    
    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic == peripheralReferences.eslControlPoint else {
            return
        }
        
        guard error == nil else {
            finish(.failure(.errorFromCharacteristic(error: error!)))
            return
        }
    
        guard let value = characteristic.value?.bytes else {
            finish(.failure(.errorFromAccessPoint))
            return
        }
        
        debugPrint("ESL Command Configure: Did update value \(value) for characteristic")
    
        guard value[0] == command.opcode else {
            return
        }
        
        logContext?.logNotify(bytes: value)
        guard value[1] == 0 else {
            logContext?.logAccessPointError(status: value[1])
            finish(.failure(.errorFromAccessPoint))
            return
        }
        
        if let tag = SILESLTagDecoder().decodeTag(from: Array(value[2..<value.count])) {
            finish(.success(tag))
        } else {
            finish(.failure(.errorFromAccessPoint))
        }
    }
    
    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic == peripheralReferences.eslControlPoint else {
            return
        }
        
        guard error == nil else {
            finish(.failure(.errorFromCharacteristic(error: error!)))
            return
        }
        
        debugPrint("ESL Command Configure: Did update notification state \(characteristic.isNotifying) for characteristic")
        
        if !characteristic.isNotifying {
            finish(.failure(.characteristicIsntNotifying))
        }
    }
}

class SILESLCommandAssignGroupRunner: NSObject, SILESLCommandRunner, CBPeripheralDelegate {
    typealias T = Bool
    typealias W = SILESLCommandGenericError
    typealias S = SILESLCommandAssignGroup
    
    var commandResult: PublishRelay<Result<Bool, SILESLCommandGenericError>> = PublishRelay()
    var logContext: SILESLCommandRunnerLogContext?
    private let command: SILESLCommandAssignGroup
    private let peripheral: CBPeripheral
    private let peripheralReferences: SILESLPeripheralGATTReferences
    private let session: SILESLGattCommandSession
    
    init(peripheral: CBPeripheral,
         peripheralReferences: SILESLPeripheralGATTReferences,
         command: SILESLCommandAssignGroup) {
        self.peripheral = peripheral
        self.peripheralReferences = peripheralReferences
        self.command = command
        self.session = SILESLGattCommandSession(peripheral: peripheral)
        super.init()
        self.session.attach(owner: self)
    }
    
    func perform(timeout: TimeInterval) {
        guard let eslControlPoint = peripheralReferences.eslControlPoint else {
            finish(.failure(.missingCharacteristic))
            return
        }
        
        guard eslControlPoint.isNotifying else {
            finish(.failure(.characteristicIsntNotifying))
            return
        }
        
        session.startTimeout(timeout) { [weak self] in
            debugPrint("ESL Command Assign Group: Timeout")
            self?.logContext?.logTimeout()
            self?.finish(.failure(.timeout))
        }
        
        logContext?.logWrite(to: eslControlPoint)
        self.peripheral.writeValue(Data(bytes: command.dataToSend), for: eslControlPoint, type: .withResponse)
    }
    
    private func finish(_ result: Result<Bool, SILESLCommandGenericError>) {
        guard session.complete() else { return }
        commandResult.accept(result)
    }
    
    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic == peripheralReferences.eslControlPoint else { return }
        logContext?.logWriteResponse(for: characteristic, error: error)
        guard error == nil else {
            finish(.failure(.errorFromCharacteristic(error: error!)))
            return
        }
    }
    
    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic == peripheralReferences.eslControlPoint else { return }
        guard error == nil else {
            logContext?.logCharacteristicError(error!)
            finish(.failure(.errorFromCharacteristic(error: error!)))
            return
        }
        guard let value = characteristic.value?.bytes else {
            finish(.failure(.errorFromAccessPoint))
            return
        }
        guard value[0] == command.opcode else { return }
        logContext?.logNotify(bytes: value)
        guard value[1] == 0 else {
            logContext?.logAccessPointError(status: value[1])
            finish(.failure(.errorFromAccessPoint))
            return
        }
        finish(.success(true))
    }
    
    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic == peripheralReferences.eslControlPoint else { return }
        guard error == nil else {
            finish(.failure(.errorFromCharacteristic(error: error!)))
            return
        }
        if !characteristic.isNotifying {
            finish(.failure(.characteristicIsntNotifying))
        }
    }
}

