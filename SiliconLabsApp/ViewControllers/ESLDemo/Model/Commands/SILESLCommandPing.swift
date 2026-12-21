//
//  SILESLCommandPing.swift
//  BlueGecko
//
//  Created by Kamil Czajka on 10.5.2023.
//  Copyright © 2023 SiliconLabs. All rights reserved.
//

import Foundation
import CoreBluetooth
import RxSwift
import RxCocoa

class SILESLCommandPing: SILESLCommand {
    let name = "ping"
    let opcode: UInt8 = 8
    
    private let eslId: SILESLIdAddress
    private let groupId: UInt?
    
    init(eslId: SILESLIdAddress, groupId: UInt? = nil) {
        self.eslId = eslId
        self.groupId = groupId
    }
    
    func getFullCommand() -> String {
        var command = name
        command.append(" ")
        command.append(eslId.commandToken(groupId: groupId))
        
        return command
    }
}

class SILESLCommandPingRunner: NSObject, SILESLCommandRunner, CBPeripheralDelegate {
    typealias T = SILESLBasicStateResponse
    typealias W = SILESLCommandGenericError
    typealias S = SILESLCommandPing
    
    var commandResult: PublishRelay<Result<SILESLBasicStateResponse, SILESLCommandGenericError>> = PublishRelay()
    var logContext: SILESLCommandRunnerLogContext?
    private let command: SILESLCommandPing
    private let peripheral: CBPeripheral
    private let peripheralReferences: SILESLPeripheralGATTReferences
    private let session: SILESLGattCommandSession
    private let BasicStateResponseOpcode = 16
    private let MessageLength = 7
    
    init(peripheral: CBPeripheral,
         peripheralReferences: SILESLPeripheralGATTReferences,
         command: SILESLCommandPing) {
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
            debugPrint("ESL Command Ping: Timeout")
            self?.logContext?.logTimeout()
            self?.finish(.failure(.timeout))
        }
        
        logContext?.logWrite(to: eslControlPoint)
        self.peripheral.writeValue(Data(bytes: command.dataToSend), for: eslControlPoint, type: .withResponse)
    }
    
    private func finish(_ result: Result<SILESLBasicStateResponse, SILESLCommandGenericError>) {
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
        
        debugPrint("ESL Command Ping: Did write value for characteristic")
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
        
        debugPrint("ESL Command Ping: Did update value \(value) for characteristic")
        
        guard value[0] == command.opcode else {
            return
        }
        
        logContext?.logNotify(bytes: value)
        guard value[1] == 0 else {
            logContext?.logAccessPointError(status: value[1])
            finish(.failure(.errorFromAccessPoint))
            return
        }
        
        guard value[4] == BasicStateResponseOpcode else {
            finish(.failure(.errorFromAccessPoint))
            return
        }
        
        guard value.count == MessageLength else {
            finish(.failure(.errorFromAccessPoint))
            return
        }
        
        let responseBytes = Array(value[5...6])
        let decodedResponse = decodeResponse(responseBytes)
        finish(.success(decodedResponse))
    }
    
    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic == peripheralReferences.eslControlPoint else {
            return
        }
        
        guard error == nil else {
            finish(.failure(.errorFromCharacteristic(error: error!)))
            return
        }
        
        debugPrint("ESL Command Ping: Did update notification state \(characteristic.isNotifying) for characteristic")
        
        if !characteristic.isNotifying {
            finish(.failure(.characteristicIsntNotifying))
        }
    }

    private func decodeResponse(_ value: [UInt8]) -> SILESLBasicStateResponse {
        return SILESLBasicStateResponse(bits: value[0], activeLed: value[1])
    }
}

