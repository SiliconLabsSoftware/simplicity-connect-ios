import Foundation

/// Persists certificates and default selections in UserDefaults.
struct CertificatePersistence {
    private static let listKey = "cbap_certificates"
    private static let defaultRootKey    = "cbap_default_root_id"
    private static let defaultFactoryKey = "cbap_default_factory_id"
    private static let defaultBatchKey   = "cbap_default_batch_id"
    private static let defaultDeviceKey  = "cbap_default_device_id"
    private static let defaultKeyKey     = "cbap_default_key_id"
    private static let removedBundledKey = "cbap_removed_bundled_resources"

    /// Loads the saved certificate list.
    /// First launch (no saved list) seeds the five bundled demo certificates as defaults.
    /// Later launches restore exactly what the user saved — deletes/imports stay as-is.
    static func loadAll(restoreBundled: Bool = false) -> [CertificateItem] {
        UserDefaults.standard.removeObject(forKey: removedBundledKey)

        guard let data = UserDefaults.standard.data(forKey: listKey) else {
            // Initial launch only.
            return applyDefaults(ensureBundled([]))
        }

        let stored: [CertificateItem]
        if let items = try? JSONDecoder().decode([CertificateItem].self, from: data) {
            stored = items
        } else if let migrated = migrateLegacyList(data) {
            stored = migrated
        } else {
            UserDefaults.standard.removeObject(forKey: listKey)
            return applyDefaults(ensureBundled([]))
        }

        // Explicit restore (rare): re-insert missing bundled files. Default path never does this
        // so user deletions survive kill/relaunch.
        if restoreBundled {
            return applyDefaults(ensureBundled(stored))
        }
        return applyDefaults(stored)
    }

    private static func migrateLegacyList(_ data: Data) -> [CertificateItem]? {
        guard let raw = try? JSONSerialization.jsonObject(with: data),
              let array = raw as? [[String: Any]] else { return nil }
        let kept = array.filter { ($0["type"] as? String) != "APP" }
        guard let filtered = try? JSONSerialization.data(withJSONObject: kept),
              let items = try? JSONDecoder().decode([CertificateItem].self, from: filtered) else {
            return nil
        }
        saveAll(items)
        return items
    }

    /// Adds any shipped certificate that is not already in the list.
    private static func ensureBundled(_ items: [CertificateItem]) -> [CertificateItem] {
        var result = items
        var changed = false
        for entry in BundledCertificates.all {
            guard !result.contains(where: { $0.bundledResourceName == entry.resourceName }) else { continue }
            let hasDefault = result.contains { $0.type == entry.type && $0.id == defaultId(for: entry.type) }
            result.append(BundledCertificates.item(for: entry, isDefault: !hasDefault))
            if !hasDefault {
                setDefaultId(entry.type, id: entry.id)
            }
            changed = true
        }
        if changed || items.count != result.count {
            saveAll(result)
        }
        return result
    }

    private static func applyDefaults(_ items: [CertificateItem]) -> [CertificateItem] {
        let rootId = defaultId(for: .root)
        let factoryId = defaultId(for: .factory)
        let batchId = defaultId(for: .batch)
        let deviceId = defaultId(for: .device)
        let keyId = defaultId(for: .privateKey)
        return items.map { item in
            var copy = item
            switch item.type {
            case .root:       copy.isDefault = item.id == rootId
            case .factory:    copy.isDefault = item.id == factoryId
            case .batch:      copy.isDefault = item.id == batchId
            case .device:     copy.isDefault = item.id == deviceId
            case .privateKey: copy.isDefault = item.id == keyId
            }
            return copy
        }
    }

    static func saveAll(_ items: [CertificateItem]) {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: listKey)
        }
    }

    static func setDefaultId(_ type: CertType, id: UUID?) {
        UserDefaults.standard.set(id?.uuidString, forKey: key(for: type))
    }

    static func defaultId(for type: CertType) -> UUID? {
        UserDefaults.standard.string(forKey: key(for: type)).flatMap { UUID(uuidString: $0) }
    }

    /// Application Support folder for user-imported PEM copies.
    static var importedCertificatesDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("CBAPCertificates", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Copies a user-picked PEM into the app sandbox so it survives kill/relaunch.
    static func storeImportedPEM(from sourceURL: URL, id: UUID) -> (relativePath: String, size: Int64?)? {
        let ok = sourceURL.startAccessingSecurityScopedResource()
        defer { if ok { sourceURL.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: sourceURL) else { return nil }
        let fileName = "\(id.uuidString).pem"
        let dest = importedCertificatesDirectory.appendingPathComponent(fileName)
        do {
            try data.write(to: dest, options: .atomic)
            let size = (try? dest.resourceValues(forKeys: [.fileSizeKey]))?.fileSize.map(Int64.init)
            return ("CBAPCertificates/\(fileName)", size)
        } catch {
            return nil
        }
    }

    static func removeImportedFile(relativePath: String?) {
        guard let relativePath, !relativePath.isEmpty else { return }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let url = base.appendingPathComponent(relativePath)
        try? FileManager.default.removeItem(at: url)
    }

    private static func key(for type: CertType) -> String {
        switch type {
        case .root:       return defaultRootKey
        case .factory:    return defaultFactoryKey
        case .batch:      return defaultBatchKey
        case .device:     return defaultDeviceKey
        case .privateKey: return defaultKeyKey
        }
    }
}
