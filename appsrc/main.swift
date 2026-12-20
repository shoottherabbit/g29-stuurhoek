import Cocoa
import WebKit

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
func ensureServer() {
    if serverUp() { return }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: PROJECT + "/.venv/bin/python")
    p.arguments = [PROJECT + "/server.py"]
    p.currentDirectoryURL = URL(fileURLWithPath: PROJECT)
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    do { try p.run(); serverProc = p } catch {}
}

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
        DispatchQueue.global().async {
            ensureServer()
            for _ in 0..<20 { if serverUp() { break }; Thread.sleep(forTimeInterval: 0.5) }
            DispatchQueue.main.async { self.load() }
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
