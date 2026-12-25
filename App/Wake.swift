import SwiftUI
import UniformTypeIdentifiers
import AlarmKit
import AVFoundation
import PhotosUI
import UserNotifications

@main struct WakeApp: App {
    init() { UNUserNotificationCenter.current().delegate = BedNotifications.shared }
    @StateObject private var store = Store()
    var body: some Scene {
        WindowGroup {
            Group {
                #if targetEnvironment(simulator)
                if ProcessInfo.processInfo.arguments.contains("wake-warm") || ProcessInfo.processInfo.arguments.contains("wake-cool") { Appearance() }
                else if ProcessInfo.processInfo.arguments.contains("wake-sleep") || ProcessInfo.processInfo.arguments.contains("wake-plan") { SleepView() }
                else if ProcessInfo.processInfo.arguments.contains("wake-modes") || ProcessInfo.processInfo.arguments.contains("wake-push") {
                    NavigationStack {
                        ScrollView { ChallengeSettings(item:.constant(Entry(level:4,challenge:ProcessInfo.processInfo.arguments.contains("wake-push") ? .qr : .all))).padding() }
                            .photoSurface().navigationTitle("Задания")
                    }
                } else if ProcessInfo.processInfo.arguments.contains("wake-night"), let night = store.planEntries.first { Editor(item:night) } else { Home() }
                #else
                Home()
                #endif
            }.environmentObject(store).preferredColorScheme(.dark).tint(store.theme.accent)
        }
    }
}

struct Home: View {
    @EnvironmentObject var store: Store
    @Environment(\.scenePhase) var phase
    @State private var tab = 0
    @State private var draft: Entry?
    @State private var styling = false
    @State private var sleep = false
    @State private var deleting: Entry?
    private func showBedtime() {
        guard store.defaults.bool(forKey:"openSleep"),store.ringing == nil else { return }
        store.defaults.removeObject(forKey:"openSleep")
        styling = false
        draft = nil
        sleep = true
    }
    private var alarms: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    ClockPanel()
                    HStack {
                        Text("Будильники").font(.title2.bold())
                        Spacer()
                        Button { draft = Entry() } label: { Image(systemName:"plus.circle.fill").font(.largeTitle) }
                    }
                    if store.entries.allSatisfy({ $0.batch != nil }) {
                        Button { draft = Entry() } label: {
                            Label("Добавить будильник",systemImage:"alarm").frame(maxWidth:.infinity).padding()
                        }.buttonStyle(.bordered)
                    }
                    ForEach(store.entries.filter { $0.batch == nil }) { item in
                        HStack {
                            Button { draft = item } label: {
                                VStack(alignment:.leading,spacing:4) {
                                    Text(item.clock).font(.system(size:38,weight:.medium,design:.rounded)).foregroundStyle(item.enabled ? Color.white : .gray)
                                    if item.mode.reps {
                                        Text(item.workout.map { $0.kind.name + " " + String($0.target) + ($0.kind == .plank ? " с" : "") }.joined(separator:" · ")).font(.caption).lineLimit(2)
                                    }
                                    Text(item.summary).font(.subheadline).foregroundStyle(store.theme.accent)
                                    Text(item.song.isEmpty ? "Системный сигнал" : title(item.song)).lineLimit(1).font(.footnote).foregroundStyle(.secondary)
                                }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            Button { store.ringing = Session(entry:item,preview:true) } label: { Image(systemName:"play.circle.fill").font(.title2) }.accessibilityLabel("Предпросмотр со звуком")
                            Toggle("Включить", isOn:Binding(get:{ item.enabled },set:{ value in
                                Task {
                                    do { if value { try await store.enable(item) } else { try store.disable(item) } }
                                    catch { store.error = error.localizedDescription }
                                }
                            })).labelsHidden().disabled(store.working)
                            Button { deleting = item } label: { Image(systemName:"trash").foregroundStyle(.secondary).padding(.leading,4) }
                        }.padding().glassPanel()
                    }
                }.padding()
            }.photoSurface().navigationTitle("Wake Up")
            .toolbar { Button("Aa") { styling = true } }
        }
    }
    var body:some View {
        TabView(selection:$tab) {
            Tab("Будильники",systemImage:"alarm.fill",value:0) { alarms }
            Tab("Статистика",systemImage:"chart.bar.fill",value:1) { StatisticsScreen(active:tab == 1) }
            Tab("Профиль",systemImage:"person.fill",value:2) { ProfileScreen(styling:$styling,sleep:$sleep) }
        }.tint(store.theme.accent)
        .onAppear {
            #if targetEnvironment(simulator)
            let args = ProcessInfo.processInfo.arguments
            if args.contains("wake-stats") { tab = 1 }
            if args.contains("wake-profile") { tab = 2 }
            #endif
        }
        .sheet(isPresented:$sleep) { SleepView() }
        .sheet(isPresented:$styling) { Appearance() }
        .sheet(item:$draft) { item in Editor(item:item) }
        .fullScreenCover(item:$store.ringing) { session in Ring(session:session) }
        .onChange(of:store.ringing?.id) { _,id in if id != nil { sleep = false; styling = false; draft = nil } }
        .confirmationDialog("Удалить будильник?",isPresented:Binding(get:{deleting != nil},set:{ if !$0 { deleting = nil } }),titleVisibility:.visible) {
            Button("Удалить",role:.destructive) {
                guard let item = deleting else { return }
                do { try store.disable(item,delete:true) } catch { store.error = error.localizedDescription }
            }
        }
        .alert("Wake Up",isPresented:Binding(get:{!store.error.isEmpty},set:{_ in store.error = ""})) {
            Button("Понятно") {}
        } message: { Text(store.error) }
        .onAppear { store.refresh(); showBedtime() }
        .task { await store.migrateBedtime() }
        .onReceive(NotificationCenter.default.publisher(for:Notification.Name("openSleep"))) { _ in showBedtime() }
        .onChange(of:phase) { _,p in if p == .active { store.refresh(); showBedtime(); store.publishWidget(force:true); Task { await store.refillBedtime() } } }
        .onReceive(NotificationCenter.default.publisher(for:.wakeNow)) { _ in store.refresh() }
        .task {
            for await _ in AlarmManager.shared.alarmUpdates { store.refresh() }
        }
    }
}

struct Editor: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @State var item: Entry
    @State private var error = ""
    @State private var preview: Session?
    @State private var confirmEdit = false
    private var impact:String {
        let span = Int(item.time.timeIntervalSince(item.bedtime ?? item.time)/60)
        let old = store.entries.first { $0.id == item.id }
        let offset = Int(item.time.timeIntervalSince(old?.time ?? item.time)/60)
        let date = item.time.formatted(.dateTime.day().month(.wide).locale(Locale(identifier:"ru_RU")))
        let change:String
        if offset == 0 {
            change = "Подъём останется в \(item.clock)."
        } else {
            let direction = offset > 0 ? "позже" : "раньше"
            let previous = old?.clock ?? ""
            change = "\(date) подъём на \(abs(offset)) мин \(direction).\n\(previous) → \(item.clock)"
        }
        let duration = span > 0 ? "На сон по плану \(span/60) ч \(span%60) мин." : "Проверь время отбоя."
        return "\(change)\n\(duration) Остальные дни не изменятся."
    }
    private func saveEntry() {
        Task {
            do {
                if item.batch != nil { try await store.editNight(item) }
                else { try await store.enable(item) }
                dismiss()
            } catch { self.error = error.localizedDescription }
        }
    }
    var body: some View {
        NavigationStack {
            Form {
                if item.batch != nil {
                    Section("Одна ночь") {
                        DatePicker("Отбой",selection:Binding(get:{item.bedtime ?? item.time},set:{ item.bedtime = $0 }),displayedComponents:[.date,.hourAndMinute]).disabled(item.checkedIn != nil)
                        DatePicker("Подъём",selection:$item.time,displayedComponents:[.date,.hourAndMinute])
                        Text(impact).font(.footnote).foregroundStyle(.secondary)
                    }.environment(\.locale,Locale(identifier:"ru_RU")).listRowBackground(store.theme.base.opacity(0.60))
                } else {
                DatePicker("Время",selection:$item.time,displayedComponents:.hourAndMinute)
                    .datePickerStyle(.wheel).labelsHidden().frame(maxWidth:.infinity)
                    .environment(\.locale,Locale(identifier:"ru_RU"))
                    .listRowBackground(store.theme.base.opacity(0.60))
                Section(item.summary) {
                    HStack(spacing:4) {
                        ForEach(0..<7,id:\.self) { i in
                            Button {
                                if item.days.contains(i) { item.days.remove(i) } else { item.days.insert(i) }
                            } label: {
                                Text(names[i]).font(.subheadline.bold()).frame(maxWidth:.infinity,minHeight:38)
                                  .background(item.days.contains(i) ? store.theme.solid : store.theme.base.opacity(0.65),in:RoundedRectangle(cornerRadius:10))
                            }.buttonStyle(.plain)
                        }
                    }
                }
                .listRowBackground(store.theme.base.opacity(0.60))
                }
                Section {
                    NavigationLink { MediaShelf(item:$item) } label: {
                        VStack(alignment:.leading,spacing:7) {
                            Text("Медиатека").font(.headline)
                            Label(item.song.isEmpty ? "Системная мелодия" : title(item.song),systemImage:"music.note")
                            Label(item.movie.isEmpty ? "Без клипа" : title(item.movie),systemImage:"film")
                        }.font(.subheadline.weight(.semibold)).buttonStyle(.glass).lineLimit(1)
                    }
                } footer: { Text("На заблокированном экране звучит до 27 секунд песни. Если фрагмент не читается или слишком тихий, используется системный сигнал. Нажми «Открыть» для полной песни, клипа и задачи. «Стоп» глушит системный сигнал. Если выбрано задание, Wake Up попросит iOS открыть его.") }
                .listRowBackground(store.theme.base.opacity(0.60))
                Section("Пробуждение") {
                    NavigationLink {
                        ScrollView { ChallengeSettings(item:$item).padding() }.photoSurface().navigationTitle("Задания")
                    } label: { Label(item.taskName,systemImage:item.mode.symbol) }
                    Button { do { try item.validate(); preview = Session(entry:item,preview:true) } catch { self.error = error.localizedDescription } } label: { Label("Предпросмотр со звуком",systemImage:"play.circle.fill") }
                }
                .listRowBackground(store.theme.base.opacity(0.60))
                Button {
                    if item.batch == nil { saveEntry() } else { confirmEdit = true }
                } label: {
                    Text(store.working ? "Сохраняю…" : item.batch != nil ? "Сохранить изменения" : "Сохранить и включить").font(.headline).frame(maxWidth:.infinity).foregroundStyle(.white)
                }.listRowBackground(store.theme.solid).disabled(store.working)
            }.scrollContentBackground(.hidden).photoSurface()
            .alert("Изменить одну ночь?",isPresented:$confirmEdit) {
                Button("Отмена",role:.cancel) {}
                Button("Сохранить") { saveEntry() }
            } message: { Text(impact) }
            .navigationTitle(item.batch == nil ? "Будильник" : "Ночь по плану").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button("Отмена") { dismiss() } } }
            .alert("Wake Up",isPresented:Binding(get:{!error.isEmpty},set:{_ in error = ""})) {
                Button("Понятно") {}
            } message: { Text(error) }
        }.fullScreenCover(item:$preview) { Ring(session:$0) }.interactiveDismissDisabled(store.working)
    }
}

struct MediaShelf: View {
    @EnvironmentObject var store:Store
    @Binding var item: Entry
    @State private var video = false
    @State private var importing = false
    @State private var entries = [String]()
    @State private var error = ""
    @State private var preview: Session?
    @State private var sample: AVAudioPlayer?
    func reload() {
        let formats = video ? ["mp4","m4v","mov"] : ["mp3","wav","m4a","caf","aac"]
        entries = ((try? files.contentsOfDirectory(atPath:root.path)) ?? []).filter {
            formats.contains(($0 as NSString).pathExtension.lowercased())
        }.sorted()
    }
    func select(_ path:String) { if video { item.movie = path } else { item.song = path } }
    var body: some View {
        List {
            Picker("Тип",selection:$video) { Text("Музыка").tag(false); Text("Видео").tag(true) }.pickerStyle(.segmented)
            Button { importing = true } label: { Label("Импорт из «Файлов»",systemImage:"plus.circle.fill") }
            ForEach([""] + entries,id:\.self) { path in
                HStack {
                    if !video && !path.isEmpty { Art(path:path) }
                    Button { select(path) } label: {
                        HStack {
                            Text(path.isEmpty ? (video ? "Без клипа" : "Системный сигнал") : title(path)).lineLimit(2)
                            Spacer()
                            if (video ? item.movie : item.song) == path { Image(systemName:"checkmark.circle.fill").foregroundStyle(store.theme.accent) }
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    if !path.isEmpty {
                        Button {
                            sample?.stop()
                            if video {
                                var temp = item
                                temp.movie = path
                                preview = Session(entry:temp,preview:true)
                            } else {
                                if sample?.url == media(path) { sample = nil; return }
                                do {
                                    let player = try AVAudioPlayer(contentsOf:media(path))
                                    player.volume = 0.35
                                    player.play()
                                    sample = player
                                } catch { self.error = error.localizedDescription }
                            }
                        } label: { Image(systemName:sample?.url == media(path) ? "stop.circle" : "play.circle").font(.title2) }.buttonStyle(.borderless)
                    }
                }
            }
            Button("Предпросмотр клипа с музыкой") { sample?.stop(); sample = nil; preview = Session(entry:item,preview:true) }
        }.photoSurface().navigationTitle("Медиатека")
        .onAppear { reload() }.onDisappear { sample?.stop() }
        .onReceive(NotificationCenter.default.publisher(for:UIApplication.didEnterBackgroundNotification)) { _ in sample?.stop() }
        .onChange(of:video) { _,_ in sample?.stop();sample = nil;reload() }
        .fileImporter(isPresented:$importing,allowedContentTypes:video ? [.movie] : [.audio],allowsMultipleSelection:true) { result in
            do {
                for url in try result.get() { select(try copyMedia(url,video:video)) }
            } catch { self.error = error.localizedDescription }
            reload()
        }
        .fullScreenCover(item:$preview) { Ring(session:$0) }
        .alert("Медиатека",isPresented:Binding(get:{!error.isEmpty},set:{_ in error = ""})) { Button("Закрыть") {} } message: { Text(error) }
    }
}
struct Art: View {
    @EnvironmentObject var store:Store
    let path: String
    @State private var image: UIImage?
    var body: some View {
        Group {
            if let image { Image(uiImage:image).resizable().scaledToFill() }
            else { Image(systemName:"music.note").foregroundStyle(.white) }
        }.frame(width:44,height:44).background(store.theme.solid).clipShape(RoundedRectangle(cornerRadius:9))
        .task(id:path) {
            let asset = AVURLAsset(url:media(path))
            guard let tags = try? await asset.load(.commonMetadata) else { return }
            for tag in tags where tag.commonKey == .commonKeyArtwork {
                if let bytes = try? await tag.load(.dataValue) { image = UIImage(data:bytes); break }
            }
        }
    }
}
