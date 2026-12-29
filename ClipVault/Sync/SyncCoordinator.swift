import AppKit
import Combine
import Foundation

/// Coordinates the local phone sync server, pairing QR state, settings toggles, and incoming clips.
final class SyncCoordinator: ObservableObject {
    private static let enabledKey = "clipvault.sync.enabled"
    private static let autoCopyKey = "clipvault.sync.autoCopyToClipboard"
    private static let connectedTimeout: TimeInterval = 90

    private let clipboardManager: ClipboardManager
    private let pairingManager: PairingManager
    private var server: LocalSyncServer?
    private var presenceTimer: Timer?

    @Published var isSyncEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isSyncEnabled, forKey: Self.enabledKey)
            if isSyncEnabled {
                startServerIfNeeded()
            } else {
                stopServer()
            }
        }
    }

    @Published var autoCopyToClipboard: Bool {
        didSet {
            UserDefaults.standard.set(autoCopyToClipboard, forKey: Self.autoCopyKey)
        }
    }

    @Published private(set) var serverState: LocalSyncServer.State = .stopped
    @Published private(set) var listeningPort: UInt16 = SyncConstants.defaultPort
    @Published private(set) var lastConnectedDeviceName: String?
    @Published private(set) var lastConnectedAt: Date?
    @Published private(set) var pairingQRImage: NSImage?
    @Published private(set) var localAddresses: [String] = []

    var isPhoneConnected: Bool {
        guard let lastConnectedAt else { return false }
        return Date().timeIntervalSince(lastConnectedAt) <= Self.connectedTimeout
    }

    var statusSummary: String {
        switch serverState {
        case .stopped:
            return "Disabled"
        case .starting:
            return "Starting..."
        case .listening(let port):
            if isPhoneConnected, let name = lastConnectedDeviceName {
                return "Connected · \(name)"
            }
            return "Listening on port \(port)"
        case .failed(let message):
            return message
        }
    }

    init(
        clipboardManager: ClipboardManager,
        pairingManager: PairingManager = PairingManager()
    ) {
        self.clipboardManager = clipboardManager
        self.pairingManager = pairingManager

        let defaults = UserDefaults.standard
        if defaults.object(forKey: Self.enabledKey) == nil {
            self.isSyncEnabled = true
        } else {
            self.isSyncEnabled = defaults.bool(forKey: Self.enabledKey)
        }

        if defaults.object(forKey: Self.autoCopyKey) == nil {
            self.autoCopyToClipboard = true
        } else {
            self.autoCopyToClipboard = defaults.bool(forKey: Self.autoCopyKey)
        }

        refreshPairingInfo()
    }

    func start() {
        refreshPairingInfo()
        if isSyncEnabled {
            startServerIfNeeded()
        }
        startPresenceTimer()
    }

    func stop() {
        presenceTimer?.invalidate()
        presenceTimer = nil
        stopServer()
    }

    func refreshPairingInfo() {
        localAddresses = PairingManager.localIPv4Addresses()
        pairingQRImage = pairingManager.generateQRCodeImage(port: listeningPort)
    }

    func unpairAndResetToken() {
        pairingManager.rotateToken()
        lastConnectedDeviceName = nil
        lastConnectedAt = nil
        refreshPairingInfo()
    }

    private func startServerIfNeeded() {
        guard server == nil else { return }

        let newServer = LocalSyncServer(
            port: SyncConstants.defaultPort,
            deviceName: pairingManager.deviceName,
            tokenProvider: { [weak self] in
                self?.pairingManager.pairingToken ?? ""
            },
            onClipReceived: { [weak self] clip in
                guard let self else {
                    return ClipUploadResponse(status: "unavailable", deduplicated: false, id: nil)
                }
                return await self.clipboardManager.receiveRemoteClip(
                    clip,
                    autoCopyToPasteboard: self.autoCopyToClipboard
                )
            },
            onStateChanged: { [weak self] state in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.serverState = state
                    if case .listening(let port) = state {
                        self.listeningPort = port
                        self.refreshPairingInfo()
                    }
                }
            },
            onDeviceSeen: { [weak self] deviceName in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.lastConnectedDeviceName = deviceName
                    self.lastConnectedAt = Date()
                }
            }
        )

        server = newServer
        newServer.start()
    }

    private func stopServer() {
        server?.stop()
        server = nil
        serverState = .stopped
    }

    private func startPresenceTimer() {
        presenceTimer?.invalidate()
        let timer = Timer(timeInterval: 15, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.objectWillChange.send()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        presenceTimer = timer
    }
}
