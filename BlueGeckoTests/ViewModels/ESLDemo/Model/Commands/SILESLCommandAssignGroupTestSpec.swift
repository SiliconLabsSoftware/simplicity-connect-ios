//
//  SILESLCommandAssignGroupTestSpec.swift
//  BlueGeckoTests
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//

import Foundation
import Quick
import Nimble
@testable import BlueGecko

class SILESLCommandAssignGroupTestSpec: QuickSpec {
    override func spec() {
        it("builds config -i -g command") {
            let sut = SILESLCommandAssignGroup(eslId: 4, groupId: 2)
            expect(sut.dataToSend).to(equal("config -i 4 -g 2".bytes))
        }
        
        it("builds display_image with group") {
            let sut = SILESLCommandDisplayImage(eslId: .broadcast, imageIndex: 1, displayIndex: 0, groupId: 1)
            expect(sut.dataToSend).to(equal("display_image all -g 1 1 0".bytes))
        }
        
        it("builds display_image with delay") {
            let sut = SILESLCommandDisplayImage(eslId: .unicast(id: 0),
                                                imageIndex: 1,
                                                displayIndex: 0,
                                                schedule: .delay(milliseconds: 10000))
            expect(sut.dataToSend).to(equal("display_image 0 1 0 --delay=10000".bytes))
        }
        
        it("builds display_image with time and group") {
            let sut = SILESLCommandDisplayImage(eslId: .broadcast,
                                                imageIndex: 1,
                                                displayIndex: 0,
                                                groupId: 2,
                                                schedule: .atTime(hour: 9, minute: 15, second: 0))
            expect(sut.dataToSend).to(equal("display_image all -g 2 1 0 --time=09:15:00".bytes))
        }
        
        it("builds ping with group") {
            let sut = SILESLCommandPing(eslId: .unicast(id: 3), groupId: 2)
            expect(sut.dataToSend).to(equal("ping 3 -g 2".bytes))
        }
    }
}
