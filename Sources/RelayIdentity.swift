import CryptoKit
import Foundation
import LocalAuthentication
import Network
import Security

/// TLS proves possession of the key. The relay must check peerID against
/// its pins or an explicit join before exchanging any clipboard commands.
final class RelayIdentity {
    let id: String
    private let identity: sec_identity_t
    private enum Failure: Error { case unavailable }

    init(directory: URL) throws {
        #if os(iOS)
        let key = try RelayStore.signingKey()
        #else
        let key = try Self.signingKey(in: directory)
        #endif
        let attributes = [kSecAttrKeyClass: kSecAttrKeyClassPrivate,
                          kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom] as CFDictionary
        let der = try Self.certificate(key)
        guard let secret = SecKeyCreateWithData(key.x963Representation as CFData, attributes, nil),
              let cert = SecCertificateCreateWithData(nil, der as CFData),
              let pair = SecIdentityCreate(nil, cert, secret),
              let identity = sec_identity_create(pair) else { throw Failure.unavailable }
        self.identity = identity
        id = Self.fingerprint(key.publicKey)
    }

    #if os(macOS)
    private static let imageProtocol = "typeduo-image/1"

    static func negotiatedImages(_ connection: NWConnection) -> Bool {
        guard #available(macOS 15.5, *),
              let tls = connection.metadata(definition: NWProtocolTLS.definition) as? NWProtocolTLS.Metadata,
              let name = sec_protocol_metadata_copy_negotiated_protocol(tls.securityProtocolMetadata)
        else { return false }
        defer { free(UnsafeMutableRawPointer(mutating: name)) }
        return String(cString: name) == imageProtocol
    }
    #endif

    #if TYPEDUO_RELAY_TEST
    var simulatePhone = false
    #else
    private let simulatePhone = false
    #endif

    func tls() -> NWProtocolTLS.Options {
        let tls = NWProtocolTLS.Options()
        let options = tls.securityProtocolOptions
        #if os(macOS) && (TYPEDUO_RELAY_IMAGES || TYPEDUO_RELAY_TEST)
        // Negotiate without adding fields to the strictly parsed v1 handshake.
        if #available(macOS 15.5, *), !simulatePhone {
            sec_protocol_options_add_tls_application_protocol(options, Self.imageProtocol)
        }
        #endif
        sec_protocol_options_set_min_tls_protocol_version(options, .TLSv13)
        sec_protocol_options_set_max_tls_protocol_version(options, .TLSv13)
        sec_protocol_options_set_tls_tickets_enabled(options, false)
        sec_protocol_options_set_tls_resumption_enabled(options, false)
        sec_protocol_options_set_tls_ocsp_enabled(options, false)
        sec_protocol_options_set_local_identity(options, identity)
        sec_protocol_options_set_peer_authentication_required(options, true)
        sec_protocol_options_set_verify_block(options, { metadata, trust, complete in
            // Only inspect the peer-supplied leaf. Never build a public PKI chain.
            let reference = sec_trust_copy_ref(trust).takeRetainedValue()
            complete(SecTrustSetNetworkFetchAllowed(reference, false) == errSecSuccess &&
                     RelayIdentity.peerKey(metadata) != nil)
        }, .global(qos: .userInitiated))
        return tls
    }

    static func peerID(_ connection: NWConnection) -> String? {
        guard case .ready = connection.state,
              let tls = connection.metadata(definition: NWProtocolTLS.definition) as? NWProtocolTLS.Metadata
        else { return nil }
        let metadata = tls.securityProtocolMetadata
        guard sec_protocol_metadata_get_negotiated_tls_protocol_version(metadata) == .TLSv13,
              !sec_protocol_metadata_get_early_data_accepted(metadata),
              let key = peerKey(metadata) else { return nil }
        return fingerprint(key)
    }

    private static func peerKey(_ metadata: sec_protocol_metadata_t) -> P256.Signing.PublicKey? {
        var certificates = [SecCertificate]()
        guard sec_protocol_metadata_access_peer_certificate_chain(metadata, {
            certificates.append(sec_certificate_copy_ref($0).takeRetainedValue())
        }), certificates.count == 1, let key = SecCertificateCopyKey(certificates[0]),
            let point = SecKeyCopyExternalRepresentation(key, nil) as Data? else { return nil }
        return try? P256.Signing.PublicKey(x963Representation: point)
    }

    private static func fingerprint(_ key: P256.Signing.PublicKey) -> String {
        SHA256.hash(data: key.derRepresentation).map { String(format: "%02x", $0) }.joined()
    }

    #if os(macOS)
    // CryptoKit HPKE (RFC 9180) protects the TLS key at rest. The Secure
    // Enclave's encrypted key representation can only be reopened on this Mac.
    private struct Envelope: Codable {
        let enclave, encapsulatedKey, ciphertext: Data
    }

    private static func signingKey(in directory: URL) throws -> P256.Signing.PrivateKey {
        typealias WrappingKey = SecureEnclave.P256.KeyAgreement.PrivateKey
        let context = LAContext()
        context.interactionNotAllowed = true
        let suite = HPKE.Ciphersuite.P256_SHA256_AES_GCM_256
        let info = Data("TypeDuo Relay Identity v1".utf8)
        let files = FileManager.default
        var file = directory.appendingPathComponent("identity.hpke")
        if files.fileExists(atPath: file.path) {
            let stored = try PropertyListDecoder().decode(Envelope.self, from: Data(contentsOf: file))
            let key = try WrappingKey(dataRepresentation: stored.enclave, authenticationContext: context)
            var recipient = try HPKE.Recipient(privateKey: key, ciphersuite: suite, info: info,
                                               encapsulatedKey: stored.encapsulatedKey)
            return try P256.Signing.PrivateKey(rawRepresentation: recipient.open(stored.ciphertext))
        }
        guard let access = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, [], nil)
        else { throw Failure.unavailable }
        let key = try WrappingKey(accessControl: access, authenticationContext: context)
        let secret = P256.Signing.PrivateKey()
        var sender = try HPKE.Sender(recipientKey: key.publicKey, ciphersuite: suite, info: info)
        let stored = try Envelope(enclave: key.dataRepresentation, encapsulatedKey: sender.encapsulatedKey,
                                  ciphertext: sender.seal(secret.rawRepresentation))
        try files.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try PropertyListEncoder().encode(stored).write(to: file, options: .withoutOverwriting)
        try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try file.setResourceValues(values)
        return secret
    }
    #endif

    // Minimal X.509 certificate for TLS. Pin the SPKI, not the renewed signature.
    private static func certificate(_ key: P256.Signing.PrivateKey) throws -> Data {
        func der(_ tag: UInt8, _ data: Data) -> Data {
            let n = data.count
            let length: [UInt8] = n < 128 ? [UInt8(n)] : n < 256 ? [0x81, UInt8(n)] :
                [0x82, UInt8(n >> 8), UInt8(n & 255)]
            return Data([tag] + length) + data
        }
        let spki = key.publicKey.derRepresentation
        let serial = der(2, Data([1]) + SHA256.hash(data: spki).prefix(16))
        let ecdsaSHA256 = der(0x30, Data([6, 8, 0x2a, 0x86, 0x48, 0xce, 0x3d, 4, 3, 2]))
        let cn = Data([6, 3, 0x55, 4, 3]) + der(0x0c, Data("TypeDuo".utf8))
        let name = der(0x30, der(0x31, der(0x30, cn)))
        let dates = der(0x30, der(0x17, Data("000101000000Z".utf8)) + der(0x18, Data("99991231235959Z".utf8)))
        let tbs = der(0x30, serial + ecdsaSHA256 + name + dates + name + spki)
        let signature = try key.signature(for: tbs).derRepresentation
        return der(0x30, tbs + ecdsaSHA256 + der(3, Data([0]) + signature))
    }
}
