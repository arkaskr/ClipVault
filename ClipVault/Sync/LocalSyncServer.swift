import AppKit
import Foundation
import Network

/// Lightweight, zero-dependency HTTP/1.1 LAN server built on `Network.framework`
/// that advertises `_clipvault._tcp` via Bonjour and receives clips from paired Android devices.
nonisolated final class LocalSyncServer: @unchecked Sendable {
    enum State: Sendable, Equatable {
        case stopped
        case starting
        case listening(port: UInt16)
        case failed(String)
    }

    private let queue = DispatchQueue(label: "com.clipvault.sync-server", qos: .userInitiated)
    private let requestedPort: UInt16
    private let deviceName: String
    private let tokenProvider: @Sendable () -> String
    private let onClipReceived: @Sendable (IncomingRemoteClip) async -> ClipUploadResponse
    private let onStateChanged: @Sendable (State) -> Void
    private let onDeviceSeen: @Sendable (String) -> Void

    private var listener: NWListener?

    init(
        port: UInt16 = SyncConstants.defaultPort,
        deviceName: String,
        tokenProvider: @escaping @Sendable () -> String,
        onClipReceived: @escaping @Sendable (IncomingRemoteClip) async -> ClipUploadResponse,
        onStateChanged: @escaping @Sendable (State) -> Void,
        onDeviceSeen: @escaping @Sendable (String) -> Void
    ) {
        self.requestedPort = port
        self.deviceName = deviceName
        self.tokenProvider = tokenProvider
        self.onClipReceived = onClipReceived
        self.onStateChanged = onStateChanged
        self.onDeviceSeen = onDeviceSeen
    }

    func start() {
        queue.async { [weak self] in
            self?.startLocked()
        }
    }

    func stop() {
        queue.async { [weak self] in
            self?.stopLocked()
        }
    }

    private func startLocked() {
        if listener != nil { return }
        onStateChanged(.starting)

        guard let nwPort = NWEndpoint.Port(rawValue: requestedPort) else {
            onStateChanged(.failed("Invalid sync port: \(requestedPort)"))
            return
        }

        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true

        do {
            let newListener = try NWListener(using: parameters, on: nwPort)
            newListener.service = NWListener.Service(
                name: deviceName,
                type: SyncConstants.bonjourServiceType
            )

            newListener.stateUpdateHandler = { [weak self, weak newListener] state in
                guard let self else { return }
                switch state {
                case .ready:
                    let actualPort = newListener?.port?.rawValue ?? self.requestedPort
                    self.onStateChanged(.listening(port: actualPort))
                case .failed(let error):
                    self.listener = nil
                    self.onStateChanged(.failed(error.localizedDescription))
                case .cancelled:
                    self.onStateChanged(.stopped)
                default:
                    break
                }
            }

            newListener.newConnectionHandler = { [weak self] connection in
                self?.handleConnection(connection)
            }

            listener = newListener
            newListener.start(queue: queue)
        } catch {
            onStateChanged(.failed(error.localizedDescription))
        }
    }

    private func stopLocked() {
        listener?.cancel()
        listener = nil
        onStateChanged(.stopped)
    }

    private func handleConnection(_ connection: NWConnection) {
        connection.start(queue: queue)
        let buffer = HTTPRequestBuffer()
        receiveNextChunk(on: connection, buffer: buffer)
    }

    private func receiveNextChunk(on connection: NWConnection, buffer: HTTPRequestBuffer) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self else {
                connection.cancel()
                return
            }

            if let data, !data.isEmpty {
                let result = buffer.append(data)
                switch result {
                case .complete(let request):
                    self.route(request: request, on: connection)
                    return
                case .error(let statusCode, let message):
                    self.sendJSON(
                        SyncErrorResponse(error: message),
                        statusCode: statusCode,
                        on: connection
                    )
                    return
                case .incomplete:
                    break
                }
            }

            if let error {
                _ = error
                connection.cancel()
                return
            }

            if isComplete {
                self.sendJSON(
                    SyncErrorResponse(error: "Incomplete HTTP request."),
                    statusCode: 400,
                    on: connection
                )
                return
            }

            self.receiveNextChunk(on: connection, buffer: buffer)
        }
    }

    private func route(request: HTTPRequest, on connection: NWConnection) {
        let authHeader = request.header("authorization") ?? ""
        let expectedToken = tokenProvider()
        guard authHeader.hasPrefix("Bearer ") else {
            sendJSON(
                SyncErrorResponse(error: "Missing Bearer token."),
                statusCode: 401,
                on: connection
            )
            return
        }

        let providedToken = String(authHeader.dropFirst("Bearer ".count)).trimmingCharacters(in: .whitespaces)
        guard SyncCrypto.constantTimeEquals(providedToken, expectedToken) else {
            sendJSON(
                SyncErrorResponse(error: "Invalid pairing token."),
                statusCode: 401,
                on: connection
            )
            return
        }

        let remoteDevice = request.header("x-device-name")?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let remoteDevice, !remoteDevice.isEmpty {
            onDeviceSeen(remoteDevice)
        }

        let path = request.path.split(separator: "?", maxSplits: 1).first.map(String.init) ?? request.path

        switch (request.method, path) {
        case ("GET", "/v1/ping"):
            let response = PingResponse(
                app: "ClipVault",
                deviceName: deviceName,
                version: String(SyncConstants.protocolVersion),
                serverTime: Int64(Date().timeIntervalSince1970 * 1000)
            )
            sendJSON(response, statusCode: 200, on: connection)

        case ("POST", "/v1/clip/text"):
            handleTextUpload(request: request, fallbackDevice: remoteDevice, on: connection)

        case ("POST", "/v1/clip/image"):
            handleImageUpload(request: request, fallbackDevice: remoteDevice, on: connection)

        default:
            sendJSON(
                SyncErrorResponse(error: "Not found."),
                statusCode: 404,
                on: connection
            )
        }
    }

    private func handleTextUpload(request: HTTPRequest, fallbackDevice: String?, on connection: NWConnection) {
        guard request.body.count <= SyncConstants.maxTextBodyBytes else {
            sendJSON(SyncErrorResponse(error: "Text payload too large."), statusCode: 413, on: connection)
            return
        }

        guard let dto = try? JSONDecoder().decode(TextClipRequest.self, from: request.body) else {
            sendJSON(SyncErrorResponse(error: "Invalid JSON payload."), statusCode: 400, on: connection)
            return
        }

        guard !dto.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            sendJSON(SyncErrorResponse(error: "Text cannot be empty."), statusCode: 400, on: connection)
            return
        }

        let resolvedDevice = dto.deviceName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let device = (resolvedDevice?.isEmpty == false ? resolvedDevice : nil) ?? fallbackDevice ?? "Android Phone"
        onDeviceSeen(device)

        let hash = dto.contentHash?.isEmpty == false ? dto.contentHash! : SyncCrypto.sha256Hex(dto.text)
        let createdAt = dto.createdAt.map { Date(timeIntervalSince1970: TimeInterval($0) / 1000.0) } ?? Date()

        let clip = IncomingRemoteClip(
            payload: .text(dto.text),
            deviceName: device,
            contentHash: hash,
            createdAt: createdAt
        )

        Task { [weak self] in
            guard let self else { return }
            let result = await self.onClipReceived(clip)
            self.queue.async {
                self.sendJSON(result, statusCode: 200, on: connection)
            }
        }
    }

    private func handleImageUpload(request: HTTPRequest, fallbackDevice: String?, on connection: NWConnection) {
        guard !request.body.isEmpty else {
            sendJSON(SyncErrorResponse(error: "Empty image body."), statusCode: 400, on: connection)
            return
        }

        guard request.body.count <= SyncConstants.maxImageBodyBytes else {
            sendJSON(SyncErrorResponse(error: "Image payload exceeds 25 MB limit."), statusCode: 413, on: connection)
            return
        }

        let contentType = (request.header("content-type") ?? "").lowercased()
        let fileExtension: String
        if contentType.contains("jpeg") || contentType.contains("jpg") {
            fileExtension = "jpg"
        } else if contentType.contains("webp") {
            fileExtension = "webp"
        } else if contentType.contains("heic") || contentType.contains("heif") {
            fileExtension = "heic"
        } else {
            fileExtension = "png"
        }

        var width = request.header("x-clip-width").flatMap(Int.init) ?? 0
        var height = request.header("x-clip-height").flatMap(Int.init) ?? 0

        if width <= 0 || height <= 0 {
            if let rep = NSBitmapImageRep(data: request.body) {
                width = rep.pixelsWide
                height = rep.pixelsHigh
            }
        }

        let device = fallbackDevice ?? "Android Phone"
        onDeviceSeen(device)

        let providedHash = request.header("x-clip-hash")?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hash = (providedHash?.isEmpty == false ? providedHash : nil) ?? SyncCrypto.sha256Hex(request.body)

        let clip = IncomingRemoteClip(
            payload: .image(data: request.body, fileExtension: fileExtension, width: width, height: height),
            deviceName: device,
            contentHash: hash,
            createdAt: Date()
        )

        Task { [weak self] in
            guard let self else { return }
            let result = await self.onClipReceived(clip)
            self.queue.async {
                self.sendJSON(result, statusCode: 200, on: connection)
            }
        }
    }

    private func sendJSON<T: Encodable>(_ payload: T, statusCode: Int, on connection: NWConnection) {
        let body = (try? JSONEncoder().encode(payload)) ?? Data("{\"error\":\"encoding\"}".utf8)
        let reason = Self.reasonPhrase(for: statusCode)
        var header = "HTTP/1.1 \(statusCode) \(reason)\r\n"
        header += "Content-Type: application/json; charset=utf-8\r\n"
        header += "Content-Length: \(body.count)\r\n"
        header += "Connection: close\r\n\r\n"

        var packet = Data(header.utf8)
        packet.append(body)

        connection.send(content: packet, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private static func reasonPhrase(for code: Int) -> String {
        switch code {
        case 200: return "OK"
        case 400: return "Bad Request"
        case 401: return "Unauthorized"
        case 404: return "Not Found"
        case 413: return "Payload Too Large"
        default: return "Internal Server Error"
        }
    }
}

// MARK: - Incremental HTTP/1.1 Request Parser

private nonisolated struct HTTPRequest: Sendable {
    let method: String
    let path: String
    let headers: [String: String]
    let body: Data

    func header(_ lowercaseName: String) -> String? {
        headers[lowercaseName.lowercased()]
    }
}

private nonisolated final class HTTPRequestBuffer {
    enum ParseResult {
        case incomplete
        case complete(HTTPRequest)
        case error(statusCode: Int, message: String)
    }

    private static let headerTerminator = Data("\r\n\r\n".utf8)

    private var buffer = Data()
    private var parsedMethod: String?
    private var parsedPath: String?
    private var parsedHeaders: [String: String] = [:]
    private var expectedBodyLength: Int?
    private var headerEndIndex: Int?

    func append(_ chunk: Data) -> ParseResult {
        buffer.append(chunk)

        if headerEndIndex == nil {
            guard let range = buffer.range(of: Self.headerTerminator) else {
                if buffer.count > SyncConstants.maxHeaderBytes {
                    return .error(statusCode: 400, message: "HTTP headers too large.")
                }
                return .incomplete
            }

            let headerData = buffer.subdata(in: buffer.startIndex..<range.lowerBound)
            guard let headerString = String(data: headerData, encoding: .utf8) else {
                return .error(statusCode: 400, message: "Invalid HTTP header encoding.")
            }

            let lines = headerString.components(separatedBy: "\r\n")
            guard let requestLine = lines.first else {
                return .error(statusCode: 400, message: "Missing HTTP request line.")
            }

            let parts = requestLine.split(separator: " ")
            guard parts.count >= 2 else {
                return .error(statusCode: 400, message: "Malformed HTTP request line.")
            }

            parsedMethod = String(parts[0]).uppercased()
            parsedPath = String(parts[1])

            for line in lines.dropFirst() {
                guard let colonIndex = line.firstIndex(of: ":") else { continue }
                let key = line[..<colonIndex].trimmingCharacters(in: .whitespaces).lowercased()
                let value = line[line.index(after: colonIndex)...].trimmingCharacters(in: .whitespaces)
                parsedHeaders[key] = value
            }

            let contentLength = parsedHeaders["content-length"].flatMap(Int.init) ?? 0
            if contentLength > SyncConstants.maxImageBodyBytes {
                return .error(statusCode: 413, message: "Request body exceeds maximum size.")
            }

            expectedBodyLength = max(0, contentLength)
            headerEndIndex = range.upperBound
        }

        guard let headerEndIndex,
              let expectedBodyLength,
              let parsedMethod,
              let parsedPath else {
            return .incomplete
        }

        let availableBodyBytes = buffer.count - headerEndIndex
        if availableBodyBytes < expectedBodyLength {
            return .incomplete
        }

        let bodyStart = buffer.index(buffer.startIndex, offsetBy: headerEndIndex)
        let bodyEnd = buffer.index(bodyStart, offsetBy: expectedBodyLength)
        let body = buffer.subdata(in: bodyStart..<bodyEnd)

        return .complete(
            HTTPRequest(
                method: parsedMethod,
                path: parsedPath,
                headers: parsedHeaders,
                body: body
            )
        )
    }
}
