//
//  SILESLCommandList.swift
//  BlueGecko
//
//  Created by Kamil Czajka on 21.3.2023.
//  Copyright © 2023 SiliconLabs. All rights reserved.
//

import Foundation
import CoreBluetooth
import RxSwift
import RxCocoa

class SILESLCommandList: SILESLCommand {
    let name = "list"
    let opcode: UInt8 = 7
    
    private let synchronized = "s"
    
    init() { }
    
    func getFullCommand() -> String {
        var command = name
        command.append(" ")
        command.append(synchronized)
        
        return command
    }
}

class SILESLCommandListRunner: NSObject, SILESLCommandRunner, CBPeripheralDelegate {
    typealias T = [SILESLTag]
    typealias W = SILESLCommandGenericError
    typealias S = SILESLCommandList
    
    var commandResult: PublishRelay<Result<[SILESLTag], SILESLCommandGenericError>> = PublishRelay()
    var logContext: SILESLCommandRunnerLogContext?
    private let command: SILESLCommandList
    private let peripheral: CBPeripheral
    private let peripheralReferences: SILESLPeripheralGATTReferences
    private let session: SILESLGattCommandSession
    private var tags: [SILESLTag] = []
    
    init(peripheral: CBPeripheral,
         peripheralReferences: SILESLPeripheralGATTReferences,
         command: SILESLCommandList) {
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
            debugPrint("ESL Command List: Timeout")
            self?.logContext?.logTimeout()
            self?.finish(.failure(.timeout))
        }
        
        logContext?.logWrite(to: eslControlPoint)
        self.peripheral.writeValue(Data(bytes: command.dataToSend), for: eslControlPoint, type: .withResponse)
    }
    
    private func finish(_ result: Result<[SILESLTag], SILESLCommandGenericError>) {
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
        
        debugPrint("ESL Command List: Did write value for characteristic")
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

        
        debugPrint("ESL Command List: Did update value \(value) for characteristic")
    
        guard value[0] == command.opcode else {
            return
        }
        
        logContext?.logNotify(bytes: value)
        guard value[1] == 0 else {
            logContext?.logAccessPointError(status: value[1])
            finish(.failure(.errorFromAccessPoint))
            return
        }
        
        if let tag = SILESLTagDecoder().decodeListTag(from: Array(value[3..<value.count])) {
            self.tags.append(tag)
        }
        
        if value[2] == 1 {
            finish(.success(self.tags))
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
        
        debugPrint("ESL Command List: Did update notification state \(characteristic.isNotifying) for characteristic")
        
        if !characteristic.isNotifying {
            finish(.failure(.characteristicIsntNotifying))
        }
    }
}

