//
//  SILESLTagDecoderTestSpec.swift
//  BlueGeckoTests
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//

import Foundation
import Quick
import Nimble
@testable import BlueGecko

class SILESLTagDecoderTestSpec: QuickSpec {
    override func spec() {
        let sut = SILESLTagDecoder()
        let mac = "34:25:b4:a9:4a:a1"
        
        it("decodes list payload with ESL address group and full MAC") {
            var payload: [UInt8] = [2, 1, 0, 1] // max+1, displays, esl lo/hi -> group 1, id 0
            payload.append(contentsOf: mac.utf8.map { UInt8($0) })
            payload.append(contentsOf: [0x54, 0x00, 0x59, 0x00])
            
            let tag = sut.decodeListTag(from: payload)
            
            expect(tag).toNot(beNil())
            expect(tag?.btAddress.address).to(equal(mac))
            expect(tag?.groupId).to(equal(1))
            expect(tag?.eslId).to(equal(.unicast(id: 0)))
            expect(tag?.maxImageIndex).to(equal(1))
        }
        
        it("decodes configure payload with default group") {
            var payload: [UInt8] = [0, 2, 1] // esl id, max+1, displays
            payload.append(contentsOf: mac.utf8.map { UInt8($0) })
            payload.append(contentsOf: [0x54, 0x00, 0x59, 0x00])
            
            let tag = sut.decodeTag(from: payload)
            
            expect(tag).toNot(beNil())
            expect(tag?.btAddress.address).to(equal(mac))
            expect(tag?.groupId).to(equal(0))
        }
    }
}
