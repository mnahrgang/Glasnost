import Cocoa
import ServiceManagement

let appVersion = "0.9l"
var settingsWindow: NSWindow?, logWindow: NSWindow?

func makeWindow(_ title: String, _ size: NSSize) -> NSWindow {
    let w = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    w.title = title; w.isReleasedWhenClosed = false; w.center()
    return w
}

extension App {
    @objc func openSettings() {
        settingsWindow?.close()
        let w = makeWindow("Glasnost \(appVersion) – " + L("Einstellungen", "Settings"), NSSize(width: 460, height: 790))
        let stack = NSStackView()
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 7
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 20, bottom: 18, right: 20)
        func popup(_ title: String, _ key: String, _ names: [String], _ standard: Int) {
            let p = NSPopUpButton()
            p.addItems(withTitles: names); p.selectItem(at: selected(key, standard))
            p.identifier = NSUserInterfaceItemIdentifier(key); p.target = self; p.action = #selector(popupChanged)
            let label = NSTextField(labelWithString: title)
            label.widthAnchor.constraint(equalToConstant: 170).isActive = true
            p.isEnabled = !locked(key)
            stack.addArrangedSubview(NSStackView(views: [label, p]))
        }
        func check(_ title: String, _ key: String, _ state: Bool, _ action: Selector) {
            let b = NSButton(checkboxWithTitle: title, target: self, action: action)
            b.identifier = NSUserInterfaceItemIdentifier(key); b.state = state ? .on : .off
            b.isEnabled = !locked(action == #selector(countryChanged) ? "watched" : key)
            stack.addArrangedSubview(b)
        }
        popup(L("Sprache", "Language"), "lang", ["Deutsch", "English"], 0)
        popup(L("Farbschema", "Color scheme"), "theme", themes.map { $0.name.components(separatedBy: "|")[lang] }, 0)
        popup(L("Farbe beim Empfangen", "Receive color"), "incolor", [L("Weiß", "White"), "Gold", L("Mint", "Mint")], 0)
        popup(L("Tempo der Strahlen", "Beam speed"), "speed", [L("Ruhig", "Calm"), "Normal", L("Schnell", "Fast"), L("Tempo nach Datenrate", "Speed by data rate")], 1)
        popup(L("Stärke der Strahlen", "Beam width"), "width", [L("Fein", "Thin"), "Normal", L("Kräftig", "Bold"), L("Länge nach Datenmenge", "Length by data volume")], 1)
        popup(L("Nachtabdunkelung", "Night shading"), "dim", [L("Leicht", "Light"), L("Mittel", "Medium"), L("Stark", "Strong")], 1)
        for (title, key) in [(L("Alarmfarbe nach Verdacht", "Alarm color by suspicion"), "heat"), (L("Legende", "Legend"), "legend"),
                             (L("Ländernamen", "Country names"), "names"), (L("Tag und Nacht", "Day and night"), "night"),
                             (L("Städtelichter", "City lights"), "lights"), (L("Lupe mit beiden Maustasten", "Magnifier with both buttons"), "lens"),
                             (L("Symbol im Dock", "Dock icon"), "dock"),
                             (L("Webserver-Sirene (Port 80/443)", "Web server siren (port 80/443)"), "siren")] {
            check(title, key, on(key), #selector(boxChanged))
        }
        check(L("Beim Anmelden starten", "Start at login"), "auto", SMAppService.mainApp.status == .enabled, #selector(autostart))
        stack.addArrangedSubview(NSTextField(labelWithString: L("Rot markierte Länder", "Countries marked red")))
        for (cc, name) in watchable.sorted(by: { $0.value < $1.value }) {
            check(lang == 1 ? (englishNames[cc] ?? name) : name, cc, watched.contains(cc), #selector(countryChanged))
        }
        if !licensed {
            stack.addArrangedSubview(NSTextField(labelWithString: L("Freie Version: Anpassungen sind gesperrt.", "Free version: customizing is locked.")))
            stack.addArrangedSubview(NSStackView(views: [NSButton(title: L("Lizenz kaufen …", "Buy license …"), target: self, action: #selector(buy)),
                                                         NSButton(title: L("Lizenz eingeben …", "Enter license …"), target: self, action: #selector(enterLicense))]))
        }
        stack.addArrangedSubview(NSTextField(labelWithString: " "))
        stack.addArrangedSubview(NSTextField(labelWithString: "(C) 2026 by Hand und Fuß Kommunikationsdesign, mnahrgang"))
        w.contentView = stack
        settingsWindow = w
        NSApp.activate(ignoringOtherApps: true); w.makeKeyAndOrderFront(nil)
    }
    @objc func popupChanged(_ p: NSPopUpButton) {
        let key = p.identifier?.rawValue ?? ""
        select(key, p.indexOfSelectedItem)
        if key == "lang" { cache = [:]; dock(); openSettings() }
        rebuild()
    }
    @objc func boxChanged(_ b: NSButton) {
        let key = b.identifier?.rawValue ?? ""
        prefs.set(b.state == .on, forKey: key)
        if key == "dock" { dock(); NSApp.activate(ignoringOtherApps: true) }
        rebuild()
    }
    @objc func countryChanged(_ b: NSButton) {
        var set = watched
        if b.state == .on { set.insert(b.identifier!.rawValue) } else { set.remove(b.identifier!.rawValue) }
        prefs.set(Array(set), forKey: "watched")
    }

    // Protokoll mit roten Zeilen ab 80 % Gefahr
    @objc func showLog() {
        logWindow?.close()
        let w = makeWindow("Glasnost – " + L("Protokoll (neueste zuerst)", "Log (newest first)"), NSSize(width: 900, height: 480))
        let scroll = NSTextView.scrollableTextView()
        let view = scroll.documentView as! NSTextView
        view.isEditable = false
        let all = ((try? String(contentsOf: logURL, encoding: .utf8)) ?? "").split(separator: "\n").dropFirst()
        let out = NSMutableAttributedString()
        for line in all.suffix(1000).reversed() {
            let f = line.split(separator: ";", omittingEmptySubsequences: false).map(String.init)
            let score = f.count > 7 ? Int(f[7]) ?? 0 : 0
            let text = f.prefix(7).joined(separator: "  |  ") + (score > 0 ? "  |  \(score) %" : "") + "\n"
            out.append(NSAttributedString(string: text, attributes: [.font: NSFont.monospacedSystemFont(ofSize: 11, weight: score >= 80 ? .bold : .regular),
                .foregroundColor: score >= 80 ? NSColor.systemRed : NSColor.labelColor]))
        }
        if out.length == 0 { view.string = L("Noch keine Einträge", "No entries yet") } else { view.textStorage?.setAttributedString(out) }
        w.contentView = scroll
        logWindow = w
        NSApp.activate(ignoringOtherApps: true); w.makeKeyAndOrderFront(nil)
    }
}
