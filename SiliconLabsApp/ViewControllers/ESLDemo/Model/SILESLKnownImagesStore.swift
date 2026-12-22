//
//  SILESLKnownImagesStore.swift
//  BlueGecko
//
//  Copyright © 2026 SiliconLabs. All rights reserved.
//

import Foundation

/// Session-only slot image URLs for Display Image / Image Update popups.
/// Not written to UserDefaults. Disk copies live under tmp/EslDemo and are cleared
/// when the app process starts again (after kill) or when `clearSession()` runs.
enum SILESLKnownImagesStore {
    private static let exportDirName = "EslDemo"
    private static var memoryByAddress: [String: [URL?]] = [:]
    private static let lock = NSLock()
    
    /// Saves a slot image URL for the given Bluetooth address (session memory only).
    static func save(address: String, slot: Int, url: URL?) {
        guard slot == 0 || slot == 1 else { return }
        lock.lock()
        defer { lock.unlock() }
        var slots = memoryByAddress[address.lowercased()] ?? [nil, nil]
        while slots.count < 2 { slots.append(nil) }
        slots[slot] = url
        memoryByAddress[address.lowercased()] = slots
    }
    
    /// Restores slot URLs from session memory when the file still exists.
    static func load(address: String) -> [URL?] {
        lock.lock()
        let slots = memoryByAddress[address.lowercased()] ?? []
        lock.unlock()
        var result: [URL?] = [nil, nil]
        for index in 0..<2 {
            guard index < slots.count, let url = slots[index] else { continue }
            if FileManager.default.fileExists(atPath: url.path) {
                result[index] = url
            }
        }
        return result
    }
    
    /// Applies session-memory images onto a tag when its in-memory slots are empty.
    static func restoreIfNeeded(onto tag: SILESLTag) {
        let persisted = load(address: tag.btAddress.address)
        for index in 0..<2 {
            let currentExists = tag.knownImages[index].map { FileManager.default.fileExists(atPath: $0.path) } ?? false
            if !currentExists, let url = persisted[index] {
                tag.knownImages[index] = url
            }
        }
    }
    
    /// Clears in-memory slot map and any on-disk ESL image copies (tmp + legacy Documents).
    static func clearSession() {
        lock.lock()
        memoryByAddress.removeAll()
        lock.unlock()
        clearLegacyPersistedIndex()
        SILFileWriter(exportDirName: exportDirName, baseLocation: .temporary).clearExportDir()
        // Older builds wrote under Documents/EslDemo — remove leftovers so kill/relaunch is clean.
        SILFileWriter(exportDirName: exportDirName, baseLocation: .documents).clearExportDir()
    }
    
    /// Drops any leftover UserDefaults index from older builds.
    static func clearLegacyPersistedIndex() {
        UserDefaults.standard.removeObject(forKey: "ESLDemoKnownImagesByAddress")
    }
}
