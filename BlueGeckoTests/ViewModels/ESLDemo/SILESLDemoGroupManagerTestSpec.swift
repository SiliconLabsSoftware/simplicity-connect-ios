//
//  SILESLDemoGroupManagerTestSpec.swift
//  BlueGeckoTests
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//

import Foundation
import Quick
import Nimble
@testable import BlueGecko

class SILESLDemoGroupManagerTestSpec: QuickSpec {
    override func spec() {
        var sut: SILESLDemoGroupManager!
        
        beforeEach {
            sut = SILESLDemoGroupManager()
        }
        
        it("starts with three fixed groups") {
            expect(sut.groups.map { $0.id }).to(equal([0, 1, 2]))
            expect(sut.groups.map { $0.name }).to(equal(["Group 1", "Group 2", "Group 3"]))
        }
        
        it("filters members by group id") {
            let tag0 = SILESLTag(btAddress: SILBluetoothAddress(address: "aa:bb:cc:dd:ee:00", addressType: .public),
                                 eslId: .unicast(id: 0),
                                 maxImageIndex: 1,
                                 displaysNumber: 1,
                                 sensors: [],
                                 groupId: 0)
            let tag1 = SILESLTag(btAddress: SILBluetoothAddress(address: "aa:bb:cc:dd:ee:01", addressType: .public),
                                 eslId: .unicast(id: 1),
                                 maxImageIndex: 1,
                                 displaysNumber: 1,
                                 sensors: [],
                                 groupId: 1)
            expect(sut.members(of: 0, in: [tag0, tag1]).count).to(equal(1))
            expect(sut.members(of: 1, in: [tag0, tag1]).count).to(equal(1))
        }
        
        it("normalizes unknown group ids to group 1") {
            let tag = SILESLTag(btAddress: SILBluetoothAddress(address: "34:25:b4:a9:4a:a1", addressType: .public),
                                eslId: .unicast(id: 0),
                                maxImageIndex: 1,
                                displaysNumber: 1,
                                sensors: [],
                                groupId: 9)
            sut.normalizeTagGroup(tag)
            expect(tag.groupId).to(equal(SILESLDemoGroupManager.defaultGroupId))
        }
        
        it("keeps valid AP group ids after sync") {
            let tag = SILESLTag(btAddress: SILBluetoothAddress(address: "34:25:b4:a9:4a:a1", addressType: .public),
                                eslId: .unicast(id: 0),
                                maxImageIndex: 1,
                                displaysNumber: 1,
                                sensors: [],
                                groupId: 2)
            sut.normalizeTagGroup(tag)
            expect(tag.groupId).to(equal(2))
            expect(sut.group(for: 2)?.name).to(equal("Group 3"))
        }
    }
}
