//
//  SILDemoLogger.swift
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//
//  Demo-scoped logging facade (demo-agnostic). Obtained from
//  SILDemoActivityLogService.startSession; each demo holds one instance for its
//  active session. Formats a SILDemoLogRecord (title + subtitle from
//  SILDemoLogContext) and appends via the service.
//
//  Use plain, user-facing event titles and put structured detail (source, service,
//  properties, UUID, etc.) in context.details for the subtitle. info/warning/error
//  all persist the same way; log level is not stored in Realm.
//

import Foundation

/// Demo-scoped logger bound to one demo name.
final class SILDemoLogger {
    private let demoName: String
    private weak var service: SILDemoActivityLogService?

    init(demoName: String, service: SILDemoActivityLogService) {
        self.demoName = demoName
        self.service = service
    }

    func log(title: String,
             context: SILDemoLogContext,
             aggregateKey: String? = nil,
             partitionKey: String = "") {
        let record = SILDemoLogRecord(title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                                      subtitle: context.formattedSubtitle(),
                                      demoName: demoName,
                                      partitionKey: partitionKey)
        service?.append(record, aggregateKey: aggregateKey)
    }

    func info(_ title: String,
              source: SILDemoLogSource,
              details: String? = nil,
              aggregateKey: String? = nil,
              partitionKey: String = "") {
        log(title: title,
            context: SILDemoLogContext(source: source, details: details),
            aggregateKey: aggregateKey,
            partitionKey: partitionKey)
    }

    func warning(_ title: String,
                 source: SILDemoLogSource,
                 details: String? = nil,
                 partitionKey: String = "") {
        log(title: title,
            context: SILDemoLogContext(source: source, details: details),
            partitionKey: partitionKey)
    }

    func error(_ title: String,
               source: SILDemoLogSource,
               details: String? = nil,
               partitionKey: String = "") {
        log(title: title,
            context: SILDemoLogContext(source: source, details: details),
            partitionKey: partitionKey)
    }
}
