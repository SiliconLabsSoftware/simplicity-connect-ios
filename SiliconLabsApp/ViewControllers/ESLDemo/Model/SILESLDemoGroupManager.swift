//
//  SILESLDemoGroupManager.swift
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//

import Foundation

struct SILESLDemoGroup: Equatable {
    let id: UInt
    var name: String
}

/// Fixed three-group registry mapped to ESL Address group IDs 0…2.
/// Membership is stored on each `SILESLTag.groupId` and restored from AP `list s`.
class SILESLDemoGroupManager {
    static let defaultGroupId: UInt = 0
    static let maxGroups = 3
    static let fixedGroupIds: [UInt] = [0, 1, 2]
    
    private(set) var groups: [SILESLDemoGroup]
    
    init() {
        groups = Self.fixedGroupIds.enumerated().map { index, id in
            SILESLDemoGroup(id: id, name: "Group \(index + 1)")
        }
    }
    
    func group(for id: UInt) -> SILESLDemoGroup? {
        return groups.first(where: { $0.id == id })
    }
    
    func members(of groupId: UInt, in tags: [SILESLTag]) -> [SILESLTag] {
        return tags.filter { $0.groupId == groupId }
    }
    
    /// Keeps tag membership within the fixed demo groups after AP sync.
    func normalizeTagGroup(_ tag: SILESLTag) {
        if group(for: tag.groupId) == nil {
            tag.groupId = Self.defaultGroupId
        }
    }
}
