import Foundation

enum CertType: String, Codable, CaseIterable, Identifiable {
    case root       = "ROOT"
    case factory    = "FACTORY"
    case batch      = "BATCH"
    case device     = "DEVICE"
    case privateKey = "PRIVATE_KEY"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .root:       return "Root certificate"
        case .factory:    return "Factory certificate"
        case .batch:      return "Batch certificate"
        case .device:     return "Device certificate"
        case .privateKey: return "Device private key"
        }
    }
}

struct CertificateItem: Identifiable, Equatable, Codable {
    let id: UUID
    let type: CertType
    let name: String
    let sizeBytes: Int64?
    var isDefault: Bool
    var bookmarkData: Data?
    /// Relative path under Application Support for a copied user import (survives kill).
    var storedRelativePath: String?
    /// Set for a certificate shipped in the app bundle. Nil for a file the user picked.
    var bundledResourceName: String?

    init(id: UUID = UUID(),
         type: CertType,
         name: String,
         sizeBytes: Int64? = nil,
         isDefault: Bool = false,
         bookmarkData: Data? = nil,
         storedRelativePath: String? = nil,
         bundledResourceName: String? = nil) {
        self.id = id
        self.type = type
        self.name = name
        self.sizeBytes = sizeBytes
        self.isDefault = isDefault
        self.bookmarkData = bookmarkData
        self.storedRelativePath = storedRelativePath
        self.bundledResourceName = bundledResourceName
    }

    var isBundled: Bool { bundledResourceName != nil }

    func resolveURL() -> URL? {
        if let bundledResourceName,
           let url = Bundle.main.url(forResource: bundledResourceName, withExtension: "pem") {
            return url
        }
        if let storedRelativePath,
           let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            return base.appendingPathComponent(storedRelativePath)
        }
        guard let data = bookmarkData else { return nil }
        var stale = false
        return try? URL(resolvingBookmarkData: data, bookmarkDataIsStale: &stale)
    }

    func readData() -> Data? {
        if bundledResourceName != nil {
            guard let url = resolveURL() else { return nil }
            return try? Data(contentsOf: url)
        }
        if let storedRelativePath,
           let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            let url = base.appendingPathComponent(storedRelativePath)
            return try? Data(contentsOf: url)
        }
        guard let url = resolveURL() else { return nil }
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        return try? Data(contentsOf: url)
    }
}

/// Demo chain shipped with the app. Shown in the certificate list and used until the user picks another file.
enum BundledCertificates {
    struct Entry {
        let id: UUID
        let type: CertType
        let resourceName: String
    }

    static let all: [Entry] = [
        Entry(id: UUID(uuidString: "C8A90000-0000-4000-8000-000000000001")!, type: .root, resourceName: "01_root_certificate"),
        Entry(id: UUID(uuidString: "C8A90000-0000-4000-8000-000000000002")!, type: .factory, resourceName: "02_factory_certificate"),
        Entry(id: UUID(uuidString: "C8A90000-0000-4000-8000-000000000003")!, type: .batch, resourceName: "03_batch_certificate"),
        Entry(id: UUID(uuidString: "C8A90000-0000-4000-8000-000000000004")!, type: .device, resourceName: "04_device_certificate"),
        Entry(id: UUID(uuidString: "C8A90000-0000-4000-8000-000000000005")!, type: .privateKey, resourceName: "05_device_private_key")
    ]

    static func item(for entry: Entry, isDefault: Bool) -> CertificateItem {
        let url = Bundle.main.url(forResource: entry.resourceName, withExtension: "pem")
        let size = url.flatMap { try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize }.map(Int64.init)
        return CertificateItem(
            id: entry.id,
            type: entry.type,
            name: "\(entry.resourceName).pem",
            sizeBytes: size,
            isDefault: isDefault,
            bundledResourceName: entry.resourceName
        )
    }
}
