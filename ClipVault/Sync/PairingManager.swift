import AppKit
import CoreImage
import Darwin
import Foundation
import Security

/// Manages pairing credentials (device ID + 256-bit Bearer token), local IPv4 discovery, and QR generation.
final class PairingManager {
    private static let deviceIDKey = "clipvault.sync.deviceID"
    private static let tokenKey = "clipvault.sync.pairingToken"

    private let defaults: UserDefaults

    private(set) var deviceID: String
    private(set) var pairingToken: String

    var deviceName: String {
        Host.current().localizedName ?? "Mac"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        if let savedID = defaults.string(forKey: Self.deviceIDKey), !savedID.isEmpty {
            self.deviceID = savedID
        } else {
            let newID = UUID().uuidString.lowercased()
            defaults.set(newID, forKey: Self.deviceIDKey)
            self.deviceID = newID
        }

        if let savedToken = defaults.string(forKey: Self.tokenKey), !savedToken.isEmpty {
            self.pairingToken = savedToken
        } else {
            let newToken = Self.generateSecureToken()
            defaults.set(newToken, forKey: Self.tokenKey)
            self.pairingToken = newToken
        }
    }

    /// Rotates the Bearer token, immediately revoking any previously paired Android device.
    @discardableResult
    func rotateToken() -> String {
        let fresh = Self.generateSecureToken()
        pairingToken = fresh
        defaults.set(fresh, forKey: Self.tokenKey)
        return fresh
    }

    func makePairingPayload(port: UInt16) -> PairingPayload {
        PairingPayload(
            v: SyncConstants.protocolVersion,
            deviceId: deviceID,
            deviceName: deviceName,
            hosts: Self.localIPv4Addresses(),
            port: port,
            token: pairingToken,
            certFp: nil
        )
    }

    func makePairingJSONString(port: UInt16) -> String? {
        let payload = makePairingPayload(port: port)
        guard let data = try? JSONEncoder().encode(payload) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Renders a crisp, unblurred QR code image for the given pairing payload.
    func generateQRCodeImage(port: UInt16, size: CGFloat = 220) -> NSImage? {
        guard let jsonString = makePairingJSONString(port: port),
              let data = jsonString.data(using: .utf8),
              let filter = CIFilter(name: "CIQRCodeGenerator") else {
            return nil
        }

        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")

        guard let outputImage = filter.outputImage else {
            return nil
        }

        let scaleX = size / outputImage.extent.width
        let scaleY = size / outputImage.extent.height
        let transformed = outputImage.transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))

        let rep = NSCIImageRep(ciImage: transformed)
        let nsImage = NSImage(size: rep.size)
        nsImage.addRepresentation(rep)
        return nsImage
    }

    /// Collects non-loopback IPv4 addresses (Wi-Fi, Ethernet, macOS Internet Sharing, Phone Hotspot).
    nonisolated static func localIPv4Addresses() -> [String] {
        var addresses: [String] = []
        var ifaddrPointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPointer) == 0, let firstAddr = ifaddrPointer else {
            return addresses
        }
        defer { freeifaddrs(ifaddrPointer) }

        for ptr in sequence(first: firstAddr, next: { $0.pointee.ifa_next }) {
            let interface = ptr.pointee
            let addrFamily = interface.ifa_addr.pointee.sa_family
            guard addrFamily == UInt8(AF_INET) else { continue }

            let name = String(cString: interface.ifa_name)
            guard !name.hasPrefix("lo"), !name.hasPrefix("utun") else { continue }

            var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let result = getnameinfo(
                interface.ifa_addr,
                socklen_t(interface.ifa_addr.pointee.sa_len),
                &hostname,
                socklen_t(hostname.count),
                nil,
                0,
                NI_NUMERICHOST
            )
            if result == 0 {
                let ip = String(cString: hostname)
                if !ip.hasPrefix("127.") && !ip.hasPrefix("169.254.") && !addresses.contains(ip) {
                    addresses.append(ip)
                }
            }
        }

        return addresses.sorted { lhs, rhs in
            let lhsScore = interfacePriority(lhs)
            let rhsScore = interfacePriority(rhs)
            if lhsScore != rhsScore { return lhsScore < rhsScore }
            return lhs < rhs
        }
    }

    private nonisolated static func interfacePriority(_ ip: String) -> Int {
        if ip.hasPrefix("192.168.") { return 0 }
        if ip.hasPrefix("172.20.") { return 1 } // Common mobile hotspot range
        if ip.hasPrefix("10.") { return 2 }
        return 3
    }

    private static func generateSecureToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        if status != errSecSuccess {
            for index in bytes.indices {
                bytes[index] = UInt8.random(in: 0...255)
            }
        }
        return Data(bytes).base64EncodedString()
    }
}
