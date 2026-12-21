//
//  SILESLProvisioningTag.swift
//  BlueGecko
//
//  Created by Kamil Czajka on 12.4.2023.
//  Copyright © 2023 SiliconLabs. All rights reserved.
//

import Foundation
import RxSwift
import RxCocoa
import CoreBluetooth

class SILESLProvisioningTag: NSObject, SILESLCommandRunner {
    typealias T = SILESLDemoViewModelState
    typealias W = SILESLCommandGenericError
    typealias S = SILESLCommandCompound
    
    private let peripheral: CBPeripheral
    private var peripheralReferences: SILESLPeripheralGATTReferences
    private let commandRunnerFactory: SILESLCommandRunnerFactory
    private let qrData: [UInt8]
    private var timeout: TimeInterval! = 0.0
    private var currentRunningCommand: (any SILESLCommandRunner)?
    var commandResult: PublishRelay<Result<SILESLDemoViewModelState, SILESLCommandGenericError>> = PublishRelay()
    private var disposeBag = DisposeBag()
    var eslAddress: SILESLIdAddress?
    private var imageIndex: UInt?
    
    init(peripheral: CBPeripheral,
         peripheralReferences: SILESLPeripheralGATTReferences,
         commandRunnerFactory: SILESLCommandRunnerFactory,
         qrData: [UInt8]) {
        self.peripheral = peripheral
        self.peripheralReferences = peripheralReferences
        self.commandRunnerFactory = commandRunnerFactory
        self.qrData = qrData
        super.init()
    }
    
    func perform(timeout: TimeInterval) {
        let connect = commandRunnerFactory.createCommandConnectRunner(peripheral: peripheral,
                                                                      peripheralReferences: peripheralReferences,
                                                                      qrData: qrData)
        currentRunningCommand = connect
        self.timeout = timeout
        connect.commandResult.asObservable().subscribe(onNext: { [weak self] result in
            guard let self = self else { return }
            self.clearAfterCommand()
            
            switch result {
            case .success:
                self.commandResult.accept(.success(.provisioningInProgressConfig))
                
            case .failure(let error):
                self.commandResult.accept(.failure(error))
                
            }
        }).disposed(by: disposeBag)
        self.commandResult.accept(.success(.starting))
        connect.perform(timeout: timeout)
    }
    
    func configureConnectedTag() {
        let configure = commandRunnerFactory.createCommandConfigureRunner(peripheral: peripheral,
                                                                          peripheralReferences: peripheralReferences)
        currentRunningCommand = configure
        configure.commandResult.asObservable().subscribe(onNext: { [weak self] result in
            guard let self = self else { return }
            self.clearAfterCommand()
            
            switch result {
            case .success(let tag):
                self.commandResult.accept(.success(.provisioningInProgressImageUpdate(tag: tag)))
                
            case .failure(let error):
                self.disconnectConnectedTag(after: "Configure", with: error)
                
            }
        }).disposed(by: disposeBag)
        self.commandResult.accept(.success(.starting))
        configure.perform(timeout: timeout)
    }
    
    func imageUpdate(address: SILESLIdAddress,
                     imageIndex: UInt,
                     imageFile: URL,
                     showImageAfterUpdate: Bool = false) {
        imageUpdate(address: address,
                    uploads: [(imageIndex, imageFile)],
                    showImageAfterUpdate: showImageAfterUpdate)
    }
    
    func imageUpdate(address: SILESLIdAddress,
                     uploads: [(UInt, URL)],
                     showImageAfterUpdate: Bool = false) {
        guard !uploads.isEmpty else {
            commandResult.accept(.failure(.unknown))
            return
        }
        pendingUploads = uploads
        uploadCursor = 0
        self.eslAddress = address
        self.showImageAfterAllUploads = showImageAfterUpdate
        imageUpdateNext()
    }
    
    private var pendingUploads: [(UInt, URL)] = []
    private var uploadCursor = 0
    private var showImageAfterAllUploads = false
    
    private func imageUpdateNext() {
        guard uploadCursor < pendingUploads.count else {
            disconnectConnectedTag(showImageAfterUpdate: showImageAfterAllUploads)
            return
        }
        
        let job = pendingUploads[uploadCursor]
        let imageUpdate = commandRunnerFactory.createCommandImageUpdateRunner(peripheral: peripheral,
                                                                              peripheralReferences: peripheralReferences,
                                                                              imageIndex: job.0,
                                                                              imageFile: job.1)
        currentRunningCommand = imageUpdate
        
        imageUpdate.commandResult.asObservable().subscribe(onNext: { [weak self] result in
            guard let self = self else { return }
            let imageUpdateCommand = self.currentRunningCommand as? SILESLCommandImageUpdateRunner
            self.clearAfterCommand()
            
            switch result {
            case .success:
                if let imageUpdateCommand = imageUpdateCommand {
                    let requestData = imageUpdateCommand.getRequestData()
                    self.imageIndex = requestData.imageIndex
                    self.commandResult.accept(.success(.processInProgressDisplayImage(address: self.eslAddress!, imageIndex: Int(requestData.imageIndex), imageFile: requestData.imageFile)))
                    self.uploadCursor += 1
                    self.imageUpdateNext()
                }

            case .failure(let error):
                self.disconnectConnectedTag(after: "Image Update", with: error)
                
            }
        }).disposed(by: disposeBag)
        
        imageUpdate.updateProgress.asObservable().subscribe(onNext: { [weak self] progress in
            guard let self = self else { return }
            self.commandResult.accept(.success(.imageUpdateProgress(progress: progress)))
        }).disposed(by: disposeBag)
        
        self.commandResult.accept(.success(.starting))
        imageUpdate.perform(timeout: timeout)
    }
        
    func disconnectConnectedTag(showImageAfterUpdate: Bool = false,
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
                if let _ = command, let error = error {
                    self.commandResult.accept(.failure(error))
                } else if showImageAfterUpdate,
                          let eslAddress = self.eslAddress,
                          let imageIndex = self.imageIndex {
                    self.displayImage(address: eslAddress, imageIndex: imageIndex, displayIndex: 0)
                } else {
                    // Always terminate so the progress UI can dismiss.
                    self.commandResult.accept(.success(.completed))
                }
                
            case .failure(let error):
                self.commandResult.accept(.failure(error))
                
            }
        }).disposed(by: disposeBag)
        self.commandResult.accept(.success(.starting))
        disconnect.perform(timeout: timeout)
    }
    
    private func displayImage(address: SILESLIdAddress,
                              imageIndex: UInt,
                              displayIndex: UInt) {
        let displayImage = commandRunnerFactory.createCommandDisplayImageRunner(peripheral: peripheral,
                                                                                peripheralReferences: peripheralReferences,
                                                                                eslId: address,
                                                                                imageIndex: imageIndex,
                                                                                displayIndex: displayIndex)
        currentRunningCommand = displayImage
        displayImage.commandResult.asObservable().subscribe(onNext: { [weak self] result in
            guard let self = self else { return }
            self.clearAfterCommand()
            
            switch result {
            case .success(let result):
                let resolvedIndex = result.imageIndex ?? imageIndex
                self.commandResult.accept(.success(.displayedImageUpdated(address: address, imageIndex: Int(resolvedIndex))))
                // Provisioning ends here (unlike SILESLImageUpdate, which disconnects after display).
                // Emit completed so the ViewModel clears state and the progress overlay dismisses.
                self.commandResult.accept(.success(.completed))
                
            case .failure(let error):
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
    
    /// Cancels an in-flight image transfer during provisioning, then disconnects.
    /// Returns false if no image transfer is currently running.
    func cancelUploading() -> Bool {
        guard let imageUpdate = currentRunningCommand as? SILESLCommandImageUpdateRunner else {
            return false
        }
        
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
    
    /// Best-effort stop used when leaving the demo screen or restarting provisioning.
    /// Does not emit on `commandResult` — the ViewModel clears ownership itself.
    func forceAbort() {
        if let imageUpdate = currentRunningCommand as? SILESLCommandImageUpdateRunner {
            imageUpdate.cancel()
            if let transfer = peripheralReferences.eslTransferImage {
                peripheral.writeValue(Data(repeating: 0x01, count: 1), for: transfer, type: .withResponse)
            }
        }
        // Drop in-flight connect/configure/etc. without waiting — a new provision owns GATT next.
        if let sessionOwner = currentRunningCommand as? NSObject {
            if peripheral.delegate === sessionOwner {
                peripheral.delegate = nil
            }
        }
        clearAfterCommand()
    }
}

