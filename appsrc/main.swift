import Cocoa
import WebKit
import Sparkle

let PORT = 8029
let URL_STR = "http://127.0.0.1:\(PORT)"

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

var statusHandler: ((String) -> Void)?
let embeddedServer = LocalServer()

/// Start de ingebouwde stuurserver, tenzij er al een server op de poort antwoordt (bijv. de ontwikkel-LaunchAgent).
func startEmbeddedServer() {
    if serverUp() { return }
    DispatchQueue.main.sync { G29.shared.start() }
    embeddedServer.start(port: UInt16(PORT)) { msg in statusHandler?(msg) }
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
            startEmbeddedServer()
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
    func applicationWillTerminate(_ n: Notification) {}
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
