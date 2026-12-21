//
//  SILDemoActivityLogService.swift
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//
//  Central Realm-backed store for demo Activity Logs (demo-agnostic). A session
//  is one demo cycle (enter demo → leave home). Entries append to the active
//  session; endCurrentSession marks it completed for the LOGS(N) badge and
//  history list.
//
//  Integration for any demo:
//  1. startSession(demoName:demoLabel:) at demo entry — returns SILDemoLogger.
//  2. Log via logger.info/warning/error or logger.log(title:context:).
//  3. endCurrentSession(reason:) when the user exits the demo.
//
//  Notifications: reloadNotification (log UI refresh),
//  countChangedNotification (LOGS badge). Realm schema lives under
//  ActivityLogs/Database/; migration in SILRealmConfiguration.
//
//  Retention: Activity Log sessions older than 10 days are deleted from Realm
//  (all demos). Runs on app launch, history open, and a periodic timer.
//  Skips the session currently being recorded.
//
import Foundation
import RealmSwift
import UIKit

/// Lightweight, detached snapshot of a completed session for list display.
struct SILDemoActivityLogSessionSummary {
    let id: String
    let demoName: String
    let demoLabel: String
    let sessionTitle: String
    let eventCount: Int
    let date: Date

    var displayName: String {
        SILDemoActivityLogService.shared.displayName(forSession: id)
    }

    /// Value shown in the "Demo Name" row on the history card.
    var demoNameDetail: String {
        if demoName == SILConnectedDeviceDemoConfiguration.demoName {
            return displayName
        }
        return demoName
    }
}

@objcMembers
class SILDemoActivityLogService: NSObject {

    static let shared = SILDemoActivityLogService()

    /// Posted whenever entries are added or cleared so a visible log screen can reload.
    static let reloadNotification = Notification.Name("SILDemoActivityLogReloadNotification")
    /// Posted whenever the completed-session count changes (drives the LOGS(N) badge).
    static let countChangedNotification = Notification.Name("SILDemoActivityLogCountChangedNotification")

    /// Keep Activity Log sessions for 10 days, then delete them from Realm (all demos).
    static let retentionPeriod: TimeInterval = 10 * 24 * 60 * 60
    /// Avoid purging on every badge refresh; launch / history still purge immediately.
    private static let retentionPurgeMinimumInterval: TimeInterval = 60 * 60

    /// User-controlled auto-scroll preference for the log screen. Defaults to ON.
    var shouldAutoScroll: Bool = true

    /// Id of the session currently being recorded (a demo is open), if any.
    private(set) var currentSessionId: String?
    private var currentDemoName: String = ""
    private var currentDemoLabel: String = ""
    /// Incremented on session start/clear so in-flight Realm writes cannot resurrect deleted entries.
    private var persistGeneration: UInt64 = 0
    private var lastRetentionPurgeAt: Date?
    private var retentionTimer: Timer?

    private struct PendingAppend {
        var record: SILDemoLogRecord
        var description: String
        var timestamp: String
        let aggregateKey: String?
        var aggregateCount: Int
    }

    private struct LiveLogItem {
        let aggregateKey: String?
        var title: String
        var subtitle: String
        var description: String
        var timestamp: String
        var demoName: String
        var partitionKey: String
        var count: Int
    }

    private let appendQueue = DispatchQueue(label: "com.silabs.demo.activitylog.append")
    private var pendingAppends: [PendingAppend] = []
    private var liveLogItems: [LiveLogItem] = []
    /// While true the in-memory buffer is the only source of truth for the live session,
    /// so an empty buffer reads as "no entries" instead of falling back to Realm.
    private var isLiveBufferAuthoritative = false
    private let realmWriteQueue = DispatchQueue(label: "com.silabs.demo.activitylog.realm", qos: .utility)
    private var reloadWorkItem: DispatchWorkItem?
    private let reloadDebounceInterval: TimeInterval = 0.15
    private let periodicFlushInterval: TimeInterval = 60
    private var periodicFlushTimer: Timer?
    private var pendingFlushWorkItem: DispatchWorkItem?
    private let appendFlushDelay: TimeInterval = 0.25

    private let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter
    }()

    private override init() {
        super.init()
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(persistLiveSessionForAppLifecycle(_:)),
                                               name: UIApplication.willResignActiveNotification,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(persistLiveSessionForAppLifecycle(_:)),
                                               name: UIApplication.didEnterBackgroundNotification,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(persistLiveSessionForAppLifecycle(_:)),
                                               name: UIApplication.willTerminateNotification,
                                               object: nil)
        startRetentionTimer()
    }

    /// Periodically removes Activity Log sessions past the 10-day retention window.
    private func startRetentionTimer() {
        retentionTimer?.invalidate()
        let timer = Timer(timeInterval: 60 * 60, repeats: true) { [weak self] _ in
            self?.purgeExpiredSessionsIfNeeded()
        }
        RunLoop.main.add(timer, forMode: .common)
        retentionTimer = timer
    }

    /// Completes the open session immediately. Used when the process is about to die.
    func finalizeSessionInterruptedByTermination() {
        flushLiveSessionToRealmNow()
        guard currentSessionId != nil else { return }
        endCurrentSession(reason: "app_terminated")
    }

    /// Completes any in-progress session left behind by a crash or force-quit so it
    /// appears in Recent Activity Logs instead of being discarded on the next demo start.
    func recoverSessionsInterruptedByTermination() {
        performOnMain(sync: true) {
            var didCompleteAny = false
            autoreleasepool {
                guard let realm = try? Realm() else { return }
                try? realm.write {
                    didCompleteAny = self.completeOrphanedIncompleteSessions(in: realm,
                                                                             excludingSessionId: self.currentSessionId)
                }
            }
            if didCompleteAny {
                NotificationCenter.default.post(name: SILDemoActivityLogService.countChangedNotification, object: nil)
                NotificationCenter.default.post(name: SILDemoActivityLogService.reloadNotification, object: nil)
            }
        }
    }

    // MARK: - Session lifecycle

    @discardableResult
    func startSession(demoName: String, demoLabel: String) -> SILDemoLogger {
        performOnMain(sync: true) {
            autoreleasepool {
                guard let realm = try? Realm() else { return }
                let session = SILDemoActivityLogSessionEntity()
                session.demoName = demoName
                session.demoLabel = demoLabel
                try? realm.write {
                    let recovered = self.completeOrphanedIncompleteSessions(in: realm, excludingSessionId: nil)
                    if recovered {
                        DispatchQueue.main.async {
                            NotificationCenter.default.post(name: SILDemoActivityLogService.countChangedNotification, object: nil)
                        }
                    }
                    realm.add(session)
                }
                self.currentSessionId = session.id
                self.currentDemoName = demoName
                self.currentDemoLabel = demoLabel
                self.liveLogItems.removeAll()
                self.isLiveBufferAuthoritative = true
                self.appendQueue.sync {
                    self.persistGeneration += 1
                    self.pendingAppends.removeAll()
                }
            }
        }
        startPeriodicFlushTimer()
        NotificationCenter.default.post(name: SILDemoActivityLogService.reloadNotification, object: nil)
        return SILDemoLogger(demoName: demoName, service: self)
    }

    func endCurrentSession(reason: String) {
        pendingFlushWorkItem?.cancel()
        pendingFlushWorkItem = nil
        stopPeriodicFlushTimer()
        performOnMain(sync: true) {
            self.flushPendingAppendsBlocking()
            let sessionIdBeforeComplete = self.currentSessionId
            var didComplete = false
            autoreleasepool {
                guard let realm = try? Realm(),
                      let id = sessionIdBeforeComplete,
                      let session = realm.object(ofType: SILDemoActivityLogSessionEntity.self, forPrimaryKey: id),
                      !session.isCompleted else {
                    self.currentSessionId = nil
                    self.currentDemoName = ""
                    self.currentDemoLabel = ""
                    return
                }
                try? realm.write {
                    session.isCompleted = true
                    session.endedAt = Date()
                    session.endReason = reason
                    if !self.currentDemoLabel.isEmpty {
                        session.demoLabel = self.currentDemoLabel
                    }
                }
                self.currentSessionId = nil
                self.currentDemoName = ""
                self.currentDemoLabel = ""
                didComplete = true
            }
            if let sessionId = sessionIdBeforeComplete {
                self.refreshLiveLogItemsFromRealm(sessionId: sessionId)
            }
            self.isLiveBufferAuthoritative = false
            if didComplete {
                NotificationCenter.default.post(name: SILDemoActivityLogService.countChangedNotification, object: nil)
                NotificationCenter.default.post(name: SILDemoActivityLogService.reloadNotification, object: nil)
            }
        }
    }

    // MARK: - Logging

    func flushLiveSessionToRealmNow() {
        performOnMain(sync: true) {
            self.flushPendingAppendsBlocking()
        }
    }

    func append(_ record: SILDemoLogRecord, aggregateKey: String? = nil) {
        let description = record.subtitle.isEmpty ? record.title : "\(record.title)\n\(record.subtitle)"
        let timestamp = dateFormatter.string(from: Date())
        let aggregateKey = aggregateKey?.isEmpty == false ? aggregateKey : nil
        let isAggregateUpdate = aggregateKey != nil
            && liveLogItems.contains { $0.aggregateKey == aggregateKey }
        let pending = PendingAppend(record: record,
                                    description: description,
                                    timestamp: timestamp,
                                    aggregateKey: aggregateKey,
                                    aggregateCount: 1)

        // Queue persistence first so session-end flush never misses entries still in flight.
        if !isAggregateUpdate {
            appendQueue.sync {
                pendingAppends.append(pending)
            }
            scheduleFlushAfterAppend()
        }

        let applyLiveUpdate = {
            if let aggregateKey = aggregateKey,
               let index = self.liveLogItems.lastIndex(where: { $0.aggregateKey == aggregateKey }) {
                var item = self.liveLogItems[index]
                item.title = record.title
                item.subtitle = record.subtitle
                item.description = description
                item.timestamp = timestamp
                item.count += 1
                self.liveLogItems[index] = item
            } else {
                self.liveLogItems.append(LiveLogItem(aggregateKey: aggregateKey,
                                                       title: record.title,
                                                       subtitle: record.subtitle,
                                                       description: description,
                                                       timestamp: timestamp,
                                                       demoName: record.demoName,
                                                       partitionKey: record.partitionKey,
                                                       count: 1))
            }
            NotificationCenter.default.post(name: SILDemoActivityLogService.reloadNotification, object: nil)
        }

        if Thread.isMainThread {
            applyLiveUpdate()
        } else {
            DispatchQueue.main.async(execute: applyLiveUpdate)
        }
    }

    private func refreshLiveLogItemsFromRealm(sessionId: String) {
        liveLogItems = entries(forSession: sessionId).map { model in
            LiveLogItem(aggregateKey: nil,
                        title: model.logTitle ?? "",
                        subtitle: model.logSubtitle ?? "",
                        description: model.logDescription ?? "",
                        timestamp: model.timestamp ?? "",
                        demoName: "",
                        partitionKey: model.partitionKey ?? "",
                        count: 1)
        }
    }

    private func startPeriodicFlushTimer() {
        performOnMain(sync: false) {
            self.periodicFlushTimer?.invalidate()
            let timer = Timer(timeInterval: self.periodicFlushInterval, repeats: true) { [weak self] _ in
                self?.flushPendingAppends()
            }
            RunLoop.main.add(timer, forMode: .common)
            self.periodicFlushTimer = timer
        }
    }

    private func scheduleFlushAfterAppend() {
        flushPendingAppends()
    }

    @objc private func persistLiveSessionForAppLifecycle(_ notification: Notification) {
        let application = UIApplication.shared
        var backgroundTask = UIBackgroundTaskIdentifier.invalid
        backgroundTask = application.beginBackgroundTask(withName: "SILActivityLogPersist") {
            if backgroundTask != .invalid {
                application.endBackgroundTask(backgroundTask)
                backgroundTask = .invalid
            }
        }
        pendingFlushWorkItem?.cancel()
        pendingFlushWorkItem = nil
        flushLiveSessionToRealmNow()
        if notification.name == UIApplication.willTerminateNotification {
            finalizeSessionInterruptedByTermination()
        }
        if backgroundTask != .invalid {
            application.endBackgroundTask(backgroundTask)
            backgroundTask = .invalid
        }
    }

    private func stopPeriodicFlushTimer() {
        performOnMain(sync: false) {
            self.pendingFlushWorkItem?.cancel()
            self.pendingFlushWorkItem = nil
            self.periodicFlushTimer?.invalidate()
            self.periodicFlushTimer = nil
        }
    }

    private func flushPendingAppends() {
        let snapshot: (batch: [PendingAppend], generation: UInt64) = appendQueue.sync {
            let batch = pendingAppends
            pendingAppends.removeAll()
            return (batch, persistGeneration)
        }
        let batch = snapshot.batch
        let generation = snapshot.generation
        guard !batch.isEmpty else { return }

        let sessionId = currentSessionId
        let demoLabel = currentDemoLabel
        let demoName = currentDemoName

        realmWriteQueue.async { [weak self] in
            guard let self = self else { return }
            let isStale = self.appendQueue.sync { generation != self.persistGeneration }
            guard !isStale else { return }
            var createdSessionId: String?
            autoreleasepool {
                guard let realm = try? Realm() else { return }
                try? realm.write {
                    let session = self.sessionForAppending(demo: batch[0].record.demoName,
                                                           demoLabel: demoLabel,
                                                           sessionId: sessionId,
                                                           in: realm)
                    if sessionId == nil {
                        createdSessionId = session.id
                    }
                    for pending in batch {
                        let entry = SILDemoActivityLogEntryEntity()
                        entry.timestamp = pending.timestamp
                        entry.logTitle = pending.record.title
                        entry.logSubtitle = pending.record.subtitle
                        entry.logDescription = pending.description
                        entry.demoName = pending.record.demoName
                        entry.partitionKey = pending.record.partitionKey
                        entry.createdAt = Date()
                        realm.add(entry)
                        session.entries.append(entry)
                    }
                }
            }
            DispatchQueue.main.async {
                guard generation == self.appendQueue.sync(execute: { self.persistGeneration }) else { return }
                if let createdSessionId = createdSessionId {
                    self.currentSessionId = createdSessionId
                    if self.currentDemoLabel.isEmpty {
                        self.currentDemoLabel = demoLabel
                    }
                    if self.currentDemoName.isEmpty {
                        self.currentDemoName = demoName.isEmpty ? batch[0].record.demoName : demoName
                    }
                }
            }
        }
    }

    private func scheduleCoalescedReloadNotification() {
        NotificationCenter.default.post(name: SILDemoActivityLogService.reloadNotification, object: nil)
    }

    private func flushPendingAppendsBlocking() {
        while true {
            let snapshot: (batch: [PendingAppend], generation: UInt64) = appendQueue.sync {
                let batch = pendingAppends
                pendingAppends.removeAll()
                return (batch, persistGeneration)
            }
            let batch = snapshot.batch
            let generation = snapshot.generation
            guard !batch.isEmpty else { break }

            let sessionId = currentSessionId
            let demoLabel = currentDemoLabel
            let demoName = currentDemoName
            var createdSessionId: String?
            realmWriteQueue.sync {
                let isStale = self.appendQueue.sync { generation != self.persistGeneration }
                guard !isStale else { return }
                autoreleasepool {
                    guard let realm = try? Realm() else { return }
                    try? realm.write {
                        let session = self.sessionForAppending(demo: batch[0].record.demoName,
                                                               demoLabel: demoLabel,
                                                               sessionId: sessionId,
                                                               in: realm)
                        if sessionId == nil {
                            createdSessionId = session.id
                        }
                        for pending in batch {
                            let entry = SILDemoActivityLogEntryEntity()
                            entry.timestamp = pending.timestamp
                            entry.logTitle = pending.record.title
                            entry.logSubtitle = pending.record.subtitle
                            entry.logDescription = pending.description
                            entry.demoName = pending.record.demoName
                            entry.partitionKey = pending.record.partitionKey
                            entry.createdAt = Date()
                            realm.add(entry)
                            session.entries.append(entry)
                        }
                    }
                }
            }
            if let createdSessionId = createdSessionId {
                currentSessionId = createdSessionId
                if currentDemoLabel.isEmpty {
                    currentDemoLabel = demoLabel
                }
                if currentDemoName.isEmpty {
                    currentDemoName = demoName.isEmpty ? batch[0].record.demoName : demoName
                }
            }
        }
    }

    // MARK: - Reading

    func completedSessionCount() -> Int {
        // Keep LOGS(N) accurate without requiring the user to open history.
        purgeExpiredSessionsIfNeeded()
        var count = 0
        performOnMain(sync: true) {
            autoreleasepool {
                guard let realm = try? Realm() else { return }
                count = realm.objects(SILDemoActivityLogSessionEntity.self).filter("isCompleted == true").count
            }
        }
        return count
    }

    func completedSessions() -> [SILDemoActivityLogSessionSummary] {
        purgeExpiredSessionsIfNeeded()
        var result: [SILDemoActivityLogSessionSummary] = []
        performOnMain(sync: true) {
            autoreleasepool {
                guard let realm = try? Realm() else { return }
                let sessions = realm.objects(SILDemoActivityLogSessionEntity.self)
                    .filter("isCompleted == true")
                    .sorted(byKeyPath: "endedAt", ascending: false)
                for session in sessions {
                    result.append(SILDemoActivityLogSessionSummary(id: session.id,
                                                                   demoName: session.demoName,
                                                                   demoLabel: session.demoLabel,
                                                                   sessionTitle: session.sessionTitle,
                                                                   eventCount: session.entries.count,
                                                                   date: session.endedAt ?? session.createdAt))
                }
            }
        }
        return result
    }

    /// Detached, immutable snapshots safe to use for display on the main thread.
    func entries(forSession sessionId: String, partitionKeys: [String]? = nil) -> [SILLogDataModel] {
        var result: [SILLogDataModel] = []
        performOnMain(sync: true) {
            autoreleasepool {
                guard let realm = try? Realm(),
                      let session = realm.object(ofType: SILDemoActivityLogSessionEntity.self, forPrimaryKey: sessionId) else { return }
                for object in session.entries {
                    if let keys = partitionKeys {
                        if keys.isEmpty || !Self.matchesPartition(object.partitionKey, allowedKeys: keys) {
                            continue
                        }
                    }
                    let model = SILLogDataModel()
                    model.timestamp = object.timestamp
                    model.logTitle = object.logTitle.isEmpty ? object.logDescription : object.logTitle
                    model.logSubtitle = object.logSubtitle
                    model.logDescription = object.logDescription
                    model.partitionKey = object.partitionKey
                    result.append(model)
                }
            }
        }
        return result
    }

    func currentSessionEntries(fallbackSessionId: String? = nil, partitionKeys: [String]? = nil) -> [SILLogDataModel] {
        if isLiveBufferAuthoritative || !liveLogItems.isEmpty {
            if let keys = partitionKeys {
                guard !keys.isEmpty else { return [] }
                return liveLogItems
                    .filter { Self.matchesPartition($0.partitionKey, allowedKeys: keys) }
                    .map { logDataModel(from: $0) }
            }
            return liveLogItems.map { logDataModel(from: $0) }
        }
        let sessionId = currentSessionId ?? fallbackSessionId
        guard let id = sessionId else { return [] }
        return entries(forSession: id, partitionKeys: partitionKeys)
    }

    private func logDataModel(from item: LiveLogItem) -> SILLogDataModel {
        let model = SILLogDataModel()
        model.timestamp = item.timestamp
        model.logTitle = item.title
        model.logSubtitle = item.subtitle
        model.logDescription = item.description
        model.partitionKey = item.partitionKey
        return model
    }

    func logsString(forSession sessionId: String, partitionKeys: [String]? = nil) -> String {
        let models = entries(forSession: sessionId, partitionKeys: partitionKeys)
        var string = "Activity log:\n"
        for model in models {
            string.append("\(model.timestamp ?? "") \(model.logDescription ?? "")\n")
        }
        return string
    }

    func displayName(forSession sessionId: String) -> String {
        if sessionId == currentSessionId, !currentDemoLabel.isEmpty {
            return Self.resolvedDisplayLabel(demoName: currentDemoName, demoLabel: currentDemoLabel)
        }
        var name = ""
        var demoName = ""
        performOnMain(sync: true) {
            autoreleasepool {
                guard let realm = try? Realm(),
                      let session = realm.object(ofType: SILDemoActivityLogSessionEntity.self, forPrimaryKey: sessionId) else { return }
                demoName = session.demoName
                name = Self.displayName(demoName: session.demoName,
                                        sessionTitle: session.sessionTitle,
                                        demoLabel: session.demoLabel)
            }
        }
        if demoName == SILMatterDemoConfiguration.demoName {
            if !name.contains("Wi-Fi"),
               !name.contains("Thread"),
               let enriched = enrichedMatterSessionLabel(forSession: sessionId, storedLabel: name) {
                return enriched
            }
            return SILMatterDemoConfiguration.normalizedDisplayLabel(name)
        }
        return name
    }

    private func enrichedMatterSessionLabel(forSession sessionId: String, storedLabel: String) -> String? {
        let entries = entries(forSession: sessionId)
        guard !entries.isEmpty else { return nil }

        var transportLabel: String?
        var deviceType: String?

        for entry in entries.reversed() {
            let blob = [entry.logTitle, entry.logSubtitle, entry.logDescription]
                .compactMap { $0 }
                .joined(separator: "\n")
            if transportLabel == nil {
                if blob.contains("Commissioned via: Wi-Fi") || blob.contains("Transport: Wi-Fi") {
                    transportLabel = "Wi-Fi"
                } else if blob.contains("Commissioned via: Thread") || blob.contains("Transport: Thread") {
                    transportLabel = "Thread"
                }
            }
            if deviceType == nil, let typeId = Self.extractDeviceTypeID(from: blob) {
                deviceType = typeId
            }
            if transportLabel != nil, deviceType != nil {
                break
            }
        }

        if let transportLabel, let deviceType, !deviceType.isEmpty {
            return SILMatterDemoConfiguration.sessionLabel(transportLabel: transportLabel, deviceType: deviceType)
        }

        if let transportLabel, storedLabel.localizedCaseInsensitiveContains("commission") {
            return SILMatterDemoConfiguration.commissioningSessionLabel(transportLabel: transportLabel)
        }

        return nil
    }

    private static func extractDeviceTypeID(from text: String) -> String? {
        let pattern = #"Device Type: (\d+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.numberOfRanges > 1,
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }

    func currentSessionDisplayName(fallbackSessionId: String? = nil) -> String {
        if !currentDemoLabel.isEmpty {
            return Self.resolvedDisplayLabel(demoName: currentDemoName, demoLabel: currentDemoLabel)
        }
        guard let sessionId = currentSessionId ?? fallbackSessionId else {
            return "Activity Log"
        }
        return displayName(forSession: sessionId)
    }

    func renameSession(sessionId: String, title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        performOnMain(sync: false) {
            autoreleasepool {
                guard let realm = try? Realm(),
                      let session = realm.object(ofType: SILDemoActivityLogSessionEntity.self, forPrimaryKey: sessionId) else { return }
                try? realm.write {
                    session.sessionTitle = trimmed
                }
            }
            NotificationCenter.default.post(name: SILDemoActivityLogService.reloadNotification, object: nil)
        }
    }

    func updateCurrentSessionDemoLabel(_ demoLabel: String) {
        let trimmed = demoLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        currentDemoLabel = trimmed
        performOnMain(sync: true) {
            autoreleasepool {
                guard let realm = try? Realm(),
                      let id = self.currentSessionId,
                      let session = realm.object(ofType: SILDemoActivityLogSessionEntity.self, forPrimaryKey: id) else { return }
                try? realm.write {
                    session.demoLabel = trimmed
                }
            }
            NotificationCenter.default.post(name: SILDemoActivityLogService.reloadNotification, object: nil)
        }
    }

    // MARK: - Retention (10-day Activity Log cleanup)

    /// Deletes Activity Log sessions older than 10 days from Realm (entries included).
    /// Uses `endedAt` if present, else `createdAt`. Does not delete the live recording session.
    @discardableResult
    func purgeExpiredSessions(olderThan retention: TimeInterval = SILDemoActivityLogService.retentionPeriod) -> Int {
        guard retention > 0 else { return 0 }
        let cutoff = Date().addingTimeInterval(-retention)
        var deletedCount = 0
        performOnMain(sync: true) {
            autoreleasepool {
                guard let realm = try? Realm() else { return }
                let liveId = self.currentSessionId
                let candidates = Array(realm.objects(SILDemoActivityLogSessionEntity.self))
                let expired = candidates.filter { session in
                    if let liveId, session.id == liveId {
                        return false
                    }
                    let referenceDate = session.endedAt ?? session.createdAt
                    return referenceDate < cutoff
                }
                guard !expired.isEmpty else { return }
                deletedCount = expired.count
                try? realm.write {
                    for session in expired {
                        realm.delete(session.entries)
                        realm.delete(session)
                    }
                }
            }
            self.lastRetentionPurgeAt = Date()
            if deletedCount > 0 {
                NotificationCenter.default.post(name: SILDemoActivityLogService.countChangedNotification, object: nil)
                NotificationCenter.default.post(name: SILDemoActivityLogService.reloadNotification, object: nil)
            }
        }
        return deletedCount
    }

    /// Purges expired logs unless a purge already ran within the last hour.
    @discardableResult
    func purgeExpiredSessionsIfNeeded(olderThan retention: TimeInterval = SILDemoActivityLogService.retentionPeriod) -> Int {
        if let last = lastRetentionPurgeAt,
           Date().timeIntervalSince(last) < Self.retentionPurgeMinimumInterval {
            return 0
        }
        return purgeExpiredSessions(olderThan: retention)
    }

    // MARK: - Clearing

    /// Removes all entries from the active session — from memory and from Realm — but keeps
    /// recording, so returning to the log screen shows only events logged after the clear.
    /// `fallbackSessionId` covers the case where the session already ended while the live
    /// screen is still showing it.
    func clearCurrentSessionEntries(fallbackSessionId: String? = nil) {
        appendQueue.sync {
            self.persistGeneration += 1
            pendingAppends.removeAll()
        }
        performOnMain(sync: true) {
            self.liveLogItems.removeAll()
            self.isLiveBufferAuthoritative = true
            // Let any Realm write dispatched before the clear finish first, otherwise it
            // would re-insert those entries right after the delete below.
            self.realmWriteQueue.sync { }
            autoreleasepool {
                guard let realm = try? Realm() else { return }
                realm.refresh()
                let sessionId = self.currentSessionId ?? fallbackSessionId
                try? realm.write {
                    let openSessions = realm.objects(SILDemoActivityLogSessionEntity.self).filter("isCompleted == false")
                    for session in Array(openSessions) {
                        realm.delete(session.entries)
                    }
                    if let sessionId = sessionId,
                       let session = realm.object(ofType: SILDemoActivityLogSessionEntity.self, forPrimaryKey: sessionId) {
                        realm.delete(session.entries)
                    }
                }
            }
        }
        NotificationCenter.default.post(name: SILDemoActivityLogService.reloadNotification, object: nil)
    }

    func deleteSession(sessionId: String) {
        var didDeleteCompletedSession = false
        performOnMain(sync: true) {
            autoreleasepool {
                guard let realm = try? Realm(),
                      let session = realm.object(ofType: SILDemoActivityLogSessionEntity.self, forPrimaryKey: sessionId) else { return }
                didDeleteCompletedSession = session.isCompleted
                try? realm.write {
                    realm.delete(session.entries)
                    realm.delete(session)
                }
                if self.currentSessionId == sessionId {
                    self.currentSessionId = nil
                }
            }
        }
        if didDeleteCompletedSession {
            NotificationCenter.default.post(name: SILDemoActivityLogService.countChangedNotification, object: nil)
        }
        NotificationCenter.default.post(name: SILDemoActivityLogService.reloadNotification, object: nil)
    }

    func clearAllHistory() {
        performOnMain(sync: false) {
            autoreleasepool {
                guard let realm = try? Realm() else { return }
                let completed = realm.objects(SILDemoActivityLogSessionEntity.self).filter("isCompleted == true")
                try? realm.write {
                    self.delete(completed, in: realm)
                }
            }
            NotificationCenter.default.post(name: SILDemoActivityLogService.countChangedNotification, object: nil)
            NotificationCenter.default.post(name: SILDemoActivityLogService.reloadNotification, object: nil)
        }
    }

    // MARK: - Helpers

    private static func matchesPartition(_ partitionKey: String, allowedKeys: [String]) -> Bool {
        if partitionKey.isEmpty {
            return allowedKeys.contains("shared")
        }
        return allowedKeys.contains(partitionKey)
    }

    static func displayName(demoName: String, sessionTitle: String, demoLabel: String = "") -> String {
        let trimmedTitle = sessionTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedTitle.isEmpty {
            return trimmedTitle
        }

        let trimmedLabel = demoLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedLabel.isEmpty {
            if demoName == SILConnectedDeviceDemoConfiguration.demoName {
                return SILConnectedDeviceDemoConfiguration.resolvedProtocolDisplayName(fromStoredLabel: trimmedLabel)
            }
            return trimmedLabel
        }

        return demoName
    }

    /// Matter-only title rewriting. Other demos (e.g. Wi-Fi Commissioning) keep their own label.
    private static func resolvedDisplayLabel(demoName: String, demoLabel: String) -> String {
        if demoName == SILMatterDemoConfiguration.demoName {
            return SILMatterDemoConfiguration.normalizedDisplayLabel(demoLabel)
        }
        return demoLabel
    }

    /// Must be called inside an active Realm write transaction.
    private func sessionForAppending(demo: String,
                                     demoLabel: String,
                                     sessionId: String?,
                                     in realm: Realm) -> SILDemoActivityLogSessionEntity {
        if let sessionId = sessionId,
           let session = realm.object(ofType: SILDemoActivityLogSessionEntity.self, forPrimaryKey: sessionId) {
            return session
        }
        let session = SILDemoActivityLogSessionEntity()
        session.demoName = demo
        session.demoLabel = demoLabel.isEmpty ? "\(demo) Example" : demoLabel
        realm.add(session)
        return session
    }

    /// Must be called inside a write transaction's surrounding `autoreleasepool`; the
    /// caller owns the write. Returns a managed session (creating one if needed).
    private func resolveOrCreateCurrentSession(demo: String, demoLabel: String, in realm: Realm) -> SILDemoActivityLogSessionEntity {
        if let id = currentSessionId,
           let session = realm.object(ofType: SILDemoActivityLogSessionEntity.self, forPrimaryKey: id) {
            return session
        }
        let session = SILDemoActivityLogSessionEntity()
        session.demoName = demo
        session.demoLabel = demoLabel.isEmpty ? "\(demo) Example" : demoLabel
        try? realm.write {
            realm.add(session)
        }
        currentSessionId = session.id
        currentDemoName = demo
        currentDemoLabel = session.demoLabel
        return session
    }

    /// Deletes sessions together with their owned entries (Realm does not cascade).
    private func delete(_ sessions: Results<SILDemoActivityLogSessionEntity>, in realm: Realm) {
        for session in sessions {
            realm.delete(session.entries)
        }
        realm.delete(sessions)
    }

    /// Marks leftover live sessions as completed so a force-quit still shows in history.
    /// Empty sessions are discarded. Must be called inside a Realm write.
    @discardableResult
    private func completeOrphanedIncompleteSessions(in realm: Realm, excludingSessionId: String?) -> Bool {
        let incomplete = realm.objects(SILDemoActivityLogSessionEntity.self).filter("isCompleted == false")
        var didCompleteAny = false
        for session in Array(incomplete) {
            if let excludingSessionId, session.id == excludingSessionId {
                continue
            }
            if session.entries.isEmpty {
                realm.delete(session.entries)
                realm.delete(session)
                continue
            }
            session.isCompleted = true
            if session.endedAt == nil {
                session.endedAt = Date()
            }
            if session.endReason.isEmpty {
                session.endReason = "app_terminated"
            }
            didCompleteAny = true
        }
        return didCompleteAny
    }

    private func performOnMain(sync: Bool, _ work: @escaping () -> Void) {
        if Thread.isMainThread {
            work()
        } else if sync {
            DispatchQueue.main.sync(execute: work)
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }
}
