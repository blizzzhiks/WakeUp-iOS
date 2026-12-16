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
