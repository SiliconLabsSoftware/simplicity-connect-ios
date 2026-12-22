//
//  SILDemoActivityLogEntryEntity.swift
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//
//  Realm model for one Activity Log line item. Owned by SILDemoActivityLogSessionEntity
//  via a List<> relationship. Mapped to SILLogDataModel for display in
//  SILBrowserLogTableViewCell (logTitle bold, logSubtitle below, timestamp in the
//  time column). Written only by SILDemoActivityLogService.append(_:).
//

import Foundation
import RealmSwift

@objcMembers
class SILDemoActivityLogEntryEntity: Object {
    dynamic var id: String = UUID().uuidString
    dynamic var createdAt: Date = Date()
    dynamic var timestamp: String = ""
    dynamic var logTitle: String = ""
    dynamic var logSubtitle: String = ""
    dynamic var logDescription: String = ""
    dynamic var demoName: String = ""
    /// Optional partition for multi-stream demos (e.g. Range Test TX/RX). Empty for legacy demos.
    dynamic var partitionKey: String = ""

    override public static func primaryKey() -> String? {
        return "id"
    }
}
