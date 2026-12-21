//
//  SILDemoActivityLogSessionEntity.swift
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//
//  Realm model for one Activity Log session (one demo run). Holds ordered
//  SILDemoActivityLogEntryEntity children and summary fields for the history list.
//  isCompleted == false while a demo is open; set true in endCurrentSession.
//  sessionTitle is user-editable from the history cell rename flow.
//

import Foundation
import RealmSwift

@objcMembers
class SILDemoActivityLogSessionEntity: Object {
    dynamic var id: String = UUID().uuidString
    dynamic var demoName: String = ""
    dynamic var demoLabel: String = ""
    /// User-editable display name. When empty, `demoName` is shown in lists and the nav bar.
    dynamic var sessionTitle: String = ""
    dynamic var createdAt: Date = Date()
    dynamic var endedAt: Date?
    dynamic var endReason: String = ""
    dynamic var isCompleted: Bool = false

    let entries = List<SILDemoActivityLogEntryEntity>()

    override public static func primaryKey() -> String? {
        return "id"
    }
}
