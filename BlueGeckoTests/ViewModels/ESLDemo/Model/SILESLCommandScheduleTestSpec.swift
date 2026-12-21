//
//  SILESLCommandScheduleTestSpec.swift
//  BlueGeckoTests
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//

import Foundation
import Quick
import Nimble
@testable import BlueGecko

class SILESLCommandScheduleTestSpec: QuickSpec {
    override func spec() {
        describe("SILESLCommandSchedule") {
            it("encodes immediate as empty suffix") {
                expect(SILESLCommandSchedule.immediate.cliSuffix).to(equal(""))
            }
            
            it("encodes delay milliseconds") {
                expect(SILESLCommandSchedule.delay(milliseconds: 5000).cliSuffix).to(equal(" --delay=5000"))
            }
            
            it("encodes zero-padded time") {
                let schedule = SILESLCommandSchedule.makeAtTime(hour: 9, minute: 5, second: 7)
                expect(schedule?.cliSuffix).to(equal(" --time=09:05:07"))
            }
            
            it("rejects invalid clock components") {
                expect(SILESLCommandSchedule.makeAtTime(hour: 24, minute: 0, second: 0)).to(beNil())
                expect(SILESLCommandSchedule.makeAtTime(hour: 0, minute: 60, second: 0)).to(beNil())
                expect(SILESLCommandSchedule.makeAtTime(hour: 0, minute: 0, second: 60)).to(beNil())
            }
            
            it("clamps out-of-range clock components") {
                expect(SILESLCommandSchedule.clampedAtTime(hour: 25, minute: 70, second: -1).cliSuffix)
                    .to(equal(" --time=23:59:00"))
            }
            
            it("builds delay from seconds and rejects over 24h") {
                expect(SILESLCommandSchedule.delay(seconds: 30)?.cliSuffix).to(equal(" --delay=30000"))
                expect(SILESLCommandSchedule.delay(seconds: 86_400)?.cliSuffix).to(equal(" --delay=86400000"))
                expect(SILESLCommandSchedule.delay(seconds: 86_401)).to(beNil())
                expect(SILESLCommandSchedule.delay(seconds: 0)).to(beNil())
            }
            
            it("encodes cancel timed LED as absolute zero") {
                expect(SILESLCommandSchedule.cancelTimed.cliSuffix).to(equal(" --absolute=0"))
                expect(SILESLCommandSchedule.cancelTimed.isCancelTimed).to(beTrue())
            }
            
            it("describes delay duration for toast copy") {
                expect(SILESLCommandSchedule.delay(milliseconds: 30_000).scheduledDescription)
                    .to(equal("for 30 seconds"))
            }
            
            it("reports seconds until a delay applies") {
                expect(SILESLCommandSchedule.delay(milliseconds: 5000).secondsUntilApply).to(equal(5))
                expect(SILESLCommandSchedule.immediate.secondsUntilApply).to(beNil())
                expect(SILESLCommandSchedule.cancelTimed.secondsUntilApply).to(beNil())
            }
        }
    }
}
