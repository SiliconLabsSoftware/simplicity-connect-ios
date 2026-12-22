import Foundation
import CryptoKit
import CommonCrypto
import Security

/// Ephemeral P-256 session and AES-CCM pairing parameters for the EFR CBAP component.
/// Layout matches `sl_bt_cbap_crypto.c`: 65-byte uncompressed key, 64-byte raw ECDSA,
/// HKDF-SHA256 salt `CBAP+HKDFv1`, AES-128-CCM with a 12-byte nonce and a 16-byte tag.
enum CBAPSession {
    static let publicKeyLen = 65
    static let signatureLen = 64
    static let sessionDataLen = publicKeyLen + signatureLen // 129
    static let passkeyLen = 4
    static let ioCapabilityLen = 1
    static let pairingPlainLen = passkeyLen + ioCapabilityLen // 5
    static let ccmTagLen = 16
    static let pairingCipherLen = pairingPlainLen + ccmTagLen // 21
    static let hkdfSalt = Data("CBAP+HKDFv1".utf8)
    static let hkdfKeyInfo = Data("CBAP_PLUS_KEYS".utf8)
    static let hkdfNonceInfo = Data("CBAP_PLUS_IV".utf8)

    /// SMP IO capability the phone must send. The EFR central switches to DisplayOnly only for this value.
    static let phoneIOCapability: UInt8 = 0x04
    /// SMP IO capability an EFR peripheral sends.
    static let displayOnlyIOCapability: UInt8 = 0x00

    struct Keys {
        let aesKey: Data
        let nonce: Data
    }

    struct RemoteSession {
        let publicKey: P256.KeyAgreement.PublicKey
        let signingKey: P256.Signing.PublicKey
    }

    // MARK: - Device key

    static func loadDeviceKey(from item: CertificateItem) -> P256.Signing.PrivateKey? {
        guard let data = item.readData(),
              let pem = String(data: data, encoding: .utf8) else { return nil }
        return try? loadPrivateKeyFromPEM(pem)
    }

    static func loadPrivateKeyFromPEM(_ pemString: String) throws -> P256.Signing.PrivateKey {
        let cleaned = pemString
            .replacingOccurrences(of: "-----BEGIN EC PRIVATE KEY-----", with: "")
            .replacingOccurrences(of: "-----END EC PRIVATE KEY-----", with: "")
            .replacingOccurrences(of: "-----BEGIN PRIVATE KEY-----", with: "")
            .replacingOccurrences(of: "-----END PRIVATE KEY-----", with: "")
            .components(separatedBy: .whitespacesAndNewlines).joined()
        guard let derData = Data(base64Encoded: cleaned) else {
            throw CBAPCryptoError.invalidPEM
        }
        return try P256.Signing.PrivateKey(derRepresentation: derData)
    }

    // MARK: - Session data

    /// Fresh ECDH key, signed by the device certificate key. Returns 129 bytes.
    static func makeLocalSessionData(deviceKey: P256.Signing.PrivateKey) throws -> (data: Data, agreement: P256.KeyAgreement.PrivateKey) {
        let agreement = P256.KeyAgreement.PrivateKey()
        let publicPoint = agreement.publicKey.x963Representation
        guard publicPoint.count == publicKeyLen else { throw CBAPCryptoError.badLength }
        let signature = try deviceKey.signature(for: publicPoint)
        var data = publicPoint
        data.append(signature.rawRepresentation)
        guard data.count == sessionDataLen else { throw CBAPCryptoError.badLength }
        return (data, agreement)
    }

    static func parseRemoteSession(_ data: Data, deviceCertificateKey: SecKey) -> RemoteSession? {
        guard data.count == sessionDataLen else { return nil }
        let point = data.prefix(publicKeyLen)
        let rawSig = data.suffix(signatureLen)
        guard let x963 = secKeyUncompressed(deviceCertificateKey),
              let agreementPub = try? P256.KeyAgreement.PublicKey(x963Representation: point),
              let signingPub = try? P256.Signing.PublicKey(x963Representation: x963),
              let ecdsa = try? P256.Signing.ECDSASignature(rawRepresentation: rawSig),
              signingPub.isValidSignature(ecdsa, for: point) else {
            return nil
        }
        return RemoteSession(publicKey: agreementPub, signingKey: signingPub)
    }

    static func deriveKeys(local: P256.KeyAgreement.PrivateKey, remote: P256.KeyAgreement.PublicKey) throws -> Keys {
        let shared = try local.sharedSecretFromKeyAgreement(with: remote)
        let aes = shared.hkdfDerivedSymmetricKey(
            using: SHA256.self,
            salt: hkdfSalt,
            sharedInfo: hkdfKeyInfo,
            outputByteCount: 16
        )
        let nonce = shared.hkdfDerivedSymmetricKey(
            using: SHA256.self,
            salt: hkdfSalt,
            sharedInfo: hkdfNonceInfo,
            outputByteCount: 12
        )
        return Keys(aesKey: aes.rawBytes, nonce: nonce.rawBytes)
    }

    // MARK: - Pairing parameters

    static func randomPasskey() -> UInt32 {
        UInt32.random(in: 0..<1_000_000)
    }

    static func encryptPairingParameters(passkey: UInt32, ioCapability: UInt8, keys: Keys) -> Data? {
        guard passkey < 1_000_000 else { return nil }
        var plain = Data()
        var be = passkey.bigEndian
        plain.append(Data(bytes: &be, count: 4))
        plain.append(ioCapability)
        guard plain.count == pairingPlainLen else { return nil }
        return CBAPAESCCM.encrypt(key: keys.aesKey, nonce: keys.nonce, plaintext: plain)
    }

    static func decryptPairingParameters(_ cipher: Data, keys: Keys) -> (passkey: UInt32, ioCapability: UInt8)? {
        guard cipher.count == pairingCipherLen,
              let plain = CBAPAESCCM.decrypt(key: keys.aesKey, nonce: keys.nonce, ciphertext: cipher),
              plain.count == pairingPlainLen else {
            return nil
        }
        let bytes = [UInt8](plain)
        let passkey = (UInt32(bytes[0]) << 24) | (UInt32(bytes[1]) << 16)
            | (UInt32(bytes[2]) << 8) | UInt32(bytes[3])
        let io = bytes[4]
        guard passkey < 1_000_000 else { return nil }
        return (passkey, io)
    }

    /// Checks the handoff vectors. A false result means AES-CCM or HKDF drifted from the EFR.
    static func testVectorsMatch() -> Bool {
        let dA = try? P256.KeyAgreement.PrivateKey(rawRepresentation: Data(repeating: 0x11, count: 32))
        let dB = try? P256.KeyAgreement.PrivateKey(rawRepresentation: Data(repeating: 0x22, count: 32))
        guard let dA, let dB, let keys = try? deriveKeys(local: dA, remote: dB.publicKey) else { return false }
        let expectKey = Data(hex: "1acd2d61f529ec3054556bb2bfef183a")
        let expectNonce = Data(hex: "458f9c27cb24999be3a95c2c")
        guard keys.aesKey == expectKey, keys.nonce == expectNonce else { return false }
        let ct1 = CBAPAESCCM.encrypt(key: keys.aesKey, nonce: keys.nonce, plaintext: Data(hex: "0001e24004"))
        let ct2 = CBAPAESCCM.encrypt(key: keys.aesKey, nonce: keys.nonce, plaintext: Data(hex: "000f120600"))
        return ct1 == Data(hex: "4fe12ac817f5b0fd3abf11d54179b5643d262335e5")
            && ct2 == Data(hex: "4fefda8e13d0f6c104a4676da7b8038c79e4c75aba")
    }

    private static func secKeyUncompressed(_ key: SecKey) -> Data? {
        var error: Unmanaged<CFError>?
        return SecKeyCopyExternalRepresentation(key, &error) as Data?
    }
}

enum CBAPCryptoError: Error {
    case invalidPEM
    case badLength
    case ccmFailed
}

/// AES-128-CCM, 12-byte nonce, 16-byte tag, no associated data.
/// NIST SP 800-38C with L = 3. Checked against the EFR handoff vectors.
enum CBAPAESCCM {
    static func encrypt(key: Data, nonce: Data, plaintext: Data) -> Data? {
        guard key.count == 16, nonce.count == 12 else { return nil }
        guard let tag = cbcMac(key: key, nonce: nonce, plaintext: plaintext) else { return nil }
        guard let s0 = ctrBlock(key: key, nonce: nonce, counter: 0) else { return nil }
        guard let body = ctrXor(key: key, nonce: nonce, data: plaintext) else { return nil }
        var out = body
        out.append(xor(tag, s0.prefix(16)))
        return out
    }

    static func decrypt(key: Data, nonce: Data, ciphertext: Data) -> Data? {
        guard ciphertext.count >= 16 else { return nil }
        let bodyLen = ciphertext.count - 16
        let body = ciphertext.prefix(bodyLen)
        let tagEnc = ciphertext.suffix(16)
        guard let s0 = ctrBlock(key: key, nonce: nonce, counter: 0),
              let plain = ctrXor(key: key, nonce: nonce, data: body),
              let expect = cbcMac(key: key, nonce: nonce, plaintext: plain) else {
            return nil
        }
        let tag = xor(Data(tagEnc), s0.prefix(16))
        guard tag == expect else { return nil }
        return plain
    }

    private static func cbcMac(key: Data, nonce: Data, plaintext: Data) -> Data? {
        let L = 3
        let flags = UInt8(((16 - 2) / 2) << 3) | UInt8(L - 1)
        var b0 = Data([flags])
        b0.append(nonce)
        b0.append(contentsOf: lengthBytes(plaintext.count, L))
        guard var x = aesEncryptBlock(key: key, block: b0) else { return nil }
        let pad = (16 - (plaintext.count % 16)) % 16
        let padded = plaintext + Data(repeating: 0, count: pad)
        var offset = 0
        while offset < padded.count {
            let block = xor(x, padded[offset..<(offset + 16)])
            guard let next = aesEncryptBlock(key: key, block: block) else { return nil }
            x = next
            offset += 16
        }
        return x
    }

    private static func ctrXor(key: Data, nonce: Data, data: Data) -> Data? {
        var out = Data()
        var counter = 1
        var offset = 0
        while offset < data.count {
            let n = min(16, data.count - offset)
            guard let s = ctrBlock(key: key, nonce: nonce, counter: counter) else { return nil }
            out.append(xor(data[offset..<(offset + n)], s.prefix(n)))
            counter += 1
            offset += n
        }
        return out
    }

    private static func ctrBlock(key: Data, nonce: Data, counter: Int) -> Data? {
        let L = 3
        var block = Data([UInt8(L - 1)])
        block.append(nonce)
        block.append(contentsOf: lengthBytes(counter, L))
        return aesEncryptBlock(key: key, block: block)
    }

    private static func lengthBytes(_ value: Int, _ length: Int) -> [UInt8] {
        var v = value
        var bytes = [UInt8](repeating: 0, count: length)
        for i in stride(from: length - 1, through: 0, by: -1) {
            bytes[i] = UInt8(v & 0xff)
            v >>= 8
        }
        return bytes
    }

    private static func xor(_ a: Data, _ b: Data) -> Data {
        let left = [UInt8](a)
        let right = [UInt8](b)
        let n = min(left.count, right.count)
        return Data((0..<n).map { left[$0] ^ right[$0] })
    }

    private static func aesEncryptBlock(key: Data, block: Data) -> Data? {
        guard key.count == kCCKeySizeAES128, block.count == kCCBlockSizeAES128 else { return nil }
        let keyBytes = [UInt8](key)
        let input = [UInt8](block)
        var output = [UInt8](repeating: 0, count: kCCBlockSizeAES128)
        var outLen = 0
        let status = CCCrypt(
            CCOperation(kCCEncrypt),
            CCAlgorithm(kCCAlgorithmAES),
            CCOptions(kCCOptionECBMode),
            keyBytes, keyBytes.count,
            nil,
            input, input.count,
            &output, output.count,
            &outLen
        )
        guard status == kCCSuccess, outLen == kCCBlockSizeAES128 else { return nil }
        return Data(output)
    }
}

private extension SymmetricKey {
    var rawBytes: Data {
        withUnsafeBytes { Data($0) }
    }
}

private extension Data {
    init(hex: String) {
        var data = Data()
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            if let byte = UInt8(hex[index..<next], radix: 16) {
                data.append(byte)
            }
            index = next
        }
        self = data
    }
}
