import Foundation
import Security

/// Certificate framing and chain verification for standard CBAP (Full role).
///
/// The local chain is checked once, the same way the firmware checks it at
/// initialization: root is self-signed, root signs factory, factory signs batch,
/// batch signs device. It is checked again only when one of those certificates changes.
/// A connection does not use the root. The remote batch certificate must be signed
/// by the local factory certificate, and the remote device certificate by that batch.
class CBAPCertificateManager {
    static let fragmentHeaderLen = 1
    /// Conservative default payload; callers may override from ATT MTU.
    static let defaultPayloadLen = 100

    private(set) var rootDer: Data?
    private(set) var factoryDer: Data?
    private(set) var localBatchDer: Data?
    private(set) var localDeviceDer: Data?
    /// Certificates that already passed the one-time local chain check.
    /// Shared so the check done when the demo opens is not repeated by a later connection.
    private static var acceptedLocalChain: (root: Data, factory: Data, batch: Data, device: Data)?
    /// Why the latest local chain check failed. Nil when the chain is accepted.
    private(set) var localChainError: String?
    /// True only when this call performed the chain check, not when it reused a previous one.
    private(set) var didValidateLocalChain = false

    /// Call when the user changes default Root/Factory/Batch/Device so the next load re-checks.
    static func invalidateAcceptedLocalChain() {
        acceptedLocalChain = nil
    }

    private(set) var remoteBatchDer: Data?
    private(set) var remoteDeviceDer: Data?
    private(set) var remoteDevicePubKey: SecKey?

    private var receiveBuffer = Data()
    private var outboundCert: Data?
    private var outboundOffset = 0
    private var outboundComplete = false

    // MARK: - Load local materials

    /// - Parameter forceValidate: When true, ignore `acceptedLocalChain` and always re-check signatures.
    func loadLocalMaterials(from store: CertificateStore = .shared, forceValidate: Bool = false) -> Bool {
        localChainError = nil
        didValidateLocalChain = false
        guard let rootItem = store.defaultRoot,
              let factoryItem = store.defaultFactory,
              let batchItem = store.defaultBatch,
              let deviceItem = store.defaultDevice else {
            Self.acceptedLocalChain = nil
            clearLocalChain()
            localChainError = "Set default ROOT, FACTORY, BATCH, and DEVICE"
            return false
        }
        guard let root = Self.loadCertDer(from: rootItem) else {
            Self.acceptedLocalChain = nil
            clearLocalChain()
            localChainError = "Default root certificate is invalid"
            return false
        }
        guard let factory = Self.loadCertDer(from: factoryItem) else {
            Self.acceptedLocalChain = nil
            clearLocalChain()
            localChainError = "Default factory certificate is invalid"
            return false
        }
        guard let batch = Self.loadCertDer(from: batchItem) else {
            Self.acceptedLocalChain = nil
            clearLocalChain()
            localChainError = "Default batch certificate is invalid"
            return false
        }
        guard let device = Self.loadCertDer(from: deviceItem) else {
            Self.acceptedLocalChain = nil
            clearLocalChain()
            localChainError = "Default device certificate is invalid"
            return false
        }

        if !forceValidate,
           let accepted = Self.acceptedLocalChain,
           accepted.root == root,
           accepted.factory == factory,
           accepted.batch == batch,
           accepted.device == device {
            rootDer = root
            factoryDer = factory
            localBatchDer = batch
            localDeviceDer = device
            return true
        }

        didValidateLocalChain = true
        if let reason = Self.localChainFailure(root: root, factory: factory, batch: batch, device: device) {
            Self.acceptedLocalChain = nil
            clearLocalChain()
            localChainError = reason
            NSLog("[CBAP] Local chain check FAILED: %@", reason)
            return false
        }

        rootDer = root
        factoryDer = factory
        localBatchDer = batch
        localDeviceDer = device
        Self.acceptedLocalChain = (root, factory, batch, device)
        NSLog("[CBAP] Local chain checked once: root, factory, batch, device")
        return true
    }

    private func clearLocalChain() {
        rootDer = nil
        factoryDer = nil
        localBatchDer = nil
        localDeviceDer = nil
    }

    // MARK: - Inbound framed cert

    func beginReception() {
        receiveBuffer = Data()
    }

    /// Append a framed chunk. First byte: 1 = more, 0 = last. Returns completed DER on last.
    func handleRemoteCertChunk(_ value: Data) -> (complete: Data?, error: String?) {
        guard value.count >= 1 else { return (nil, "empty chunk") }
        let flag = value[0]
        guard flag == 0 || flag == 1 else { return (nil, "bad continuation flag \(flag)") }
        receiveBuffer.append(value.dropFirst())
        if flag == 0 {
            let cert = receiveBuffer
            receiveBuffer = Data()
            return (cert, nil)
        }
        return (nil, nil)
    }

    func storeRemoteBatch(_ der: Data) { remoteBatchDer = der }
    func storeRemoteDevice(_ der: Data) { remoteDeviceDer = der }

    // MARK: - Outbound framed cert

    func beginSending(_ der: Data) {
        outboundCert = der
        outboundOffset = 0
        outboundComplete = false
    }

    func nextOutboundChunk(payloadLen: Int = defaultPayloadLen) -> Data? {
        guard let src = outboundCert, !outboundComplete else { return nil }
        let remaining = src.count - outboundOffset
        let take = min(remaining, max(1, payloadLen))
        let isLast = (outboundOffset + take) >= src.count
        var chunk = Data(capacity: take + 1)
        chunk.append(isLast ? 0 : 1)
        chunk.append(src[outboundOffset..<(outboundOffset + take)])
        outboundOffset += take
        if isLast { outboundComplete = true }
        return chunk
    }

    var isOutboundComplete: Bool { outboundComplete }

    // MARK: - Chain verify

    /// Remote batch ← local factory, then remote device ← remote batch. Root is not used.
    func verifyRemoteChain() -> Bool {
        guard let factory = factoryDer,
              let batch = remoteBatchDer, let device = remoteDeviceDer else {
            NSLog("[CBAP] Missing chain material for verify")
            return false
        }
        guard Self.issued(batch, by: factory) else {
            NSLog("[CBAP] Remote batch certificate was not issued by the local factory certificate")
            return false
        }
        guard Self.issued(device, by: batch) else {
            NSLog("[CBAP] Remote device certificate was not issued by the remote batch certificate")
            return false
        }
        guard let deviceCert = SecCertificateCreateWithData(nil, device as CFData),
              let key = SecCertificateCopyKey(deviceCert) else {
            NSLog("[CBAP] Failed to read the remote device public key")
            return false
        }
        remoteDevicePubKey = key
        NSLog("[CBAP] Remote chain verified against the local factory certificate")
        return true
    }

    /// Nil when root ← self, factory ← root, batch ← factory, and device ← batch all hold.
    /// Messages for the CBAP certificate leave-validation alert.
    ///
    /// Batch/device checks use the full chain with **root as the only trust anchor**.
    /// Using an intermediate alone as the anchor can falsely succeed on some iOS versions,
    /// which let a wrong batch/device default leave without the validation alert.
    static func localChainFailure(root: Data, factory: Data, batch: Data, device: Data) -> String? {
        guard let rootCert = SecCertificateCreateWithData(nil, root as CFData) else {
            return "Default root certificate is invalid"
        }
        guard let factoryCert = SecCertificateCreateWithData(nil, factory as CFData) else {
            return "Default factory certificate is invalid"
        }
        guard let batchCert = SecCertificateCreateWithData(nil, batch as CFData) else {
            return "Default batch certificate is invalid"
        }
        guard let deviceCert = SecCertificateCreateWithData(nil, device as CFData) else {
            return "Default device certificate is invalid"
        }

        if !issued(root, by: root) {
            return "Default root certificate is not self-signed"
        }
        // factory ← root (root is a real self-signed anchor)
        if !trusted(leaf: factoryCert, intermediates: [], anchor: rootCert)
            || !issuerMatches(factoryCert, issuer: rootCert) {
            return "Default factory certificate is not issued by this root certificate"
        }
        // batch ← factory ← root
        if !trusted(leaf: batchCert, intermediates: [factoryCert], anchor: rootCert)
            || !issuerMatches(batchCert, issuer: factoryCert) {
            return "Default batch certificate is not issued by this factory certificate"
        }
        // device ← batch ← factory ← root
        if !trusted(leaf: deviceCert, intermediates: [batchCert, factoryCert], anchor: rootCert)
            || !issuerMatches(deviceCert, issuer: batchCert) {
            return "Default device certificate is not issued by this batch certificate"
        }
        return nil
    }

    /// True when `issuerDER` is the certificate that signed `subjectDER`.
    /// Used for root self-check and remote-chain checks (factory as local anchor).
    static func issued(_ subjectDER: Data, by issuerDER: Data) -> Bool {
        guard let subject = SecCertificateCreateWithData(nil, subjectDER as CFData),
              let issuer = SecCertificateCreateWithData(nil, issuerDER as CFData),
              issuerMatches(subject, issuer: issuer) else {
            return false
        }
        return trusted(leaf: subject, intermediates: [], anchor: issuer)
    }

    private static func issuerMatches(_ subject: SecCertificate, issuer: SecCertificate) -> Bool {
        guard let subjectIssuer = SecCertificateCopyNormalizedIssuerSequence(subject) as Data?,
              let issuerSubject = SecCertificateCopyNormalizedSubjectSequence(issuer) as Data? else {
            return false
        }
        return subjectIssuer == issuerSubject
    }

    /// Evaluates `leaf` (+ optional intermediates) against a single trusted `anchor`.
    private static func trusted(leaf: SecCertificate, intermediates: [SecCertificate], anchor: SecCertificate) -> Bool {
        let policy = SecPolicyCreateBasicX509()
        var trust: SecTrust?
        let certs: [SecCertificate] = [leaf] + intermediates
        guard SecTrustCreateWithCertificates(certs as CFArray, policy, &trust) == errSecSuccess,
              let trust else {
            return false
        }
        SecTrustSetAnchorCertificates(trust, [anchor] as CFArray)
        SecTrustSetAnchorCertificatesOnly(trust, true)
        var error: CFError?
        return SecTrustEvaluateWithError(trust, &error)
    }

    func resetState() {
        remoteBatchDer = nil
        remoteDeviceDer = nil
        remoteDevicePubKey = nil
        receiveBuffer = Data()
        outboundCert = nil
        outboundOffset = 0
        outboundComplete = false
    }

    // MARK: - PEM / DER helpers

    static func loadCertDer(from item: CertificateItem) -> Data? {
        guard let data = item.readData() else { return nil }
        let der: Data?
        if let pem = String(data: data, encoding: .utf8), pem.contains("CERTIFICATE") {
            der = pemToDer(pem)
        } else {
            // Reject non-certificate PEMs (e.g. private keys) wrongly used as cert defaults.
            der = data
        }
        guard let der, SecCertificateCreateWithData(nil, der as CFData) != nil else { return nil }
        return der
    }

    static func pemToDer(_ pem: String) -> Data? {
        let cleaned = pem
            .replacingOccurrences(of: "-----BEGIN CERTIFICATE-----", with: "")
            .replacingOccurrences(of: "-----END CERTIFICATE-----", with: "")
            .components(separatedBy: .whitespacesAndNewlines).joined()
        return Data(base64Encoded: cleaned)
    }
}
