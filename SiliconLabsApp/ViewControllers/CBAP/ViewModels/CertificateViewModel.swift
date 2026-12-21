import Foundation
import SwiftUI

/// Certificate tab: list, add, delete, set defaults. Syncs with CertificateStore.
class CertificateViewModel: ObservableObject {
    /// Posted with a `CertificateItem` when a default certificate/key is set.
    static let certificateDefaultSetNotification = Notification.Name("cbapCertificateDefaultSet")

    @Published var items: [CertificateItem] = []
    @Published var defaultRoot: CertificateItem?
    @Published var defaultFactory: CertificateItem?
    @Published var defaultBatch: CertificateItem?
    @Published var defaultDevice: CertificateItem?
    @Published var defaultDevicePrivateKey: CertificateItem?

    private let store = CertificateStore.shared

    init() {
        reloadFromLocal()
    }

    /// Reloads the persisted list (imports, deletes, and defaults) without re-adding deleted bundled files.
    func reloadFromLocal() {
        items = CertificatePersistence.loadAll(restoreBundled: false)
        defaultRoot = items.first { $0.type == .root && $0.isDefault }
        defaultFactory = items.first { $0.type == .factory && $0.isDefault }
        defaultBatch = items.first { $0.type == .batch && $0.isDefault }
        defaultDevice = items.first { $0.type == .device && $0.isDefault }
        defaultDevicePrivateKey = items.first { $0.type == .privateKey && $0.isDefault }
        syncStore()
    }

    func add(_ item: CertificateItem) {
        guard !items.contains(where: { $0.id == item.id }) else { return }
        items.append(item)
        persist()
    }

    func remove(_ item: CertificateItem) {
        // Bundled assets (01…05) are not removable.
        guard !item.isBundled else { return }
        items.removeAll { $0.id == item.id }
        CertificatePersistence.removeImportedFile(relativePath: item.storedRelativePath)
        if defaultRoot?.id == item.id {
            defaultRoot = nil
            store.clearDefault(for: .root)
            CertificatePersistence.setDefaultId(.root, id: nil)
        }
        if defaultFactory?.id == item.id {
            defaultFactory = nil
            store.clearDefault(for: .factory)
            CertificatePersistence.setDefaultId(.factory, id: nil)
        }
        if defaultBatch?.id == item.id {
            defaultBatch = nil
            store.clearDefault(for: .batch)
            CertificatePersistence.setDefaultId(.batch, id: nil)
        }
        if defaultDevice?.id == item.id {
            defaultDevice = nil
            store.clearDefault(for: .device)
            CertificatePersistence.setDefaultId(.device, id: nil)
        }
        if defaultDevicePrivateKey?.id == item.id {
            defaultDevicePrivateKey = nil
            store.clearDefault(for: .privateKey)
            CertificatePersistence.setDefaultId(.privateKey, id: nil)
        }
        refreshDefaultFlags()
        persist()
        store.hydrateFromPersistence(restoreBundled: false)
    }

    func setDefault(_ item: CertificateItem) {
        switch item.type {
        case .root:       defaultRoot = item
        case .factory:    defaultFactory = item
        case .batch:      defaultBatch = item
        case .device:     defaultDevice = item
        case .privateKey: defaultDevicePrivateKey = item
        }
        CertificatePersistence.setDefaultId(item.type, id: item.id)
        store.setDefault(item)
        refreshDefaultFlags()
        persist()
        // Ready flag stays false until leave/demo appear re-validates the full chain.
        store.markDemoNotReady()
        NotificationCenter.default.post(name: Self.certificateDefaultSetNotification, object: item)
    }

    private func refreshDefaultFlags() {
        let rootId = defaultRoot?.id
        let factoryId = defaultFactory?.id
        let batchId = defaultBatch?.id
        let deviceId = defaultDevice?.id
        let keyId = defaultDevicePrivateKey?.id
        items = items.map { item in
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

    private func syncStore() {
        // Clear then apply so removed defaults are reflected in the singleton.
        for type in CertType.allCases {
            if items.first(where: { $0.type == type && $0.isDefault }) == nil {
                store.clearDefault(for: type)
            }
        }
        if let r = defaultRoot { store.setDefault(r) }
        if let f = defaultFactory { store.setDefault(f) }
        if let b = defaultBatch { store.setDefault(b) }
        if let d = defaultDevice { store.setDefault(d) }
        if let k = defaultDevicePrivateKey { store.setDefault(k) }
    }

    private func persist() {
        CertificatePersistence.saveAll(items)
    }
}
