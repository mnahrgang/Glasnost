import Cocoa

let prefs = UserDefaults.standard
func choice(_ k: String, _ standard: Int) -> Int { locked(k) ? standard : min(max(prefs.object(forKey: k) as? Int ?? standard, 0), k == "theme" ? themes.count - 1 : 2) }
let inColors: [(name: String, hex: Int)] = [("Weiß", 0xF4F8FF), ("Gold", 0xFFD166), ("Mint", 0x8CFFC1)]
var lang: Int { prefs.integer(forKey: "lang") }
func L(_ de: String, _ en: String) -> String { lang == 1 ? en : de }
func region(_ cc: String) -> String { Locale(identifier: lang == 1 ? "en_US" : "de_DE").localizedString(forRegionCode: cc) ?? cc }
let englishNames = ["RU": "Russia", "CN": "China", "KP": "North Korea", "IR": "Iran", "BY": "Belarus"]
func on(_ k: String) -> Bool { locked(k) ? true : prefs.object(forKey: k) as? Bool ?? true }
typealias Theme = (name: String, sea: Int, land: [Int], line: Int, apps: [Int])
func hsb(_ h: Double, _ s: CGFloat, _ b: CGFloat) -> Int {
    let c = NSColor(deviceHue: CGFloat((h + 360).truncatingRemainder(dividingBy: 360) / 360), saturation: s, brightness: b, alpha: 1)
    return Int(c.redComponent * 255) << 16 | Int(c.greenComponent * 255) << 8 | Int(c.blueComponent * 255)
}
// Harmonieregeln wie im Farbrad von Adobe Color: Abstände zum Grundton in Grad
func harmony(_ name: String, _ base: Double, _ offsets: [Double]) -> Theme {
    let apps = offsets.enumerated().map { n, o -> Int in
        var h = (base + o + 360).truncatingRemainder(dividingBy: 360)
        if h < 20 || h > 340 { h = 30 } // Rot bleibt dem Alarm vorbehalten
        return hsb(h, n % 2 == 0 ? 0.75 : 0.45, 1)
    }
    return (name, hsb(base, 0.7, 0.2), [0.19, 0.22, 0.25, 0.17].map { hsb(base, 0.55, $0) }, hsb(base, 0.5, 0.72), apps)
}
// Von Hand abgestimmte Schemata (rötlich, Schwarz-Weiß, poppig)
let handPicked: [Theme] = [
        ("Rubin (rötlich)|Ruby (reddish)", 0x2A0A10, [0x2E0F16, 0x36121A, 0x3E151F, 0x270D13], 0xB04A5C, [0xFF9AA8, 0xFFB36B, 0xF4D6C8, 0xFF7FC0]),
    ("Terrakotta (rötlich)|Terracotta (reddish)", 0x2B120B, [0x33180F, 0x3B1C11, 0x432114, 0x2D150D], 0xC2704E, [0xFFC08A, 0xFFE3B0, 0xFF9E6D, 0x9ADBD0]),
    ("Schwarz-Weiß|Black and white", 0x161616, [0x202020, 0x272727, 0x2E2E2E, 0x1B1B1B], 0x8C8C8C, [0xFFFFFF, 0xD0D0D0, 0xA8A8A8]),
    ("Papier (hell auf Schwarz)|Paper (high contrast)", 0x050505, [0x101010, 0x151515, 0x1A1A1A, 0x0C0C0C], 0xE8E8E8, [0xFFFFFF, 0xC8C8C8]),
    ("Neon Pop|Neon pop", 0x16003A, [0x230A52, 0x2C0D63, 0x351074, 0x1D0845], 0xFF3DCB, [0x00F5FF, 0xFFF200, 0x39FF14, 0xFF3DCB]),
    ("Miami (Pop)|Miami (pop)", 0x06303F, [0x0B4152, 0x0E4C5F, 0x11576C, 0x093845], 0x2EF2D0, [0xFF6EC7, 0x2EF2D0, 0xFFB347, 0xB18CFF]),
    ("Bonbon (Pop)|Candy (pop)", 0x34103F, [0x431852, 0x4E1D5F, 0x59226C, 0x3B1447], 0xFF9AD5, [0xFF8AD8, 0x8AE9FF, 0xFFF38A, 0xA8FF9E])]
let themes: [Theme] = [
    harmony("Ozean (analog)|Ocean (analogous)", 215, [-30, -15, 0, 15, 30]),
    harmony("Bernstein (analog)|Amber (analogous)", 35, [-10, 0, 10, 20, 30]),
    harmony("Matrix (monochrom)|Matrix (monochrome)", 135, [0, 0, 0, 0, 0]),
    harmony("Nordlicht (Triade)|Aurora (triad)", 165, [0, 120, 240]),
    harmony("Violett (komplementär)|Violet (complementary)", 260, [0, 180, 20, 200]),
    harmony("Petrol (geteilt komplementär)|Teal (split complementary)", 190, [0, 150, 210]),
    harmony("Indigo (Quadrat)|Indigo (square)", 235, [0, 90, 180, 270]),
    harmony("Graphit (Schattierungen)|Graphite (shades)", 220, [0, 0, 0]),
    harmony("Koralle (zusammengesetzt)|Coral (compound)", 18, [0, 30, 180, 210]),
    harmony("Lagune (doppelt geteilt)|Lagoon (double split)", 185, [0, -30, 30, 150, 210]),
    harmony("Pflaume (analog)|Plum (analogous)", 300, [-30, -15, 0, 15, 30]),
    harmony("Sand (monochrom)|Sand (monochrome)", 45, [0, 0, 0]),
    harmony("Smaragd (Rechteck)|Emerald (rectangle)", 150, [0, 60, 180, 240]),
    harmony("Mitternacht (Triade)|Midnight (triad)", 245, [0, 120, 240])] + handPicked
var theme: Theme { themes[choice("theme", 0)] }

let watchable = ["RU": "Russland", "CN": "China", "KP": "Nordkorea", "IR": "Iran", "BY": "Belarus"]
var watched: Set<String> { Set((locked("watched") ? nil : prefs.stringArray(forKey: "watched")) ?? ["RU", "CN", "IR", "KP"]) }

func countryPath(_ cc: String, _ size: CGSize) -> CGPath {
    let path = CGMutablePath()
    for f in features {
        guard let p = f["properties"] as? [String: Any], p["ISO_A2_EH"] as? String == cc,
              let g = f["geometry"] as? [String: Any], let coords = g["coordinates"] as? [Any] else { continue }
        let polys: [Any] = g["type"] as? String == "Polygon" ? [coords] : coords
        for poly in polys {
            for ring in (poly as? [[[Double]]]) ?? [] {
                path.addLines(between: ring.map { project($0[0], $0[1], size) }); path.closeSubpath()
            }
        }
    }
    return path
}

let logURL: URL = {
    let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Glasnost")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir.appendingPathComponent("protokoll.csv")
}()
func writeLog(_ fields: [String]) {
    if !FileManager.default.fileExists(atPath: logURL.path) {
        try? "Zeit;App;IP;Land;Stadt;Betreiber;Grund;Gefahr\n".write(to: logURL, atomically: true, encoding: .utf8)
    }
    guard let h = try? FileHandle(forWritingTo: logURL) else { return }
    defer { try? h.close() }
    _ = try? h.seekToEnd()
    let line = fields.map { $0.replacingOccurrences(of: ";", with: ",") }.joined(separator: ";") + "\n"
    try? h.write(contentsOf: Data(line.utf8))
}

// Leser für das MMDB-Format
struct MMDB {
    let d: Data; var nodes = 0, bits = 0, version = 6
    init?(_ name: String) {
        guard let u = Bundle.main.url(forResource: name, withExtension: "mmdb"), let data = try? Data(contentsOf: u, options: .mappedIfSafe),
              let m = data.range(of: Data([0xab, 0xcd, 0xef]) + Data("MaxMind.com".utf8), options: .backwards) else { return nil }
        d = data
        var p = m.upperBound
        guard let meta = decode(&p, m.upperBound) as? [String: Any] else { return nil }
        nodes = meta["node_count"] as? Int ?? 0; bits = meta["record_size"] as? Int ?? 0; version = meta["ip_version"] as? Int ?? 6
    }
    func uint(_ p: inout Int, _ n: Int, _ start: Int = 0) -> Int {
        var v = start
        for _ in 0..<n { v = (v &<< 8) | Int(d[p]); p += 1 }
        return v
    }
    func decode(_ p: inout Int, _ base: Int) -> Any {
        let c = Int(d[p]); p += 1
        var type = c >> 5
        if type == 1 {
            let n = (c >> 3) & 3
            var q = base + uint(&p, n + 1, n == 3 ? 0 : c & 7) + [0, 2048, 526336, 0][n]
            return decode(&q, base)
        }
        if type == 0 { type = 7 + Int(d[p]); p += 1 }
        var size = c & 31
        if size >= 29 { let n = size - 28; size = [29, 285, 65821][n - 1] + uint(&p, n) }
        switch type {
        case 2: defer { p += size }; return String(decoding: d[p..<p+size], as: UTF8.self)
        case 3: return Double(bitPattern: UInt64(truncatingIfNeeded: uint(&p, 8)))
        case 7:
            var map: [String: Any] = [:]
            for _ in 0..<size { let k = decode(&p, base) as? String ?? ""; map[k] = decode(&p, base) }
            return map
        case 11: return (0..<size).map { _ in decode(&p, base) }
        case 14: return size != 0
        case 4, 10, 15: p += size; return 0
        default: return uint(&p, size)
        }
    }
    func lookup(_ ip: String) -> [String: Any]? {
        let text = String(ip.split(separator: "%").first ?? "")
        var v4 = in_addr(), v6 = in6_addr(), bytes: [UInt8]
        if inet_pton(AF_INET, text, &v4) == 1 {
            bytes = withUnsafeBytes(of: &v4) { Array($0) }
            if version == 6 { bytes = [UInt8](repeating: 0, count: 12) + bytes }
        } else if version == 6, inet_pton(AF_INET6, text, &v6) == 1 {
            bytes = withUnsafeBytes(of: &v6) { Array($0) }
        } else { return nil }
        var node = 0
        for i in 0..<bytes.count * 8 where node < nodes {
            let right = Int(bytes[i / 8] >> (7 - i % 8)) & 1
            var p = node * bits / 4 + right * (bits / 8)
            if bits == 28 {
                p = node * 7 + right * 4
                let high = right == 0 ? Int(d[node * 7 + 3]) >> 4 : Int(d[node * 7 + 3]) & 15
                node = uint(&p, 3, high)
            } else { node = uint(&p, bits / 8) }
        }
        guard node > nodes else { return nil }
        let base = nodes * bits / 4 + 16
        var p = base + node - nodes - 16
        return decode(&p, base) as? [String: Any]
    }
}
let cityDB = MMDB("city"), asnDB = MMDB("asn")
func locate(_ ip: String) -> Geo? {
    guard let r = cityDB?.lookup(ip), let l = r["location"] as? [String: Any],
          let lat = l["latitude"] as? Double, let lon = l["longitude"] as? Double else { return nil }
    let names = (r["city"] as? [String: Any])?["names"] as? [String: Any]
    return Geo(lat: lat, lon: lon, city: (names?[lang == 1 ? "en" : "de"] ?? names?["en"]) as? String ?? "?",
               cc: (r["country"] as? [String: Any])?["iso_code"] as? String ?? "?",
               org: asnDB?.lookup(ip)?["autonomous_system_organization"] as? String ?? "")
}

let cities: [(lat: Double, lon: Double, pop: Double)] = {
    guard let u = Bundle.main.url(forResource: "cities", withExtension: "geojson"), let d = try? Data(contentsOf: u),
          let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let f = j["features"] as? [[String: Any]] else { return [] }
    return f.compactMap { x in
        guard let p = x["properties"] as? [String: Any], let a = p["latitude"] as? Double, let o = p["longitude"] as? Double else { return nil }
        return (a, o, (p["pop_max"] as? NSNumber)?.doubleValue ?? 0)
    }
}()

func cityLights(_ size: CGSize, _ scale: CGFloat) -> CALayer {
    let layer = CALayer(); layer.frame = CGRect(origin: .zero, size: size)
    for c in cities {
        let at = project(c.lon, c.lat, size), r = CGFloat(min(max(log10(max(c.pop, 1)) - 4, 0.4), 3))
        let dot = CALayer()
        dot.frame = CGRect(x: at.x - r/2, y: at.y - r/2, width: r, height: r); dot.cornerRadius = r/2
        dot.backgroundColor = rgb(0xFFD98A, 0.85)
        layer.addSublayer(dot)
    }
    layer.shouldRasterize = true; layer.rasterizationScale = scale
    return layer
}

// Nachtmaske aus dem aktuellen Sonnenstand
func night(_ size: CGSize) -> CGImage? {
    let w = 480, h = Int(480 * size.height / size.width), now = Date()
    var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
    let day = Double(cal.ordinality(of: .day, in: .year, for: now) ?? 1)
    let hour = now.timeIntervalSince(cal.startOfDay(for: now)) / 3600
    let dec = -23.44 * .pi / 180 * cos(2 * .pi * (day + 10) / 365), sun = -15 * (hour - 12) * .pi / 180
    let k = min(Double(size.width) / (2 * .pi), Double(size.height) / (miller(84) - miller(-58)))
    let center = (miller(84) + miller(-58)) / 2
    var px = [UInt8](repeating: 0, count: w * h * 4)
    for row in 0..<h {
        let y = (0.5 - (Double(row) + 0.5) / Double(h)) * Double(size.height) / k + center
        let lat = (atan(exp(y / 1.25)) - .pi / 4) / 0.4
        for col in 0..<w {
            let lon = ((Double(col) + 0.5) / Double(w) - 0.5) * Double(size.width) / k
            if abs(lon) > .pi || lat > 1.47 || lat < -1.02 { continue }
            let cz = sin(lat) * sin(dec) + cos(lat) * cos(dec) * cos(lon - sun)
            px[(row * w + col) * 4 + 3] = UInt8(255 * min(max((0.08 - cz) / 0.2, 0), 1))
        }
    }
    guard let provider = CGDataProvider(data: Data(px) as CFData) else { return nil }
    return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
}

// Bekannte bösartige IPs: Listen werden geladen und nur lokal abgeglichen
let feeds = [("IPsum", "https://raw.githubusercontent.com/stamparm/ipsum/master/levels/3.txt"),
             ("Feodo (Botnetz)", "https://feodotracker.abuse.ch/downloads/ipblocklist.txt")]
var badIPs: [String: String] = [:]
func loadFeeds(force: Bool = false) {
    let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Glasnost")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    for (n, feed) in feeds.enumerated() {
        let file = dir.appendingPathComponent("liste\(n).txt")
        func read() {
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { return }
            for line in text.split(whereSeparator: { $0.isNewline }) where !line.hasPrefix("#") {
                badIPs[line.trimmingCharacters(in: .whitespaces)] = feed.0
            }
        }
        read()
        let attributes = try? FileManager.default.attributesOfItem(atPath: file.path)
        if !force, let age = attributes?[.modificationDate] as? Date, Date().timeIntervalSince(age) < 86400 { continue }
        URLSession.shared.dataTask(with: URL(string: feed.1)!) { data, response, _ in
            guard let data = data, (response as? HTTPURLResponse)?.statusCode == 200 else { return }
            DispatchQueue.main.async { try? data.write(to: file); read() }
        }.resume()
    }
}

// Verdachtswert 0...100: eine grobe Faustregel, keine Schadsoftware-Erkennung
func rate(malicious: Bool, cc: String, port: Int, new: Bool, org: String, sent: Int, received: Int) -> (score: Int, reasons: [String]) {
    var score = 0, reasons: [String] = []
    func add(_ points: Int, _ text: String) { score += points; reasons.append(text) }
    if malicious { add(100, L("IP auf Sperrliste", "IP on blocklist")) }
    if watched.contains(cc) { add(60, L("beobachtetes Land", "watched country")) }
    if [21, 23, 25, 80, 110, 143].contains(port) { add(15, L("meist unverschlüsselter Port ", "usually unencrypted port ") + "\(port)") }
    else if ![22, 53, 123, 443, 465, 587, 853, 993, 995, 3478, 5223, 5228].contains(port) { add(20, L("ungewöhnlicher Port ", "unusual port ") + "\(port)") }
    if new { add(15, L("neu", "new")) }
    if sent > 20_000_000 && sent > 4 * received { add(25, L("großer Upload", "large upload")) }
    if org.isEmpty { add(10, L("Betreiber unbekannt", "unknown provider")) }
    return (min(score, 100), reasons)
}
func heatColor(_ score: Int) -> Int { score < 15 ? 0x2F8CFF : score < 30 ? 0x35D6C8 : score < 50 ? 0xFFD23F : score < 75 ? 0xFF8A2A : 0xFF2A35 }
// helle Variante für die Empfangsrichtung
func pale(_ h: Int) -> Int { [16, 8, 0].reduce(0) { $0 | (((h >> $1 & 255) + 255) / 2) << $1 } }

// Kurze Sirene, höchstens alle 30 Sekunden
var lastSiren = Date.distantPast
let sirenSound = Bundle.main.url(forResource: "alarm", withExtension: "wav").flatMap { NSSound(contentsOf: $0, byReference: false) }
func siren() {
    guard on("siren"), Date().timeIntervalSince(lastSiren) > 30 else { return }
    lastSiren = Date(); sirenSound?.play()
}

// Tempo und Stärke: Eintrag 3 bedeutet "automatisch nach Daten"
let autoKeys = ["speed": "paceauto", "width": "lengthauto"]
func selected(_ key: String, _ standard: Int) -> Int {
    if let auto = autoKeys[key], on(auto) { return 3 }
    return choice(key, standard)
}
func select(_ key: String, _ n: Int) {
    if let auto = autoKeys[key] { prefs.set(n == 3, forKey: auto) }
    prefs.set(autoKeys[key] != nil && n == 3 ? 1 : n, forKey: key)
}
