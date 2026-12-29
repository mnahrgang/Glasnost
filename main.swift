import Cocoa
import ServiceManagement
import QuartzCore

struct Geo: Codable { let lat: Double; let lon: Double; let city: String; let cc: String; var org = "" }
struct Link: Hashable { let app: String; let ip: String; let id: String; let bytesIn: Int; let bytesOut: Int; var port = 0, inbound80 = false }
struct Target { let app: String; let geo: Geo; let up: Double; let down: Double; var sent = 0, received = 0, malicious = false, score = 0; var reasons: [String] = []; var port = 0 }

func rgb(_ h: Int, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat(h >> 16 & 255)/255, green: CGFloat(h >> 8 & 255)/255, blue: CGFloat(h & 255)/255, alpha: a)
}
func color(_ app: String) -> Int { theme.apps[app.unicodeScalars.reduce(0) { $0 + Int($1.value) } % theme.apps.count] }

// Miller-Projektion, Ausschnitt 84° N bis 58° S
func miller(_ lat: Double) -> Double { 1.25 * log(tan(.pi/4 + 0.4 * lat * .pi/180)) }
func project(_ lon: Double, _ lat: Double, _ s: CGSize) -> CGPoint {
    let top = miller(84), bottom = miller(-58)
    let k = min(Double(s.width) / (2 * .pi), Double(s.height) / (top - bottom))
    return CGPoint(x: Double(s.width)/2 + k * lon * .pi/180,
                   y: Double(s.height)/2 + k * (miller(lat) - (top + bottom)/2))
}

let features: [[String: Any]] = {
    guard let u = Bundle.main.url(forResource: "world", withExtension: "geojson"),
          let d = try? Data(contentsOf: u),
          let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return [] }
    return j["features"] as? [[String: Any]] ?? []
}()

func drawMap(_ size: CGSize, _ scale: CGFloat, center: CGPoint? = nil, lens d: CGFloat = 0, zoom: CGFloat = 1) -> CGImage? {
    let space = CGColorSpaceCreateDeviceRGB()
    guard let c = CGContext(data: nil, width: Int((center == nil ? size.width : d)*scale), height: Int((center == nil ? size.height : d)*scale), bitsPerComponent: 8,
        bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    c.scaleBy(x: scale, y: scale)
    if let p = center {
        c.translateBy(x: d/2, y: d/2); c.scaleBy(x: zoom, y: zoom); c.translateBy(x: -p.x, y: -p.y)
    }
    let mid = CGPoint(x: size.width/2, y: size.height/2)
    if let g = CGGradient(colorsSpace: space, colors: [rgb(theme.sea), rgb(0x040406)] as CFArray, locations: [0, 1]) {
        c.drawRadialGradient(g, startCenter: mid, startRadius: 0, endCenter: mid, endRadius: size.width*0.65, options: .drawsAfterEndLocation)
    }
    c.setStrokeColor(rgb(0x6F94C9, 0.08)); c.setLineWidth(0.5)
    for lon in stride(from: -180.0, through: 180, by: 30) {
        c.move(to: project(lon, -58, size)); c.addLine(to: project(lon, 84, size))
    }
    for lat in stride(from: -30.0, through: 60, by: 30) {
        c.move(to: project(-180, lat, size)); c.addLine(to: project(180, lat, size))
    }
    c.strokePath()
    for f in features {
        guard let g = f["geometry"] as? [String: Any], let coords = g["coordinates"] as? [Any],
              let p = f["properties"] as? [String: Any], p["ADM0_A3"] as? String != "ATA" else { continue }
        let polys: [Any] = g["type"] as? String == "Polygon" ? [coords] : coords
        let path = CGMutablePath()
        for poly in polys {
            for ring in (poly as? [[[Double]]]) ?? [] {
                path.addLines(between: ring.map { project($0[0], $0[1], size) }); path.closeSubpath()
            }
        }
        let tone = theme.land[(p["MAPCOLOR7"] as? Int ?? 0) % 4]
        c.addPath(path); c.setFillColor(rgb(tone)); c.fillPath(using: .evenOdd)
        c.addPath(path); c.setStrokeColor(rgb(theme.line, 0.55)); c.setLineWidth(0.6); c.strokePath()
    }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
    for f in features where on("names") {
        guard let p = f["properties"] as? [String: Any], let x = p["LABEL_X"] as? Double, let y = p["LABEL_Y"] as? Double,
              let rank = p["LABELRANK"] as? Int, rank <= 4, p["ADM0_A3"] as? String != "ATA" else { continue }
        let name = (p[lang == 1 ? "NAME_EN" : "NAME_DE"] as? String ?? p["NAME"] as? String ?? "") as NSString
        let attr: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: rank <= 2 ? 10 : 8, weight: .light),
            .foregroundColor: NSColor(white: 0.85, alpha: 0.6), .kern: 0.6]
        let at = project(x, y, size), w = name.size(withAttributes: attr)
        name.draw(at: CGPoint(x: at.x - w.width/2, y: at.y - w.height/2), withAttributes: attr)
    }
    NSGraphicsContext.restoreGraphicsState()
    return c.makeImage()
}

func isPublic(_ ip: String) -> Bool {
    if ip.contains(":") { return ip.hasPrefix("2") || ip.hasPrefix("3") }
    let p = ip.split(separator: ".").compactMap { Int($0) }
    guard p.count == 4, p[0] != 0, p[0] != 10, p[0] != 127, p[0] < 224 else { return false }
    return !(p[0] == 192 && p[1] == 168) && !(p[0] == 172 && (16...31).contains(p[1]))
        && !(p[0] == 169 && p[1] == 254) && !(p[0] == 100 && (64...127).contains(p[1]))
}

// nettop liefert je Verbindung die bisher empfangenen und gesendeten Bytes
func connections() -> [Link] {
    let task = Process(), pipe = Pipe()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/nettop")
    task.arguments = ["-L", "1", "-x", "-n", "-m", "tcp", "-J", "bytes_in,bytes_out"]
    task.standardOutput = pipe
    task.standardError = FileHandle.nullDevice
    guard (try? task.run()) != nil else { return [] }
    let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    task.waitUntilExit()
    var app = "?", iIn = -1, iOut = -1, result: [Link] = []
    for line in out.split(separator: "\n") {
        let f = line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        if let i = f.firstIndex(of: "bytes_in"), let o = f.firstIndex(of: "bytes_out") { iIn = i; iOut = o; continue }
        guard iIn > 0, iOut > 0, f.count > max(iIn, iOut) else { continue }
        let name = f[iIn - 1]
        if let arrow = name.range(of: "<->") {
            let remote = String(name[arrow.upperBound...])
            // IPv4 trennt den Port mit ":", IPv6 mit "."
            guard let sep = remote.lastIndex(of: name.hasPrefix("tcp6") ? "." : ":") else { continue }
            let ip = String(remote[..<sep])
            let six = name.hasPrefix("tcp6")
            let local = name[..<arrow.lowerBound]
            let localPort = Int(local.split(separator: six ? "." : ":").last ?? "") ?? 0
            let inbound80 = (localPort == 80 || localPort == 443) && !ip.hasPrefix("127.") && ip != "::1" && ip != "*"
            if isPublic(ip) || inbound80 { result.append(Link(app: app, ip: ip, id: app + name, bytesIn: Int(f[iIn]) ?? 0, bytesOut: Int(f[iOut]) ?? 0, port: inbound80 ? localPort : Int(remote[remote.index(after: sep)...]) ?? 0, inbound80: inbound80)) }
        } else if let dot = name.lastIndex(of: "."), let pid = Int32(name[name.index(after: dot)...]) {
            app = NSRunningApplication(processIdentifier: pid)?.localizedName ?? String(name[..<dot])
        }
    }
    return result
}

final class Screen {
    let window: NSWindow, size: CGSize, scale: CGFloat
    let shade = CALayer(), mask = CALayer(), arcs = CALayer(), legend = CATextLayer(), red = CALayer()
    var marked = Set<String>()
    let lens = CALayer()
    var home: Geo?, lensAt: CGPoint?, lensDrawn = Date.distantPast
    let tip = CALayer(), tipText = CATextLayer()
    var points: [(at: CGPoint, target: Target)] = []
    var shown: [String: CALayer] = [:]
    init(_ s: NSScreen) {
        size = s.frame.size; scale = s.backingScaleFactor
        window = NSWindow(contentRect: s.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        window.ignoresMouseEvents = true; window.isReleasedWhenClosed = false
        let view = NSView(frame: CGRect(origin: .zero, size: size)), root = CALayer()
        root.contents = drawMap(size, scale)
        view.layer = root; view.wantsLayer = true
        if on("night") {
            shade.frame = view.bounds; shade.opacity = [0.15, 0.28, 0.5][choice("dim", 1)]; mask.frame = view.bounds
            root.addSublayer(shade)
            if on("lights") { let lights = cityLights(size, scale); lights.mask = mask; root.addSublayer(lights) }
            sun()
        }
        legend.frame = CGRect(x: 28, y: 30, width: 620, height: 420)
        legend.contentsScale = scale; legend.isWrapped = true; legend.isHidden = !on("legend")
        root.addSublayer(red); root.addSublayer(arcs); root.addSublayer(legend)
        tip.isHidden = true; tip.zPosition = 10
        tipText.contentsScale = scale; tipText.isWrapped = true; tip.addSublayer(tipText)
        tip.backgroundColor = rgb(0x050A14, 0.92); tip.borderColor = rgb(0x9DB8E8, 0.6); tip.borderWidth = 1; tip.cornerRadius = 8
        root.addSublayer(tip)
        let version = CATextLayer()
        version.string = "Glasnost " + appVersion; version.fontSize = 11; version.contentsScale = scale
        version.foregroundColor = rgb(0xC9DAF2, 0.6); version.alignmentMode = .right
        version.frame = CGRect(x: size.width - 200, y: 90, width: 180, height: 16)
        root.addSublayer(version)
        lens.isHidden = true; lens.zPosition = 9; lens.masksToBounds = true
        lens.borderWidth = 3; lens.borderColor = rgb(0xC9DAF2, 0.95)
        root.addSublayer(lens)
        window.contentView = view
        window.setFrame(s.frame, display: true); window.orderFront(nil)
    }
    func mark(_ bad: Set<String>) {
        if bad == marked { return }
        marked = bad
        red.sublayers = bad.map { cc -> CALayer in
            let l = shape(countryPath(cc, size), 0xFF2030, 1.5, 0.9)
            l.fillColor = rgb(0xFF2030, 0.4)
            return l
        }
    }
    // Zeigt Stadt und Prozesse, wenn der Mauszeiger auf einem Endpunkt steht
    // 10 cm Durchmesser anhand der echten Bildschirmgröße
    var lensSize: CGFloat {
        let id = window.screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? CGMainDisplayID()
        let mm = CGDisplayScreenSize(id).width
        return mm > 0 ? 100 * size.width / mm : 480
    }
    func drawLens(_ p: CGPoint) {
        if let old = lensAt, hypot(old.x - p.x, old.y - p.y) < 1, Date().timeIntervalSince(lensDrawn) < 1 { return }
        lensAt = p; lensDrawn = Date()
        let d = lensSize, zoom: CGFloat = 3
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        lens.frame = CGRect(x: p.x - d/2, y: p.y - d/2, width: d, height: d); lens.cornerRadius = d/2
        lens.contents = drawMap(size, scale, center: p, lens: d, zoom: zoom)
        lens.sublayers = nil
        lens.isHidden = false
        func inside(_ q: CGPoint) -> CGPoint { CGPoint(x: d/2 + (q.x - p.x) * zoom, y: d/2 + (q.y - p.y) * zoom) }
        var named = Set<String>()
        for point in points {
            let t = point.target, q = inside(point.at), hex = on("heat") ? heatColor(t.score) : color(t.app)
            if let h = home {
                let a = project(h.lon, h.lat, size), b = point.at
                let control = CGPoint(x: (a.x+b.x)/2, y: min((a.y+b.y)/2 + hypot(b.x - a.x, b.y - a.y) * 0.3, size.height - 20))
                let path = CGMutablePath()
                path.move(to: inside(a)); path.addQuadCurve(to: q, control: inside(control))
                lens.addSublayer(shape(path, hex, 1.5, 0.8))
            }
            if hypot(q.x - d/2, q.y - d/2) > d/2 { continue }
            lens.addSublayer(shape(ring(q, 4), hex, 2, 1))
            let text = "\(t.geo.city) · \(t.app)"
            if named.count < 20 && named.insert(text).inserted {
                let l = CATextLayer()
                l.string = text; l.fontSize = 10; l.contentsScale = scale; l.foregroundColor = rgb(0xFFFFFF)
                l.shadowOpacity = 1; l.shadowRadius = 2; l.shadowOffset = .zero
                l.frame = CGRect(x: q.x + 7, y: q.y - 7 - CGFloat(named.count % 3) * 11, width: 220, height: 14)
                lens.addSublayer(l)
            }
        }
    }
    func closeLens() { lens.isHidden = true; lensAt = nil }

    func hover(_ mouse: CGPoint) {
        let p = CGPoint(x: mouse.x - window.frame.minX, y: mouse.y - window.frame.minY)
        let near = points.filter { hypot($0.at.x - p.x, $0.at.y - p.y) < 10 }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        tip.isHidden = near.isEmpty || !lens.isHidden
        if tip.isHidden { return }
        var lines: [String] = []
        for (city, list) in Dictionary(grouping: near, by: { "\($0.target.geo.city) (\($0.target.geo.cc))" }).sorted(by: { $0.key < $1.key }) {
            lines.append(city)
            for app in Set(list.map { $0.target.app }).sorted() {
                let orgs = Set(list.filter { $0.target.app == app }.map { $0.target.geo.org }).subtracting([""]).sorted()
                lines.append("  " + app + (orgs.isEmpty ? "" : " · " + orgs.joined(separator: ", ")))
                if let t = list.filter({ $0.target.app == app }).map({ $0.target }).max(by: { $0.score < $1.score }) {
                    lines.append("    " + L("Verdacht", "Suspicion") + " \(t.score)/100" + (t.reasons.isEmpty ? "" : ": " + t.reasons.joined(separator: ", ")))
                    lines.append(String(format: "    ↑ %.1f MB   ↓ %.1f MB", Double(t.sent) / 1_048_576, Double(t.received) / 1_048_576))
                }
            }
        }
        let text = NSAttributedString(string: lines.prefix(14).joined(separator: "\n"),
            attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.white])
        let box = text.boundingRect(with: CGSize(width: 340, height: 400), options: .usesLineFragmentOrigin).size
        let padX: CGFloat = 14, padY: CGFloat = 10
        let w = ceil(box.width) + 2 * padX + 2, h = ceil(box.height) + 2 * padY
        tipText.string = text
        tipText.frame = CGRect(x: padX, y: padY, width: w - 2 * padX, height: h - 2 * padY)
        tip.frame = CGRect(x: min(p.x + 14, size.width - w - 8), y: max(min(p.y + 14, size.height - h - 30), 8), width: w, height: h)
    }
    func sun() { if on("night") { let i = night(size); shade.contents = i; mask.contents = i } }

    func shape(_ path: CGPath, _ hex: Int, _ width: CGFloat, _ alpha: CGFloat) -> CAShapeLayer {
        let l = CAShapeLayer()
        l.path = path; l.fillColor = nil; l.strokeColor = rgb(hex, alpha); l.lineWidth = width; l.lineCap = .round
        l.shadowColor = rgb(hex); l.shadowOpacity = 1; l.shadowRadius = 7; l.shadowOffset = .zero; l.contentsScale = scale
        return l
    }
    func ring(_ at: CGPoint, _ r: CGFloat) -> CGPath { CGPath(ellipseIn: CGRect(x: at.x-r, y: at.y-r, width: 2*r, height: 2*r), transform: nil) }

    // kind: 0 ruhend, 1 senden, 2 empfangen; level: Datenmenge 0...2
    func arc(_ from: Geo, _ to: Geo, _ hex: Int, _ kind: Int, _ level: Int, _ pace: Int) -> CALayer {
        let a = project(from.lon, from.lat, size), b = project(to.lon, to.lat, size)
        let lift = hypot(b.x - a.x, b.y - a.y) * 0.3
        let path = CGMutablePath()
        path.move(to: a)
        path.addQuadCurve(to: b, control: CGPoint(x: (a.x+b.x)/2, y: min((a.y+b.y)/2 + lift, size.height - 20)))
        let group = CALayer()
        group.addSublayer(shape(path, hex, 1, kind > 0 ? 0.35 : 0.2))
        if kind > 0 {
            // Senden in App-Farbe, Empfangen hell zurück; Länge und Breite nach Datenmenge.
            let back = kind == 2, tailLength = [0.04, 0.09, 0.17, 0.3, 0.45][level]
            let widths: [CGFloat] = [1.4, 2.2, 3.2, 4.6, 6.5], factors: [CGFloat] = [0.6, 1, 1.6]
            let base = widths[level], factor = factors[choice("width", 1)]
            let pulse = shape(path, back ? (on("heat") ? pale(hex) : inColors[choice("incolor", 0)].hex) : hex, base * factor, 1)
            pulse.strokeStart = 0; pulse.strokeEnd = 0
            let head = CABasicAnimation(keyPath: back ? "strokeStart" : "strokeEnd"), tail = CABasicAnimation(keyPath: back ? "strokeEnd" : "strokeStart")
            head.fromValue = back ? 1.0 : 0.0; head.toValue = back ? -tailLength : 1 + tailLength
            tail.fromValue = back ? 1 + tailLength : -tailLength; tail.toValue = back ? 0.0 : 1.0
            let paces: [Double] = [3.6, 2.8, 2.1, 1.5, 1.0], speeds: [Double] = [1.8, 1, 0.55]
            let run = CAAnimationGroup()
            run.animations = [head, tail]; run.duration = paces[pace] * speeds[choice("speed", 1)]; run.repeatCount = .infinity
            run.timeOffset = Double.random(in: 0..<run.duration)
            pulse.add(run, forKey: "flow")
            group.addSublayer(pulse)
        }
        group.addSublayer(shape(ring(b, 2.5), hex, 2, 1))
        return group
    }

    func crosshair(_ from: Geo, _ to: Geo, atEnd: Bool = false) -> CALayer {
        let a = project(from.lon, from.lat, size), b = project(to.lon, to.lat, size)
        // gleicher Bogen wie in arc()
        let c = CGPoint(x: (a.x+b.x)/2, y: min((a.y+b.y)/2 + hypot(b.x - a.x, b.y - a.y) * 0.3, size.height - 20))
        let path = CGMutablePath()
        path.move(to: a); path.addQuadCurve(to: b, control: c)
        let m = atEnd ? b : CGPoint(x: 0.25*a.x + 0.5*c.x + 0.25*b.x, y: 0.25*a.y + 0.5*c.y + 0.25*b.y)
        let cross = CGMutablePath()
        cross.addPath(ring(m, 9))
        let ticks: [(CGFloat, CGFloat)] = [(1, 0), (-1, 0), (0, 1), (0, -1)]
        for (dx, dy) in ticks {
            cross.move(to: CGPoint(x: m.x + 4*dx, y: m.y + 4*dy))
            cross.addLine(to: CGPoint(x: m.x + 15*dx, y: m.y + 15*dy))
        }
        let group = CALayer(), line = shape(path, 0xFF2030, 1.5, 0.9)
        line.lineDashPattern = [6, 5]
        group.zPosition = 9
        group.addSublayer(line); group.addSublayer(shape(cross, 0xFF2030, 2, 1))
        return group
    }

    // Gelb blitzender Bogen für eingehende Zugriffe auf Port 80 und 443
    func flash(_ from: Geo, _ to: Geo, _ hex: Int = 0xFFE600) -> CALayer {
        let a = project(from.lon, from.lat, size), b = project(to.lon, to.lat, size)
        let path = CGMutablePath()
        path.move(to: a)
        path.addQuadCurve(to: b, control: CGPoint(x: (a.x+b.x)/2, y: min((a.y+b.y)/2 + hypot(b.x - a.x, b.y - a.y) * 0.3, size.height - 20)))
        let l = shape(path, hex, 4.5, 1)
        l.zPosition = 8; l.shadowRadius = 14
        let blink = CAKeyframeAnimation(keyPath: "opacity")
        blink.values = [1, 0.1, 1, 0.1, 0.1]; blink.keyTimes = [0, 0.1, 0.2, 0.35, 1]
        blink.duration = 0.9; blink.repeatCount = .infinity
        l.add(blink, forKey: "flash")
        return l
    }

    func update(home: Geo, targets: [Target], alerts: [String: Date], threats: [String], knocks: [(geo: Geo?, text: String)]) {
        self.home = home
        points = targets.map { (project($0.geo.lon, $0.geo.lat, size), $0) }
        var wanted: [String: () -> CALayer] = [:]
        for (place, list) in Dictionary(grouping: targets, by: { "\($0.app)|\($0.geo.city)|\($0.geo.cc)" }).prefix(80) {
            let t = list[0], hex = on("heat") ? heatColor(list.map { $0.score }.max() ?? 0) : color(t.app)
            let up = list.reduce(0) { $0 + $1.up }, down = list.reduce(0) { $0 + $1.down }
            for (kind, rate) in [(1, up), (2, down), (0, up + down == 0 ? 1.0 : 0)] where rate > 0 {
                let amount = kind == 2 ? t.received : t.sent
                let level = on("lengthauto") ? min(max(Int(log10(Double(max(amount, 1)))) - 4, 0), 4) : 2
                let pace = on("paceauto") ? min(max(Int(log10(max(rate, 1))) - 2, 0), 4) : 2 // Tempo nach aktueller Datenrate
                wanted["\(place)|\(kind)|\(level)|\(pace)|\(hex)"] = { self.arc(home, t.geo, hex, kind, level, pace) }
            }
        }
        for t in targets where watched.contains(t.geo.cc) {
            wanted["X|\(t.geo.cc)|\(t.geo.city)"] = { self.crosshair(home, t.geo) }
        }
        for k in knocks {
            guard let g = k.geo else { continue }
            wanted["K|\(g.cc)|\(g.city)"] = { self.flash(home, g) }
        }
        for t in targets where t.score >= 80 {
            wanted["S|\(t.geo.cc)|\(t.geo.city)"] = { self.flash(home, t.geo, 0xFF2030) }
        }
        for t in targets where t.malicious {
            wanted["M|\(t.geo.cc)|\(t.geo.city)"] = {
                let l = self.crosshair(home, t.geo, atEnd: true); l.zPosition = 10; return l
            }
        }
        for t in targets {
            guard alerts[t.app] != nil || alerts[t.geo.cc] != nil else { continue }
            wanted["!|\(t.geo.cc)|\(t.geo.city)"] = {
                let l = self.shape(self.ring(project(t.geo.lon, t.geo.lat, self.size), 14), 0x30E060, 3, 1)
                let blink = CABasicAnimation(keyPath: "opacity")
                blink.fromValue = 1; blink.toValue = 0.1; blink.duration = 0.5; blink.autoreverses = true; blink.repeatCount = .infinity
                l.add(blink, forKey: "blink")
                return l
            }
        }
        for (k, l) in shown where wanted[k] == nil { l.removeFromSuperlayer(); shown[k] = nil }
        for (k, make) in wanted where shown[k] == nil { let l = make(); arcs.addSublayer(l); shown[k] = l }

        let text = NSMutableAttributedString(), font = NSFont.systemFont(ofSize: 12)
        func add(_ s: String, _ c: NSColor) { text.append(NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: c])) }
        if !alerts.isEmpty { add(L("Neu", "New") + ": \(alerts.keys.sorted().joined(separator: ", "))\n", .systemGreen) }
        let apps = Dictionary(grouping: targets, by: { $0.app }).map { (name: $0.key, list: $0.value,
            up: $0.value.reduce(0) { $0 + $1.up } / 1024, down: $0.value.reduce(0) { $0 + $1.down } / 1024) }
        for a in apps.sorted(by: { $0.up + $0.down > $1.up + $1.down }).prefix(10) {
            add("● ", NSColor(cgColor: rgb(on("heat") ? heatColor(a.list.map { $0.score }.max() ?? 0) : color(a.name)))!)
            let where_ = Set(a.list.map { "\($0.geo.city) (\($0.geo.cc))" }).sorted().prefix(2).joined(separator: ", ")
            add(String(format: "%@  ↑ %.1f  ↓ %.1f KB/s  ", a.name, a.up, a.down) + where_ + "\n", NSColor(white: 0.85, alpha: 0.85))
        }
        if !threats.isEmpty {
            add("\n" + L("Bösartige Ziele", "Malicious destinations") + "\n", .systemRed)
            for line in threats.prefix(5) { add("⌖ " + line + "\n", .systemRed) }
        }
        if !knocks.isEmpty {
            add("\n" + L("Eingehend auf Port 80/443", "Incoming on port 80/443") + "\n", .systemYellow)
            for k in knocks.prefix(3) { add("⚡ " + k.text + "\n", .systemYellow) }
        }
        legend.string = text
    }
}

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var screens: [Screen] = [], item: NSStatusItem!, home: Geo?, busy = false
    var cache: [String: Geo] = [:], last: [String: (Int, Int)] = [:], lastTime: Date?
    var rates: [String: (up: Double, down: Double, seen: Date)] = [:]
    var bad: [String: Date] = [:], logged = Set<String>()
    var threats: [String: (text: String, seen: Date)] = [:]
    var knocks: [String: (geo: Geo?, text: String, seen: Date)] = [:]
    var volume: [String: (sent: Int, received: Int)] = [:]
    var alerts: [String: Date] = [:], apps = Set<String>(), activity: NSObjectProtocol?
    let started = Date()
    var hidden: Set<String> { Set(locked("hidden") ? [] : prefs.stringArray(forKey: "hidden") ?? []) }

    func applicationDidFinishLaunching(_ n: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "GlasnostGlobe"
        item.isVisible = true
        dock()
        item.button?.image = NSImage(systemSymbolName: "globe", accessibilityDescription: "Glasnost")
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"), let icon = NSImage(contentsOf: url) {
            icon.size = NSSize(width: 22, height: 22); item.button?.image = icon
        }
        if item.button?.image == nil { item.button?.title = "🌐" }
        let menu = NSMenu(); menu.delegate = self; item.menu = menu
        rebuild()
        NotificationCenter.default.addObserver(self, selector: #selector(rebuild), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Live-Wallpaper")
        findHome()
        loadFeeds()
        Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { _ in loadFeeds() }
        Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { _ in self.tick() }
        Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
            let mouse = NSEvent.mouseLocation
            // Lupe nur, solange linke und rechte Taste gemeinsam gedrückt sind
            let both = NSEvent.pressedMouseButtons & 3 == 3
            if both && !self.bothDown { self.lensOn = on("lens") && self.onDesktop(mouse) }
            if !both { self.lensOn = false }
            self.bothDown = both
            self.screens.forEach { screen in
                if self.lensOn && screen.window.frame.contains(mouse) {
                    screen.drawLens(CGPoint(x: mouse.x - screen.window.frame.minX, y: mouse.y - screen.window.frame.minY))
                } else { screen.closeLens() }
                screen.hover(mouse)
            }
        }
        Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in
            self.screens.forEach { $0.sun() }
            if self.home == nil { self.findHome() }
        }
    }
    // Zweiter Weg zum Menü: Dock-Symbol und Menü oben links
    var paused = false
    func dock() {
        let show = on("dock")
        NSApp.setActivationPolicy(show ? .regular : .accessory)
        if !show { return }
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns") { NSApp.applicationIconImage = NSImage(contentsOf: url) }
        let main = NSMenu()
        for title in ["Glasnost", L("Einstellungen", "Settings")] {
            let i = NSMenuItem(), m = NSMenu(title: title)
            m.delegate = self; i.submenu = m; main.addItem(i)
        }
        NSApp.mainMenu = main
    }
    @objc func pause() { paused.toggle() }
    @objc func reloadLists() { loadFeeds(force: true) }
    @objc func reset() {
        for k in ["theme", "incolor", "speed", "width", "dim", "lang", "legend", "names", "night", "lights", "dock", "siren", "heat", "lens", "paceauto", "lengthauto", "hidden", "watched"] { prefs.removeObject(forKey: k) }
        cache = [:]; dock(); rebuild()
    }
    var lensOn = false
    // Frei ist der Schreibtisch, wenn dort kein normales Programmfenster liegt
    func onDesktop(_ mouse: CGPoint) -> Bool {
        let p = CGPoint(x: mouse.x, y: (NSScreen.screens.first?.frame.height ?? 0) - mouse.y)
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return !list.contains { w in
            guard w[kCGWindowLayer as String] as? Int == 0, let b = w[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: b as CFDictionary) else { return false }
            return r.contains(p)
        }
    }
    var bothDown = false
    // Einzige Online-Abfrage: der eigene Standort
    func findHome() {
        URLSession.shared.dataTask(with: URL(string: "https://ipwho.is/")!) { d, _, _ in
            guard let d = d, let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                  let lat = j["latitude"] as? Double, let lon = j["longitude"] as? Double else { return }
            DispatchQueue.main.async { self.home = Geo(lat: lat, lon: lon, city: "", cc: "") }
        }.resume()
    }
    @objc func rebuild() { screens.forEach { $0.window.close() }; screens = NSScreen.screens.map { Screen($0) } }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ m: NSMenu, _ title: String, _ action: Selector?, _ value: Any? = nil, _ checked: Bool = false) {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
            i.target = self; i.representedObject = value; i.state = checked ? .on : .off
            m.addItem(i)
        }
        func sub(_ title: String) -> NSMenu {
            let i = NSMenuItem(title: title, action: nil, keyEquivalent: ""), m = NSMenu()
            i.submenu = m; menu.addItem(i); return m
        }
        func options(_ title: String, _ key: String, _ names: [String], _ standard: Int) {
            let m = sub(title)
            for (n, name) in names.enumerated() { add(m, name, #selector(pick), [key, n] as [Any], selected(key, standard) == n) }
        }
        add(menu, "Glasnost " + appVersion, nil)
        add(menu, L("Einstellungen …", "Settings …"), #selector(openSettings))
        add(menu, licensee.map { L("Lizenziert für ", "Licensed to ") + $0 } ?? L("Freie Version", "Free version"), nil)
        if !licensed {
            add(menu, L("Lizenz kaufen …", "Buy license …"), #selector(buy))
            add(menu, L("Lizenz eingeben …", "Enter license …"), #selector(enterLicense))
        }
        add(menu, L("Auf Update prüfen …", "Check for updates …"), #selector(checkUpdate))
        options(L("Sprache", "Language"), "lang", ["Deutsch", "English"], 0)
        options(L("Farbschema", "Color scheme"), "theme", themes.map { $0.name.components(separatedBy: "|")[lang] }, 0)
        options(L("Farbe beim Empfangen", "Receive color"), "incolor", [L("Weiß", "White"), "Gold", L("Mint", "Mint")], 0)
        options(L("Tempo der Strahlen", "Beam speed"), "speed", [L("Ruhig", "Calm"), "Normal", L("Schnell", "Fast"), L("Tempo nach Datenrate", "Speed by data rate")], 1)
        options(L("Stärke der Strahlen", "Beam width"), "width", [L("Fein", "Thin"), "Normal", L("Kräftig", "Bold"), L("Länge nach Datenmenge", "Length by data volume")], 1)
        options(L("Nachtabdunkelung", "Night shading"), "dim", [L("Leicht", "Light"), L("Mittel", "Medium"), L("Stark", "Strong")], 1)
        let view = sub(L("Anzeige", "View"))
        for (title, key) in [(L("Alarmfarbe nach Verdacht", "Alarm color by suspicion"), "heat"), (L("Legende", "Legend"), "legend"), (L("Lupe mit beiden Maustasten", "Magnifier with both buttons"), "lens"), (L("Webserver-Sirene (Port 80/443)", "Web server siren (port 80/443)"), "siren"), (L("Ländernamen", "Country names"), "names"), (L("Tag und Nacht", "Day and night"), "night"), (L("Städtelichter bei Nacht", "City lights"), "lights"), (L("Symbol im Dock", "Dock icon"), "dock")] {
            add(view, title, #selector(toggle), key, on(key))
        }
        let hide = sub(L("Apps ausblenden", "Hide apps"))
        for a in apps.union(hidden).sorted() { add(hide, a, #selector(hideApp), a, hidden.contains(a)) }
        let red = sub(L("Rot markierte Länder", "Countries marked red"))
        for (cc, name) in watchable.sorted(by: { $0.value < $1.value }) { add(red, lang == 1 ? (englishNames[cc] ?? name) : name, #selector(watch), cc, watched.contains(cc)) }
        menu.addItem(.separator())
        add(menu, L("Bedrohungslisten", "Threat lists") + ": \(badIPs.count) IPs", nil)
        add(menu, L("Listen jetzt aktualisieren", "Update lists now"), #selector(reloadLists))
        add(menu, L("Aktualisierung anhalten", "Pause updates"), #selector(pause), nil, paused)
        add(menu, L("Protokoll anzeigen", "Show log"), #selector(showLog))
        add(menu, L("Tagesrückblick …", "Today’s summary …"), #selector(summary))
        add(menu, L("Beim Anmelden starten", "Start at login"), #selector(autostart), nil, SMAppService.mainApp.status == .enabled)
        menu.addItem(.separator())
        add(menu, L("Standardeinstellungen", "Restore defaults"), #selector(reset))
        menu.addItem(withTitle: L("Glasnost beenden", "Quit Glasnost"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }
    @objc func pick(_ i: NSMenuItem) {
        guard let v = i.representedObject as? [Any], let key = v[0] as? String, let n = v[1] as? Int else { return }
        select(key, n)
        if key == "lang" { cache = [:]; dock() }
        rebuild()
    }
    // Erneutes Öffnen der App zeigt das Menü, falls das Symbol keinen Platz in der Leiste hat
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        item.menu?.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        return false
    }
    @objc func toggle(_ i: NSMenuItem) { let k = i.representedObject as! String; prefs.set(!on(k), forKey: k); if k == "dock" { dock() }; rebuild() }
    @objc func hideApp(_ i: NSMenuItem) {
        let a = i.representedObject as! String
        prefs.set(Array(hidden.symmetricDifference([a])), forKey: "hidden")
    }
    @objc func watch(_ i: NSMenuItem) {
        prefs.set(Array(watched.symmetricDifference([i.representedObject as! String])), forKey: "watched")
    }
    @objc func autostart() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch { let a = NSAlert(error: error); a.runModal() }
    }
    var today: String { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return "day-" + f.string(from: Date()) }
    @objc func summary() {
        let stats = prefs.dictionary(forKey: today) as? [String: Double] ?? [:]
        func top(_ prefix: String) -> String {
            stats.filter { $0.key.hasPrefix(prefix) }.sorted { $0.value > $1.value }.prefix(8)
                .map { "\(prefix == "c:" ? region(String($0.key.dropFirst(2))) : String($0.key.dropFirst(2))): " + String(format: "%.1f MB", $0.value / 1_048_576) }.joined(separator: "\n")
        }
        let a = NSAlert(); a.messageText = L("Heute", "Today")
        a.informativeText = L("Länder", "Countries") + "\n\(top("c:"))\n\n" + L("Betreiber", "Providers") + "\n\(top("o:"))\n\nIP-Daten: DB-IP.com (CC BY 4.0)"
        NSApp.activate(ignoringOtherApps: true); a.runModal()
    }
    func tick() {
        if busy || paused { return }
        busy = true
        DispatchQueue.global().async {
            let links = connections()
            DispatchQueue.main.async { self.show(links); self.busy = false }
        }
    }
    func flag(_ name: String, _ key: String) {
        var seen = Set(prefs.stringArray(forKey: key) ?? [])
        if !seen.insert(name).inserted { return }
        prefs.set(Array(seen), forKey: key)
        if Date().timeIntervalSince(started) > 120 { alerts[name] = Date() } // erst nach der Lernphase
    }
    func show(_ links: [Link]) {
        let now = Date(), dt = max(now.timeIntervalSince(lastTime ?? now), 1)
        var stats = prefs.dictionary(forKey: today) as? [String: Double] ?? [:]
        var targets: [Target] = []
        for l in links {
            let old = last[l.id] ?? (lastTime == nil ? (l.bytesIn, l.bytesOut) : (0, 0))
            let din = max(l.bytesIn - old.0, 0), dout = max(l.bytesOut - old.1, 0)
            let up = dout > 500 && dout > din / 10, down = din > 500 && din > dout / 10
            if up || down { rates[l.id] = (up ? Double(dout) / dt : 0, down ? Double(din) / dt : 0, now) }
            if l.inbound80 {
                let g = isPublic(l.ip) ? locate(l.ip) : nil
                let from = g.map { "\($0.city) (\($0.cc))" } ?? L("lokales Netz", "local network")
                if knocks[l.ip] == nil { siren() }
                knocks[l.ip] = (g, "\(l.app): \(from) · \(l.ip) · Port \(l.port)", now)
                if logged.insert("80" + l.id).inserted {
                    writeLog([ISO8601DateFormatter().string(from: now), l.app, l.ip, g?.cc ?? "", g?.city ?? "", g?.org ?? "", "Eingehend Port \(l.port)"])
                }
            }
            if !isPublic(l.ip) { continue }
            if cache[l.ip] == nil { cache[l.ip] = locate(l.ip) }
            guard let g = cache[l.ip] else { continue }
            let feed = badIPs[l.ip]
            if let feed = feed {
                threats[l.app + l.ip] = ("\(l.app): \(g.city) (\(g.cc)) · \(l.ip) · \(feed)", now)
            }
            if watched.contains(g.cc) || feed != nil {
                bad[g.cc] = now
            }
            stats["c:" + g.cc, default: 0] += Double(din + dout)
            stats["o:" + (g.org.isEmpty ? L("Unbekannt", "Unknown") : g.org), default: 0] += Double(din + dout)
            apps.insert(l.app); flag(l.app, "seenApps"); flag(g.cc, "seenCountries")
            let place = "\(l.app)|\(g.city)|\(g.cc)"
            var total = volume[place] ?? (0, 0)
            total.sent += dout; total.received += din; volume[place] = total
            let danger = rate(malicious: feed != nil, cc: g.cc, port: l.port, new: alerts[l.app] != nil || alerts[g.cc] != nil,
                              org: g.org, sent: total.sent, received: total.received).score
            if (watched.contains(g.cc) || feed != nil || danger >= 80) && logged.insert(l.id + "\(danger >= 80)").inserted {
                writeLog([ISO8601DateFormatter().string(from: now), l.app, l.ip, g.cc, g.city, g.org, feed ?? (watched.contains(g.cc) ? "Land" : "Verdacht"), "\(danger)"])
            }
            if !hidden.contains(l.app) || feed != nil { targets.append(Target(app: l.app, geo: g, up: rates[l.id]?.up ?? 0, down: rates[l.id]?.down ?? 0, malicious: feed != nil, port: l.port)) }
        }
        for i in targets.indices {
            let total = volume["\(targets[i].app)|\(targets[i].geo.city)|\(targets[i].geo.cc)"]
            targets[i].sent = total?.sent ?? 0; targets[i].received = total?.received ?? 0
            let t = targets[i]
            let verdict = rate(malicious: t.malicious, cc: t.geo.cc, port: t.port, new: alerts[t.app] != nil || alerts[t.geo.cc] != nil,
                               org: t.geo.org, sent: t.sent, received: t.received)
            targets[i].score = verdict.score; targets[i].reasons = verdict.reasons
        }
        prefs.set(stats, forKey: today)
        last = Dictionary(links.map { ($0.id, ($0.bytesIn, $0.bytesOut)) }, uniquingKeysWith: { a, _ in a })
        lastTime = now
        rates = rates.filter { now.timeIntervalSince($0.value.seen) < 5 }
        alerts = alerts.filter { now.timeIntervalSince($0.value) < 15 }
        bad = bad.filter { now.timeIntervalSince($0.value) < 60 }
        threats = threats.filter { now.timeIntervalSince($0.value.seen) < 600 } // 10 Minuten stehen lassen
        screens.forEach { $0.mark(Set(bad.keys)) }
        knocks = knocks.filter { now.timeIntervalSince($0.value.seen) < 30 }
        if let h = home { screens.forEach { $0.update(home: h, targets: targets, alerts: alerts, threats: threats.values.sorted { $0.seen > $1.seen }.map { $0.text }, knocks: knocks.values.map { ($0.geo, $0.text) }) } }
    }
}

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
