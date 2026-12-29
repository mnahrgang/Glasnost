import Cocoa
import CryptoKit

func info(_ key: String) -> String { Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "" }
func publicKey() -> Curve25519.Signing.PublicKey? {
    Data(base64Encoded: info("GlasnostPublicKey")).flatMap { try? Curve25519.Signing.PublicKey(rawRepresentation: $0) }
}
func licenseName(_ key: String) -> String? {
    let p = key.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ".").map(String.init)
    guard p.count == 2, let payload = Data(base64Encoded: p[0]), let sig = Data(base64Encoded: p[1]),
          publicKey()?.isValidSignature(sig, for: payload) == true,
          let text = String(data: payload, encoding: .utf8), text.hasPrefix("LIC:") else { return nil }
    return String(text.dropFirst(4).split(separator: "|").first ?? "")
}
var licensee: String? = licenseName(UserDefaults.standard.string(forKey: "license") ?? "")
var licensed: Bool { licensee != nil }
// Frei bleiben Sprache, Autostart, Dock-Symbol und das Abschalten der Sirene
let freeKeys: Set<String> = ["lang", "dock", "siren", "auto"]
func locked(_ key: String) -> Bool { !licensed && !freeKeys.contains(key) }

func ask(_ title: String, _ text: String, _ buttons: [String], field: NSTextField? = nil) -> Bool {
    let a = NSAlert(); a.messageText = title; a.informativeText = text; a.accessoryView = field
    buttons.forEach { a.addButton(withTitle: $0) }
    NSApp.activate(ignoringOtherApps: true)
    return a.runModal() == .alertFirstButtonReturn
}

extension App: NSMenuItemValidation {
    func validateMenuItem(_ i: NSMenuItem) -> Bool {
        if licensed { return i.action != nil }
        switch i.action {
        case #selector(pick(_:)): return (i.representedObject as? [Any])?.first as? String == "lang"
        case #selector(toggle(_:)): return freeKeys.contains(i.representedObject as? String ?? "")
        case #selector(hideApp(_:)), #selector(watch(_:)): return false
        default: return i.action != nil
        }
    }
    @objc func enterLicense() {
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 360, height: 24))
        field.stringValue = NSPasteboard.general.string(forType: .string).flatMap { licenseName($0) == nil ? nil : $0 } ?? ""
        guard ask(L("Lizenz eingeben", "Enter license"), L("Schlüssel kopieren, dann steht er hier schon drin.", "Copy the key first and it is filled in."), ["OK", L("Abbrechen", "Cancel")], field: field) else { return }
        if licenseName(field.stringValue) == nil { _ = ask(L("Schlüssel ungültig", "Invalid key"), "", ["OK"]); return }
        prefs.set(field.stringValue, forKey: "license"); licensee = licenseName(field.stringValue)
        settingsWindow?.close(); rebuild()
    }
    @objc func buy() {
        if let url = URL(string: info("GlasnostShop")), url.scheme == "https" { NSWorkspace.shared.open(url) }
        else { _ = ask(L("Noch kein Shop eingerichtet", "No shop configured yet"), "", ["OK"]) }
    }

    // Update von GitHub: nur mit gültiger Signatur und höherer Version
    @objc func checkUpdate() {
        let repo = info("GlasnostRepo")
        func say(_ t: String) { DispatchQueue.main.async { _ = ask(t, "", ["OK"]) } }
        guard !repo.isEmpty, let api = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else { return say(L("Kein GitHub-Projekt eingerichtet", "No GitHub project configured")) }
        URLSession.shared.dataTask(with: api) { data, _, _ in
            guard let d = data, let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let tag = j["tag_name"] as? String,
                  let assets = j["assets"] as? [[String: Any]] else { return say(L("Keine Version gefunden", "No release found")) }
            let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
            if version.compare(appVersion, options: .numeric) != .orderedDescending { return say(L("Glasnost ist aktuell", "Glasnost is up to date")) }
            func url(_ name: String) -> URL? { (assets.first { $0["name"] as? String == name }?["browser_download_url"] as? String).flatMap { URL(string: $0) } }
            let name = "Glasnost_\(version).zip"
            guard let zipURL = url(name), let sigURL = url(name + ".sig") else { return say(L("Release ist unvollständig", "Release is incomplete")) }
            DispatchQueue.main.async {
                guard ask("Glasnost \(version)", L("Neue Version herunterladen und installieren?", "Download and install the new version?"), [L("Installieren", "Install"), L("Später", "Later")]) else { return }
                DispatchQueue.global().async {
                    guard let zip = try? Data(contentsOf: zipURL), let sig = try? Data(contentsOf: sigURL),
                          publicKey()?.isValidSignature(sig, for: zip) == true else { return say(L("Signatur ungültig, nichts installiert", "Invalid signature, nothing installed")) }
                    DispatchQueue.main.async { self.install(zip, version) }
                }
            }
        }.resume()
    }
    func install(_ zip: Data, _ version: String) {
        let fm = FileManager.default, dir = fm.temporaryDirectory.appendingPathComponent("glasnost-" + UUID().uuidString)
        let file = dir.appendingPathComponent("update.zip"), new = dir.appendingPathComponent("Glasnost.app"), target = Bundle.main.bundleURL
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true); try zip.write(to: file)
            let unzip = try Process.run(URL(fileURLWithPath: "/usr/bin/ditto"), arguments: ["-x", "-k", file.path, dir.path])
            unzip.waitUntilExit()
            guard Bundle(url: new)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == version else { throw CocoaError(.fileReadCorruptFile) }
            do { _ = try fm.replaceItemAt(target, withItemAt: new) }
            catch { // z. B. per Installer als root abgelegt: von Hand ziehen lassen
                NSWorkspace.shared.activateFileViewerSelecting([new])
                _ = ask(L("Bitte von Hand ersetzen", "Please replace manually"), L("Ziehe die neue Glasnost.app in den Programme-Ordner.", "Drag the new Glasnost.app into Applications."), ["OK"])
                return
            }
            _ = try Process.run(URL(fileURLWithPath: "/bin/sh"), arguments: ["-c", "sleep 1; /usr/bin/open \"$0\"", target.path])
            NSApp.terminate(nil)
        } catch { _ = ask(L("Update fehlgeschlagen", "Update failed"), error.localizedDescription, ["OK"]) }
    }
}
