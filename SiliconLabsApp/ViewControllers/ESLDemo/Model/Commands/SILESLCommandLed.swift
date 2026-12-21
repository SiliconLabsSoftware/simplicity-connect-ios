//
//  SILESLCommandLed.swift
//  BlueGecko
//
//  Created by Kamil Czajka on 21.3.2023.
//  Copyright © 2023 SiliconLabs. All rights reserved.
//

import Foundation
import CoreBluetooth
import RxSwift
import RxCocoa

enum SILESLLedState: String {
    case on
    case off
}

class SILESLCommandLed: SILESLCommand {
    let name = "led"
    let opcode: UInt8 = 6
    
    let ledState: SILESLLedState
    let address: SILESLIdAddress
    private let index: UInt
    private let groupId: UInt?
    private let schedule: SILESLCommandSchedule

    init(ledState: SILESLLedState,
         address: SILESLIdAddress,
         index: UInt,
         groupId: UInt? = nil,
         schedule: SILESLCommandSchedule = .immediate) {
        self.ledState = ledState
        self.address = address
        self.index = index
        self.groupId = groupId
        self.schedule = schedule
    }
    
    func getFullCommand() -> String {
        var command = name
        command.append(" ")
        command.append(ledState.rawValue)
        command.append(" ")
        command.append(address.commandToken(groupId: groupId))
        command.append(" ")
        command.append("index=\(index)")
        command.append(schedule.cliSuffix)
        
        return command
    }
}

class SILESLCommandLedRunner: NSObject, SILESLCommandRunner, CBPeripheralDelegate {
    typealias T = Bool
    typealias W = SILESLCommandGenericError
    typealias S = SILESLCommandLed
    
    var commandResult: PublishRelay<Result<Bool, SILESLCommandGenericError>> = PublishRelay()
    var logContext: SILESLCommandRunnerLogContext?
    private let command: SILESLCommandLed
    private let peripheral: CBPeripheral
    private let peripheralReferences: SILESLPeripheralGATTReferences
    private let session: SILESLGattCommandSession
    
    init(peripheral: CBPeripheral,
         peripheralReferences: SILESLPeripheralGATTReferences,
         command: SILESLCommandLed ) {
        self.peripheral = peripheral
        self.peripheralReferences = peripheralReferences
        self.command = command
        self.session = SILESLGattCommandSession(peripheral: peripheral)
        super.init()
        self.session.attach(owner: self)
    }
    
    func getRequestData() -> (address: SILESLIdAddress, newLedState: SILESLLedState) {
        return (address: command.address, newLedState: command.ledState)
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
            debugPrint("ESL Command Led: Timeout")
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
        guard characteristic == peripheralReferences.eslControlPoint else {
            return
        }
        
        logContext?.logWriteResponse(for: characteristic, error: error)
        guard error == nil else {
            finish(.failure(.errorFromCharacteristic(error: error!)))
            return
        }
        
        debugPrint("ESL Command Led: Did write value for characteristic")
    }
    
    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic == peripheralReferences.eslControlPoint else {
            return
        }
        
        guard error == nil else {
            logContext?.logCharacteristicError(error!)
            finish(.failure(.errorFromCharacteristic(error: error!)))
            return
        }
    
        guard let value = characteristic.value?.bytes else {
            finish(.failure(.errorFromAccessPoint))
            return
        }
        
        debugPrint("ESL Command Led: Did update value \(value) for characteristic")
        
        guard value[0] == command.opcode else {
            return
        }
        
        logContext?.logNotify(bytes: value)
        guard value[1] == 0 else {
            logContext?.logAccessPointError(status: value[1])
            finish(.failure(.errorFromAccessPoint))
            return
        }
        
        finish(.success(true))
    }
    
    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic == peripheralReferences.eslControlPoint else {
            return
        }
        
        guard error == nil else {
            finish(.failure(.errorFromCharacteristic(error: error!)))
            return
        }
        
        debugPrint("ESL Command Led: Did update notification state \(characteristic.isNotifying) for characteristic")
        
        if !characteristic.isNotifying {
            finish(.failure(.characteristicIsntNotifying))
        }
    }
}

