import SwiftUI
import AVFoundation
import BackgroundTasks
import WebKit

// ITCS als echte iOS-App: ein Programm für alle Bereiche (Fahrerterminal, Zub-App, Leitstelle, Fahrgastinfo …).
// Die Inhalte kommen wie bisher vom Server – Updates am Server sind sofort in der App, ohne die App neu zu installieren.

struct Bereich: Identifiable, Hashable {
    let id: String
    let name: String
    let sub: String
    let icon: String
    let url: String
    var gps = false        // Standort an die Seite weitergeben und im Hintergrund weiterlaufen
}

let SERVER = "https://ibis-controll.de/"

let TERMINALS: [Bereich] = [
    Bereich(id: "t_bogestra", name: "Bogestra", sub: "Fahrerterminal", icon: "bus.fill", url: SERVER + "bogestra/", gps: true),
    Bereich(id: "t_groeger", name: "Gröger Reisen", sub: "Fahrerterminal", icon: "bus.fill", url: SERVER + "groeger/", gps: true),
    Bereich(id: "t_mesenhohl", name: "Mesenhohl", sub: "Fahrerterminal", icon: "bus.fill", url: SERVER + "mesenhohl/", gps: true),
    Bereich(id: "t_broemmel", name: "Brömmel", sub: "Fahrerterminal", icon: "bus.fill", url: SERVER + "broemmel/", gps: true),
    Bereich(id: "t_nx", name: "National Express", sub: "Fahrerterminal", icon: "tram.fill", url: SERVER + "nx/", gps: true),
    Bereich(id: "t_hst", name: "HST", sub: "Fahrerterminal", icon: "bus.fill", url: SERVER + "hst/", gps: true),
    Bereich(id: "t_hsbnrw", name: "Historische S-Bahn", sub: "Fahrerterminal", icon: "tram.fill", url: SERVER + "hsbnrw/", gps: true),
    Bereich(id: "t_sonstiges", name: "Sonstige", sub: "Fahrerterminal", icon: "bus.fill", url: SERVER + "sonstiges/", gps: true),
]

// Jedes Werkzeug ist eine eigene App (eigenes Symbol auf dem Home-Bildschirm). Welche, steht in Info.plist unter ITCSModus.
let MODUS = (Bundle.main.object(forInfoDictionaryKey: "ITCSModus") as? String) ?? "terminal"

let APPS: [String: Bereich] = [
    "zub": Bereich(id: "zub", name: "Zub-App", sub: "Zugbegleiter Historische S-Bahn", icon: "person.badge.shield.checkmark.fill", url: SERVER + "hsb-karte/zub/", gps: true),
    "leitstelle": Bereich(id: "leitstelle", name: "Leitstelle", sub: "Lage, Disposition, Funk", icon: "display.2", url: SERVER + "leitstelle.html"),
    "fas": Bereich(id: "fas", name: "Fahrgastinfo", sub: "Abfahrten, Störungen, Fahrten", icon: "info.circle.fill", url: SERVER + "ris/"),
    "karte": Bereich(id: "karte", name: "Live-Karte HSB", sub: "Historische S-Bahn live", icon: "map.fill", url: SERVER + "hsb-karte.html"),
    "fahrschule": Bereich(id: "fahrschule", name: "Fahrschule", sub: "Nachweise, Lernkarten", icon: "graduationcap.fill", url: SERVER + "fahrschule/"),
    "mitglieder": Bereich(id: "mitglieder", name: "Mitglieder", sub: "Einsätze, Dienste, Verein", icon: "person.3.fill", url: SERVER + "verein/mitglieder.html"),
]

// Adresse lässt sich in der App ändern (Menü … → Adresse ändern) – ohne neu zu bauen
func adresse(_ b: Bereich) -> Bereich {
    guard let u = UserDefaults.standard.string(forKey: "adresse." + b.id), !u.isEmpty else { return b }
    var x = b; x = Bereich(id: b.id, name: b.name, sub: b.sub, icon: b.icon, url: u, gps: b.gps); return x
}

func meinBereich() -> Bereich {
    if let b = APPS[MODUS] { return adresse(b) }
    if let b = TERMINALS.first(where: { $0.id == MODUS }) { return adresse(b) }
    return adresse(TERMINALS[0])
}

@main
struct ITCSApp: App {
    init() {
        // Ton läuft auch bei gesperrtem Bildschirm weiter und mischt sich mit anderer Musik (Spotify wird nicht unterbrochen,
        // kein „Player“ auf dem Sperrbildschirm) – dadurch rechnet das Terminal im Hintergrund weiter (Verspätung, Prognose)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        if MODUS == "fas" { WidgetHelfer.shared.registrieren() }   // iPhone-Widget im Hintergrund aktuell halten
    }
    var body: some Scene {
        WindowGroup { WebScreen(bereich: meinBereich()).preferredColorScheme(.dark) }   // jede App = genau ein Werkzeug, startet direkt
    }
}

// ------------------------------------------------------------------ Hintergrund-Aktualisierung für das iPhone-Widget (App „Fahrgastinfo“)
// iOS weckt die App ab und zu (meist alle 20–60 Min., je nachdem wie oft du sie benutzt). Dann wird die Widget-Seite unsichtbar geladen,
// sie rechnet die Abfahrten der nächsten Stunden neu aus und gibt sie an das Widget.
let BG_WIDGET = "de.ibiscontroll.itcs.fas.widget"

final class WidgetHelfer: NSObject, WKScriptMessageHandler {
    static let shared = WidgetHelfer()
    private var web: WKWebView?
    private var task: BGTask?

    func registrieren() {
        _ = BGTaskScheduler.shared.register(forTaskWithIdentifier: BG_WIDGET, using: nil) { t in self.lauf(t) }
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in self.planen() }
    }
    func planen() {
        guard halt() != nil else { return }
        let r = BGAppRefreshTaskRequest(identifier: BG_WIDGET); r.earliestBeginDate = Date(timeIntervalSinceNow: 20 * 60)
        try? BGTaskScheduler.shared.submit(r)
    }
    private func halt() -> String? {
        guard let d = UserDefaults(suiteName: APP_GROUP)?.data(forKey: "fasWidget"),
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let h = j["halt"] as? String, !h.isEmpty else { return nil }
        return h
    }
    private func lauf(_ t: BGTask) {
        planen()
        guard let h = halt(), URL(string: meinBereich().url) != nil else { t.setTaskCompleted(success: true); return }
        t.expirationHandler = { [weak self] in self?.ende(false) }
        DispatchQueue.main.async {
            self.ende(false); self.task = t
            let cfg = WKWebViewConfiguration()
            cfg.websiteDataStore = .default()
            if #available(iOS 14.0, *) { cfg.limitsNavigationsToAppBoundDomains = true }
            let uc = WKUserContentController()
            uc.add(self, name: "itcsWidget")
            uc.addUserScript(WKUserScript(source: "window.__itcsNative = true;", injectionTime: .atDocumentStart, forMainFrameOnly: true))
            cfg.userContentController = uc
            let w = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 800), configuration: cfg)
            self.web = w
            if let u = URL(string: ohneHash(meinBereich().url) + "#/widget?halt=" + kodiert(h)) { w.load(URLRequest(url: u)) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 25) { [weak self] in if self?.task === t { self?.ende(false) } }
        }
    }
    func userContentController(_ uc: WKUserContentController, didReceive message: WKScriptMessage) {
        widgetSpeichern(message.body, erzwingen: true); ende(true)
    }
    private func ende(_ ok: Bool) {
        let fertig = { guard let t = self.task else { return }; self.task = nil
            self.web?.stopLoading(); self.web?.configuration.userContentController.removeScriptMessageHandler(forName: "itcsWidget"); self.web = nil
            t.setTaskCompleted(success: ok) }
        if Thread.isMainThread { fertig() } else { DispatchQueue.main.async(execute: fertig) }
    }
}
