import Foundation
import Network
import Darwin

private let wifiTransferQueue = DispatchQueue(label: "com.pocketbooks.wifitransfer", qos: .userInitiated)

/// Zero-dependency local LAN HTTP server built on Apple's Network framework (NWListener).
/// Allows drag-and-drop media uploads from a PC browser straight into the encrypted vault,
/// and encrypted ZIP backup downloads over local Wi-Fi (100% offline LAN).
@MainActor
final class WiFiTransferServer: ObservableObject {
    @Published var isRunning: Bool = false
    @Published var serverURL: String = ""
    @Published var sessionPin: String = ""
    @Published var lastEvent: String = ""

    private var listener: NWListener?
    private weak var vault: VaultStore?

    func start(vault: VaultStore, port: UInt16 = 8080) {
        stop()
        self.vault = vault

        let pinNum = Int.random(in: 1000...9999)
        sessionPin = String(pinNum)

        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            let nwPort = NWEndpoint.Port(rawValue: port) ?? 8080
            let newListener = try NWListener(using: params, on: nwPort)

            newListener.stateUpdateHandler = { [weak self] state in
                Task { @MainActor in
                    guard let self = self else { return }
                    switch state {
                    case .ready:
                        let ip = Self.localWiFiIPAddress() ?? "127.0.0.1"
                        self.serverURL = "http://\(ip):\(port)"
                        self.isRunning = true
                        self.lastEvent = "Ready on \(self.serverURL)"
                    case .failed(let err):
                        self.lastEvent = "Server failed: \(err.localizedDescription)"
                        self.isRunning = false
                    case .cancelled:
                        self.isRunning = false
                    default:
                        break
                    }
                }
            }

            newListener.newConnectionHandler = { [weak self] connection in
                self?.handleConnection(connection)
            }

            newListener.start(queue: wifiTransferQueue)
            self.listener = newListener
        } catch {
            lastEvent = "Could not start Wi-Fi server: \(error.localizedDescription)"
            isRunning = false
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        isRunning = false
        serverURL = ""
    }

    private nonisolated func handleConnection(_ connection: NWConnection) {
        connection.start(queue: wifiTransferQueue)
        receiveHTTPRequest(on: connection, buffer: Data())
    }

    private nonisolated func receiveHTTPRequest(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1024 * 1024) { [weak self] data, _, isComplete, error in
            guard let self = self else { return }
            var current = buffer
            if let chunk = data { current.append(chunk) }

            // Check if headers are complete
            if let headerRange = current.range(of: Data("\r\n\r\n".utf8)) {
                let headerData = current.subdata(in: 0..<headerRange.lowerBound)
                let bodyStart = headerRange.upperBound
                let headerText = String(data: headerData, encoding: .utf8) ?? ""
                let contentLength = self.parseContentLength(from: headerText)

                if current.count - bodyStart >= contentLength || isComplete || error != nil {
                    let body = current.subdata(in: bodyStart..<min(current.count, bodyStart + contentLength))
                    Task { @MainActor in
                        await self.routeRequest(headerText: headerText, body: body, connection: connection)
                    }
                    return
                }
            }

            if isComplete || error != nil {
                connection.cancel()
            } else {
                self.receiveHTTPRequest(on: connection, buffer: current)
            }
        }
    }

    private nonisolated func parseContentLength(from headerText: String) -> Int {
        for line in headerText.components(separatedBy: "\r\n") {
            if line.lowercased().hasPrefix("content-length:") {
                let val = line.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)
                return Int(val) ?? 0
            }
        }
        return 0
    }

    private func routeRequest(headerText: String, body: Data, connection: NWConnection) async {
        let firstLine = headerText.components(separatedBy: "\r\n").first ?? ""
        let parts = firstLine.components(separatedBy: " ")
        guard parts.count >= 2 else {
            sendResponse(connection: connection, status: "400 Bad Request", contentType: "text/plain", body: Data("Bad Request".utf8))
            return
        }

        let method = parts[0]
        let rawPath = parts[1]
        let comps = URLComponents(string: "http://localhost" + rawPath)
        let path = comps?.path ?? "/"
        let queryItems = comps?.queryItems ?? []

        func query(_ name: String) -> String? {
            queryItems.first(where: { $0.name == name })?.value
        }

        if method == "GET" && path == "/" {
            sendResponse(connection: connection, status: "200 OK", contentType: "text/html; charset=utf-8", body: Data(Self.webUIHTML.utf8))
            return
        }

        // All API endpoints require session PIN
        guard query("pin") == sessionPin else {
            sendResponse(connection: connection, status: "403 Forbidden", contentType: "text/plain", body: Data("Invalid Session PIN".utf8))
            return
        }

        if method == "POST" && path == "/upload" {
            let filename = query("name") ?? "WIFI_\(Int(Date().timeIntervalSince1970)).jpg"
            let lower = filename.lowercased()
            guard let vault = vault, vault.isUnlocked else {
                sendResponse(connection: connection, status: "423 Locked", contentType: "text/plain", body: Data("Vault is locked".utf8))
                return
            }

            do {
                let imported: Bool
                if lower.hasSuffix(".mp4") || lower.hasSuffix(".mov") || lower.hasSuffix(".m4v") {
                    imported = try await vault.importVideoDataAsync(body, filename: filename)
                } else if lower.hasSuffix(".mp3") || lower.hasSuffix(".m4a") || lower.hasSuffix(".wav") || lower.hasSuffix(".flac") || lower.hasSuffix(".aac") {
                    imported = try await vault.importMusicDataAsync(body, filename: filename)
                } else if lower.hasSuffix(".pdf") {
                    imported = try await vault.importDocumentDataAsync(body, filename: filename)
                } else {
                    imported = try await vault.importImageDataAsync(body, filename: filename)
                }
                lastEvent = imported ? "Received: \(filename)" : "Skipped duplicate: \(filename)"
                sendResponse(connection: connection, status: "200 OK", contentType: "text/plain", body: Data((imported ? "Encrypted & Imported" : "Duplicate Skipped").utf8))
            } catch {
                sendResponse(connection: connection, status: "500 Internal Server Error", contentType: "text/plain", body: Data(error.localizedDescription.utf8))
            }
            return
        }

        if method == "GET" && path == "/backup.zip" {
            guard let pass = query("pass"), pass.count >= 6 else {
                sendResponse(connection: connection, status: "400 Bad Request", contentType: "text/plain", body: Data("Backup password must be at least 6 characters.".utf8))
                return
            }
            guard let vault = vault, vault.isUnlocked else {
                sendResponse(connection: connection, status: "423 Locked", contentType: "text/plain", body: Data("Vault is locked".utf8))
                return
            }

            do {
                let tempURL = try await vault.buildEncryptedZipBackupFileAsync(password: pass)
                defer { try? FileManager.default.removeItem(at: tempURL) }
                let zipData = try Data(contentsOf: tempURL)
                lastEvent = "Sent encrypted ZIP backup to PC"
                sendResponse(
                    connection: connection,
                    status: "200 OK",
                    contentType: "application/zip",
                    extraHeaders: ["Content-Disposition": "attachment; filename=\"PocketBooks_WiFi_Backup.zip\""],
                    body: zipData
                )
            } catch {
                sendResponse(connection: connection, status: "500 Internal Server Error", contentType: "text/plain", body: Data(error.localizedDescription.utf8))
            }
            return
        }

        sendResponse(connection: connection, status: "404 Not Found", contentType: "text/plain", body: Data("Not Found".utf8))
    }

    private func sendResponse(
        connection: NWConnection,
        status: String,
        contentType: String,
        extraHeaders: [String: String] = [:],
        body: Data
    ) {
        var header = "HTTP/1.1 \(status)\r\n"
        header += "Content-Type: \(contentType)\r\n"
        header += "Content-Length: \(body.count)\r\n"
        header += "Connection: close\r\n"
        for (k, v) in extraHeaders {
            header += "\(k): \(v)\r\n"
        }
        header += "\r\n"

        var responseData = Data(header.utf8)
        responseData.append(body)

        connection.send(content: responseData, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    // MARK: - Local Wi-Fi IP Lookup (en0)

    private static func localWiFiIPAddress() -> String? {
        var address: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        for ptr in sequence(first: firstAddr, next: { $0.pointee.ifa_next }) {
            let interface = ptr.pointee
            guard let ifaAddr = interface.ifa_addr else { continue }
            let addrFamily = ifaAddr.pointee.sa_family
            if addrFamily == UInt8(AF_INET) {
                let name = String(cString: interface.ifa_name)
                if name == "en0" || name == "en1" {
                    var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    getnameinfo(
                        ifaAddr,
                        socklen_t(ifaAddr.pointee.sa_len),
                        &hostname,
                        socklen_t(hostname.count),
                        nil,
                        0,
                        NI_NUMERICHOST
                    )
                    address = String(cString: hostname)
                    break
                }
            }
        }
        return address
    }

    private static let webUIHTML = """
    <!doctype html>
    <html>
    <head>
      <meta name="viewport" content="width=device-width,initial-scale=1">
      <title>Local Wi-Fi Transfer</title>
      <style>
        body{font-family:-apple-system,system-ui,sans-serif;background:#111;color:#f5f5f7;margin:0;padding:24px;max-width:560px;margin:auto}
        .card{background:#1c1c1e;border-radius:16px;padding:20px;margin-bottom:18px}
        input,button{width:100%;box-sizing:border-box;padding:12px;border-radius:10px;border:1px solid #333;background:#2c2c2e;color:#fff;font-size:15px;margin-top:8px}
        button{background:#0a84ff;border:none;font-weight:600;cursor:pointer}
        button:disabled{opacity:.5}
        #log{font-size:13px;color:#30d158;margin-top:10px;white-space:pre-line}
      </style>
    </head>
    <body>
      <h2>Wi-Fi Local Transfer</h2>
      <div class="card">
        <label>Session PIN (shown on iPhone)</label>
        <input id="pin" placeholder="4-digit PIN" maxlength="6">
      </div>
      <div class="card">
        <h3>Upload Photos, Videos or PDFs</h3>
        <input id="files" type="file" multiple accept="image/*,video/*,.pdf">
        <button onclick="uploadAll()">Encrypt & Upload to Vault</button>
        <div id="log"></div>
      </div>
      <div class="card">
        <h3>Download Encrypted ZIP Backup</h3>
        <input id="bpass" type="password" placeholder="Backup Password (min 6 chars)">
        <button onclick="downloadBackup()">Download Encrypted .zip</button>
      </div>
      <script>
        async function uploadAll(){
          const pin=document.getElementById('pin').value.trim();
          const files=document.getElementById('files').files;
          const log=document.getElementById('log');
          if(!pin||!files.length){log.textContent='Enter PIN and select files.';return;}
          log.textContent='';
          for(let i=0;i<files.length;i++){
            const f=files[i];
            log.textContent+=`Uploading ${f.name} (${i+1}/${files.length})...\\n`;
            const res=await fetch('/upload?pin='+encodeURIComponent(pin)+'&name='+encodeURIComponent(f.name),{method:'POST',body:f});
            const txt=await res.text();
            log.textContent+=`-> ${txt}\\n`;
          }
        }
        function downloadBackup(){
          const pin=document.getElementById('pin').value.trim();
          const pass=document.getElementById('bpass').value;
          if(!pin||pass.length<6){alert('Enter PIN and backup password (min 6 chars).');return;}
          window.location='/backup.zip?pin='+encodeURIComponent(pin)+'&pass='+encodeURIComponent(pass);
        }
      </script>
    </body>
    </html>
    """
}
