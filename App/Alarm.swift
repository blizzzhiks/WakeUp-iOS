import UserNotifications
import SwiftUI
import AlarmKit
import WidgetKit
import ActivityKit
import AppIntents
import AVFoundation

struct Entry: Codable, Identifiable {
    var id = UUID()
    var time = Calendar.current.date(bySettingHour: 8, minute: 0, second: 0, of: Date()) ?? Date()
    var days = Set<Int>()
    var enabled = false
    var song = ""
    var movie = ""
    var level = 0
    var once: Date?
    var challenge: Challenge?
    var repetitions: Int?
    var digest: String?
    var anyCode: Bool?
    var acceptsAnyCode: Bool { anyCode ?? (digest == nil) }
    var expectedCode: String? { acceptsAnyCode ? nil : digest }
    var batch: UUID?
    var bedtime: Date?
    var mode:Challenge { challenge ?? (level > 0 ? .math : .plain) }
    var target:Int { min(30,max(5,repetitions ?? 10)) }
    func validate() throws {
        if mode.scans && !acceptsAnyCode && digest == nil { throw issue("Сначала запомни QR-код или штрихкод в разделе заданий.") }
    }
    var clock: String { time.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(Locale(identifier: "ru_RU"))) }
    var summary: String {
        if batch != nil { return "Сон · " + time.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier:"ru_RU"))) }
        if days.isEmpty { return "Один раз" }
        if days.count == 7 { return "Ежедневно" }
        if days == Set(0...4) { return "Будни" }
        return days.sorted().map { names[$0] }.joined(separator: "  ")
    }
}
let names = ["Пн","Вт","Ср","Чт","Пт","Сб","Вс"]
let levels = ["Без задачи","Плюс и минус","Плюс и минус до 120","Умножение и деление","Простое уравнение","Умножение"]
let samples = ["","8 + 5 = ?   ·   17 − 9 = ?","63 − 28 = ?   ·   37 + 46 = ?","8 × 12 = ?   ·   72 ÷ 9 = ?","3x + 5 = 26","8 × 12 = ?"]
let blue = Color(red: 0.19, green: 0.46, blue: 1)
let ink = Color(red: 0.044, green: 0.065, blue: 0.108)
let panel = Color(red: 0.09, green: 0.13, blue: 0.20)
let files = FileManager.default
let library = files.urls(for: .libraryDirectory, in: .userDomainMask)[0]
let root = library.appendingPathComponent("Application Support/WakeUp", isDirectory: true)
let soundFolder = library.appendingPathComponent("Sounds", isDirectory: true)
let cover = root.appendingPathComponent("background.jpg")
func media(_ name: String) -> URL { root.appendingPathComponent(name) }
func title(_ path: String) -> String {
    (path as NSString).deletingPathExtension
}
func issue(_ message: String) -> NSError {
    NSError(domain: "WakeUp", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
}
func copyMedia(_ source: URL, video: Bool) throws -> String {
    let access = source.startAccessingSecurityScopedResource()
    defer { if access { source.stopAccessingSecurityScopedResource() } }
    let ext = source.pathExtension.lowercased()
    guard (video ? ["mp4","m4v","mov"] : ["mp3","wav","m4a","aac","caf"]).contains(ext) else {
        throw issue(video ? "Выбери MP4 или MOV." : "Выбери MP3, M4A или WAV.")
    }
    var name = source.lastPathComponent
    var i = 2
    while files.fileExists(atPath: media(name).path) {
        name = "\(title(source.lastPathComponent)) (\(i)).\(ext)"
        i += 1
    }
    try files.copyItem(at: source, to: media(name))
    return name
}

// AlarmKit receives a short local PCM tone. The app plays the complete song.
func makeTone(_ song: String) throws -> String {
    let name = UUID().uuidString + ".caf"
    let path = soundFolder.appendingPathComponent(name)
    let input = try AVAudioFile(forReading: media(song))
    let format = input.processingFormat
    guard input.length > 0, format.channelCount <= 2, format.sampleRate <= 96000 else {
        throw issue("Выбери обычный стереофайл MP3, M4A или WAV.")
    }
    let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM,
        AVSampleRateKey: format.sampleRate, AVNumberOfChannelsKey: format.channelCount,
        AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
        AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false]
    let output = try AVAudioFile(forWriting: path, settings: settings)
    guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16384) else {
        throw issue("Не удалось подготовить звук.")
    }
    var remaining = min(input.length, AVAudioFramePosition(format.sampleRate * 27))
    let initial = remaining
    while remaining > 0 {
        try input.read(into: buffer, frameCount: AVAudioFrameCount(min(remaining, 16384)))
        if buffer.frameLength == 0 { break }
        try output.write(from: buffer)
        remaining -= AVAudioFramePosition(buffer.frameLength)
    }
    guard remaining < initial else { throw issue("Пустая мелодия.") }
    return name
}

struct WakeData: AlarmMetadata {}
struct OpenWake: LiveActivityIntent {
    static var title: LocalizedStringResource = "Открыть Wake Up"
    static var openAppWhenRun = true
    @Parameter(title: "Будильник") var key: String
    init() { key = "" }
    init(_ id: UUID) { key = id.uuidString }
    @MainActor func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: key) {
            UserDefaults.standard.set(key, forKey: "pending")
            try? AlarmManager.shared.stop(id: id)
            NotificationCenter.default.post(name: .wakeNow, object: nil)
        }
        return .result()
    }
}
extension Notification.Name { static let wakeNow = Notification.Name("wakeNow") }
struct Session: Identifiable {
    let id = UUID()
    let entry: Entry
    let preview: Bool
}

@MainActor final class Store: ObservableObject {
    @Published var entries: [Entry] = []
    @Published var ringing: Session?
    @Published var error = ""
    @Published var working = false
    @Published var theme = PhotoTheme.basic
    var themeTask:Task<Void,Never>?
    @Published var look = ClockLook.saved {
        didSet {
            if oldValue.background != look.background { updateColors() }
            defaults.set(try? JSONEncoder().encode(look),forKey:"clockLook")
            publishWidget()
        }
    }
    @Published var backgrounds = [String]()
    @Published var widgetIssue = ""
    var hasWidget: Bool { Bundle.main.builtInPlugInsURL.map { files.fileExists(atPath:$0.appendingPathComponent("WakeWidget.appex").path) } ?? false }
    func reloadPhotos() {
        let photos = ((try? files.contentsOfDirectory(atPath:root.path)) ?? []).filter {
            $0 == "background.jpg" || ($0.hasPrefix("wall-") && $0.hasSuffix(".jpg"))
        }.sorted()
        backgrounds = photos
        if !photos.contains(look.background) { look.background = photos.first ?? "" }
    }
    var widgetAlarms: [Moment] {
        entries.filter { $0.enabled }.map { item in
            let time = Calendar.current.dateComponents([.hour,.minute],from:item.time)
            return Moment(hour:time.hour ?? 0,minute:time.minute ?? 0,days:item.days.sorted(),once:item.once,track:item.song.isEmpty ? "Системный сигнал" : title(item.song))
        }
    }
    private let relay = Relay()
    private var lastWidget: Data?
    func publishWidget(force: Bool = false) {
        guard hasWidget else { return }

        let alarms = widgetAlarms
        let photo = look.background.isEmpty ? nil : thumbnail(media(look.background),size:720)?.jpegData(compressionQuality:0.8)
        let snapshot = Snapshot(alarms:alarms,photo:photo,look:look)
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            let bytes = try encoder.encode(snapshot)
            guard force || lastWidget != bytes else { return }
            lastWidget = bytes
            if let url = Snapshot.url, (try? bytes.write(to:url,options:.atomic)) != nil {
                WidgetCenter.shared.reloadTimelines(ofKind:"UpcomingWake")
                widgetIssue = "Расписание записано в общую папку."
            } else {
                widgetIssue = "Ожидаю подтверждения от виджета…"
                relay.publish(bytes) { [weak self] message in
                    Task { @MainActor in self?.widgetIssue = message }
                }
            }
        } catch { widgetIssue = "Не удалось записать расписание. " + error.localizedDescription }
    }
    let defaults = UserDefaults.standard
    let manager = AlarmManager.shared
    init() {
        do {
            for dir in [root,soundFolder] { try files.createDirectory(at: dir, withIntermediateDirectories: true) }
            if let data = defaults.data(forKey: "alarms") {
                entries = try JSONDecoder().decode([Entry].self, from: data)
            }
            for i in entries.indices where entries[i].enabled && entries[i].days.isEmpty && entries[i].once == nil {
                let t = Calendar.current.dateComponents([.hour,.minute],from:entries[i].time)
                entries[i].once = Calendar.current.nextDate(after:.now,matching:t,matchingPolicy:.nextTime)
            }
            #if targetEnvironment(simulator)
            seedColors()
            #endif
            reloadPhotos()
            updateColors()
            publishWidget(force:true)
        } catch { self.error = error.localizedDescription }
    }
    func save() {
        do { defaults.set(try JSONEncoder().encode(entries), forKey: "alarms"); publishWidget() }
        catch { self.error = error.localizedDescription }
    }
    func refresh() {
        if let pending = defaults.string(forKey: "pending"),
           let item = entries.first(where: { $0.id.uuidString == pending }) {
            defaults.removeObject(forKey: "pending")
            ringing = Session(entry: item, preview: false)
        }
        guard !working else { return }
        guard let current = try? manager.alarms else { publishWidget(); return }
        let ids = Set(current.map(\.id))
        for index in entries.indices where entries[index].enabled && !ids.contains(entries[index].id) {
            entries[index].enabled = false
        }
        save()
    }
    func removeTone(_ id: UUID) {
        let key = "tone." + id.uuidString
        if let old = defaults.string(forKey: key) {
            try? files.removeItem(at: soundFolder.appendingPathComponent(old))
            defaults.removeObject(forKey: key)
        }
    }
    func disable(_ item: Entry, delete: Bool = false) throws {
        if try manager.alarms.contains(where: { $0.id == item.id }) { try manager.cancel(id: item.id) }
        if let index = entries.firstIndex(where: { $0.id == item.id }) {
            if delete { entries.remove(at: index) } else { entries[index].enabled = false }
        }
        if item.batch != nil { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers:[item.id.uuidString]) }
        removeTone(item.id)
        save()
    }
    func enable(_ item: Entry) async throws {
        try item.validate()
        guard item.batch == nil else { throw issue("Измени расписание в разделе «Режим сна».") }
        guard !working else { throw issue("Дождись сохранения будильника.") }
        working = true
        defer { working = false }
        guard try await manager.requestAuthorization() == .authorized else {
            throw issue("Разреши будильники для Wake Up в настройках iPhone.")
        }
        try await scheduleOne(item)
    }
    func scheduleOne(_ item:Entry) async throws {
        let days: [Locale.Weekday] = [.monday,.tuesday,.wednesday,.thursday,.friday,.saturday,.sunday]
        let t = Calendar.current.dateComponents([.hour,.minute], from: item.time)
        let time = Alarm.Schedule.Relative.Time(hour: t.hour ?? 8, minute: t.minute ?? 0)
        let relative = Alarm.Schedule.relative(.init(time: time, repeats: item.days.isEmpty ? .never : .weekly(item.days.sorted().map { days[$0] })))
        let stop = AlarmButton(text: "Стоп", textColor: .white, systemImageName: "stop.fill")
        let enter = AlarmButton(text: "Открыть", textColor: .white, systemImageName: "sunrise.fill")
        let alert = AlarmPresentation.Alert(title: "Доброе утро!", stopButton: stop, secondaryButton: enter, secondaryButtonBehavior: .custom)
        let attrs = AlarmAttributes<WakeData>(presentation: .init(alert: alert), tintColor: theme.accent)
        var tone: String?
        if !item.song.isEmpty {
            tone = try await Task.detached { try makeTone(item.song) }.value
        }
        let configuration = AlarmManager.AlarmConfiguration<WakeData>(
            schedule: item.batch == nil ? relative : .fixed(item.time), attributes: attrs, secondaryIntent: OpenWake(item.id),
            sound: tone.map { AlertConfiguration.AlertSound.named($0) } ?? .default)
        do {
            _ = try await manager.schedule(id: item.id, configuration: configuration)
        } catch {
            if let tone { try? files.removeItem(at: soundFolder.appendingPathComponent(tone)) }
            throw error
        }
        removeTone(item.id)
        if let tone { defaults.set(tone, forKey: "tone." + item.id.uuidString) }
        var active = item
        active.enabled = true
        active.once = item.batch != nil ? item.time : item.days.isEmpty ? Calendar.current.nextDate(after:.now,matching:t,matchingPolicy:.nextTime) : nil
        entries.removeAll { $0.id == item.id }
        entries.insert(active, at: 0)
        save()
    }
}
