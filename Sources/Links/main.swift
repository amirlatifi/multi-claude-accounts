import AppKit

// "Claude Accounts Links": a background helper with no window. When it is the Mac's default browser,
// every web link arrives here, and it passes each one to the right real browser (see Routing.swift).
//
//   ClaudeAccountsLinks --explain <pid>   prints where a link opened by that process would go

final class LinksDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSAppleEventManager.shared().setEventHandler(
            self, andSelector: #selector(handleURL(_:reply:)),
            forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
    }

    @objc func handleURL(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        guard let text = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue,
              let url = URL(string: text), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return }
        let pid = event.attributeDescriptor(forKeyword: keySenderPIDAttr)?.int32Value ?? 0
        let decision = Routing.decide(pid: pid)
        if let account = decision.account {
            let profile = decision.profileDir.map { " (\($0))" } ?? ""
            Routing.log("\(account) -> \(decision.browser.deletingPathExtension().lastPathComponent)\(profile): \(url.host ?? "?")")
        } else if debug {
            // Other links are never logged in normal use. With --debug, only the program that opened one is.
            Routing.log("debug: link from \(decision.opener.isEmpty ? "unknown (pid \(pid))" : decision.opener) -> \(decision.browser.lastPathComponent)")
        }
        Routing.open(url, with: decision)
    }
}

let arguments = CommandLine.arguments
let debug = arguments.contains("--debug")
if arguments.count == 3, arguments[1] == "--explain", let pid = Int32(arguments[2]) {
    let decision = Routing.decide(pid: pid)
    print("opener: \(decision.opener.isEmpty ? "unknown" : decision.opener)")
    print("account: \(decision.account ?? "none")")
    print("browser: \(decision.browser.path)")
    print("browser profile: \(decision.profileDir ?? "none")")
    exit(0)
}

let app = NSApplication.shared
let delegate = LinksDelegate()
app.delegate = delegate
app.run()
