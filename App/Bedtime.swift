import SwiftUI
import UserNotifications
import AlarmKit

final class BedNotifications:NSObject,UNUserNotificationCenterDelegate {
    static let shared = BedNotifications()
    func userNotificationCenter(_ center:UNUserNotificationCenter,willPresent notification:UNNotification,
        withCompletionHandler completionHandler:@escaping (UNNotificationPresentationOptions)->Void) {
        completionHandler([.banner,.sound,.list])
    }
    func userNotificationCenter(_ center:UNUserNotificationCenter,didReceive response:UNNotificationResponse,
        withCompletionHandler completionHandler:@escaping ()->Void) {
        UserDefaults.standard.set(true,forKey:"openSleep")
        DispatchQueue.main.async { NotificationCenter.default.post(name:Notification.Name("openSleep"),object:nil) }
        completionHandler()
    }
}

extension Store {
    func clearReminders(_ item:Entry) {
        let id = item.id.uuidString
        let ids = BedMessage.identifiers(id)
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers:ids)
        center.removeDeliveredNotifications(withIdentifiers:ids)
    }
    // Keep the nearest requests queued. A full month has up to 93 notifications.
    func syncBedtime() async throws {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        let nights = planEntries
        let now = Date()
        var last = [String:Int]()
        var requests = [(date:Date,id:String,text:String)]()
        var changed = false
        for night in nights {
            guard let bed = night.bedtime else { continue }
            let check = BedCheck(bed:bed,wake:night.time)
            let clock = bed.formatted(.dateTime.hour(.twoDigits(amPM:.omitted)).minute(.twoDigits).locale(Locale(identifier:"ru_RU")))
            var picks = night.bedChoices ?? [:]
            for stage in BedMessage.allCases {
                let key = stage.rawValue
                let choice = stage.pick(previous:last[key],saved:picks[key])
                picks[key] = choice
                last[key] = choice
                guard night.enabled,night.reminders == true,
                      let when = check.fireDate(stage,after:now,confirmed:night.checkedIn != nil) else { continue }
                requests.append((when,night.id.uuidString+"."+key,stage.options(bed:clock)[choice]))
            }
            if picks != night.bedChoices,let i = entries.firstIndex(where:{ $0.id == night.id }) {
                entries[i].bedChoices = picks
                changed = true
            }
        }
        if changed { save() }
        let owned = Set(nights.flatMap { BedMessage.identifiers($0.id.uuidString) })
        let old = pending.filter { owned.contains($0.identifier) }
        let capacity = max(0,63 - (pending.count-old.count))
        let window = requests.sorted { $0.date < $1.date }.prefix(capacity)
        let keep = Set(window.map { $0.id })
        let obsolete = old.map { $0.identifier }.filter { !keep.contains($0) }
        if !obsolete.isEmpty { center.removePendingNotificationRequests(withIdentifiers:obsolete) }
        for request in window {
            if let previous = old.first(where:{ $0.identifier == request.id }),
               previous.content.body == request.text,previous.content.title.isEmpty,
               let trigger = previous.trigger as? UNCalendarNotificationTrigger,
               let due = trigger.nextTriggerDate(),abs(due.timeIntervalSince(request.date)) < 1 { continue }
            guard request.date > .now else { continue }
            let content = UNMutableNotificationContent()
            content.body = request.text
            content.sound = .default
            let parts = Calendar.current.dateComponents([.year,.month,.day,.hour,.minute],from:request.date)
            let trigger = UNCalendarNotificationTrigger(dateMatching:parts,repeats:false)
            try await center.add(UNNotificationRequest(identifier:request.id,content:content,trigger:trigger))
        }
    }
    func setReminders(_ enabled:Bool) async throws {
        guard !working else { return }
        working = true
        defer { working = false }
        if enabled {
            guard try await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound]) else {
                throw issue("Разреши уведомления Wake Up в настройках iPhone.")
            }
        }
        for i in entries.indices where entries[i].batch != nil { entries[i].reminders = enabled }
        save()
        if !enabled {
            for night in planEntries { clearReminders(night) }
            return
        }
        try await syncBedtime()
    }
    func migrateBedtime() async {
        guard !working,let first = planEntries.first else { return }
        if first.reminders != nil {
            if first.reminders == true { await refillBedtime() }
            return
        }
        let requests = await UNUserNotificationCenter.current().pendingNotificationRequests()
        guard !working,planEntries.first?.batch == first.batch,planEntries.first?.reminders == nil else { return }
        let ids = Set(requests.map { $0.identifier })
        let enabled = planEntries.contains { ids.contains($0.id.uuidString) }
        do { try await setReminders(enabled) } catch { self.error = error.localizedDescription }
    }
    func refillBedtime() async {
        guard !working,planEntries.first?.reminders == true else { return }
        working = true
        defer { working = false }
        do { try await syncBedtime() } catch { self.error = error.localizedDescription }
    }
    func confirmBed(_ item:Entry) {
        guard !working,let i = entries.firstIndex(where:{ $0.id == item.id && $0.enabled && $0.time > .now }) else { return }
        entries[i].checkedIn = .now
        clearReminders(item)
        save()
        Task { await refillBedtime() }
    }
    func editNight(_ item:Entry) async throws {
        try item.validate()
        let nights = planEntries
        guard !working,let i = nights.firstIndex(where:{ $0.id == item.id && $0.enabled }),
              let bed = item.bedtime,nights[i].time > .now else { throw issue("Этот звонок уже прошёл или недоступен.") }
        guard BedCheck(bed:bed,wake:item.time).fits(previous:i > 0 ? nights[i-1].time : nil,
            next:i+1 < nights.count ? nights[i+1].bedtime : nil,now:.now),item.time.timeIntervalSince(bed) < 86400 else {
            throw issue("Проверь даты. Отбой должен быть до подъёма, а эта ночь не должна пересекаться с соседними.")
        }
        working = true
        defer { working = false }
        guard try await manager.requestAuthorization() == .authorized else { throw issue("Разреши будильники для Wake Up.") }
        var revised = item
        revised.checkedIn = nights[i].checkedIn
        revised.reminders = nights[i].reminders
        revised.bedChoices = nights[i].bedChoices
        try await scheduleOne(revised)
        do { try await syncBedtime() }
        catch { throw issue("Звонок сохранён. Не удалось обновить напоминания. Выключи и включи их в режиме сна.") }
    }
}
