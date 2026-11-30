import AppKit

/// One entry in the "Open links in" menu of an account.
struct BrowserChoice: Identifiable, Hashable {
    var appPath: String?
    var profileDir: String?
    var label: String

    var id: String { "\(appPath ?? "usual")|\(profileDir ?? "")" }

    static let usual = BrowserChoice(appPath: nil, profileDir: nil, label: "My usual browser")
}

enum Browsers {
    /// The usual browser, then every installed browser. Chrome-family browsers with several profiles
    /// are listed once per profile, because a profile has its own sign-ins.
    static func choices() -> [BrowserChoice] {
        var list = [BrowserChoice.usual]
        var seen = Set<String>()
        for app in NSWorkspace.shared.urlsForApplications(toOpen: Routing.webProbe) where !Routing.isOurs(app) {
            guard let bundleID = Bundle(url: app)?.bundleIdentifier, seen.insert(bundleID).inserted else { continue }
            let name = FileManager.default.displayName(atPath: app.path).replacingOccurrences(of: ".app", with: "")
            let profiles = Routing.chromiumProfiles(bundleID: bundleID)
            if profiles.count > 1 {
                for profile in profiles {
                    list.append(BrowserChoice(appPath: app.path, profileDir: profile.dir, label: "\(name): \(profile.name)"))
                }
            } else {
                list.append(BrowserChoice(appPath: app.path, profileDir: nil, label: name))
            }
        }
        return list
    }

    static func label(for profile: Profile) -> String {
        guard let app = profile.browserApp else { return BrowserChoice.usual.label }
        let name = URL(fileURLWithPath: app).deletingPathExtension().lastPathComponent
        guard let dir = profile.browserProfile else { return name }
        let bundleID = Bundle(url: URL(fileURLWithPath: app))?.bundleIdentifier ?? ""
        let shown = Routing.chromiumProfiles(bundleID: bundleID).first { $0.dir == dir }?.name ?? dir
        return "\(name): \(shown)"
    }
}
