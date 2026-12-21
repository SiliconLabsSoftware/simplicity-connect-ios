//
//  SILESLCommandImageUpdate.swift
//  BlueGecko
//
//  Created by Kamil Czajka on 21.3.2023.
//  Copyright © 2023 SiliconLabs. All rights reserved.
//

import Foundation
import CoreBluetooth
import RxSwift
import RxCocoa

class SILESLCommandImageUpdate: SILESLCommand {
    let name = "image_update"
    let opcode: UInt8 = 3
    
    let imageIndex: UInt
    let imageFile: URL
    var imageFileData: Data? {
        get {
            return try? Data(contentsOf: imageFile)
        }
    }
    private let imageName = "a"
    
    init(imageIndex: UInt, imageFile: URL) {
        self.imageIndex = imageIndex
        self.imageFile = imageFile
    }
    
    func getFullCommand() -> String {
        var command = name
        command.append(" ")
        command.append("\(imageIndex)")
        command.append(" ")
        command.append(imageName)
        command.append(getImageFileExtension())
        
        return command
    }
    
    private func getImageFileExtension() -> String {
        return ".\(imageFile.pathExtension)"
    }
}

class SILESLCommandImageUpdateRunner: NSObject, SILESLCommandRunner, CBPeripheralDelegate {
    typealias T = Bool
    typealias W = SILESLCommandGenericError
    typealias S = SILESLCommandImageUpdate
    
    var updateProgress: PublishRelay<String> = PublishRelay()
    var commandResult: PublishRelay<Result<Bool, SILESLCommandGenericError>> = PublishRelay()
    var logContext: SILESLCommandRunnerLogContext?
    private let command: SILESLCommandImageUpdate
    private let peripheral: CBPeripheral
    private let peripheralReferences: SILESLPeripheralGATTReferences
    private let session: SILESLGattCommandSession
    
    private let firstByteInChunk = (usual: UInt8(0), last: UInt8(1))
    private let efrMaxChunkSize = 182
    private lazy var chunkSize: Int = min(self.peripheral.maximumWriteValueLength(for: .withResponse) - 1, efrMaxChunkSize - 1)
    private lazy var fileContent = self.command.imageFileData
    private var timeout: TimeInterval = 0.0
    
    init(peripheral: CBPeripheral,
         peripheralReferences: SILESLPeripheralGATTReferences,
         command: SILESLCommandImageUpdate) {
        self.peripheral = peripheral
        self.peripheralReferences = peripheralReferences
        self.command = command
        self.session = SILESLGattCommandSession(peripheral: peripheral)
        super.init()
        self.session.attach(owner: self)
    }
    
    func getRequestData() -> (imageIndex: UInt, imageFile: URL) {
        return (imageIndex: command.imageIndex, imageFile: command.imageFile)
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
        
        guard let _ = self.command.imageFileData else {
            finish(.failure(.unknown))
            return
        }
        
        self.timeout = timeout
        self.installTimer()
        logContext?.logWrite(to: eslControlPoint)
        self.peripheral.writeValue(Data(bytes: command.dataToSend), for: eslControlPoint, type: .withResponse)
    }
    
    func cancel() {
        _ = session.complete()
    }
    
    private func finish(_ result: Result<Bool, SILESLCommandGenericError>) {
        guard session.complete() else { return }
        commandResult.accept(result)
    }
    
    private func installTimer() {
        session.startTimeout(self.timeout) { [weak self] in
            debugPrint("ESL Command Image Update: Timeout")
            self?.logContext?.logTimeout()
            self?.finish(.failure(.timeout))
        }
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
        
        debugPrint("ESL Command Image Update: Did write value for characteristic")
    }
    
    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard !session.isFinished else { return }
        session.cancelTimeout()
        
        guard characteristic == peripheralReferences.eslControlPoint || characteristic == peripheralReferences.eslTransferImage else {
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
        
        debugPrint("ESL Command Image Update: Did update value \(value) for characteristic")
        
        if characteristic == peripheralReferences.eslControlPoint {
            processCommandResult(bytes: value)
        } else {
            logContext?.helper?.logTransferImageNotify(bytes: value, partitionKey: logContext?.partitionKey ?? SILESLDemoConfiguration.partition(for: .tag))
            processResponseDuringUpdate(bytes: value)
        }
    }
    
    private func processCommandResult(bytes: [UInt8]) {
        guard bytes[0] == command.opcode else {
            return
        }
        
        logContext?.logNotify(bytes: bytes)
        guard bytes[1] == 0 else {
            logContext?.logAccessPointError(status: bytes[1])
            finish(.failure(.errorFromAccessPoint))
            return
        }

        finish(.success(true))
    }
    
    private func processResponseDuringUpdate(bytes: [UInt8]) {
        let headerLength = 1
        let offsetLength = 4
        let reservedDataLength = 1
        let headerFirstByte = 239
  
        guard bytes.count == headerLength + offsetLength + reservedDataLength else {
            finish(.failure(.errorFromAccessPoint))
            return
        }
        
        guard Int(bytes[0]) == headerFirstByte else {
            finish(.failure(.errorFromAccessPoint))
            return
        }
            
        let bytesStartingOffset = bytes.dropFirst(headerLength)
        let offsetBytes = bytesStartingOffset[1..<(1 + offsetLength)]
        let offsetValue = offsetBytes.reversed().reduce(0) { $0 << 8 + Int($1) }
        
        sendNextChunk(offset: offsetValue)
    }
    
    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic == peripheralReferences.eslControlPoint || characteristic == peripheralReferences.eslTransferImage else {
            return
        }
        
        guard error == nil else {
            finish(.failure(.errorFromCharacteristic(error: error!)))
            return
        }
        
        debugPrint("ESL Command Image Update: Did update notification state \(characteristic.uuid) to value \(characteristic.isNotifying)")
        
        if !characteristic.isNotifying {
            finish(.failure(.characteristicIsntNotifying))
        }
    }
    
    private func sendNextChunk(offset: Int) {
        guard !session.isFinished else { return }
        guard let imageFileData = self.fileContent else { return }
        let progressInPercent = String(format: "%.1f", (Double(offset) / Double(imageFileData.count) * 100))
        updateProgress.accept("\(progressInPercent)%")
        
        let amountOfDataToSend = imageFileData.count - offset
        guard amountOfDataToSend >= 0 else {
            finish(.failure(.errorFromAccessPoint))
            return
        }
        let isLastChunk = amountOfDataToSend <= chunkSize
        let takeAmountOfBytes: Int! = amountOfDataToSend <= chunkSize ? amountOfDataToSend : chunkSize
        var dataToSend = Data(repeating: 0, count: 1)
        dataToSend[0] = isLastChunk ? firstByteInChunk.last : firstByteInChunk.usual
        let chunkData = imageFileData[offset..<(offset + takeAmountOfBytes)].bytes
        dataToSend.append(chunkData, count: takeAmountOfBytes)
        
        debugPrint("ESL Command Image Update: Chunk data \(dataToSend.bytes)")
        
        guard let eslTransferImage = self.peripheralReferences.eslTransferImage else {
            finish(.failure(.missingCharacteristic))
            return
        }
        
        self.installTimer()
        let total = imageFileData.count
        let transferred = min(offset + takeAmountOfBytes, total)
        logContext?.helper?.logChunkWrite(data: dataToSend,
                                          characteristic: eslTransferImage,
                                          partitionKey: logContext?.partitionKey ?? SILESLDemoConfiguration.partition(for: .tag),
                                          label: "Image Chunk",
                                          transferredBytes: transferred,
                                          totalBytes: total)
        peripheral.writeValue(dataToSend, for: eslTransferImage, type: .withResponse)
    }
}

