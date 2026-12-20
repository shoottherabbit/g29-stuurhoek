import Foundation
import IOKit
import IOKit.hid

// Eigen stuurserver in Swift: praat direct met het G29 (IOKit) en dient de pagina op 127.0.0.1:8029.
// Zelfde commando's en API als server.py; er is geen Python of internet meer nodig.

let SUPPORT = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Application Support/G29 Stuur").path

struct G29Error: Error, LocalizedError {
    let message: String
    var errorDescription: String? { message }
    init(_ m: String) { message = m }
}

final class G29 {
    static let shared = G29()
    static let vid = 0x046D, pid = 0xC24F
    static let minRange = 40, maxRange = 900

    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    private let hw = NSRecursiveLock()           // één gesprek tegelijk met het stuur
    private let state = NSLock()
    private var gamepad: IOHIDDevice?
    private var settings: [String: Any] = [:]
    private var settingsURL: URL { URL(fileURLWithPath: SUPPORT + "/settings.json") }

    // MARK: start en verbinding (moet op de hoofdthread)
    func start() {
        try? FileManager.default.createDirectory(atPath: SUPPORT, withIntermediateDirectories: true)
        loadSettings()
        let match: [String: Any] = [kIOHIDVendorIDKey as String: G29.vid, kIOHIDProductIDKey as String: G29.pid]
        IOHIDManagerSetDeviceMatching(manager, match as CFDictionary)
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { ctx, _, _, device in
            Unmanaged<G29>.fromOpaque(ctx!).takeUnretainedValue().added(device)
        }, ctx)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { ctx, _, _, device in
            Unmanaged<G29>.fromOpaque(ctx!).takeUnretainedValue().removed(device)
        }, ctx)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    /// Het gamepad-interface (0) is het enige waarop macOS het schrijven toestaat.
    private func isGamepadInterface(_ d: IOHIDDevice) -> Bool {
        if let n = IOHIDDeviceGetProperty(d, "bInterfaceNumber" as CFString) as? Int { return n == 0 }
        return (IOHIDDeviceGetProperty(d, kIOHIDPrimaryUsagePageKey as CFString) as? Int) == 1
    }

    fileprivate func added(_ d: IOHIDDevice) {
        guard isGamepadInterface(d) else { return }
        state.lock(); gamepad = d; state.unlock()
        // Het stuur even laten opstarten en dan de opgeslagen waarden terugzetten.
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) { self.applyWithRetries() }
    }

    fileprivate func removed(_ d: IOHIDDevice) {
        state.lock(); if let g = gamepad, g == d { gamepad = nil }; state.unlock()
    }

    var connected: Bool { state.lock(); defer { state.unlock() }; return gamepad != nil }

    private func applyWithRetries() {
        for _ in 0..<4 {
            do { try applySaved(); return } catch { Thread.sleep(forTimeInterval: 2) }
        }
    }

    // MARK: instellingen
    private func loadSettings() {
        if let d = try? Data(contentsOf: settingsURL),
           let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] { settings = o }
    }
    var currentSettings: [String: Any] { state.lock(); defer { state.unlock() }; return settings }
    private func save(_ key: String, _ value: Any) {
        state.lock()
        settings[key] = value
        let snapshot = settings
        state.unlock()
        if let d = try? JSONSerialization.data(withJSONObject: snapshot, options: [.prettyPrinted]) {
            try? d.write(to: settingsURL)
        }
    }

    func applySaved() throws {
        hw.lock(); defer { hw.unlock() }
        let s = currentSettings
        if let r = (s["range"] as? NSNumber)?.intValue { try setRange(r) }
        if let f = (s["friction"] as? NSNumber)?.doubleValue { try setFriction(f) }
        if let a = s["autocenter"] as? [String: Any] {
            try setAutocenter(enabled: (a["enabled"] as? Bool) ?? false, percent: (a["value"] as? NSNumber)?.doubleValue ?? 0)
        }
    }

    // MARK: commando's (bytes uit g29py / de Linux-driver)
    private func send(_ messages: [[UInt8]]) throws {
        hw.lock(); defer { hw.unlock() }
        state.lock(); let dev = gamepad; state.unlock()
        guard let dev = dev else { throw G29Error("G29 niet gevonden. Is het stuur aangesloten?") }
        let opened = IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone))
        guard opened == kIOReturnSuccess else {
            throw G29Error(String(format: "Stuur openen mislukt (0x%08X)", UInt32(bitPattern: opened)))
        }
        defer { IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone)) }
        for m in messages {
            // Report-ID 0: precies de 7 commandobytes gaan naar het stuur.
            let r = m.withUnsafeBufferPointer { IOHIDDeviceSetReport(dev, kIOHIDReportTypeOutput, 0, $0.baseAddress!, m.count) }
            if r != kIOReturnSuccess {
                throw G29Error(String(format: "Schrijven geweigerd (0x%08X)", UInt32(bitPattern: r)))
            }
        }
    }

    private func pct(_ v: Double, _ name: String) throws -> Double {
        guard v >= 0 && v <= 100 else { throw G29Error("\(name) moet tussen 0 en 100 liggen") }
        return v / 100
    }

    func setRange(_ degrees: Int) throws {
        guard degrees >= G29.minRange && degrees <= G29.maxRange else {
            throw G29Error("Waarde moet tussen \(G29.minRange) en \(G29.maxRange) liggen")
        }
        try send([[0xF8, 0x81, UInt8(degrees & 0xFF), UInt8((degrees >> 8) & 0xFF), 0, 0, 0]])
    }

    func setFriction(_ percent: Double) throws {
        let v = UInt8((try pct(percent, "Wrijving") * 7).rounded())
        try send([[0x21, 0x02, v, 0x00, v, 0x00, 0x00]])
    }

    func setAutocenter(enabled: Bool, percent: Double) throws {
        if !enabled { try send([[0xF5, 0, 0, 0, 0, 0, 0]]); return }
        let force = UInt8((try pct(percent, "Centreerveer") * 255).rounded())
        try send([[0x14, 0, 0, 0, 0, 0, 0], [0xFE, 0x0D, 7, 7, force, 0, 0, 0]])
    }

    func calibrate() throws {
        try send([[0xF8, 0x0A, 0, 0, 0, 0, 0], [0xF8, 0x09, 0x05, 0x01, 0x01, 0, 0]])
        Thread.sleep(forTimeInterval: 5)
    }

    // MARK: API-acties die ook opslaan
    func apiRange(_ v: Int) throws { try setRange(v); save("range", v) }
    func apiFriction(_ v: Double) throws { try setFriction(v); save("friction", v) }
    func apiAutocenter(_ enabled: Bool, _ v: Double) throws {
        try setAutocenter(enabled: enabled, percent: v)
        save("autocenter", ["enabled": enabled, "value": v])
    }
    func apiCalibrate() throws {
        try calibrate()
        Thread.sleep(forTimeInterval: 2)
        try applySaved()          // kalibratie kan de hoek terugzetten: meteen herstellen
    }
}

// MARK: - kleine HTTP-server (alleen 127.0.0.1, gewone sockets)
final class LocalServer {
    func start(port: UInt16, onFail: @escaping (String) -> Void) {
        let s = socket(AF_INET, SOCK_STREAM, 0)
        guard s >= 0 else { onFail("Server starten mislukt: geen socket"); return }
        var yes: Int32 = 1
        setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        let r = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(s, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard r == 0 else {
            let why = String(cString: strerror(errno)); close(s)
            onFail("Server starten mislukt: poort \(port) (\(why))"); return
        }
        listen(s, 16)
        Thread.detachNewThread { [weak self] in
            while true {
                let c = accept(s, nil, nil)
                if c < 0 { Thread.sleep(forTimeInterval: 0.05); continue }
                DispatchQueue.global().async { self?.serve(c) }
            }
        }
    }

    private struct Request { let method: String; let path: String; let headers: [String: String]; let body: Data }

    private func parse(_ data: Data) -> Request? {
        guard let sep = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        guard let head = String(data: data[..<sep.lowerBound], encoding: .utf8) else { return nil }
        let lines = head.components(separatedBy: "\r\n")
        let parts = (lines.first ?? "").split(separator: " ")
        guard parts.count >= 2 else { return nil }
        var headers: [String: String] = [:]
        for l in lines.dropFirst() {
            if let i = l.firstIndex(of: ":") {
                headers[l[..<i].lowercased()] = l[l.index(after: i)...].trimmingCharacters(in: .whitespaces)
            }
        }
        let len = Int(headers["content-length"] ?? "0") ?? 0
        let bodyStart = sep.upperBound
        guard data.count - bodyStart >= len else { return nil }
        return Request(method: String(parts[0]), path: String(parts[1]), headers: headers, body: Data(data[bodyStart..<(bodyStart + len)]))
    }

    private func serve(_ c: Int32) {
        defer { close(c) }
        var one: Int32 = 1
        setsockopt(c, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        var tv = timeval(tv_sec: 5, tv_usec: 0)
        setsockopt(c, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        var buffer = Data()
        var chunk = [UInt8](repeating: 0, count: 65536)
        while true {
            if let req = parse(buffer) { respond(c, req); return }
            let n = recv(c, &chunk, chunk.count, 0)
            if n <= 0 || buffer.count > 1_000_000 { return }
            buffer.append(chunk, count: n)
        }
    }

    private func writeAll(_ c: Int32, _ data: Data) {
        data.withUnsafeBytes { (p: UnsafeRawBufferPointer) in
            var off = 0
            while off < data.count {
                let n = send(c, p.baseAddress! + off, data.count - off, 0)
                if n <= 0 { return }
                off += n
            }
        }
    }

    private func reply(_ c: Int32, _ code: Int, _ type: String, _ body: Data) {
        let reason = [200: "OK", 400: "Bad Request", 403: "Forbidden", 404: "Not Found"][code] ?? "OK"
        var out = Data("HTTP/1.1 \(code) \(reason)\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n".utf8)
        out.append(body)
        writeAll(c, out)
    }

    private func json(_ c: Int32, _ code: Int, _ obj: Any) {
        let d = (try? JSONSerialization.data(withJSONObject: obj)) ?? Data("{}".utf8)
        reply(c, code, "application/json", d)
    }

    private func respond(_ c: Int32, _ r: Request) {
        let w = G29.shared
        if r.method == "GET" {
            switch r.path {
            case "/api/status":
                json(c, 200, ["connected": w.connected, "min": G29.minRange, "max": G29.maxRange])
            case "/api/settings":
                json(c, 200, w.currentSettings)
            case "/", "/index.html":
                if let d = try? Data(contentsOf: URL(fileURLWithPath: (Bundle.main.resourcePath ?? "") + "/index.html")) {
                    reply(c, 200, "text/html; charset=utf-8", d)
                } else { reply(c, 404, "text/plain", Data("index.html ontbreekt".utf8)) }
            default:
                reply(c, 404, "text/plain", Data("niet gevonden".utf8))
            }
            return
        }
        guard r.method == "POST", ["/api/range", "/api/friction", "/api/autocenter", "/api/calibrate"].contains(r.path) else {
            reply(c, 404, "text/plain", Data("niet gevonden".utf8)); return
        }
        let host = (r.headers["host"] ?? "").split(separator: ":").first.map(String.init) ?? ""
        guard host == "127.0.0.1" || host == "localhost" else {
            json(c, 403, ["ok": false, "error": "Niet toegestaan"]); return
        }
        do {
            let body = (try? JSONSerialization.jsonObject(with: r.body) as? [String: Any]) ?? [:]
            var value: Any = 0
            switch r.path {
            case "/api/range":
                guard let v = (body["value"] as? NSNumber)?.intValue else { throw G29Error("value ontbreekt") }
                try w.apiRange(v); value = v
            case "/api/friction":
                guard let v = (body["value"] as? NSNumber)?.doubleValue else { throw G29Error("value ontbreekt") }
                try w.apiFriction(v); value = v
            case "/api/autocenter":
                let v = (body["value"] as? NSNumber)?.doubleValue ?? 0
                guard let e = body["enabled"] as? Bool else { throw G29Error("enabled ontbreekt") }
                try w.apiAutocenter(e, v); value = v
            default:
                try w.apiCalibrate(); value = 0
            }
            json(c, 200, ["ok": true, "value": value])
        } catch {
            json(c, 400, ["ok": false, "error": error.localizedDescription])
        }
    }
}
