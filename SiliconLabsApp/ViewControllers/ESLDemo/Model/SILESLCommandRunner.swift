//
//  SILESLCommandRunner.swift
//  BlueGecko
//
//  Created by Kamil Czajka on 21.3.2023.
//  Copyright © 2023 SiliconLabs. All rights reserved.
//

import Foundation
import CoreBluetooth
import RxSwift
import RxCocoa

protocol SILESLResponseError: Error { }

enum SILESLCommandGenericError: SILESLResponseError, Equatable, LocalizedError {
    case missingCharacteristic
    case errorFromCharacteristic(error: Error)
    case characteristicIsntNotifying
    case errorFromAccessPoint
    case timeout
    case unknown
    case tagResponseError(error: SILESLDisplayImageError)
    case busy
    case canceled
    
    static func == (lhs: SILESLCommandGenericError, rhs: SILESLCommandGenericError) -> Bool {
        switch (lhs, rhs) {
        case (.missingCharacteristic, .missingCharacteristic):
            return true
            
        case (.errorFromCharacteristic(error: let lhsError), .errorFromCharacteristic(error: let rhsError)):
            return lhsError.localizedDescription == rhsError.localizedDescription
            
        case (.characteristicIsntNotifying, .characteristicIsntNotifying):
            return true
            
        case (.errorFromAccessPoint, .errorFromAccessPoint):
            return true
            
        case (.timeout, .timeout):
            return true
        
        case (.unknown, .unknown):
            return true
            
        case (.busy, .busy):
            return true
            
        case (.canceled, .canceled):
            return true
    
        default:
            return false
        }
    }
    
    public var errorDescription: String? {
        switch self {
        case .missingCharacteristic:
            return "Missing ESL Control Point characteristic."
        case .errorFromCharacteristic(error: let error):
            return "Error from ESL Control Point characteristic: \(error.localizedDescription)."
        case .characteristicIsntNotifying:
            return "Characteristic ESL Control Point isn't notifying."
        case .errorFromAccessPoint:
            return "Error when processing command through Access Point."
        case .timeout:
            return "Timed out waiting for the Access Point. If provisioning a tag, move it closer and ensure it is advertising, then try again."
        case .unknown:
            return "Unknown error."
        case .tagResponseError(error: let error):
            return "\(error.localizedDescription)"
        case .busy:
            return "Another command is already in progress."
        case .canceled:
            return "Command was canceled."
        }
    }
}

protocol SILESLResponseData { }

extension Bool: SILESLResponseData { }

protocol SILESLCommand {
    var dataToSend: [UInt8] { get }
    var name: String { get }
    var opcode: UInt8 { get }
    func getFullCommand() -> String
}

extension SILESLCommand {
    var dataToSend: [UInt8] {
        get {
            let command = getFullCommand()
            return command.bytes
        }
    }
}

class SILESLCommandCompound: SILESLCommand {
    var name: String = ""
    var opcode: UInt8 = 100
    
    func getFullCommand() -> String {
        return ""
    }
}

protocol SILESLCommandRunner {
    associatedtype T: SILESLResponseData
    associatedtype W: SILESLResponseError
    associatedtype S: SILESLCommand
    
    var commandResult: PublishRelay<Result<T, W>> { get }
    
    func perform(timeout: TimeInterval)
}

struct SILESLCommandRunnerLogContext {
    weak var helper: SILESLActivityLogHelper?
    let partitionKey: String
    let commandName: String
    let command: SILESLCommand

    func logWrite(to characteristic: CBCharacteristic) {
        helper?.logCommandWrite(command: command, characteristic: characteristic, partitionKey: partitionKey)
    }

    func logWriteResponse(for characteristic: CBCharacteristic, error: Error?, label: String? = nil) {
        let name = label ?? commandName
        helper?.logWriteResponse(commandName: name,
                                 for: characteristic,
                                 error: error,
                                 partitionKey: partitionKey)
    }

    func logNotify(bytes: [UInt8]) {
        let opcode = bytes.first ?? command.opcode
        helper?.logControlPointNotify(commandName: commandName,
                                      opcode: opcode,
                                      bytes: bytes,
                                      partitionKey: partitionKey)
    }

    func logTimeout() {
        helper?.logCommandTimeout(commandName: commandName, partitionKey: partitionKey)
    }

    func logAccessPointError(status: UInt8) {
        helper?.logAccessPointError(commandName: commandName, status: status, partitionKey: partitionKey)
    }

    func logCharacteristicError(_ error: Error) {
        helper?.logCommandFailed(name: commandName,
                                 error: .errorFromCharacteristic(error: error),
                                 partitionKey: partitionKey)
    }
}
