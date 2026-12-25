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
                item.reminders = remind
                try await scheduleOne(item)
            }
            if remind { try await syncBedtime() }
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
    @State private var editing:Entry?
    @State private var installing = false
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
    var reminderInfo:some View {
        Text("Напомним за час и за 5 минут до отбоя. Если через 5 минут после отбоя нет отметки, напишем ещё раз. Подъём останется по плану.").font(.footnote).foregroundStyle(.secondary)
    }
    var body:some View {
        NavigationStack {
            Form {
                if store.planEntries.isEmpty || installing {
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
                        Toggle("Напомнить об отбое",isOn:$remind)
                        if remind { reminderInfo }
                    }
                    .listRowBackground(store.theme.base.opacity(0.6))
                    if proposed.isEmpty {
                        Text("Проверь время сна. Выбери сдвиг до 12 часов и темп, при котором план займёт до 31 дня.").foregroundStyle(.orange)
                    } else {
                        Section {
                            NavigationLink { MediaShelf(item:$template) } label: { Label("Музыка и клип",systemImage:"music.note") }
                            NavigationLink { ScrollView { ChallengeSettings(item:$template).padding() }.photoSurface().navigationTitle("Задания") } label: {
                                Label(template.taskName,systemImage:template.mode.symbol)
                            }
                        } footer: {
                            Text("План закончится после последнего звонка. Другие будильники продолжат работать. Не забывай продлевать подпись приложения.")
                        }
                        .listRowBackground(store.theme.base.opacity(0.6))
                        Button {
                            Task {
                                installing = true
                                defer { installing = false }
                                do { try await store.install(proposed,template:template,remind:remind) }
                                catch { self.error = error.localizedDescription }
                            }
                        } label: {
                            Text(store.working ? "Сохраняю…" : "Включить план и будильники").bold().frame(maxWidth:.infinity).foregroundStyle(.white)
                        }.listRowBackground(store.theme.solid)
                        Section("Подъём · \(plan.days) дн. · сон \(plan.span/60) ч \(plan.span%60) мин") {
                            ForEach(proposed) { day in row(day.bed,day.wake) }
                        }
                        .listRowBackground(store.theme.base.opacity(0.6))
                    }
                } else {
                    TimelineView(.periodic(from:.now,by:30)) { tick in
                        if let next = store.planEntries.first(where:{ $0.enabled && $0.time > tick.date }),let bed = next.bedtime {
                            VStack(alignment:.leading,spacing:12) {
                                Label("Ближайшая ночь",systemImage:"moon.stars.fill").font(.headline)
                                HStack {
                                    Text(hour(bed))
                                    Image(systemName:"arrow.right").font(.title3)
                                    Text(next.clock).foregroundStyle(store.theme.accent)
                                }.font(.largeTitle.bold()).monospacedDigit()
                                Text(next.time,format:.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier:"ru_RU"))).font(.subheadline)
                                if let stamp = next.checkedIn {
                                    Label("Отбой отмечен в " + hour(stamp) + ". Спокойной ночи!",systemImage:"checkmark.circle.fill").foregroundStyle(store.theme.accent)
                                } else {
                                    Button { store.confirmBed(next) } label: {
                                        Label("Ложусь спать",systemImage:"moon.zzz.fill").bold().frame(maxWidth:.infinity)
                                    }.buttonStyle(.borderedProminent).tint(store.theme.solid)
                                    Text("Отметка отключит напоминания на эту ночь. Будильник останется включён.").font(.footnote).foregroundStyle(.secondary)
                                }
                            }.padding(.vertical,6)
                        }
                    }.listRowBackground(store.theme.base.opacity(0.7))
                    Section {
                        Toggle("Напоминания об отбое",isOn:Binding(get:{store.planEntries.first?.reminders == true},set:{ value in
                            Task { do { try await store.setReminders(value) } catch { self.error = error.localizedDescription } }
                        }))
                        reminderInfo
                    }.listRowBackground(store.theme.base.opacity(0.6))
                    Section {
                        ForEach(store.planEntries) { item in
                            let canEdit = item.enabled && item.time > .now
                            Button { editing = item } label: {
                                VStack(alignment:.leading,spacing:5) {
                                    HStack {
                                        row(item.bedtime ?? item.time,item.time)
                                        if canEdit { Image(systemName:"pencil").font(.caption) }
                                    }
                                    if let stamp = item.checkedIn {
                                        Label("Отметка в " + hour(stamp),systemImage:"checkmark.circle").font(.caption)
                                    } else if item.time <= .now { Text("Без отметки").font(.caption) }
                                }.opacity(canEdit ? 1 : 0.6)
                            }.buttonStyle(.plain).disabled(!canEdit)
                        }
                    } header: { Text("Звонки по плану") } footer: { Text("Нажми на будущий звонок, чтобы изменить только эту ночь.") }
                    .listRowBackground(store.theme.base.opacity(0.6))
                    if let final = store.planEntries.last, final.time <= .now {
                        Button("Продолжить ежедневно в " + final.clock) {
                            Task {
                                var regular = final
                                regular.id = UUID(); regular.batch = nil; regular.systemID = nil; regular.checkedIn = nil; regular.reminders = nil; regular.bedtime = nil; regular.days = Set(0...6)
                                do { try await store.enable(regular); try store.clearPlan() }
                                catch { self.error = error.localizedDescription }
                            }
                        }
                    }
                    Button("Убрать план",role:.destructive) { stopping = true }
                }
            }.disabled(store.working).scrollContentBackground(.hidden).photoSurface()
            .navigationTitle("Режим сна").toolbar { Button("Готово") { dismiss() }.disabled(store.working) }
            .sheet(item:$editing) { night in Editor(item:night) }
            .confirmationDialog("Отменить все звонки и напоминания этого плана?",isPresented:$stopping,titleVisibility:.visible) {
                Button("Убрать план",role:.destructive) {
                    do { try store.clearPlan() } catch { self.error = error.localizedDescription }
                }
            }
            .alert("Режим сна",isPresented:Binding(get:{!error.isEmpty},set:{_ in error = ""})) { Button("Закрыть") {} } message: { Text(error) }
        }.interactiveDismissDisabled(store.working)
    }
}
