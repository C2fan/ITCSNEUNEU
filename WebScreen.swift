import SwiftUI
import WebKit
import CoreLocation
import WidgetKit

// Ein Bereich als Vollbild-Webansicht: Standort (ohne ständiges Nachfragen), Mikrofon/Kamera für Funk und Fotos,
// Ansagen ohne Antippen, Bildschirm bleibt an, Dialoge (Bestätigen/Eingabe) wie im Browser.

final class WebModel: ObservableObject {
    @Published var laedt = true
    @Published var fehler: String? = nil
    @Published var erstGeladen = false
    weak var web: WKWebView?
    func neuLaden() { fehler = nil; web?.reload() }
}

struct WebScreen: View {
    let bereich: Bereich
    @StateObject private var model = WebModel()
    @State private var menu = false
    @State private var adrDlg = false
    @State private var adrNeu = ""
    @State private var neuBuild = 0   // 867: neuere Version in TestFlight

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Color(red: 0.06, green: 0.09, blue: 0.16).ignoresSafeArea()
            WebView(bereich: bereich, model: model)
                .opacity(model.erstGeladen ? 1 : 0)
            if neuBuild > 0 {
                VStack {
                    HStack(spacing: 10) {
                        Image(systemName: "arrow.down.app.fill").font(.system(size: 20))
                        Text("Neue Version in TestFlight").font(.system(size: 14, weight: .semibold))
                        Spacer(minLength: 4)
                        Button("Öffnen") { if let u = URL(string: "itms-beta://") { UIApplication.shared.open(u) } }.font(.system(size: 14, weight: .bold))
                        Button { UserDefaults.standard.set(neuBuild, forKey: "tfWeg"); neuBuild = 0 } label: { Image(systemName: "xmark").font(.system(size: 13, weight: .bold)) }
                    }
                    .foregroundColor(.white).padding(.horizontal, 14).padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color(red: 0.12, green: 0.43, blue: 0.85)).shadow(radius: 6))
                    .padding(.horizontal, 12).padding(.top, 6)
                    Spacer()
                }.frame(maxWidth: .infinity, maxHeight: .infinity).transition(.move(edge: .top))
            }
            if !model.erstGeladen && model.fehler == nil {   // Startbild statt weißer Seite/Ladebalken
                VStack(spacing: 16) {
                    Image(systemName: bereich.icon).font(.system(size: 64, weight: .semibold)).foregroundColor(.white.opacity(0.9))
                    Text(bereich.name).font(.title2.bold()).foregroundColor(.white)
                    ProgressView().tint(.white)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if let f = model.fehler {
                VStack(spacing: 14) {
                    Image(systemName: "wifi.exclamationmark").font(.system(size: 44))
                    Text("Keine Verbindung zum Server").font(.headline)
                    Text(f).font(.caption).foregroundColor(.secondary).multilineTextAlignment(.center)
                    Button("Erneut versuchen") { model.neuLaden() }.buttonStyle(.borderedProminent)
                }
                .padding(30).frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(red: 0.06, green: 0.09, blue: 0.16))
            }
            Button { menu = true } label: {
                Image(systemName: "ellipsis.circle.fill").font(.system(size: 26))
                    .foregroundColor(.white.opacity(0.55)).padding(6)
            }
            .padding(.leading, 4).padding(.bottom, 2)
            .confirmationDialog(bereich.name, isPresented: $menu, titleVisibility: .visible) {
                Button("Neu laden") { model.neuLaden() }
                Button("Zur Startseite des Bereichs") { if let u = URL(string: bereich.url) { model.fehler = nil; model.web?.load(URLRequest(url: u)) } }
                Button("Adresse ändern …") { adrNeu = model.web?.url?.absoluteString ?? bereich.url; adrDlg = true }
                Button("In Safari öffnen") { if let u = model.web?.url ?? URL(string: bereich.url) { UIApplication.shared.open(u) } }
                Button("Abbrechen", role: .cancel) {}
            }
        }
        .alert("Adresse ändern", isPresented: $adrDlg) {
            TextField("https://…", text: $adrNeu).keyboardType(.URL).autocapitalization(.none)
            Button("Speichern") {
                var u = adrNeu.trimmingCharacters(in: .whitespaces); if !u.isEmpty && !u.lowercased().hasPrefix("http") { u = "https://" + u }
                UserDefaults.standard.set(u, forKey: "adresse." + bereich.id)
                if let x = URL(string: u) { model.fehler = nil; model.web?.load(URLRequest(url: x)) }
            }
            Button("Standard wiederherstellen") { UserDefaults.standard.removeObject(forKey: "adresse." + bereich.id); if let x = URL(string: APPS[bereich.id]?.url ?? TERMINALS.first(where: { $0.id == bereich.id })?.url ?? bereich.url) { model.web?.load(URLRequest(url: x)) } }
            Button("Abbrechen", role: .cancel) {}
        } message: { Text("Startadresse dieser App (wird gemerkt).") }
        .onOpenURL { url in   // Tipp auf das iPhone-Widget → Halttafel dieser Haltestelle
            guard let h = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "halt" })?.value,
                  let u = URL(string: ohneHash(model.web?.url?.absoluteString ?? bereich.url) + "#/tafel?halt=" + kodiert(h)) else { return }
            model.fehler = nil; model.web?.load(URLRequest(url: u))
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .task { neuBuild = await tfNeuerBuild() }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }
}

struct WebView: UIViewRepresentable {
    let bereich: Bereich
    let model: WebModel

    func makeCoordinator() -> Coordinator { Coordinator(bereich: bereich, model: model) }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []          // Ansagen/Gong ohne vorheriges Antippen
        cfg.websiteDataStore = .default()                          // Anmeldung, Einstellungen bleiben gespeichert
        if #available(iOS 14.0, *) { cfg.limitsNavigationsToAppBoundDomains = true }   // nötig, damit iOS Service-Worker erlaubt → läuft auch OFFLINE aus dem Speicher
        cfg.applicationNameForUserAgent = "Version/17.0 Mobile/15E148 Safari/604.1 ITCS-iOS/1.0"
        let uc = WKUserContentController()
        uc.add(context.coordinator, name: "itcsGeo")
        uc.add(context.coordinator, name: "itcsBg")
        if MODUS == "fas" { uc.add(context.coordinator, name: "itcsWidget") }   // Abfahrten für das iPhone-Widget
        if MODUS == "leitstelle" { uc.add(context.coordinator, name: "itcsLage") }   // 862 Lage-Widget verbinden
        uc.add(context.coordinator, name: "itcsLive")   // 858/859 Live-Aktivität
        uc.addUserScript(WKUserScript(source: "window.__itcsNative = true; try { if (navigator.mediaSession) { navigator.mediaSession.metadata = null; navigator.mediaSession.playbackState = 'none'; } } catch(e) {}", injectionTime: .atDocumentStart, forMainFrameOnly: true))
        uc.addUserScript(WKUserScript(source: GEO_SHIM, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        cfg.userContentController = uc

        let w = WKWebView(frame: .zero, configuration: cfg)
        w.navigationDelegate = context.coordinator
        w.uiDelegate = context.coordinator
        w.allowsBackForwardNavigationGestures = true
        w.isOpaque = false
        w.backgroundColor = UIColor(red: 0.06, green: 0.09, blue: 0.16, alpha: 1)
        w.scrollView.contentInsetAdjustmentBehavior = .never
        if #available(iOS 16.4, *) { w.isInspectable = true }
        context.coordinator.web = w
        model.web = w
        if let u = URL(string: bereich.url) { w.load(URLRequest(url: u)) }
        return w
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        coordinator.stopGeo()
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "itcsGeo")
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "itcsBg")
        if MODUS == "fas" { uiView.configuration.userContentController.removeScriptMessageHandler(forName: "itcsWidget") }
        if MODUS == "leitstelle" { uiView.configuration.userContentController.removeScriptMessageHandler(forName: "itcsLage") }
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "itcsLive")
    }

    // ------------------------------------------------------------------ Coordinator
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, CLLocationManagerDelegate {
        let bereich: Bereich
        let model: WebModel
        weak var web: WKWebView?
        let lm = CLLocationManager()
        var watching = false
        // Hintergrund: iOS hält die Webseite an, wenn der Bildschirm aus ist → die App meldet Position und „noch da“ selbst an den Server
        var cfg: [String: Any]? = nil
        var imHintergrund = false
        var lastPos = Date.distantPast, lastPoll = Date.distantPast

        init(bereich: Bereich, model: WebModel) {
            self.bereich = bereich; self.model = model
            super.init()
            NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in self?.imHintergrund = true; self?.lastPoll = .distantPast }
            NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in self?.imHintergrund = false }
            lm.delegate = self
            lm.desiredAccuracy = kCLLocationAccuracyBestForNavigation
            lm.distanceFilter = kCLDistanceFilterNone
            lm.activityType = .automotiveNavigation
            lm.pausesLocationUpdatesAutomatically = false
        }

        // --- Standort: die Seite ruft navigator.geolocation auf → hier nativ erfüllt (nur einmal fragen)
        func userContentController(_ uc: WKUserContentController, didReceive message: WKScriptMessage) {
            if message.name == "itcsWidget" { widgetSpeichern(message.body); return }
            if message.name == "itcsLage" { lageSpeichern(message.body); return }
            if message.name == "itcsLive" { if #available(iOS 16.2, *), let j = message.body as? [String: Any] { LiveAkt.run(j) }; return }
            if message.name == "itcsBg" {
                guard let d = message.body as? [String: Any] else { return }
                if d["off"] != nil { cfg = nil } else { cfg = d; startGeo() }   // angemeldet → Ortung dauerhaft an
                return
            }
            guard let d = message.body as? [String: Any], let op = d["op"] as? String else { return }
            if op == "start" { startGeo() }
            else if op == "stop" && cfg == nil { stopGeo() }
        }

        func startGeo() {
            if lm.authorizationStatus == .notDetermined { lm.requestWhenInUseAuthorization() }
            if bereich.gps, Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") != nil {
                lm.allowsBackgroundLocationUpdates = true            // Position läuft auch bei gesperrtem Bildschirm weiter
                lm.showsBackgroundLocationIndicator = true
            }
            if !watching { watching = true; lm.startUpdatingLocation() }
            if let l = lm.location { self.sendeOrt(l) }
        }

        func stopGeo() {
            if watching { watching = false; lm.stopUpdatingLocation() }
        }

        func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
            let s = m.authorizationStatus
            if s == .denied || s == .restricted {
                web?.evaluateJavaScript("window.__itcsGeoErr && window.__itcsGeoErr(1,'Standort in den iOS-Einstellungen für ITCS erlauben')")
            } else if watching { m.startUpdatingLocation() }
        }

        func locationManager(_ m: CLLocationManager, didUpdateLocations locs: [CLLocation]) {
            guard let l = locs.last else { return }
            self.sendeOrt(l)
            if imHintergrund, cfg != nil {
                let now = Date()
                if now.timeIntervalSince(lastPos) >= ((cfg?["every"] as? Double) ?? 2) { lastPos = now; nativPos(l) }
                if now.timeIntervalSince(lastPoll) >= 20 { lastPoll = now; nativPoll() }
            }
        }

        func sendeOrt(_ l: CLLocation) {   // Position an die Seite (navigator.geolocation-Ersatz)
            let spd = l.speed >= 0 ? String(l.speed) : "null"
            let hdg = l.course >= 0 ? String(l.course) : "null"
            let alt = l.verticalAccuracy >= 0 ? String(l.altitude) : "null"
            let js = "window.__itcsGeo && window.__itcsGeo(\(l.coordinate.latitude),\(l.coordinate.longitude),\(l.horizontalAccuracy),\(spd),\(hdg),\(alt),\(Int(l.timestamp.timeIntervalSince1970 * 1000)))"
            web?.evaluateJavaScript(js)
        }

        func nativPost(_ op: String, _ body: [String: Any], _ extraHeaders: [String: String] = [:]) {
            guard let c = cfg, let base = c["base"] as? String, let co = c["c"] as? String,
                  var comp = URLComponents(string: base) else { return }
            comp.queryItems = [URLQueryItem(name: "a", value: op), URLQueryItem(name: "c", value: co)]
            guard let url = comp.url, let data = try? JSONSerialization.data(withJSONObject: body) else { return }
            var r = URLRequest(url: url, timeoutInterval: 10)
            r.httpMethod = "POST"; r.httpBody = data
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if let t = c["tt"] as? String, !t.isEmpty { r.setValue(t, forHTTPHeaderField: "X-TToken") }
            if let t = c["ts"] as? String, !t.isEmpty { r.setValue(t, forHTTPHeaderField: "X-TSub") }
            for (k, v) in extraHeaders { r.setValue(v, forHTTPHeaderField: k) }
            let task = UIApplication.shared.beginBackgroundTask(withName: "itcs") {}
            URLSession.shared.dataTask(with: r) { _, _, _ in DispatchQueue.main.async { UIApplication.shared.endBackgroundTask(task) } }.resume()
        }

        // Position senden: Terminal (tgpos) oder allgemein (op + body aus der Seite, z. B. Zub-App: zb/gps)
        func nativPos(_ l: CLLocation) {
            guard let c = cfg else { return }
            if let op = c["op"] as? String {
                var b = (c["body"] as? [String: Any]) ?? [:]
                b["lat"] = l.coordinate.latitude; b["lon"] = l.coordinate.longitude; b["acc"] = Int(l.horizontalAccuracy)
                if l.speed >= 0 { b["spd"] = l.speed }
                nativPost(op, b, (c["headers"] as? [String: String]) ?? [:]); return
            }
            var b: [String: Any] = ["device": c["device"] ?? "", "vid": c["vid"] ?? "", "lat": l.coordinate.latitude, "lon": l.coordinate.longitude,
                                    "acc": Int(l.horizontalAccuracy), "age": max(0, Int(Date().timeIntervalSince(l.timestamp) * 1000))]
            if l.speed >= 0 { b["spd"] = l.speed }
            if l.course >= 0 && l.speed > 1 { b["hdg"] = Int(l.course) }
            nativPost("tgpos", b)
        }

        func nativPoll() {
            guard let c = cfg, c["op"] == nil else { return }   // nur Terminal: „noch da“
            nativPost("tpoll", ["device": c["device"] ?? "", "bg": true, "nat": true, "events": [Any](), "acks": [Any]()])
        }

        // --- Navigation
        func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let u = a.request.url else { return decisionHandler(.allow) }
            let s = (u.scheme ?? "").lowercased()
            let eigen = (u.host ?? "").hasSuffix("ibis-controll.de") || s == "about" || s == "blob" || s == "data"
            if ["tel", "mailto", "sms", "maps", "itms-apps", "whatsapp"].contains(s) || u.host == "maps.apple.com" || (!eigen && a.targetFrame?.isMainFrame == true && (s == "http" || s == "https")) {
                UIApplication.shared.open(u); return decisionHandler(.cancel)
            }
            decisionHandler(.allow)
        }

        func webView(_ w: WKWebView, didStartProvisionalNavigation n: WKNavigation!) { model.laedt = true }
        func webView(_ w: WKWebView, didFinish n: WKNavigation!) { model.laedt = false; model.fehler = nil; model.erstGeladen = true }
        func webView(_ w: WKWebView, didCommit n: WKNavigation!) { DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.model.erstGeladen = true } }
        func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) { fail(e) }
        func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: Error) { fail(e) }
        func fail(_ e: Error) {
            model.laedt = false
            let ns = e as NSError
            if ns.code == NSURLErrorCancelled || ns.code == 102 { return }   // abgebrochen / „Frame load interrupted“
            model.fehler = e.localizedDescription
        }
        func webViewWebContentProcessDidTerminate(_ w: WKWebView) { w.reload() }   // iOS hat die Seite wegen Speicher beendet → neu laden

        // --- Fenster (target=_blank, window.open): gleiche Seite → hier öffnen, fremde Seite → Safari
        func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures f: WKWindowFeatures) -> WKWebView? {
            if let u = a.request.url {
                let eigen = (u.host ?? "").hasSuffix("ibis-controll.de") || u.host == w.url?.host
                if eigen { w.load(a.request) } else { UIApplication.shared.open(u) }
            }
            return nil
        }

        // --- Mikrofon/Kamera für Sprechfunk, Live-TV, QR
        @available(iOS 15.0, *)
        func webView(_ w: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType, decisionHandler: @escaping (WKPermissionDecision) -> Void) {
            decisionHandler(.grant)
        }

        // --- alert / confirm / prompt wie im Browser
        func top() -> UIViewController? {
            let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
            var vc = scene?.windows.first(where: { $0.isKeyWindow })?.rootViewController
            while let p = vc?.presentedViewController { vc = p }
            return vc
        }

        func webView(_ w: WKWebView, runJavaScriptAlertPanelWithMessage m: String, initiatedByFrame f: WKFrameInfo, completionHandler: @escaping () -> Void) {
            let a = UIAlertController(title: nil, message: m, preferredStyle: .alert)
            a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
            if let t = top() { t.present(a, animated: true) } else { completionHandler() }
        }

        func webView(_ w: WKWebView, runJavaScriptConfirmPanelWithMessage m: String, initiatedByFrame f: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
            let a = UIAlertController(title: nil, message: m, preferredStyle: .alert)
            a.addAction(UIAlertAction(title: "Abbrechen", style: .cancel) { _ in completionHandler(false) })
            a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(true) })
            if let t = top() { t.present(a, animated: true) } else { completionHandler(false) }
        }

        func webView(_ w: WKWebView, runJavaScriptTextInputPanelWithPrompt p: String, defaultText d: String?, initiatedByFrame f: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
            let a = UIAlertController(title: nil, message: p, preferredStyle: .alert)
            a.addTextField { $0.text = d }
            a.addAction(UIAlertAction(title: "Abbrechen", style: .cancel) { _ in completionHandler(nil) })
            a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(a.textFields?.first?.text) })
            if let t = top() { t.present(a, animated: true) } else { completionHandler(nil) }
        }
    }
}

// Ersetzt navigator.geolocation in der Seite: Positionen kommen vom iPhone-GPS der App
let GEO_SHIM = """
(function(){
  if (!window.webkit || !window.webkit.messageHandlers || !window.webkit.messageHandlers.itcsGeo) return;
  var W = {}, n = 0, last = null, once = [];
  function post(op){ try { window.webkit.messageHandlers.itcsGeo.postMessage({op: op}); } catch(e){} }
  function pos(p){ return { coords: { latitude: p[0], longitude: p[1], accuracy: p[2], speed: p[3], heading: p[4], altitude: p[5], altitudeAccuracy: null }, timestamp: p[6] }; }
  window.__itcsGeo = function(la, lo, ac, sp, hd, al, ts){ last = [la, lo, ac, sp, hd, al, ts]; var P = pos(last);
    for (var k in W) { try { W[k].ok(P); } catch(e){} }
    var o = once; once = []; o.forEach(function(f){ try { f.ok(P); } catch(e){} });
    if (!Object.keys(W).length) post('stop'); };
  window.__itcsGeoErr = function(code, msg){ var E = { code: code, message: msg, PERMISSION_DENIED: 1, POSITION_UNAVAILABLE: 2, TIMEOUT: 3 };
    for (var k in W) { if (W[k].err) try { W[k].err(E); } catch(e){} }
    var o = once; once = []; o.forEach(function(f){ if (f.err) try { f.err(E); } catch(e){} }); };
  var geo = {
    getCurrentPosition: function(ok, err, opt){ var max = opt && opt.maximumAge || 0;
      if (last && Date.now() - last[6] <= Math.max(max, 3000)) { setTimeout(function(){ ok(pos(last)); }, 0); return; }
      var f = { ok: ok, err: err }; once.push(f); post('start');
      var to = opt && opt.timeout; if (to && to !== Infinity) setTimeout(function(){ var i = once.indexOf(f); if (i >= 0) { once.splice(i, 1); err && err({ code: 3, message: 'Zeitüberschreitung', TIMEOUT: 3 }); } }, to); },
    watchPosition: function(ok, err){ var id = ++n; W[id] = { ok: ok, err: err }; post('start'); if (last) setTimeout(function(){ if (W[id]) ok(pos(last)); }, 0); return id; },
    clearWatch: function(id){ delete W[id]; if (!Object.keys(W).length && !once.length) post('stop'); }
  };
  try { Object.defineProperty(navigator, 'geolocation', { value: geo, configurable: true }); } catch(e) { try { navigator.geolocation = geo; } catch(_){} }
})();
"""

// ------------------------------------------------------------------ iPhone-Widget (nur App „Fahrgastinfo“)
let APP_GROUP = "group.de.ibiscontroll.itcs"
private var widgetLetzt = Date.distantPast, widgetHalt = ""

func ohneHash(_ s: String) -> String { if let i = s.firstIndex(of: "#") { return String(s[..<i]) }; return s }
func kodiert(_ s: String) -> String { var a = CharacterSet.alphanumerics; a.insert(charactersIn: "-._~"); return s.addingPercentEncoding(withAllowedCharacters: a) ?? s }

// Die Seite schickt die Abfahrten der Widget-Haltestelle (nächste Stunden) → in die App-Gruppe, Widget neu zeichnen
func widgetSpeichern(_ body: Any, erzwingen: Bool = false) {
    guard JSONSerialization.isValidJSONObject(body), let d = try? JSONSerialization.data(withJSONObject: body) else { return }
    UserDefaults(suiteName: APP_GROUP)?.set(d, forKey: "fasWidget")
    let h = ((body as? [String: Any])?["halt"] as? String) ?? ""
    if erzwingen || h != widgetHalt || Date().timeIntervalSince(widgetLetzt) > 5 * 60 {
        widgetHalt = h; widgetLetzt = Date(); WidgetCenter.shared.reloadAllTimelines()
    }
}

// 862: Verbindung des Lage-Widgets (Schlüssel aus der Leitstelle) in die App-Gruppe
func lageSpeichern(_ body: Any) {
    let ud = UserDefaults(suiteName: APP_GROUP)
    if let j = body as? [String: Any], j["weg"] != nil { ud?.removeObject(forKey: "lageW") }
    else if JSONSerialization.isValidJSONObject(body), let d = try? JSONSerialization.data(withJSONObject: body) { ud?.set(d, forKey: "lageW") }
    WidgetCenter.shared.reloadAllTimelines()
}

// 867: Gibt es in TestFlight einen neueren Build dieser App? (GitHub-Release „tf-<Build>“, das der Workflow nach dem Hochladen anlegt)
func tfNeuerBuild() async -> Int {
    let info = Bundle.main.infoDictionary ?? [:]
    guard let repo = info["ITCSRepo"] as? String, repo.contains("/"), let eigen = Int(info["CFBundleVersion"] as? String ?? "") else { return 0 }
    let ud = UserDefaults.standard, jetzt = Date().timeIntervalSince1970
    var neu = ud.integer(forKey: "tfNeu")
    if jetzt - ud.double(forKey: "tfZeit") > 6 * 3600, let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") {
        var r = URLRequest(url: url); r.timeoutInterval = 10; r.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        if let (d, _) = try? await URLSession.shared.data(for: r), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let tag = j["tag_name"] as? String, tag.hasPrefix("tf-") {
            let body = (j["body"] as? String) ?? "", n = Int(tag.dropFirst(3)) ?? 0
            neu = body.isEmpty || body.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "," }).map(String.init).contains(MODUS) ? n : 0
            ud.set(neu, forKey: "tfNeu"); ud.set(jetzt, forKey: "tfZeit")
        }
    }
    return neu > eigen && neu != ud.integer(forKey: "tfWeg") ? neu : 0
}
