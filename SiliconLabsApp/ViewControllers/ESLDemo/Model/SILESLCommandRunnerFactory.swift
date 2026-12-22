//
//  SILESLCommandRunnerFactory.swift
//  BlueGecko
//
//  Created by Kamil Czajka on 24.3.2023.
//  Copyright © 2023 SiliconLabs. All rights reserved.
//

import Foundation
import CoreBluetooth

class SILESLCommandRunnerFactory {
    weak var activityLogHelper: SILESLActivityLogHelper?

    private func makeLogContext(command: SILESLCommand,
                                partitionKey: String) -> SILESLCommandRunnerLogContext {
        SILESLCommandRunnerLogContext(helper: activityLogHelper,
                                      partitionKey: partitionKey,
                                      commandName: command.name,
                                      command: command)
    }

    private var accessPointPartition: String { SILESLDemoConfiguration.partition(for: .accessPoint) }
    private var tagPartition: String { SILESLDemoConfiguration.partition(for: .tag) }

    func createCommandProvisioning(peripheral: CBPeripheral,
                                   peripheralReferences: SILESLPeripheralGATTReferences,
                                   commandRunnerFactory: SILESLCommandRunnerFactory,
                                   qrData: [UInt8]) -> SILESLProvisioningTag {
        return SILESLProvisioningTag(peripheral: peripheral,
                                     peripheralReferences: peripheralReferences,
                                     commandRunnerFactory: commandRunnerFactory,
                                     qrData: qrData)
    }
    
    func createCommandImageUpdate(peripheral: CBPeripheral,
                                  peripheralReferences: SILESLPeripheralGATTReferences,
                                  commandRunnerFactory: SILESLCommandRunnerFactory,
                                  address: SILESLIdAddress,
                                  imageIndex: UInt,
                                  imageFile: URL,
                                  showImageAfterUpdate: Bool = false,
                                  groupId: UInt? = nil) -> SILESLImageUpdate {
        return SILESLImageUpdate(peripheral: peripheral,
                                 peripheralReferences: peripheralReferences,
                                 commandRunnerFactory: commandRunnerFactory,
                                 address: address,
                                 uploads: [(imageIndex, imageFile)],
                                 showImageAfterUpdate: showImageAfterUpdate,
                                 groupId: groupId)
    }
    
    func createCommandImageUpdate(peripheral: CBPeripheral,
                                  peripheralReferences: SILESLPeripheralGATTReferences,
                                  commandRunnerFactory: SILESLCommandRunnerFactory,
                                  address: SILESLIdAddress,
                                  uploads: [(UInt, URL)],
                                  showImageAfterUpdate: Bool = false,
                                  groupId: UInt? = nil) -> SILESLImageUpdate {
        return SILESLImageUpdate(peripheral: peripheral,
                                 peripheralReferences: peripheralReferences,
                                 commandRunnerFactory: commandRunnerFactory,
                                 address: address,
                                 uploads: uploads,
                                 showImageAfterUpdate: showImageAfterUpdate,
                                 groupId: groupId)
    }
    
    func createCommandConnectRunner(peripheral: CBPeripheral,
                                    peripheralReferences: SILESLPeripheralGATTReferences,
                                    qrData: [UInt8]? = nil,
                                    address: SILAddress? = nil,
                                    groupId: UInt? = nil) -> SILESLCommandConnectRunner {
        if let qrData = qrData {
            let connectCommand = SILESLCommandConnect(qrData: qrData)
            let runner = SILESLCommandConnectRunner(peripheral: peripheral,
                                                    peripheralReferences: peripheralReferences,
                                                    command: connectCommand)
            runner.logContext = makeLogContext(command: connectCommand, partitionKey: tagPartition)
            return runner
        } else {
            let connectCommand = SILESLCommandConnect(address: address!, groupId: groupId)
            let runner = SILESLCommandConnectRunner(peripheral: peripheral,
                                                    peripheralReferences: peripheralReferences,
                                                    command: connectCommand)
            runner.logContext = makeLogContext(command: connectCommand, partitionKey: tagPartition)
            return runner
        }
    }
    
    func createCommandDisconnectRunner(peripheral: CBPeripheral,
                                       peripheralReferences: SILESLPeripheralGATTReferences,
                                       address: SILAddress? = nil) -> SILESLCommandDisconnectRunner {
        let disconnectCommand = SILESLCommandDisconnect(address: address)
        let runner = SILESLCommandDisconnectRunner(peripheral: peripheral,
                                                   peripheralReferences: peripheralReferences,
                                                   command: disconnectCommand)
        runner.logContext = makeLogContext(command: disconnectCommand, partitionKey: tagPartition)
        return runner
    }
    
    func createCommandImageUpdateRunner(peripheral: CBPeripheral,
                                        peripheralReferences: SILESLPeripheralGATTReferences,
                                        imageIndex: UInt,
                                        imageFile: URL) -> SILESLCommandImageUpdateRunner {
        let imageUpdateCommand = SILESLCommandImageUpdate(imageIndex: imageIndex,
                                                          imageFile: imageFile)
        let runner = SILESLCommandImageUpdateRunner(peripheral: peripheral,
                                                    peripheralReferences: peripheralReferences,
                                                    command: imageUpdateCommand)
        runner.logContext = makeLogContext(command: imageUpdateCommand, partitionKey: tagPartition)
        return runner
    }
    
    func createCommandDeleteRunner(peripheral: CBPeripheral,
                                   peripheralReferences: SILESLPeripheralGATTReferences,
                                   address: SILAddress,
                                   groupId: UInt? = nil) -> SILESLCommandDeleteRunner {
        let deleteCommand = SILESLCommandDelete(address: address, groupId: groupId)
        let runner = SILESLCommandDeleteRunner(peripheral: peripheral,
                                               peripheralReferences: peripheralReferences,
                                               command: deleteCommand)
        runner.logContext = makeLogContext(command: deleteCommand, partitionKey: accessPointPartition)
        return runner
    }
    
    func createCommandListRunner(peripheral: CBPeripheral,
                                 peripheralReferences: SILESLPeripheralGATTReferences) -> SILESLCommandListRunner {
        let listCommand = SILESLCommandList()
        let runner = SILESLCommandListRunner(peripheral: peripheral,
                                             peripheralReferences: peripheralReferences,
                                             command: listCommand)
        runner.logContext = makeLogContext(command: listCommand, partitionKey: accessPointPartition)
        return runner
    }
    
    func createCommandConfigureRunner(peripheral: CBPeripheral,
                                      peripheralReferences: SILESLPeripheralGATTReferences) -> SILESLCommandConfigureRunner {
        let configureCommand = SILESLCommandConfigure()
        let runner = SILESLCommandConfigureRunner(peripheral: peripheral,
                                                  peripheralReferences: peripheralReferences,
                                                  command: configureCommand)
        runner.logContext = makeLogContext(command: configureCommand, partitionKey: tagPartition)
        return runner
    }
    
    func createCommandAssignGroupRunner(peripheral: CBPeripheral,
                                        peripheralReferences: SILESLPeripheralGATTReferences,
                                        eslId: UInt,
                                        groupId: UInt) -> SILESLCommandAssignGroupRunner {
        let command = SILESLCommandAssignGroup(eslId: eslId, groupId: groupId)
        let runner = SILESLCommandAssignGroupRunner(peripheral: peripheral,
                                                    peripheralReferences: peripheralReferences,
                                                    command: command)
        runner.logContext = makeLogContext(command: command, partitionKey: tagPartition)
        return runner
    }
    
    func createCommandAssignTagGroup(peripheral: CBPeripheral,
                                     peripheralReferences: SILESLPeripheralGATTReferences,
                                     commandRunnerFactory: SILESLCommandRunnerFactory,
                                     btAddress: SILBluetoothAddress,
                                     eslId: UInt,
                                     targetGroupId: UInt) -> SILESLAssignTagGroup {
        return SILESLAssignTagGroup(peripheral: peripheral,
                                    peripheralReferences: peripheralReferences,
                                    commandRunnerFactory: commandRunnerFactory,
                                    btAddress: btAddress,
                                    eslId: eslId,
                                    targetGroupId: targetGroupId)
    }
    
    func createCommandDisplayImageRunner(peripheral: CBPeripheral,
                                         peripheralReferences: SILESLPeripheralGATTReferences,
                                         eslId: SILESLIdAddress,
                                         imageIndex: UInt,
                                         displayIndex: UInt,
                                         groupId: UInt? = nil,
                                         schedule: SILESLCommandSchedule = .immediate) -> SILESLCommandDisplayImageRunner {
        let displayImageCommand = SILESLCommandDisplayImage(eslId: eslId,
                                                            imageIndex: imageIndex,
                                                            displayIndex: displayIndex,
                                                            groupId: groupId,
                                                            schedule: schedule)
        let runner = SILESLCommandDisplayImageRunner(peripheral: peripheral,
                                                     peripheralReferences: peripheralReferences,
                                                     command: displayImageCommand)
        runner.logContext = makeLogContext(command: displayImageCommand, partitionKey: accessPointPartition)
        return runner
    }
    
    func createCommandLedRunner(peripheral: CBPeripheral,
                                peripheralReferences: SILESLPeripheralGATTReferences,
                                ledState: SILESLLedState,
                                address: SILESLIdAddress,
                                index: UInt,
                                groupId: UInt? = nil,
                                schedule: SILESLCommandSchedule = .immediate) -> SILESLCommandLedRunner {
        let ledCommand = SILESLCommandLed(ledState: ledState,
                                          address: address,
                                          index: index,
                                          groupId: groupId,
                                          schedule: schedule)
        let runner = SILESLCommandLedRunner(peripheral: peripheral,
                                            peripheralReferences: peripheralReferences,
                                            command: ledCommand)
        runner.logContext = makeLogContext(command: ledCommand, partitionKey: accessPointPartition)
        return runner
    }
    
    func createCommandPingRunner(peripheral: CBPeripheral,
                                 peripheralReferences: SILESLPeripheralGATTReferences,
                                 eslId: SILESLIdAddress,
                                 groupId: UInt? = nil) -> SILESLCommandPingRunner {
        let pingCommand = SILESLCommandPing(eslId: eslId, groupId: groupId)
        let runner = SILESLCommandPingRunner(peripheral: peripheral,
                                             peripheralReferences: peripheralReferences,
                                             command: pingCommand)
        runner.logContext = makeLogContext(command: pingCommand, partitionKey: accessPointPartition)
        return runner
    }
}

