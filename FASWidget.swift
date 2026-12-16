import WidgetKit
import SwiftUI
import AppIntents
import ActivityKit

// Widget-Erweiterung (ab iOS 17). Welche Widgets eine App bekommt, steuert der Schalter im Projekt:
//   FASW    → App „Fahrgastinfo“: Abfahrten (861: jede Haltestelle einzeln, Linien/Richtung filterbar) + Live-Aktivität Reisebegleiter (858)
//   LAGEW   → App „Leitstelle“: Lage auf einen Blick (862)
//   NURLIVE → Fahrerterminal-Apps: nur Live-Aktivität (859)

let W_GROUP = "group.de.ibiscontroll.itcs"
let W_BG = Color(red: 0.06, green: 0.09, blue: 0.16)

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces); if s.hasPrefix("#") { s.removeFirst() }
        if s.count == 3 { s = s.map { "\($0)\($0)" }.joined() }
        let v = UInt64(s, radix: 16) ?? 0x666666
        self.init(red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
    }
}

struct WLinie: View {
    let n: String; let col: String; var gross: CGFloat = 12
    var body: some View {
        Text(n).font(.system(size: gross, weight: .heavy)).foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.6)
            .padding(.horizontal, 5).frame(minWidth: gross * 2.8, minHeight: gross * 1.65).background(RoundedRectangle(cornerRadius: 5).fill(Color(hex: col)))
    }
}

func wUhr(_ z: Date) -> String { let f = DateFormatter(); f.dateFormat = "HH:mm"; return f.string(from: z) }
func wMin(_ z: Date, _ ab: Date) -> String {
    let m = Int((z.timeIntervalSince(ab) / 60).rounded())
    if m <= 0 { return "jetzt" }
    return m < 60 ? "\(m) Min" : wUhr(z)
}
func wVerspaetung(_ dl: Int) -> Color { dl >= 180 ? Color(red: 1, green: 0.45, blue: 0.4) : Color(red: 0.35, green: 0.9, blue: 0.5) }

// =====================================================================================================  Abfahrten (Fahrgastinfo)
#if FASW
struct WDep: Codable { let b: String; let i: Int; let k: Int; let n: String; let col: String?; let d: String?; let p: Double; let r: Double? }
struct WDaten: Codable { let halt: String; let halts: [String]?; let stops: [String: [WDep]]?; let deps: [WDep]?; let c: String; let api: String; let v: String?; let t: Double
    func deps(fuer h: String?) -> (String, [WDep]) {
        if let h = h, let d = stops?[h] { return (h, d) }
        let erst = halts?.first ?? halt
        return (erst, stops?[erst] ?? deps ?? [])
    }
}
struct WRt: Codable { let b: String; let i: Int; let dl: Int?; let nx: Int?; let skip: [Int]? }
struct WLive: Codable { let v: String?; let rt: [WRt]; let cx: [String]? }
struct WZeile: Hashable { let n: String; let col: String; let d: String; let zeit: Date; let live: Bool; let dl: Int }
struct WEintrag: TimelineEntry { let date: Date; let halt: String; let zeilen: [WZeile]; let hinweis: String? }

func wLaden() -> WDaten? {
    guard let d = UserDefaults(suiteName: W_GROUP)?.data(forKey: "fasWidget") else { return nil }
    return try? JSONDecoder().decode(WDaten.self, from: d)
}

func wLive(_ w: WDaten) async -> WLive? {
    guard var u = URLComponents(string: w.api) else { return nil }
    u.queryItems = [URLQueryItem(name: "a", value: "wrt"), URLQueryItem(name: "c", value: w.c)]
    guard let url = u.url else { return nil }
    var r = URLRequest(url: url); r.timeoutInterval = 8; r.cachePolicy = .reloadIgnoringLocalCacheData
    guard let (d, _) = try? await URLSession.shared.data(for: r) else { return nil }
    return try? JSONDecoder().decode(WLive.self, from: d)
}

// Haltestellen, die in der App „Zu meinen iPhone-Widgets“ hinzugefügt wurden
struct HaltEintrag: AppEntity {
    let id: String
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Haltestelle"
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(id)") }
    static var defaultQuery = HaltSuche()
}
struct HaltSuche: EntityQuery {
    func alle() -> [HaltEintrag] { let w = wLaden(); return (w?.halts ?? (w.map { [$0.halt] } ?? [])).filter { !$0.isEmpty }.map { HaltEintrag(id: $0) } }
    func entities(for identifiers: [String]) async throws -> [HaltEintrag] { identifiers.map { HaltEintrag(id: $0) } }
    func suggestedEntities() async throws -> [HaltEintrag] { alle() }
    func defaultResult() async -> HaltEintrag? { alle().first }
}
struct HaltWahl: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Haltestelle"
    static var description = IntentDescription("Welche Haltestelle dieses Widget zeigt. Haltestellen fügst du in der App unter „Widget“ hinzu.")
    @Parameter(title: "Haltestelle") var halt: HaltEintrag?
    @Parameter(title: "Nur Linien", description: "z. B. 302 308 – leer = alle") var linien: String?
    @Parameter(title: "Nur Richtung", description: "Teil des Ziels, z. B. Hattingen – leer = alle") var richtung: String?
}

func wZeilen(_ deps: [WDep], _ w: WDaten, _ live: WLive?, ab: Date, linien: Set<String>, richtung: String) -> [WZeile] {
    var rt: [String: WRt] = [:]; for x in live?.rt ?? [] { rt["\(x.b):\(x.i)"] = x }
    let cx = Set(live?.cx ?? []), alt = Date().timeIntervalSince1970 * 1000 - w.t > 20 * 60 * 1000
    var out: [WZeile] = []
    for x in deps {
        if !linien.isEmpty && !linien.contains(x.n.lowercased()) { continue }
        if !richtung.isEmpty && !(x.d ?? "").lowercased().contains(richtung) { continue }
        let gk = "\(x.b):\(x.i)"; if cx.contains(gk) { continue }
        var ms = x.p, lv = false, dl = 0
        if let r = rt[gk] {
            if let nx = r.nx, nx > x.k { continue }
            if let s = r.skip, s.contains(x.k) { continue }
            if let d = r.dl { dl = max(0, d); ms = x.p + Double(dl) * 1000; lv = true }
        } else if !alt, let rr = x.r { ms = rr; lv = rr != x.p; dl = Int((rr - x.p) / 1000) }
        let z = Date(timeIntervalSince1970: ms / 1000)
        if z < ab.addingTimeInterval(-30) { continue }
        out.append(WZeile(n: x.n, col: x.col ?? "#666666", d: x.d ?? "", zeit: z, live: lv, dl: dl))
    }
    return out.sorted { $0.zeit < $1.zeit }
}

struct WProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> WEintrag {
        WEintrag(date: Date(), halt: "Bochum Hbf", zeilen: [
            WZeile(n: "302", col: "#e2001a", d: "Gelsenkirchen Buer", zeit: Date().addingTimeInterval(120), live: true, dl: 0),
            WZeile(n: "308", col: "#009640", d: "Hattingen Mitte", zeit: Date().addingTimeInterval(420), live: false, dl: 0),
            WZeile(n: "318", col: "#009640", d: "Bochum-Dahlhausen", zeit: Date().addingTimeInterval(780), live: true, dl: 60)], hinweis: nil)
    }
    func filter(_ c: HaltWahl) -> (Set<String>, String) {
        let l = Set((c.linien ?? "").lowercased().split(whereSeparator: { $0 == " " || $0 == "," || $0 == ";" }).map(String.init))
        return (l, (c.richtung ?? "").trimmingCharacters(in: .whitespaces).lowercased())
    }
    func snapshot(for c: HaltWahl, in context: Context) async -> WEintrag {
        guard let w = wLaden() else { return placeholder(in: context) }
        let (h, d) = w.deps(fuer: c.halt?.id), (l, r) = filter(c)
        var live: WLive? = nil; if !context.isPreview { live = await wLive(w) }
        return WEintrag(date: Date(), halt: h, zeilen: wZeilen(d, w, live, ab: Date(), linien: l, richtung: r), hinweis: nil)
    }
    func timeline(for c: HaltWahl, in context: Context) async -> Timeline<WEintrag> {
        let jetzt = Date()
        guard let w = wLaden() else {
            return Timeline(entries: [WEintrag(date: jetzt, halt: "Fahrgastinfo", zeilen: [], hinweis: "In der App eine Haltestelle öffnen → „Widget“ → „Zu meinen iPhone-Widgets“.")], policy: .after(jetzt.addingTimeInterval(30 * 60)))
        }
        let (h, d) = w.deps(fuer: c.halt?.id), (l, r) = filter(c), live = await wLive(w)
        var hinweis: String? = nil
        let vA = (live?.v ?? "").split(separator: ".").first.map(String.init) ?? "", vB = (w.v ?? "").split(separator: ".").first.map(String.init) ?? ""
        if !vA.isEmpty && !vB.isEmpty && vA != vB { hinweis = "Fahrplan geändert – App kurz öffnen" }
        let min0 = Date(timeIntervalSince1970: floor(jetzt.timeIntervalSince1970 / 60) * 60)
        var entries: [WEintrag] = []
        for m in 0..<30 {
            let t = min0.addingTimeInterval(Double(m) * 60), z = wZeilen(d, w, live, ab: t, linien: l, richtung: r)
            var hh = hinweis; if z.isEmpty && hh == nil { hh = jetzt.timeIntervalSince1970 * 1000 - w.t > 8 * 3600 * 1000 ? "App kurz öffnen zum Aktualisieren" : "Zurzeit keine Abfahrt" }
            entries.append(WEintrag(date: t, halt: h, zeilen: z, hinweis: hh))
        }
        return Timeline(entries: entries, policy: .after(jetzt.addingTimeInterval(10 * 60)))
    }
}

func wHaltURL(_ halt: String) -> URL? {
    var u = URLComponents(); u.scheme = "de.ibiscontroll.itcs.fas"; u.host = "halt"; u.queryItems = [URLQueryItem(name: "halt", value: halt)]; return u.url
}

struct WAnsicht: View {
    @Environment(\.widgetFamily) var fam
    let e: WEintrag
    var anzahl: Int { switch fam { case .systemSmall: return 3; case .systemMedium: return 4; case .systemLarge, .systemExtraLarge: return 9; default: return 2 } }
    var body: some View { inhalt.widgetURL(wHaltURL(e.halt)).containerBackground(W_BG, for: .widget) }
    @ViewBuilder var inhalt: some View {
        if fam == .accessoryRectangular { klein } else if fam == .accessoryInline { zeile } else { gross }
    }
    var gross: some View {
        VStack(alignment: .leading, spacing: fam == .systemSmall ? 5 : 6) {
            HStack(spacing: 6) {
                Text("H").font(.system(size: 11, weight: .black)).foregroundColor(Color(red: 0.06, green: 0.3, blue: 0.1))
                    .frame(width: 18, height: 18).background(Circle().fill(Color(red: 1, green: 0.84, blue: 0)))
                Text(e.halt).font(.system(size: 13, weight: .bold)).foregroundColor(.white).lineLimit(1)
                Spacer(minLength: 0)
            }
            if e.zeilen.isEmpty {
                Spacer(minLength: 0)
                Text(e.hinweis ?? "Zurzeit keine Abfahrt").font(.caption).foregroundColor(.white.opacity(0.7))
                Spacer(minLength: 0)
            } else {
                ForEach(Array(e.zeilen.prefix(anzahl).enumerated()), id: \.offset) { _, z in
                    HStack(spacing: 6) {
                        WLinie(n: z.n, col: z.col)
                        if fam != .systemSmall { Text(z.d).font(.system(size: 13)).foregroundColor(.white).lineLimit(1) }
                        Spacer(minLength: 2)
                        Text(wMin(z.zeit, e.date)).font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundColor(z.live ? wVerspaetung(z.dl) : .white)
                    }
                    if fam == .systemSmall { Text(z.d).font(.system(size: 10)).foregroundColor(.white.opacity(0.75)).lineLimit(1).padding(.top, -3) }
                }
                Spacer(minLength: 0)
                if let h = e.hinweis { Text(h).font(.system(size: 9)).foregroundColor(.orange).lineLimit(1) }
            }
        }
    }
    var klein: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(e.halt).font(.system(size: 12, weight: .bold)).lineLimit(1)
            ForEach(Array(e.zeilen.prefix(2).enumerated()), id: \.offset) { _, z in
                HStack(spacing: 4) { Text(z.n).font(.system(size: 12, weight: .heavy)); Text(z.d).font(.system(size: 12)).lineLimit(1); Spacer(minLength: 2); Text(wMin(z.zeit, e.date)).font(.system(size: 12, weight: .semibold)) }
            }
            if e.zeilen.isEmpty { Text(e.hinweis ?? "Keine Abfahrt").font(.system(size: 11)) }
        }
    }
    var zeile: some View {
        Group { if let z = e.zeilen.first { Text("\(z.n) \(z.d) · \(wMin(z.zeit, e.date))") } else { Text(e.halt) } }
    }
}

struct AbfahrtenWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "FASAbfahrten", intent: HaltWahl.self, provider: WProvider()) { e in WAnsicht(e: e) }
            .configurationDisplayName("Abfahrten")
            .description("Nächste Abfahrten einer Haltestelle – live mit Verspätung. Lange drücken → „Widget bearbeiten“ für Haltestelle, Linien, Richtung.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline])
    }
}
#endif

// =====================================================================================================  Lage (Leitstelle)
#if LAGEW
struct LTop: Codable, Hashable { let nr: String; let l: String; let c: String?; let z: String?; let dl: Int }
struct LDaten: Codable { let co: String?; let fz: Int; let spaet: Int; let stark: Int; let umleit: Int; let notruf: Int; let top: [LTop] }
struct LEintrag: TimelineEntry { let date: Date; let d: LDaten?; let fehler: String? }
struct LVerbindung: Codable { let k: String; let c: String; let api: String; let co: String? }

struct LProvider: TimelineProvider {
    func placeholder(in context: Context) -> LEintrag {
        LEintrag(date: Date(), d: LDaten(co: "Bogestra", fz: 42, spaet: 5, stark: 2, umleit: 3, notruf: 0, top: [LTop(nr: "30207", l: "302", c: "#e2001a", z: "Buer", dl: 420)]), fehler: nil)
    }
    func getSnapshot(in context: Context, completion: @escaping (LEintrag) -> Void) {
        if context.isPreview { return completion(placeholder(in: context)) }
        Task { completion(await laden()) }
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<LEintrag>) -> Void) {
        Task { let e = await laden(); completion(Timeline(entries: [e], policy: .after(Date().addingTimeInterval(5 * 60)))) }
    }
    func laden() async -> LEintrag {
        guard let raw = UserDefaults(suiteName: W_GROUP)?.data(forKey: "lageW"), let v = try? JSONDecoder().decode(LVerbindung.self, from: raw) else {
            return LEintrag(date: Date(), d: nil, fehler: "In der Leitstellen-App: Werkzeuge → „iPhone-Widget Lage“ → Verbinden")
        }
        guard var u = URLComponents(string: v.api) else { return LEintrag(date: Date(), d: nil, fehler: "Adresse fehlt") }
        u.queryItems = [URLQueryItem(name: "a", value: "lagew"), URLQueryItem(name: "k", value: v.k)]
        guard let url = u.url else { return LEintrag(date: Date(), d: nil, fehler: "Adresse fehlt") }
        var r = URLRequest(url: url); r.timeoutInterval = 10; r.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (d, resp) = try? await URLSession.shared.data(for: r) else { return LEintrag(date: Date(), d: nil, fehler: "Keine Verbindung") }
        if let h = resp as? HTTPURLResponse, h.statusCode >= 400 {
            let msg = (try? JSONSerialization.jsonObject(with: d) as? [String: Any])?["error"] as? String
            return LEintrag(date: Date(), d: nil, fehler: msg ?? "Fehler \(h.statusCode)")
        }
        return LEintrag(date: Date(), d: try? JSONDecoder().decode(LDaten.self, from: d), fehler: nil)
    }
}

struct LKachel: View {
    let wert: Int; let text: String; let farbe: Color
    var body: some View {
        VStack(spacing: 0) {
            Text("\(wert)").font(.system(size: 22, weight: .heavy)).monospacedDigit().foregroundColor(farbe).minimumScaleFactor(0.6)
            Text(text).font(.system(size: 9, weight: .semibold)).foregroundColor(.white.opacity(0.75)).lineLimit(1).minimumScaleFactor(0.7)
        }.frame(maxWidth: .infinity).padding(.vertical, 4).background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.07)))
    }
}

struct LAnsicht: View {
    @Environment(\.widgetFamily) var fam
    let e: LEintrag
    var body: some View { inhalt.containerBackground(W_BG, for: .widget) }
    @ViewBuilder var inhalt: some View {
        if let d = e.d {
            if fam == .accessoryRectangular {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Lage \(d.co ?? "")").font(.system(size: 12, weight: .bold)).lineLimit(1)
                    Text("🚍 \(d.fz)  ⏱ \(d.spaet)  ⚠ \(d.umleit)" + (d.notruf > 0 ? "  🚨 \(d.notruf)" : "")).font(.system(size: 12))
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    HStack { Text("🖥 Lage").font(.system(size: 13, weight: .bold)).foregroundColor(.white); Text(d.co ?? "").font(.system(size: 11)).foregroundColor(.white.opacity(0.6)).lineLimit(1); Spacer(); Text(wUhr(e.date)).font(.system(size: 10)).foregroundColor(.white.opacity(0.5)) }
                    if d.notruf > 0 { Text("🚨 \(d.notruf) offener Notruf").font(.system(size: 12, weight: .heavy)).foregroundColor(.white).padding(.horizontal, 6).padding(.vertical, 2).background(RoundedRectangle(cornerRadius: 5).fill(Color.red)) }
                    HStack(spacing: 5) {
                        LKachel(wert: d.fz, text: "Fahrzeuge", farbe: .white)
                        LKachel(wert: d.spaet, text: "≥ 3 Min", farbe: d.spaet > 0 ? .orange : .white)
                        if fam != .systemSmall { LKachel(wert: d.stark, text: "≥ 5 Min", farbe: d.stark > 0 ? Color(red: 1, green: 0.45, blue: 0.4) : .white) }
                        LKachel(wert: d.umleit, text: "Umleit./Bau", farbe: d.umleit > 0 ? .yellow : .white)
                    }
                    if fam != .systemSmall {
                        ForEach(Array(d.top.prefix(fam == .systemLarge ? 6 : 2).enumerated()), id: \.offset) { _, t in
                            HStack(spacing: 6) { WLinie(n: t.l.isEmpty ? "?" : t.l, col: t.c ?? "#666666", gross: 11); Text("Kurs \(t.nr)").font(.system(size: 12)).foregroundColor(.white); Text(t.z ?? "").font(.system(size: 11)).foregroundColor(.white.opacity(0.6)).lineLimit(1); Spacer(); Text("+\(t.dl / 60)").font(.system(size: 12, weight: .bold)).foregroundColor(wVerspaetung(t.dl)) }
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
        } else {
            Text(e.fehler ?? "Keine Daten").font(.caption).foregroundColor(.white.opacity(0.8))
        }
    }
}

struct LageWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ITCSLage", provider: LProvider()) { e in LAnsicht(e: e) }
            .configurationDisplayName("Lage")
            .description("Verspätete Kurse, Umleitungen, angemeldete Fahrzeuge und Notrufe.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular])
    }
}
#endif

// =====================================================================================================  Live-Aktivität (Reisebegleiter / Fahrerterminal)
#if FASW || NURLIVE
struct LiveWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ITCSLiveAttribute.self) { ctx in
            LiveSperr(a: ctx.attributes, s: ctx.state).padding(12).activityBackgroundTint(W_BG).activitySystemActionForegroundColor(.white)
        } dynamicIsland: { ctx in
            let s = ctx.state, reise = ctx.attributes.art == "reise"
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { WLinie(n: s.linie, col: s.farbe, gross: 14).padding(.leading, 4) }
                DynamicIslandExpandedRegion(.trailing) { Text(timerInterval: Date()...max(Date(), s.zeit), countsDown: true).font(.system(size: 18, weight: .bold)).monospacedDigit().frame(maxWidth: 80).multilineTextAlignment(.trailing) }
                DynamicIslandExpandedRegion(.center) { Text(s.ziel).font(.system(size: 14, weight: .semibold)).lineLimit(1) }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack { Text((reise ? "Ausstieg: " : "Nächster Halt: ") + s.halt).font(.system(size: 13)).lineLimit(1); Spacer()
                        if s.dl >= 60 { Text("+\(s.dl / 60) Min").font(.system(size: 13, weight: .bold)).foregroundColor(wVerspaetung(s.dl)) } }
                }
            } compactLeading: {
                Text(s.linie).font(.system(size: 13, weight: .heavy)).foregroundColor(Color(hex: s.farbe))
            } compactTrailing: {
                Text(timerInterval: Date()...max(Date(), s.zeit), countsDown: true).monospacedDigit().frame(maxWidth: 52)
            } minimal: {
                Text(s.linie).font(.system(size: 11, weight: .heavy)).foregroundColor(Color(hex: s.farbe))
            }
        }
    }
}

struct LiveSperr: View {
    let a: ITCSLiveAttribute; let s: ITCSLiveAttribute.ContentState
    var body: some View {
        let reise = a.art == "reise"
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                WLinie(n: s.linie, col: s.farbe, gross: 15)
                Text(s.ziel).font(.system(size: 15, weight: .semibold)).foregroundColor(.white).lineLimit(1)
                Spacer()
                if s.dl >= 60 { Text("+\(s.dl / 60) Min").font(.system(size: 14, weight: .bold)).foregroundColor(wVerspaetung(s.dl)) }
                else { Text("pünktlich").font(.system(size: 12)).foregroundColor(wVerspaetung(0)) }
            }
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(reise ? "Ausstieg" : "Nächster Halt").font(.system(size: 11)).foregroundColor(.white.opacity(0.6))
                    Text(s.halt).font(.system(size: 16, weight: .bold)).foregroundColor(.white).lineLimit(1)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    Text(wUhr(s.zeit)).font(.system(size: 11)).foregroundColor(.white.opacity(0.6))
                    Text(timerInterval: Date()...max(Date(), s.zeit), countsDown: true).font(.system(size: 22, weight: .heavy)).monospacedDigit().foregroundColor(.white).multilineTextAlignment(.trailing)
                }
            }
            if !s.info.isEmpty { Text(s.info).font(.system(size: 11)).foregroundColor(.white.opacity(0.6)).lineLimit(1) }
        }
    }
}
#endif

// =====================================================================================================  Bündel je App
@main
struct ITCSWidgets: WidgetBundle {
    var body: some Widget {
        #if FASW
        AbfahrtenWidget()
        LiveWidget()
        #elseif LAGEW
        LageWidget()
        #else
        LiveWidget()
        #endif
    }
}
