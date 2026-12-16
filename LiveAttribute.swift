import Foundation
#if canImport(ActivityKit)
import ActivityKit

// Live-Aktivität (Sperrbildschirm + Dynamic Island) – gemeinsam für App und Widget-Erweiterung.
// art: "reise" = Reisebegleiter (Fahrgastinfo), "terminal" = Fahrerterminal
@available(iOS 16.1, *)
struct ITCSLiveAttribute: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var linie: String
        var farbe: String
        var ziel: String
        var halt: String      // Ausstieg bzw. nächster Halt
        var zeit: Date        // Ankunft/Abfahrt dort (mit Verspätung)
        var dl: Int           // Verspätung in Sekunden
        var info: String      // z. B. „noch 4 Halte“, „Kurs 30207“
    }
    var art: String
    var titel: String
}
#endif
