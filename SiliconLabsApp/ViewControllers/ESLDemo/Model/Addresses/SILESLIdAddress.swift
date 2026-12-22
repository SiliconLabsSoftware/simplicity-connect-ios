//
//  SILESLIdAddress.swift
//  BlueGeckoTests
//
//  Created by Kamil Czajka on 24.3.2023.
//  Copyright © 2023 SiliconLabs. All rights reserved.
//

import Foundation

enum SILESLIdAddress: Equatable {
    case unicast(id: UInt)
    case broadcast
    
    init?(rawValue: String) {
        if rawValue == "all" {
            self = .broadcast
            return
        } else if let id = UInt(rawValue) {
            self = .unicast(id: id)
            return
        }
        
        return nil
    }
    
    var rawValue: String {
        switch self {
        case .unicast(id: let id):
            return "\(id)"
        case .broadcast:
            return "all"
        }
    }
    
    /// Appends ` -g <id>` when a non-default group filter is provided (CLI parity).
    /// Group 0 is the AP default, so it is omitted to keep `led on 0 index=0` style commands.
    func commandToken(groupId: UInt? = nil) -> String {
        guard let groupId = groupId, groupId != SILESLDemoGroupManager.defaultGroupId else {
            return rawValue
        }
        return "\(rawValue) -g \(groupId)"
    }
}
