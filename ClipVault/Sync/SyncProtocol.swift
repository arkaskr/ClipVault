import CryptoKit
import Foundation

/// Shared constants, DTOs, and hashing helpers for local Wi-Fi/hotspot phone sync.
nonisolated enum SyncConstants {
    static let protocolVersion = 1
    static let bonjourServiceType = "_clipvault._tcp"
    static let defaultPort: UInt16 = 47821
    static let maxTextBodyBytes = 2 * 1024 * 1024       // 2 MB
    static let maxImageBodyBytes = 25 * 1024 * 1024     // 25 MB
    static let maxHeaderBytes = 64 * 1024               // 64 KB
}

nonisolated struct PairingPayload: Codable, Equatable, Sendable {
    let v: Int
    let deviceId: String
    let deviceName: String
    let hosts: [String]
    let port: UInt16
    let token: String
    let certFp: String?
}

nonisolated struct PingResponse: Codable, Equatable, Sendable {
    let app: String
    let deviceName: String
    let version: String
    let serverTime: Int64
}

nonisolated struct TextClipRequest: Codable, Equatable, Sendable {
    let text: String
    let contentHash: String?
    let deviceName: String?
    let createdAt: Int64?
}

nonisolated struct ClipUploadResponse: Codable, Equatable, Sendable {
    let status: String
    let deduplicated: Bool
    let id: Int64?
}

nonisolated struct SyncErrorResponse: Codable, Equatable, Sendable {
    let error: String
}

nonisolated struct IncomingRemoteClip: Sendable {
    enum Payload: Sendable {
        case text(String)
        case image(data: Data, fileExtension: String, width: Int, height: Int)
    }

    let payload: Payload
    let deviceName: String
    let contentHash: String
    let createdAt: Date
}

nonisolated enum SyncCrypto {
    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func sha256Hex(_ string: String) -> String {
        sha256Hex(Data(string.utf8))
    }

    /// Constant-time comparison to avoid leaking bearer token bytes via timing.
    static func constantTimeEquals(_ lhs: String, _ rhs: String) -> Bool {
        let a = Array(lhs.utf8)
        let b = Array(rhs.utf8)
        guard a.count == b.count else { return false }
        var diff: UInt8 = 0
        for index in 0..<a.count {
            diff |= a[index] ^ b[index]
        }
        return diff == 0
    }
}
