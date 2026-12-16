import SwiftUI
import AlarmKit
import UserNotifications

extension Store {
    var planEntries:[Entry] { entries.filter { $0.batch != nil }.sorted { $0.time < $1.time } }
    func clearPlan() throws {
        for entry in planEntries { try disable(entry,delete:true) }
    }
    func install(_ plan:[SleepDay],template:Entry,remind:Bool) async throws {
        try template.validate()
        guard !working, planEntries.isEmpty, let first = plan.first, first.wake > .now else { throw issue("Проверь время начала плана.") }
        working = true
        defer { working = false; publishWidget(force:true) }
        guard try await manager.requestAuthorization() == .authorized else { throw issue("Разреши будильники для Wake Up.") }
        let center = UNUserNotificationCenter.current()
        if remind {
            guard try await center.requestAuthorization(options:[.alert,.sound]) else { throw issue("Разреши уведомления или отключи напоминания об отбое.") }
        }
        let batch = UUID()
        do {
            for day in plan {
                var item = template
                item.id = UUID()
                item.time = day.wake
                item.days = []
                item.batch = batch
                item.bedtime = day.bed
                try await scheduleOne(item)
                let when = day.bed.addingTimeInterval(-1800)
                if remind && when > .now {
                    let content = UNMutableNotificationContent()
                    content.title = "До отбоя полчаса"
                    content.body = "Пора готовиться ко сну. Подъём в " + item.clock
                    content.sound = .default
                    let parts = Calendar.current.dateComponents([.year,.month,.day,.hour,.minute],from:when)
                    let trigger = UNCalendarNotificationTrigger(dateMatching:parts,repeats:false)
                    try await center.add(UNNotificationRequest(identifier:item.id.uuidString,content:content,trigger:trigger))
                }
            }
        } catch {
            let reason = error.localizedDescription
            do { try clearPlan() }
            catch { throw issue("План включён частично. Проверь оставшиеся звонки и останови план. " + reason) }
            throw issue("План не включён. " + reason)
        }
    }
}

struct SleepView:View {
    @EnvironmentObject var store:Store
    @Environment(\.dismiss) var dismiss
    @State private var plan = SleepPlan()
    @State private var template = Entry()
    @State private var remind = true
    @State private var stopping = false
    @State private var error = ""
    var proposed:[SleepDay] { plan.dates(after:.now) }
    func picker(_ label:String,_ key:WritableKeyPath<SleepPlan,Int>) -> some View {
        let binding = Binding<Date>(get:{
            let minutes = plan[keyPath:key]
            return Calendar.current.date(bySettingHour:minutes/60,minute:minutes%60,second:0,of:.now) ?? .now
        },set:{ date in
            let c = Calendar.current
            plan[keyPath:key] = 60*c.component(.hour,from:date)+c.component(.minute,from:date)
        })
        return DatePicker(label,selection:binding,displayedComponents:.hourAndMinute).environment(\.locale,Locale(identifier:"ru_RU"))
    }
    func hour(_ date:Date) -> String { date.formatted(.dateTime.hour(.twoDigits(amPM:.omitted)).minute(.twoDigits)) }
    func row(_ night:Date,_ morning:Date) -> some View {
        HStack {
            Text(morning,format:.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(Locale(identifier:"ru_RU"))).font(.subheadline)
            Spacer()
            Text(hour(night)).foregroundStyle(.secondary)
            Image(systemName:"arrow.right").font(.caption).foregroundStyle(.secondary)
            Text(hour(morning)).bold().foregroundStyle(store.theme.accent)
        }.monospacedDigit()
    }
    var body:some View {
        NavigationStack {
            Form {
                if store.planEntries.isEmpty || store.working {
                    Section {
                        picker("Ложусь",\.bed)
                        picker("Встаю",\.wake)
                        picker("Хочу вставать",\.goal)
                    }
                    .listRowBackground(store.theme.base.opacity(0.6))
                    Section("Сдвиг к более раннему подъёму") {
                        Picker("Шаг",selection:$plan.step) {
                            ForEach([15,30,45,60],id:\.self) { Text("\($0) мин").tag($0) }
                        }
                        Picker("Интервал",selection:$plan.every) {
                            Text("Каждый день").tag(1)
                            Text("Каждые 2 дня").tag(2)
                            Text("Каждые 3 дня").tag(3)
                        }
                        Toggle("За 30 минут до отбоя",isOn:$remind)
                    }
                    .listRowBackground(store.theme.base.opacity(0.6))
                    if proposed.isEmpty {
                        Text("Проверь время сна. Выбери сдвиг до 12 часов и темп, при котором план займёт до 31 дня.").foregroundStyle(.orange)
                    } else {
                        Section {
                            NavigationLink { MediaShelf(item:$template) } label: { Label("Музыка и клип",systemImage:"music.note") }
                            NavigationLink { ScrollView { ChallengeSettings(item:$template).padding() }.photoSurface().navigationTitle("Задания") } label: {
                                Label(template.mode.name,systemImage:template.mode.symbol)
                            }
                        } footer: {
                            Text("План закончится после последнего звонка. Другие будильники продолжат работать. Не забывай продлевать подпись приложения.")
                        }
                        .listRowBackground(store.theme.base.opacity(0.6))
                        Section("Подъём · \(plan.days) дн. · сон \(plan.span/60) ч \(plan.span%60) мин") {
                            ForEach(proposed) { day in row(day.bed,day.wake) }
                        }
                        .listRowBackground(store.theme.base.opacity(0.6))
                        Button {
                            Task {
                                do { try await store.install(proposed,template:template,remind:remind) }
                                catch { self.error = error.localizedDescription }
                            }
                        } label: {
                            Text(store.working ? "Сохраняю…" : "Включить план").bold().frame(maxWidth:.infinity).foregroundStyle(.white)
                        }.listRowBackground(store.theme.solid)
                    }
                } else {
                    Section("Звонки по плану") {
                        ForEach(store.planEntries) { item in
                            row(item.bedtime ?? item.time,item.time).opacity(item.enabled ? 1 : 0.45)
                        }
                    }
                    .listRowBackground(store.theme.base.opacity(0.6))
                    if let final = store.planEntries.last, final.time <= .now {
                        Button("Продолжить ежедневно в " + final.clock) {
                            Task {
                                var regular = final
                                regular.id = UUID(); regular.batch = nil; regular.bedtime = nil; regular.days = Set(0...6)
                                do { try await store.enable(regular); try store.clearPlan() }
                                catch { self.error = error.localizedDescription }
                            }
                        }
                    }
                    Button("Убрать план",role:.destructive) { stopping = true }
                }
            }.disabled(store.working).scrollContentBackground(.hidden).photoSurface()
            .navigationTitle("Режим сна").toolbar { Button("Готово") { dismiss() }.disabled(store.working) }
            .confirmationDialog("Отменить все звонки и напоминания этого плана?",isPresented:$stopping,titleVisibility:.visible) {
                Button("Убрать план",role:.destructive) {
                    do { try store.clearPlan() } catch { self.error = error.localizedDescription }
                }
            }
            .alert("Режим сна",isPresented:Binding(get:{!error.isEmpty},set:{_ in error = ""})) { Button("Закрыть") {} } message: { Text(error) }
        }.interactiveDismissDisabled(store.working)
    }
}
