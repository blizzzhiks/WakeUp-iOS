import Foundation

enum Challenge:String,Codable,CaseIterable,Identifiable {
    case plain, math, push, combo, qr, pushCode, mathCode, all
    init(from decoder:Decoder) throws {
        let container = try decoder.singleValueContainer()
        let value = try container.decode(String.self)
        if value == "squat" { self = .push; return }
        guard let mode = Self(rawValue:value) else {
            throw DecodingError.dataCorruptedError(in:container,debugDescription:"Unknown challenge")
        }
        self = mode
    }
    var id:String { rawValue }
    static let tasks:[Challenge] = [.push,.math,.qr]
    var steps:[Challenge] {
        switch self {
        case .plain: return []
        case .push,.math,.qr: return [self]
        case .combo: return [.push,.math]
        case .pushCode: return [.push,.qr]
        case .mathCode: return [.math,.qr]
        case .all: return Self.tasks
        }
    }
    func toggling(_ task:Challenge) -> Self {
        let selection = Set(steps).symmetricDifference([task])
        return Self.allCases.first { Set($0.steps) == selection } ?? self
    }
    var name:String {
        switch self {
        case .plain: return "Обычный"
        case .math: return "Математика"
        case .push: return "Отжимания"
        case .qr: return "QR-код или штрихкод"
        default: return steps.map { $0 == .qr ? "Код" : $0.name }.joined(separator:" → ")
        }
    }
    var symbol:String {
        switch self {
        case .plain: return "bell.fill"
        case .math: return "x.squareroot"
        case .push: return "figure.strengthtraining.functional"
        case .qr: return "barcode.viewfinder"
        default: return "list.number"
        }
    }
    func title(for step:Challenge) -> String {
        let text = step == .math ? "Реши задачу" : step.name
        guard steps.count > 1,let i = steps.firstIndex(of:step) else { return text }
        return "\(i+1) / \(steps.count) · \(text)"
    }
    func next(after step:Challenge) -> Challenge? {
        guard let i = steps.firstIndex(of:step),i+1 < steps.count else { return nil }
        return steps[i+1]
    }
    var requiresTask:Bool { !steps.isEmpty }
    func canComplete(step:Challenge,count:Int,target:Int,answer:Int?,solution:Int,code:String,expected:String?) -> Bool {
        guard steps.contains(step) || (self == .plain && step == .plain) else { return false }
        switch step {
        case .plain: return self == .plain
        case .math: return answer == solution
        case .push: return target > 0 && count >= target
        case .qr: return Self.accepts(code,expected:expected)
        default: return false
        }
    }
    var reps:Bool { steps.contains(.push) }
    var usesMath:Bool { steps.contains(.math) }
    var scans:Bool { steps.contains(.qr) }
    static func accepts(_ value:String,expected:String?) -> Bool {
        !value.isEmpty && (expected == nil || value == expected)
    }
}

struct SleepDay:Identifiable,Equatable {
    let bed:Date
    let wake:Date
    var id:Date { wake }
}
struct SleepPlan {
    var bed = 120
    var wake = 720
    var goal = 540
    var step = 30
    var every = 2
    var span:Int { (wake-bed+1440)%1440 }
    var advance:Int { (wake-goal+1440)%1440 }
    var days:Int { ((advance+step-1)/step)*every+1 }
    func dates(after now:Date,cal:Calendar = .current) -> [SleepDay] {
        guard span > 0, advance <= 720, days <= 31,
              let first = cal.nextDate(after:now,matching:DateComponents(hour:wake/60,minute:wake%60,second:0),matchingPolicy:.nextTime) else { return [] }
        let base = cal.startOfDay(for:first)
        return (0..<days).compactMap { i in
            let offset = min(advance,i/every*step)
            guard let day = cal.date(byAdding:.day,value:i,to:base),
                  let time = cal.date(bySettingHour:(wake-offset+1440)%1440/60,minute:(wake-offset+1440)%60,second:0,of:day),
                  let night = cal.date(byAdding:.minute,value:-span,to:time) else { return nil }
            return SleepDay(bed:night,wake:time)
        }
    }
}

struct Puzzle {
    let text: String
    let answer: Int
    init(_ level: Int) {
        let a = Int.random(in: 3...12), b = Int.random(in: 2...12)
        switch level {
        case 5:
            text = "\(a) × \(b)"
            answer = a*b
        case 4:
            let x = Int.random(in: 2...15), factor = Int.random(in: 2...6)
            text = "\(factor)x + \(a) = \(factor*x+a)"
            answer = x
        case 3:
            if Bool.random() { text = "\(a) × \(b)"; answer = a*b }
            else { text = "\(a*b) ÷ \(a)"; answer = b }
        default:
            let n = level == 2 ? Int.random(in: 30...90) : a
            let m = level == 2 ? Int.random(in: 11...29) : b
            if Bool.random() { text = "\(n) + \(m)"; answer = n+m }
            else { text = "\(m+n) − \(n)"; answer = m }
        }
    }
}

struct BedCheck {
    let bed:Date
    let wake:Date
    func fireDate(_ stage:BedMessage,after now:Date,confirmed:Bool) -> Date? {
        guard !confirmed else { return nil }
        let when = bed.addingTimeInterval(stage.offset)
        return when > now && when < wake ? when : nil
    }
    func reminders(after now:Date,confirmed:Bool) -> [Date] {
        BedMessage.allCases.compactMap { fireDate($0,after:now,confirmed:confirmed) }
    }
    func fits(previous:Date?,next:Date?,now:Date) -> Bool {
        if let previous,bed <= previous { return false }
        if let next,wake >= next { return false }
        return bed < wake && wake > now
    }
}

struct AlarmSlot:Equatable {
    let fixed:Date?
    let hour:Int
    let minute:Int
    let days:Set<Int>
    let song:String
    var single:Bool { fixed == nil && days.isEmpty }
    func fireDate(after now:Date,calendar:Calendar = .current) -> Date? {
        if let fixed { return fixed }
        guard single else { return nil }
        return calendar.nextDate(after:now,matching:DateComponents(hour:hour,minute:minute,second:0),matchingPolicy:.nextTime)
    }
    func canReuse(_ old:Self?,registered:Bool) -> Bool {
        // A saved one-shot might refer to a fired alarm, even at the same clock time.
        !single && registered && old == self
    }
}

enum BedMessage:String,CaseIterable {
    case before, soon, late
    var offset:TimeInterval {
        switch self {
        case .before: return -3600
        case .soon: return -300
        case .late: return 300
        }
    }
    func options(bed:String) -> [String] {
        switch self {
        case .before: return [
            "дружище через час отбой если в \(bed) ты не будешь в кровати это не круто",
            "бро если через час ты ещё не будешь храпеть всё потрачено",
            "дружище через час отбой не дай бог не дай бог ты не уснешь"
        ]
        case .soon: return [
            "дружище через пять минут уже должен спать давай выключай свой playstation и ложись спать",
            "через пять минут отбой давай всё баиньки",
            "через пять минут чтобы уже в кровате лежал это приказ",
            "всё дружище заканчиваем ты и так весь день тиктоки смотришь пять минут у тебя осталось"
        ]
        case .late: return [
            "дружище мы с тобой договорились а ты нарушил правила договора давай всё спать",
            "бро чё за дела пять минут прошло а ты ещё не отметился всё спать давай",
            "ты чё забыл про меня"
        ]
        }
    }
    func pick(previous:Int?,saved:Int?) -> Int {
        let choices = options(bed:"").indices.filter { $0 != previous }
        if let saved,choices.contains(saved) { return saved }
        return choices.randomElement() ?? 0
    }
    static func identifiers(_ id:String) -> [String] {
        [id] + allCases.map { id + "." + $0.rawValue }
    }
}
