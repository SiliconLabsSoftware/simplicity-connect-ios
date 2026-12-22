//
//  SILESLDisplayStateResponseTestSpec.swift
//  BlueGeckoTests
//
//  Copyright © 2023 SiliconLabs. All rights reserved.
//

import Foundation
import Quick
import Nimble
@testable import BlueGecko

class SILESLDisplayStateResponseTestSpec: QuickSpec {
    override func spec() {
        describe("SILESLDisplayStateResponse") {
            it("parses display state from GATT notification bytes") {
                let response = SILESLDisplayStateResponse(from: [5, 0, 0, 0, 17, 0, 1])
                expect(response).to(equal(SILESLDisplayStateResponse(displayIndex: 0, imageIndex: 1)))
            }
            
            it("returns nil when response opcode is not display state") {
                let response = SILESLDisplayStateResponse(from: [5, 0, 0, 1, 1, 1])
                expect(response).to(beNil())
            }
            
            it("returns nil when payload is too short") {
                let response = SILESLDisplayStateResponse(from: [5, 0, 0, 0, 17])
                expect(response).to(beNil())
            }
        }
    }
}
