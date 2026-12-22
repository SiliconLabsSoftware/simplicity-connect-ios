//
//  SILESLAssignTagGroup.swift
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//

import Foundation
import RxSwift
import RxCocoa
import CoreBluetooth

/// Connects by BLE address (advertisement path — reliable when PAwR sync is lost),
/// writes ESL Address via `config -i/-g`, then disconnects.
class SILESLAssignTagGroup: NSObject, SILESLCommandRunner {
    typealias T = Bool
    typealias W = SILESLCommandGenericError
    typealias S = SILESLCommandCompound
    
    private let peripheral: CBPeripheral
    private let peripheralReferences: SILESLPeripheralGATTReferences
    private let commandRunnerFactory: SILESLCommandRunnerFactory
    private let btAddress: SILBluetoothAddress
    private let eslId: UInt
    private let targetGroupId: UInt
    private var timeout: TimeInterval = 10.0
    private var currentRunningCommand: (any SILESLCommandRunner)?
    var commandResult: PublishRelay<Result<Bool, SILESLCommandGenericError>> = PublishRelay()
    private var disposeBag = DisposeBag()
    
    init(peripheral: CBPeripheral,
         peripheralReferences: SILESLPeripheralGATTReferences,
         commandRunnerFactory: SILESLCommandRunnerFactory,
         btAddress: SILBluetoothAddress,
         eslId: UInt,
         targetGroupId: UInt) {
        self.peripheral = peripheral
        self.peripheralReferences = peripheralReferences
        self.commandRunnerFactory = commandRunnerFactory
        self.btAddress = btAddress
        self.eslId = eslId
        self.targetGroupId = targetGroupId
        super.init()
    }
    
    func perform(timeout: TimeInterval) {
        self.timeout = timeout
        // Prefer BLE address so the AP uses connectable advertisements instead of PAwR.
        // Move/config needs a stable ACL link; PAwR often fails after "lost sync".
        let connect = commandRunnerFactory.createCommandConnectRunner(
            peripheral: peripheral,
            peripheralReferences: peripheralReferences,
            address: .btAddress(btAddress)
        )
        currentRunningCommand = connect
        connect.commandResult.asObservable().subscribe(onNext: { [weak self] result in
            guard let self = self else { return }
            self.clearAfterCommand()
            switch result {
            case .success:
                self.assignGroup()
            case .failure(let error):
                self.commandResult.accept(.failure(error))
            }
        }).disposed(by: disposeBag)
        connect.perform(timeout: timeout)
    }
    
    private func assignGroup() {
        let assign = commandRunnerFactory.createCommandAssignGroupRunner(peripheral: peripheral,
                                                                         peripheralReferences: peripheralReferences,
                                                                         eslId: eslId,
                                                                         groupId: targetGroupId)
        currentRunningCommand = assign
        assign.commandResult.asObservable().subscribe(onNext: { [weak self] result in
            guard let self = self else { return }
            self.clearAfterCommand()
            switch result {
            case .success:
                self.disconnect(success: true)
            case .failure(let error):
                self.disconnect(success: false, error: error)
            }
        }).disposed(by: disposeBag)
        assign.perform(timeout: timeout)
    }
    
    private func disconnect(success: Bool, error: SILESLCommandGenericError? = nil) {
        let disconnect = commandRunnerFactory.createCommandDisconnectRunner(peripheral: peripheral,
                                                                            peripheralReferences: peripheralReferences)
        currentRunningCommand = disconnect
        disconnect.commandResult.asObservable().subscribe(onNext: { [weak self] result in
            guard let self = self else { return }
            self.clearAfterCommand()
            if success {
                self.commandResult.accept(.success(true))
            } else {
                self.commandResult.accept(.failure(error ?? .unknown))
            }
        }).disposed(by: disposeBag)
        disconnect.perform(timeout: timeout)
    }
    
    private func clearAfterCommand() {
        disposeBag = DisposeBag()
        currentRunningCommand = nil
    }
}
