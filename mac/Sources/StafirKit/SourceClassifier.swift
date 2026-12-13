import Foundation

/** Capisce la provenienza di un file dal percorso (es. "DCIM/Camera/") e dal nome. */
public enum SourceClassifier {
    private static let waName = try! NSRegularExpression(pattern: "^(img|vid)-\\d{8}-wa\\d+")
    private static let cameraName = try! NSRegularExpression(pattern: "^(img|vid|pxl|mvimg)_\\d{8}_\\d+")

    static func matches(_ re: NSRegularExpression, _ s: String) -> Bool {
        re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }

    public static func classify(path: String?, name: String?) -> Source {
        let p = (path ?? "").lowercased()
        let n = (name ?? "").lowercased()
        // copie salvate dal fotoritocco di Stafir: «IMG_1234 modificata.jpg», «IMG_1234 edited 2.heic»
        let base = (n as NSString).deletingPathExtension
        if base.range(of: " (modificata|edited)( \\d+)?$", options: .regularExpression) != nil { return .edited }
        if p.contains("whatsapp") || matches(waName, n) { return .whatsapp }
        if p.contains("telegram") { return .telegram }
        if ["signal", "messenger", "viber", "wechat", "line/", "threema"].contains(where: p.contains) { return .messaging }
        if p.contains("screenrecord") || p.contains("screen record") || p.contains("registrazion") || n.hasPrefix("registrazione schermo") { return .screenRecording }
        // sul Mac: «Screenshot 2024-05-02 alle 17.30.00.png», «Istantanea …»
        if p.contains("screenshot") || n.hasPrefix("screenshot") || n.hasPrefix("istantanea") || n.hasPrefix("schermata") { return .screenshot }
        if p.contains("download") { return .download }
        if ["instagram", "facebook", "tiktok", "snapchat", "twitter", "pinterest"].contains(where: p.contains) { return .social }
        if p.hasPrefix("dcim/camera") || p.hasPrefix("dcim/100") || p == "dcim/" || matches(cameraName, n) { return .camera }
        if p.contains("edited") || p.contains("editor") || p.contains("snapseed") || p.contains("lightroom") { return .edited }
        return .other
    }
}
