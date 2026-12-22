import Foundation
import Combine

/// Singleton holding default certificates for standard CBAP (Full role).
class CertificateStore: ObservableObject {
    static let shared = CertificateStore()

    /// After a failed leave validation / wrong default, Scan stays blocked across Cancel,
    /// kill/relaunch, and any flaky re-check until Certificate leave succeeds again.
    private static let blockedUntilValidLeaveKey = "cbap_blocked_until_valid_leave"

    @Published var defaultRoot: CertificateItem?
    @Published var defaultFactory: CertificateItem?
    @Published var defaultBatch: CertificateItem?
    @Published var defaultDevice: CertificateItem?
    @Published var defaultDevicePrivateKey: CertificateItem?
    /// Published so Home always refreshes after Cancel / kill / wrong default selection.
    @Published private(set) var isReadyForDemo: Bool = false

    enum LeaveValidationResult {
        case ok
        case failed(message: String)
    }

    private static var blockedUntilValidLeave: Bool {
        get { UserDefaults.standard.bool(forKey: blockedUntilValidLeaveKey) }
        set { UserDefaults.standard.set(newValue, forKey: blockedUntilValidLeaveKey) }
    }

    private init() {
        // First launch seeds bundled 01…05; later launches restore the saved list as-is.
        hydrateFromPersistence(restoreBundled: false)
        refreshDemoReadiness(forceCrypto: true)
    }

    /// - Parameter restoreBundled: Only used to force re-seed missing bundled files (normally false).
    func hydrateFromPersistence(restoreBundled: Bool = false) {
        let items = CertificatePersistence.loadAll(restoreBundled: restoreBundled)
        defaultRoot = items.first { $0.type == .root && $0.isDefault }
        defaultFactory = items.first { $0.type == .factory && $0.isDefault }
        defaultBatch = items.first { $0.type == .batch && $0.isDefault }
        defaultDevice = items.first { $0.type == .device && $0.isDefault }
        defaultDevicePrivateKey = items.first { $0.type == .privateKey && $0.isDefault }
    }

    /// Full role needs all 5 types present and set as default.
    var hasAllDefaults: Bool {
        let items = CertificatePersistence.loadAll(restoreBundled: false)
        return CertType.allCases.allSatisfy { type in
            items.contains { $0.type == type && $0.isDefault }
        }
    }

    var missingDefaultsDescription: String {
        var missing: [String] = []
        if defaultRoot == nil { missing.append("ROOT") }
        if defaultFactory == nil { missing.append("FACTORY") }
        if defaultBatch == nil { missing.append("BATCH") }
        if defaultDevice == nil { missing.append("DEVICE") }
        if defaultDevicePrivateKey == nil { missing.append("private key") }
        return missing.joined(separator: ", ")
    }

    /// Re-reads defaults and force-runs chain crypto. Call on CBAP Demo appear / after cert edits.
    /// Never clears a prior leave-validation failure — only `validateForLeavingHome` success does.
    @discardableResult
    func refreshDemoReadiness(forceCrypto: Bool = true) -> Bool {
        hydrateFromPersistence(restoreBundled: false)
        guard hasAllDefaults else {
            applyNotReady(blockUntilValidLeave: false)
            return false
        }
        guard let keyItem = defaultDevicePrivateKey,
              CBAPSession.loadDeviceKey(from: keyItem) != nil else {
            applyNotReady(blockUntilValidLeave: true)
            return false
        }
        if forceCrypto {
            CBAPCertificateManager.invalidateAcceptedLocalChain()
        }
        let checker = CBAPCertificateManager()
        let ok = checker.loadLocalMaterials(from: self, forceValidate: forceCrypto)
        if !ok {
            // Persist the block so Cancel → Demo tab → reopen cannot flake into Scan.
            applyNotReady(blockUntilValidLeave: true)
            return false
        }
        // Crypto looked OK, but a previous failed leave / wrong default still blocks Scan
        // until the user leaves Certificate with a successful validation.
        if Self.blockedUntilValidLeave {
            isReadyForDemo = false
            CBAPCertificateManager.invalidateAcceptedLocalChain()
            return false
        }
        isReadyForDemo = true
        return true
    }

    /// Marks demo blocked immediately (e.g. Cancel after failed leave validation).
    func markDemoNotReady() {
        applyNotReady(blockUntilValidLeave: true)
    }

    /// Validates defaults when leaving Certificate → Home.
    /// Success is the only path that clears the persisted Scan block.
    func validateForLeavingHome() -> LeaveValidationResult {
        hydrateFromPersistence(restoreBundled: false)
        guard hasAllDefaults else {
            markDemoNotReady()
            return .failed(message: "Please confirm all certificates before continuing and set all the certificates to default.")
        }
        guard let keyItem = defaultDevicePrivateKey,
              CBAPSession.loadDeviceKey(from: keyItem) != nil else {
            markDemoNotReady()
            return .failed(message: "Default device private key is invalid")
        }
        CBAPCertificateManager.invalidateAcceptedLocalChain()
        let checker = CBAPCertificateManager()
        if checker.loadLocalMaterials(from: self, forceValidate: true) {
            Self.blockedUntilValidLeave = false
            isReadyForDemo = true
            return .ok
        }
        markDemoNotReady()
        return .failed(message: checker.localChainError ?? "Certificate validation failed")
    }

    func setDefault(_ item: CertificateItem) {
        switch item.type {
        case .root:       defaultRoot = item
        case .factory:    defaultFactory = item
        case .batch:      defaultBatch = item
        case .device:     defaultDevice = item
        case .privateKey: defaultDevicePrivateKey = item
        }
        if item.type != .privateKey {
            CBAPCertificateManager.invalidateAcceptedLocalChain()
        }
        // Do not mark ready here — leave validation is the only path back to Scan.
        isReadyForDemo = false
    }

    func clearDefault(for type: CertType) {
        switch type {
        case .root:       defaultRoot = nil
        case .factory:    defaultFactory = nil
        case .batch:      defaultBatch = nil
        case .device:     defaultDevice = nil
        case .privateKey: defaultDevicePrivateKey = nil
        }
        markDemoNotReady()
    }

    private func applyNotReady(blockUntilValidLeave: Bool) {
        isReadyForDemo = false
        if blockUntilValidLeave {
            Self.blockedUntilValidLeave = true
        }
        CBAPCertificateManager.invalidateAcceptedLocalChain()
    }
}
