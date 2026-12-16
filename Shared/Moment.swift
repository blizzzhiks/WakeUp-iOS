import Foundation
struct Moment: Codable {
    let hour: Int
    let minute: Int
    let days: [Int]
    let once: Date?
    let track: String
    func next(_ now: Date, calendar: Calendar = .current) -> Date? {
        if days.isEmpty { return once.flatMap { $0 > now ? $0 : nil } }
        return days.compactMap { day in
            calendar.nextDate(after:now,matching:DateComponents(hour:hour,minute:minute,second:0,weekday:(day+1)%7+1),matchingPolicy:.nextTime)
        }.min()
    }
}
