//
//  SILESLImageUpdate.swift
//  BlueGecko
//
//  Created by Kamil Czajka on 12.4.2023.
//  Copyright © 2023 SiliconLabs. All rights reserved.
//

import Foundation
import RxSwift
import RxCocoa
import CoreBluetooth

class SILESLImageUpdate: NSObject, SILESLCommandRunner {
    typealias T = SILESLDemoViewModelState
    typealias W = SILESLCommandGenericError
    typealias S = SILESLCommandCompound
    
    private let peripheral: CBPeripheral
    private var peripheralReferences: SILESLPeripheralGATTReferences
    private let commandRunnerFactory: SILESLCommandRunnerFactory
    private let address: SILESLIdAddress
    private let uploads: [(imageIndex: UInt, imageFile: URL)]
    private let showImageAfterUpdate: Bool
    private let groupId: UInt?
    private var uploadCursor = 0
    private var lastUploadedIndex: UInt = 0
    private var timeout: TimeInterval! = 0.0
    private var currentRunningCommand: (any SILESLCommandRunner)?
    private var isCanceled = false
    var commandResult: PublishRelay<Result<SILESLDemoViewModelState, SILESLCommandGenericError>> = PublishRelay()
    private var disposeBag = DisposeBag()
    
    init(peripheral: CBPeripheral,
         peripheralReferences: SILESLPeripheralGATTReferences,
         commandRunnerFactory: SILESLCommandRunnerFactory,
         address: SILESLIdAddress,
         uploads: [(UInt, URL)],
         showImageAfterUpdate: Bool = false,
         groupId: UInt? = nil) {
        self.peripheral = peripheral
        self.peripheralReferences = peripheralReferences
        self.commandRunnerFactory = commandRunnerFactory
        self.address = address
        self.uploads = uploads.map { (imageIndex: $0.0, imageFile: $0.1) }
        self.showImageAfterUpdate = showImageAfterUpdate
        self.groupId = groupId
        super.init()
    }
    
    func perform(timeout: TimeInterval) {
        guard !uploads.isEmpty else {
            commandResult.accept(.failure(.unknown))
            return
        }
        
        isCanceled = false
        let connect = commandRunnerFactory.createCommandConnectRunner(peripheral: peripheral,
                                                                      peripheralReferences: peripheralReferences,
                                                                      address: .eslId(address),
                                                                      groupId: groupId)
        currentRunningCommand = connect
        self.timeout = timeout
        connect.commandResult.asObservable().subscribe(onNext: { [weak self] result in
            guard let self = self else { return }
            self.clearAfterCommand()
            guard !self.isCanceled else { return }
            
            switch result {
            case .success:
                self.uploadCursor = 0
                self.imageUpdateNext()
                
            case .failure(let error):
                self.commandResult.accept(.failure(error))
                
            }
        }).disposed(by: disposeBag)
        self.commandResult.accept(.success(.starting))
        connect.perform(timeout: timeout)
    }
        
    private func imageUpdateNext() {
        guard !isCanceled else { return }
        guard uploadCursor < uploads.count else {
            // Display over PAwR after disconnect. Showing while still connected
            // often yields a tag response the AP does not forward on the control point,
            // which makes the phone runner time out despite AP success.
            disconnectConnectedTag(showImageAfterUpdate: showImageAfterUpdate)
            return
        }
        
        let job = uploads[uploadCursor]
        let imageUpdate = commandRunnerFactory.createCommandImageUpdateRunner(peripheral: peripheral,
                                                                              peripheralReferences: peripheralReferences,
                                                                              imageIndex: job.imageIndex,
                                                                              imageFile: job.imageFile)
        currentRunningCommand = imageUpdate
        
        imageUpdate.commandResult.asObservable().subscribe(onNext: { [weak self] result in
            guard let self = self else { return }
            let imageUpdateCommand = self.currentRunningCommand as? SILESLCommandImageUpdateRunner
            self.clearAfterCommand()
            guard !self.isCanceled else { return }
            
            switch result {
            case .success:
                if let imageUpdateCommand = imageUpdateCommand {
                    let requestData = imageUpdateCommand.getRequestData()
                    self.lastUploadedIndex = requestData.imageIndex
                    self.commandResult.accept(.success(.processInProgressDisplayImage(address: self.address, imageIndex: Int(requestData.imageIndex), imageFile: requestData.imageFile)))
                    self.uploadCursor += 1
                    self.imageUpdateNext()
                }

            case .failure(let error):
                self.disconnectConnectedTag(after: "Image Update", with: error)
                
            }
        }).disposed(by: disposeBag)
        
        imageUpdate.updateProgress.asObservable().subscribe(onNext: { [weak self] progress in
            guard let self = self, !self.isCanceled else { return }
            self.commandResult.accept(.success(.imageUpdateProgress(progress: progress)))
        }).disposed(by: disposeBag)
        
        self.commandResult.accept(.success(.starting))
        imageUpdate.perform(timeout: timeout)
    }
        
    private func disconnectConnectedTag(showImageAfterUpdate: Bool = false,
                                        after command: String? = nil,
                                        with error: SILESLCommandGenericError? = nil) {
        let disconnect = commandRunnerFactory.createCommandDisconnectRunner(peripheral: peripheral,
                                                                            peripheralReferences: peripheralReferences)
        
        currentRunningCommand = disconnect
        disconnect.commandResult.asObservable().subscribe(onNext: { [weak self] result in
            guard let self = self else { return }
            self.clearAfterCommand()
            
            switch result {
            case .success:
                if let error = error {
                    self.commandResult.accept(.failure(error))
                } else if showImageAfterUpdate {
                    self.displayImage(address: self.address,
                                      imageIndex: self.lastUploadedIndex,
                                      displayIndex: 0)
                } else {
                    self.commandResult.accept(.success(.completed))
                }
                
            case .failure(let disconnectError):
                self.commandResult.accept(.failure(error ?? disconnectError))
                
            }
        }).disposed(by: disposeBag)
        if !isCanceled {
            self.commandResult.accept(.success(.starting))
        }
        disconnect.perform(timeout: timeout ?? 10.0)
    }
    
    private func displayImage(address: SILESLIdAddress,
                              imageIndex: UInt,
                              displayIndex: UInt) {
        guard !isCanceled else { return }
        let displayImage = commandRunnerFactory.createCommandDisplayImageRunner(peripheral: peripheral,
                                                                                peripheralReferences: peripheralReferences,
                                                                                eslId: address,
                                                                                imageIndex: imageIndex,
                                                                                displayIndex: displayIndex,
                                                                                groupId: groupId)
        currentRunningCommand = displayImage
        displayImage.commandResult.asObservable().subscribe(onNext: { [weak self] result in
            guard let self = self else { return }
            self.clearAfterCommand()
            guard !self.isCanceled else { return }
            
            switch result {
            case .success(let result):
                let resolvedIndex = result.imageIndex ?? imageIndex
                self.commandResult.accept(.success(.displayedImageUpdated(address: address, imageIndex: Int(resolvedIndex))))
                self.commandResult.accept(.success(.completed))
                
            case .failure(let error):
                // Already disconnected before display; surface the error directly.
                self.commandResult.accept(.failure(error))
                
            }
        }).disposed(by: disposeBag)
        self.commandResult.accept(.success(.starting))
        displayImage.perform(timeout: timeout)
    }
    
    private func clearAfterCommand() {
        self.disposeBag = DisposeBag()
        self.currentRunningCommand = nil
    }
    
    /// Cancels an in-flight image transfer, then disconnects the tag.
    /// Returns false if no image transfer is currently running.
    func cancelUploadingImage() -> Bool {
        guard !isCanceled else { return false }
        guard let imageUpdate = currentRunningCommand as? SILESLCommandImageUpdateRunner else {
            return false
        }
        
        isCanceled = true
        imageUpdate.cancel()
        if let transfer = peripheralReferences.eslTransferImage {
            let dataToSend = Data(repeating: 0x01, count: 1)
            debugPrint("ESL Command Image Update: cancel transfer \(dataToSend.bytes)")
            peripheral.writeValue(dataToSend, for: transfer, type: .withResponse)
        }
        clearAfterCommand()
        disconnectConnectedTag(after: "Image Update", with: .canceled)
        return true
    }
    
    /// Best-effort stop used when leaving the demo screen.
    func forceAbort() {
        isCanceled = true
        if let imageUpdate = currentRunningCommand as? SILESLCommandImageUpdateRunner {
            imageUpdate.cancel()
            if let transfer = peripheralReferences.eslTransferImage {
                peripheral.writeValue(Data(repeating: 0x01, count: 1), for: transfer, type: .withResponse)
            }
        }
        clearAfterCommand()
        let disconnect = commandRunnerFactory.createCommandDisconnectRunner(peripheral: peripheral,
                                                                            peripheralReferences: peripheralReferences)
        disconnect.perform(timeout: 5.0)
    }
}

