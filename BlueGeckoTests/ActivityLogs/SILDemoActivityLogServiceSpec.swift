//
//  SILDemoActivityLogServiceSpec.swift
//  BlueGeckoTests
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//

import Foundation
import Nimble
import Quick
@testable import BlueGecko

class SILDemoActivityLogServiceSpec: QuickSpec {
    override func spec() {
        describe("SILDemoLogRecord") {
            it("stores the title") {
                let record = SILDemoLogRecord(title: "title check",
                                              subtitle: "Source: System",
                                              demoName: "Throughput",
                                              partitionKey: "")
                expect(record.title) == "title check"
            }

            it("stores an empty subtitle") {
                let record = SILDemoLogRecord(title: "title check",
                                              subtitle: "",
                                              demoName: "Throughput",
                                              partitionKey: "")
                expect(record.subtitle).to(beEmpty())
            }
        }

        describe("SILDemoLogContext") {
            it("formats subtitle with source only when details are empty") {
                let context = SILDemoLogContext(source: .system, details: nil)
                expect(context.formattedSubtitle()) == "Source: System"
            }

            it("formats subtitle with source and details") {
                let context = SILDemoLogContext(source: .central, details: "device=ABC")
                expect(context.formattedSubtitle()) == "Source: Central (App)\ndevice=ABC"
            }

            it("ignores blank details") {
                let context = SILDemoLogContext(source: .peripheral, details: "   ")
                expect(context.formattedSubtitle()) == "Source: Peripheral"
            }
        }

        describe("SILDemoActivityLogService.displayName") {
            it("uses session title when present") {
                let name = SILDemoActivityLogService.displayName(demoName: "Throughput",
                                                                sessionTitle: "title check",
                                                                demoLabel: "Label")
                expect(name) == "title check"
            }

            it("uses demo label when session title is empty") {
                let name = SILDemoActivityLogService.displayName(demoName: "Throughput",
                                                                sessionTitle: "",
                                                                demoLabel: "Throughput Example")
                expect(name) == "Throughput Example"
            }

            it("uses demo name when title and label are empty") {
                let name = SILDemoActivityLogService.displayName(demoName: "Throughput",
                                                                sessionTitle: "",
                                                                demoLabel: "")
                expect(name) == "Throughput"
            }
        }
    }
}
