import SwiftUI
import WidgetKit

struct ClockLook: Codable, Equatable {
    var face = 0
    var bold = true
    var photoHue: Double?
    var background = ""
    var design: Font.Design { [.default, .serif, .monospaced, .rounded][face] }
    var color: Color { photoHue.map { hue in Color(hue:hue,saturation:0.31,brightness:1) } ?? .white }
    func font(_ size: CGFloat) -> Font {
        .system(size:size, weight:bold ? .bold : .light, design:design)
    }
    static var saved: Self {
        guard let data = UserDefaults.standard.data(forKey:"clockLook"),
              let value = try? JSONDecoder().decode(Self.self,from:data) else { return Self() }
        return value
    }
}
struct Snapshot: Codable {
    let alarms: [Moment]
    let photo: Data?
    let look: ClockLook
    static var url: URL? {
        groupDirectory?.appendingPathComponent("upcoming.json")
    }
    private static let groupDirectory: URL? = {
        let expected = "group.io.github.blizzzhiks.wakeup"
        var candidates = [expected]
        // A re-signed build may use a team-specific suffix. Use only our own
        // explicitly listed groups and let the OS enforce signed permissions.
        if let file = Bundle.main.url(forResource:"embedded",withExtension:"mobileprovision"),
           let bytes = try? Data(contentsOf:file),
           let start = bytes.range(of:Data("<?xml".utf8)),
           let end = bytes.range(of:Data("</plist>".utf8),in:start.lowerBound..<bytes.endIndex),
           let plist = try? PropertyListSerialization.propertyList(from:bytes[start.lowerBound..<end.upperBound],format:nil) as? [String:Any],
           let rights = plist["Entitlements"] as? [String:Any],
           let groups = rights["com.apple.security.application-groups"] as? [String] {
            candidates += groups.filter { $0.hasPrefix(expected + ".") && !$0.contains("*") }
        }
        for group in candidates {
            if let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:group) { return dir }
        }
        return nil
    }()
    static func read() -> Snapshot? {
        guard let url, let data = try? Data(contentsOf:url) else { return nil }
        return try? JSONDecoder().decode(Self.self,from:data)
    }
    func next(_ now: Date) -> (Date,String)? {
        alarms.compactMap { alarm -> (Date,String)? in
            guard let date = alarm.next(now) else { return nil }
            return (date,alarm.track)
        }.min { $0.0 < $1.0 }
    }
}
