import Cocoa
import WebKit
import Sparkle

let PORT = 8029
let URL_STR = "http://127.0.0.1:\(PORT)"
let PROJECT = ProcessInfo.processInfo.environment["G29_PROJECT"] ?? "__PROJECT__"

func serverUp() -> Bool {
    guard let url = URL(string: URL_STR + "/api/status") else { return false }
    var ok = false
    let sem = DispatchSemaphore(value: 0)
    var req = URLRequest(url: url); req.timeoutInterval = 1
    URLSession.shared.dataTask(with: req) { d, r, _ in
        ok = (r as? HTTPURLResponse)?.statusCode == 200; sem.signal()
    }.resume()
    _ = sem.wait(timeout: .now() + 1.5)
    return ok
}

var serverProc: Process?
var statusHandler: ((String) -> Void)?

let SUPPORT = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Application Support/G29 Stuur").path

/// Voert een commando uit en geeft (status, uitvoer) terug; uitvoer gaat ook naar install.log.
func run(_ exe: String, _ args: [String], cwd: String? = nil) -> (Int32, String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: exe)
    p.arguments = args
    if let c = cwd { p.currentDirectoryURL = URL(fileURLWithPath: c) }
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = pipe
    do { try p.run() } catch { return (-1, "Kon \(exe) niet starten: \(error.localizedDescription)") }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    let out = String(data: data, encoding: .utf8) ?? ""
    let line = "$ \(exe) \(args.joined(separator: " "))\n(status \(p.terminationStatus))\n\(out)\n"
    if let h = FileHandle(forWritingAtPath: SUPPORT + "/install.log") {
        h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); h.closeFile()
    }
    return (p.terminationStatus, out)
}

/// Zoekt Python + server.py: eerst een dev-omgeving in de projectmap, anders de gebundelde server.
func ensureServer() {
    if serverUp() { return }
    let fm = FileManager.default
    var python = SUPPORT + "/venv/bin/python"
    var script = (Bundle.main.resourcePath ?? "") + "/server.py"
    var cwd = SUPPORT
    let devPy = PROJECT + "/.venv/bin/python"
    if fm.fileExists(atPath: devPy) && fm.fileExists(atPath: PROJECT + "/server.py") {
        python = devPy; script = PROJECT + "/server.py"; cwd = PROJECT
    } else if !fm.fileExists(atPath: python) {
        // Eerste keer: maak een eigen omgeving met hidapi (heeft internet en de Xcode command line tools nodig).
        statusHandler?("Eerste keer instellen: onderdelen worden geinstalleerd (ongeveer een halve minuut)...")
        try? fm.createDirectory(atPath: SUPPORT, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: SUPPORT + "/install.log", contents: Data())
        var fout = ""
        let r1 = run("/usr/bin/python3", ["-m", "venv", SUPPORT + "/venv"])
        var ok = r1.0 == 0
        if !ok { fout = r1.1 }
        if ok {
            let r2 = run(SUPPORT + "/venv/bin/python", ["-m", "pip", "install", "--disable-pip-version-check", "hidapi"])
            ok = r2.0 == 0
            if !ok { fout = r2.1 }
        }
        if !ok {
            try? fm.removeItem(atPath: SUPPORT + "/venv")
            let tail = fout.split(separator: "\n").suffix(12).joined(separator: "\n")
            statusHandler?("Installeren mislukt.\n\nControleer je internetverbinding en installeer de Xcode command line tools (Terminal: xcode-select --install). Start de app daarna opnieuw.\n\nFoutmelding:\n\(tail.isEmpty ? "(geen uitvoer)" : tail)\n\nVolledig logboek: \(SUPPORT)/install.log")
            return
        }
    }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: python)
    p.arguments = [script]
    p.currentDirectoryURL = URL(fileURLWithPath: cwd)
    var env = ProcessInfo.processInfo.environment
    env["G29_DATA"] = SUPPORT
    if cwd == PROJECT { env.removeValue(forKey: "G29_DATA") }
    p.environment = env
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    do { try p.run(); serverProc = p } catch {}
}

// Sparkle: controleert op updates (feed staat in Info.plist) en toont de standaard-updatevensters.
let updaterController = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)

class AppDelegate: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKUIDelegate {
    var window: NSWindow!
    var web: WKWebView!

    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.appearance = NSAppearance(named: .darkAqua)
        buildMenu()
        let cfg = WKWebViewConfiguration()
        web = WKWebView(frame: .zero, configuration: cfg)
        web.navigationDelegate = self
        web.uiDelegate = self
        web.setValue(false, forKey: "drawsBackground")
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1200, height: 780),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        window.title = "G29 Stuur"
        window.titlebarAppearsTransparent = true
        window.backgroundColor = NSColor(calibratedWhite: 0.04, alpha: 1)
        window.contentView = web
        window.center()
        window.setFrameAutosaveName("G29Window")
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        statusHandler = { msg in
            DispatchQueue.main.async {
                let esc = msg.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
                self.web.loadHTMLString("<body style='background:#0a0a0a;color:#ddd;font:14px -apple-system;margin:0;padding:60px 40px;white-space:pre-wrap;line-height:1.5'>\(esc)</body>", baseURL: nil)
            }
        }
        DispatchQueue.global().async {
            ensureServer()
            for _ in 0..<40 { if serverUp() { break }; Thread.sleep(forTimeInterval: 0.5) }
            DispatchQueue.main.async { if serverUp() { self.load() } }
        }
    }

    func load() { web.load(URLRequest(url: URL(string: URL_STR)!)) }

    func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.load() }
    }

    // WKWebView toont confirm()/alert() alleen als we die zelf afhandelen; anders doet een knop met bevestiging niets.
    func webView(_ w: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame f: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let a = NSAlert(); a.messageText = message
        a.addButton(withTitle: "OK"); a.addButton(withTitle: "Annuleer")
        a.beginSheetModal(for: window) { completionHandler($0 == .alertFirstButtonReturn) }
    }
    func webView(_ w: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame f: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let a = NSAlert(); a.messageText = message
        a.beginSheetModal(for: window) { _ in completionHandler() }
    }

    func buildMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem(); main.addItem(appItem)
        let appMenu = NSMenu(); appItem.submenu = appMenu
        let upd = NSMenuItem(title: "Zoek naar updates\u{2026}", action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)), keyEquivalent: "")
        upd.target = updaterController
        appMenu.addItem(upd)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Verberg G29 Stuur", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Stop G29 Stuur", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let viewItem = NSMenuItem(); main.addItem(viewItem)
        let viewMenu = NSMenu(title: "Weergave"); viewItem.submenu = viewMenu
        viewMenu.addItem(withTitle: "Ververs", action: #selector(reload), keyEquivalent: "r")
        NSApp.mainMenu = main
    }
    @objc func reload() { web.reload() }

    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ n: Notification) { /* LaunchAgent-server blijft draaien; eigen proces alleen stoppen als wij het startten */ serverProc?.terminate() }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
