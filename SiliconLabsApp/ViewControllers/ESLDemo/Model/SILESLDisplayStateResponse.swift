//
//  SILESLDisplayStateResponse.swift
//  BlueGecko
//
//  Copyright © 2023 SiliconLabs. All rights reserved.
//

import Foundation

struct SILESLDisplayStateResponse: SILESLResponseData, Equatable {
    static let responseOpcode: UInt8 = 0x11
    
    let displayIndex: UInt8
    let imageIndex: UInt8
    
    init(displayIndex: UInt8, imageIndex: UInt8) {
        self.displayIndex = displayIndex
        self.imageIndex = imageIndex
    }
    
    init?(from value: [UInt8], responseTypeIndex: Int = 4) {
        guard value.count > responseTypeIndex + 2,
              value[responseTypeIndex] == Self.responseOpcode else {
            return nil
        }
        self.displayIndex = value[responseTypeIndex + 1]
        self.imageIndex = value[responseTypeIndex + 2]
    }
}

/// Command result wrapper so `SILESLCommandDisplayImageRunner` can conform to `SILESLCommandRunner`.
struct SILESLDisplayImageResult: SILESLResponseData, Equatable {
    let displayState: SILESLDisplayStateResponse?
    
    init(displayState: SILESLDisplayStateResponse?) {
        self.displayState = displayState
    }
    
    var imageIndex: UInt? {
        displayState.map { UInt($0.imageIndex) }
    }
}
