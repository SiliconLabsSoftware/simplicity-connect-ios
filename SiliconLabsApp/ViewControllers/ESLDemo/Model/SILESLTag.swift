//
//  SILESLTag.swift
//  BlueGecko
//
//  Created by Kamil Czajka on 21.3.2023.
//  Copyright © 2023 SiliconLabs. All rights reserved.
//

import Foundation

enum SILESLTagSensor: RawRepresentable, Equatable {
    typealias RawValue = String
    
    case batteryState
    case temperature
    case unknown(id: String)
    
    init?(rawValue: String) {
        if rawValue == "0x0054" {
            self = .batteryState
            return
        } else if rawValue == "0x0059" {
            self = .temperature
            return
        } else if rawValue != "0x0000" {
            self = .unknown(id: rawValue)
            return
        }
        
        return nil
    }
    
    var rawValue: String {
        switch self {
        case .batteryState:
            return "0x0054 - Present Input Voltage"
            
        case .temperature:
            return "0x0059 - Present Device Operating Temperature"
            
        case .unknown(id: let id):
            return "\(id) - Unknown sensor"
        }
    }
}

class SILESLTag: SILESLResponseData, Equatable {
    let btAddress: SILBluetoothAddress
    let eslId: SILESLIdAddress
    let maxImageIndex: UInt
    let displaysNumber: UInt
    let sensors: [SILESLTagSensor]
    var ledState: SILESLLedState = .off
    var knownImages: [URL?] = [nil, nil]
    /// Last known image slot shown on the tag (from display state response).
    var displayedImageIndex: UInt?
    /// Local ESL Address group ID (default group = 0). Kept in sync via `config -g`.
    var groupId: UInt = SILESLDemoGroupManager.defaultGroupId
    
    init(btAddress: SILBluetoothAddress,
         eslId: SILESLIdAddress,
         maxImageIndex: UInt,
         displaysNumber: UInt,
         sensors: [SILESLTagSensor],
         groupId: UInt = SILESLDemoGroupManager.defaultGroupId) {
        self.btAddress = btAddress
        self.eslId = eslId
        self.maxImageIndex = maxImageIndex
        self.displaysNumber = displaysNumber
        self.sensors = sensors
        self.groupId = groupId
    }
    
    static func == (lhs: SILESLTag, rhs: SILESLTag) -> Bool {
        return lhs.btAddress == rhs.btAddress
            && lhs.eslId == rhs.eslId
            && lhs.maxImageIndex == rhs.maxImageIndex
            && lhs.displaysNumber == rhs.displaysNumber
            && lhs.sensors == rhs.sensors
            && lhs.ledState == rhs.ledState
            && lhs.knownImages == rhs.knownImages
            && lhs.displayedImageIndex == rhs.displayedImageIndex
            && lhs.groupId == rhs.groupId
    }
}

extension Array<SILESLTag>: SILESLResponseData { }

class SILESLTagDecoder {
    private let btAddressLength = 17
    private let sensorDataLength = 2
    
    /// Payload after configure success: `[esl_id, max_index+1, display_count, ble_mac×17, sensors…]`
    func decodeTag(from data: [UInt8]) -> SILESLTag? {
        let headerLength = 3
        guard data.count >= headerLength + btAddressLength else {
            return nil
        }
        
        let eslId = UInt(data[0])
        var maxImageIndex = Int(data[1]) - 1
        if maxImageIndex < 0 {
            maxImageIndex = 0
        }
        let displaysNumber = UInt(data[2])
        
        return buildTag(maxImageIndex: maxImageIndex,
                        displaysNumber: displaysNumber,
                        eslId: eslId,
                        groupId: SILESLDemoGroupManager.defaultGroupId,
                        data: data,
                        headerLength: headerLength)
    }
    
    /// Payload after list success (value[3…]): `[max_index+1, display_count, esl_lo, esl_hi, ble_mac×17, sensors…]`
    func decodeListTag(from data: [UInt8]) -> SILESLTag? {
        let headerLength = 4
        guard data.count >= headerLength + btAddressLength else {
            return nil
        }
        
        var maxImageIndex = Int(data[0]) - 1
        if maxImageIndex < 0 {
            maxImageIndex = 0
        }
        let displaysNumber = UInt(data[1])
        let eslAddressWord = UInt(data[2]) | (UInt(data[3]) << 8)
        let eslId = eslAddressWord & 0xFF
        let groupId = (eslAddressWord >> 8) & 0x7F
        
        return buildTag(maxImageIndex: maxImageIndex,
                        displaysNumber: displaysNumber,
                        eslId: eslId,
                        groupId: groupId,
                        data: data,
                        headerLength: headerLength)
    }
    
    private func buildTag(maxImageIndex: Int,
                          displaysNumber: UInt,
                          eslId: UInt,
                          groupId: UInt,
                          data: [UInt8],
                          headerLength: Int) -> SILESLTag? {
        let btAddressBytes = data[headerLength..<(headerLength + btAddressLength)]
        guard btAddressBytes.count == btAddressLength else {
            return nil
        }
        
        var btAddress = String()
        for byte in btAddressBytes {
            btAddress.append(String(format: "%c", byte))
        }
        
        let sensorBytes = Array(data.dropFirst(headerLength + btAddressLength))
        var eslTagSensors = [SILESLTagSensor]()
        var index = 0
        while index + 1 < sensorBytes.count {
            let sensorId = getSensorId(firstByte: sensorBytes[index + 1], secondByte: sensorBytes[index])
            if let tagSensor = SILESLTagSensor(rawValue: sensorId) {
                eslTagSensors.append(tagSensor)
            }
            index += sensorDataLength
        }
        
        return SILESLTag(btAddress: SILBluetoothAddress(address: btAddress.lowercased(), addressType: .public),
                         eslId: .unicast(id: eslId),
                         maxImageIndex: UInt(maxImageIndex),
                         displaysNumber: displaysNumber,
                         sensors: eslTagSensors,
                         groupId: groupId)
    }
    
    private func getSensorId(firstByte: UInt8, secondByte: UInt8) -> String {
        return String(format: "0x%02X%02X", firstByte, secondByte)
    }
}
