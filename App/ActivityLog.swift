import Foundation

enum StatPeriod:String,CaseIterable,Identifiable {
    case day = "День", week = "Неделя", month = "Месяц", all = "Всё время"
    var id:String { rawValue }
    var unit:Calendar.Component {
        switch self {
        case .day: return .day
        case .week: return .weekOfYear
        case .month,.all: return .month
        }
    }
    func range(_ anchor:Date,cal:Calendar) -> DateInterval? {
        self == .all ? nil : cal.dateInterval(of:unit,for:anchor)
    }
}

struct ActivityTotals:Codable {
    var values:[String:Int] = [:]
    var alarms = 0
    subscript(_ kind:Exercise) -> Int { values[kind.rawValue,default:0] }
    mutating func add(_ other:Self) {
        alarms += other.alarms
        for (key,value) in other.values { values[key,default:0] += value }
    }
}

struct ActivityLog:Codable {
    // Only numeric totals and the current session's high-water marks live on disk.
    private(set) var hours:[Date:ActivityTotals] = [:]
    private var lastSession:UUID?
    private var stages:[Int:Int] = [:]
    private var finished = false
    @discardableResult
    mutating func record(_ id:UUID,preview:Bool,stage:Int = 0,goal:ExerciseGoal? = nil,
                         count:Int = 0,at now:Date,cal:Calendar) -> Bool {
        guard !preview,let start = cal.dateInterval(of:.hour,for:now)?.start else { return false }
        if lastSession != id {
            lastSession = id
            stages = [:]
            finished = false
        }
        guard !finished else { return false }
        if let goal {
            let previous = stages[stage,default:0]
            let n = min(count,goal.target)
            guard n > previous else { return false }
            hours[start,default:ActivityTotals()].values[goal.kind.rawValue,default:0] += n-previous
            stages[stage] = n
        } else {
            hours[start,default:ActivityTotals()].alarms += 1
            finished = true
        }
        return true
    }
    func summary(_ period:StatPeriod,anchor:Date,now:Date,cal:Calendar) -> ActivityReport {
        let span = period.range(anchor,cal:cal)
        var report = ActivityReport()
        var days:[Date:ActivityTotals] = [:]
        for (date,totals) in hours {
            let day = cal.startOfDay(for:date)
            days[day,default:ActivityTotals()].add(totals)
            if let span, date < span.start || date >= span.end { continue }
            report.total.add(totals)
            let bucket:Date
            switch period {
            case .day: bucket = date
            case .week,.month: bucket = day
            case .all: bucket = cal.dateInterval(of:.month,for:date)?.start ?? day
            }
            report.buckets[bucket,default:ActivityTotals()].add(totals)
        }
        let active = Set(days.filter { !$0.value.values.isEmpty }.keys)
        report.activeDays = active
        for kind in Exercise.allCases {
            report.records[kind.rawValue] = days.values.map { $0[kind] }.max() ?? 0
        }
        var cursor = cal.startOfDay(for:now)
        if !active.contains(cursor) { cursor = cal.date(byAdding:.day,value:-1,to:cursor) ?? cursor }
        while active.contains(cursor) {
            report.streak += 1
            guard let prior = cal.date(byAdding:.day,value:-1,to:cursor) else { break }
            cursor = prior
        }
        if let span {
            let step:Calendar.Component = period == .day ? .hour : .day
            var date = span.start
            while date < span.end {
                report.axis.append(date)
                guard let next = cal.date(byAdding:step,value:1,to:date),next > date else { break }
                date = next
            }
        } else if let first = report.buckets.keys.min() {
            var date = first
            while date <= now {
                report.axis.append(date)
                guard let next = cal.date(byAdding:.month,value:1,to:date),next > date else { break }
                date = next
            }
        }
        return report
    }
}

struct ActivityReport {
    var total = ActivityTotals()
    var buckets:[Date:ActivityTotals] = [:]
    var axis:[Date] = []
    var streak = 0
    var records:[String:Int] = [:]
    var activeDays = Set<Date>()
}
