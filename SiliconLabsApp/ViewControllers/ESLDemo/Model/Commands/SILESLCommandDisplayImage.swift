//
//  SILESLCommandDisplayImage.swift
//  BlueGecko
//
//  Created by Kamil Czajka on 21.3.2023.
//  Copyright © 2023 SiliconLabs. All rights reserved.
//

import Foundation
import CoreBluetooth
import RxSwift
import RxCocoa

enum SILESLDisplayImageError: Error, LocalizedError {
    case rfu
    case unspecifiedError
    case invalidOpcode
    case invalidState
    case invalidImageIndex
    case imageNotAvailable
    case invalidParameter
    case capacityLimit
    case insufficientBattery
    case insufficientResources
    case retry
    case quequeFull
    
    init?(rawValue: String) {
        if rawValue == "0" {
            self = .rfu
            return
        }
        else if rawValue == "1" {
            self = .unspecifiedError
            return
        }
        else if rawValue == "2" {
            self = .invalidOpcode
            return
        }
        else if rawValue == "3" {
            self = .invalidState
            return
        }
        else if rawValue == "4" {
            self = .invalidImageIndex
            return
        }
        else if rawValue == "5" {
            self = .imageNotAvailable
            return
        }
        else if rawValue == "6" {
            self = .invalidParameter
            return
        }
        else if rawValue == "7" {
            self = .capacityLimit
            return
        }
        else if rawValue == "8" {
            self = .insufficientBattery
            return
        }
        else if rawValue == "9" {
            self = .insufficientResources
            return
        }
        else if rawValue == "10" {
            self = .retry
            return
        }
        else if rawValue == "11" {
            self = .quequeFull
            return
        }
        return nil
    }
    
    public var errorDescription: String?{
        switch self {
        case .rfu:
            return "Reserved for Future Use."
        case .unspecifiedError:
            return "Any error condition that is not covered by a specific error code below."
        case .invalidOpcode:
            return "The opcode was not recognised."
        case .invalidState:
            return "The request was not valid for the present ESL state."
        case .invalidImageIndex:
            return "The Image_Index value was out of range."
        case .imageNotAvailable:
            return "The request image contained no image data."
        case .invalidParameter:
            return "The parameter value(s) or length did not match the opcode."
        case .capacityLimit:
            return "The required response could not be sent as it would exceed the payload size limit."
        case .insufficientBattery:
            return "The request could not be processed because of a lack of battery charge."
        case .insufficientResources:
            return "The request could not be processed because of a lack of resources. This may be a temporary condition."
        case .retry:
            return "The ESL is temporarily unable to give a  full response (e.g., because he required sensor hardware was asleep."
        case .quequeFull:
            return "The ESL is temporarily unable to add a further timed command to the queue of pendings commands - the queue has reached its limit."
        }
    }
}

class SILESLCommandDisplayImage: SILESLCommand {
    let name = "display_image"
    let opcode: UInt8 = 5
    
    private let eslId: SILESLIdAddress
    private let imageIndex: UInt
    private let displayIndex: UInt
    private let groupId: UInt?
    private let schedule: SILESLCommandSchedule
    
    init(eslId: SILESLIdAddress,
         imageIndex: UInt,
         displayIndex: UInt,
         groupId: UInt? = nil,
         schedule: SILESLCommandSchedule = .immediate) {
        self.eslId = eslId
        self.imageIndex = imageIndex
        self.displayIndex = displayIndex
        self.groupId = groupId
        self.schedule = schedule
    }
    
    func getFullCommand() -> String {
        var command = name
        command.append(" ")
        command.append(eslId.commandToken(groupId: groupId))
        command.append(" ")
        command.append("\(imageIndex)")
        command.append(" ")
        command.append("\(displayIndex)")
        command.append(schedule.cliSuffix)
        
        return command
    }
}

class SILESLCommandDisplayImageRunner: NSObject, SILESLCommandRunner, CBPeripheralDelegate {
    typealias T = SILESLDisplayImageResult
    typealias W = SILESLCommandGenericError
    typealias S = SILESLCommandDisplayImage
    
    var commandResult: PublishRelay<Result<SILESLDisplayImageResult, SILESLCommandGenericError>> = PublishRelay()
    var logContext: SILESLCommandRunnerLogContext?
    private let command: SILESLCommandDisplayImage
    private let peripheral: CBPeripheral
    private let peripheralReferences: SILESLPeripheralGATTReferences
    private let session: SILESLGattCommandSession
    
    init(peripheral: CBPeripheral,
         peripheralReferences: SILESLPeripheralGATTReferences,
         command: SILESLCommandDisplayImage) {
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
            debugPrint("ESL Command Display Image: Timeout")
            self?.logContext?.logTimeout()
            self?.finish(.failure(.timeout))
        }
        
        logContext?.logWrite(to: eslControlPoint)
        self.peripheral.writeValue(Data(bytes: command.dataToSend), for: eslControlPoint, type: .withResponse)
    }
    
    private func finish(_ result: Result<SILESLDisplayImageResult, SILESLCommandGenericError>) {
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
        
        debugPrint("ESL Command Display Image: Did write value for characteristic")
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
        
        debugPrint("ESL Command Display Image: Did update value \(value) for characteristic")
        
        guard value[0] == command.opcode else {
            return
        }
        
        logContext?.logNotify(bytes: value)
        guard value[1] == 0 else {
            logContext?.logAccessPointError(status: value[1])
            finish(.failure(.errorFromAccessPoint))
            return
        }
        
        // group message response
        guard value[2] != 255 else {
            finish(.success(SILESLDisplayImageResult(displayState: nil)))
            return
        }
      
        guard value[4] != 0 else {
            if let error = SILESLDisplayImageError(rawValue: String(value[5])) {
                finish(.failure(.tagResponseError(error: error)))
            } else {
                finish(.failure(.errorFromAccessPoint))
            }
            return
        }
        
        let displayState = SILESLDisplayStateResponse(from: value)
        finish(.success(SILESLDisplayImageResult(displayState: displayState)))
    }
    
    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic == peripheralReferences.eslControlPoint else {
            return
        }
        
        guard error == nil else {
            finish(.failure(.errorFromCharacteristic(error: error!)))
            return
        }
        
        debugPrint("ESL Command Display Image: Did update notification state \(characteristic.isNotifying) for characteristic")
        
        if !characteristic.isNotifying {
            finish(.failure(.characteristicIsntNotifying))
        }
    }
}

