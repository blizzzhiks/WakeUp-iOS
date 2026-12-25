import Foundation

// Vertical block matching on a single 48 x 64 luma thumbnail. Positive = down.
// No camera frames are stored on disk or included in widget sync.
enum VerticalMotion {
    static func shift(_ a:[UInt8],_ b:[UInt8]) -> Int {
        guard a.count == 3072,b.count == 3072 else { return 0 }
        var votes = [Int]()
        for y in stride(from:8,through:48,by:5) {
            for x in stride(from:10,through:34,by:6) {
                func cost(_ d:Int) -> Int {
                    var s = 0
                    for j in y..<y+6 {
                        for i in x..<x+5 {
                            s += abs(Int(a[j*48+i])-Int(b[(j+d)*48+i]))
                        }
                    }
                    return s
                }
                let base = cost(0)
                guard base >= 240 else { continue }
                var best = 0, least = base
                for d in -8...8 where d != 0 {
                    let loss = cost(d)+abs(d)*12
                    if loss < least { least = loss; best = d }
                }
                if least*100 < base*76 { votes.append(best) }
            }
        }
        guard votes.count >= 5 else { return 0 }
        return votes.sorted()[votes.count/2]
    }
}

struct MotionCycle {
    var down = 0
    var back = 0
    private var start:Double?
    private var last:Double?
    mutating func update(_ dy:Int,at t:Double) -> Bool {
        if let last,t-last > 0.38 { self = MotionCycle() }
        if let start,t-start > 3 { self = MotionCycle() }
        last = t
        let needed = 22
        if down < needed {
            if dy > 0 && down == 0 { start = t }
            down = max(0,down+dy)
        } else {
            back = max(0,back-dy)
        }
        guard let start,t-start >= 0.40,back >= 9 else { return false }
        self = MotionCycle()
        return true
    }
}

struct BodySample {
    let shoulders:Double
    let width:Double
    let nose:Double?
    let anchor:Double?
    let angle:Double?
    var height:Double? { anchor.map { $0-shoulders } }
}

struct BodyCounter {
    var count = 0
    var hint = "Покажи голову и плечи"
    private var top:BodySample?
    private var stable = 0
    private var candidate:BodySample?
    private var steadySince = 0.0
    private var deepest = 0.0
    private var lastDrop = 0.0
    private var headFrames = 0
    private var low = 0
    private var high = 0
    private var bottom = false
    private var lastSeen = -1.0
    private var lastCount = -1.0
    private var changed = -1.0
    private var flow = MotionCycle()
    private var returned = -10.0
    private var corroborated = -10.0
    private var lost = -10.0
    var calibrated:Bool { top != nil }
    mutating func reset() {
        let saved = count
        self = BodyCounter()
        count = saved
    }
    private func handShift(_ a:BodySample,_ b:BodySample) -> Double {
        guard let x = a.anchor,let y = b.anchor else { return 0 }
        return abs(x-y)
    }
    // Test actual stability, not just the number of frames that contain a person.
    private mutating func steadyTop(_ b:BodySample,at t:Double) -> Bool {
        guard (b.angle ?? 180) >= 132, (b.height ?? 1) > 0.09 else {
            candidate = nil
            stable = 0
            return false
        }
        guard let c = candidate,abs(c.shoulders-b.shoulders) < 0.033,
              abs(c.width-b.width) < max(0.055,c.width*0.22),
              handShift(c,b) < 0.05 else {
            candidate = b
            steadySince = t
            stable = 1
            return false
        }
        stable += 1
        return stable >= 4 && t-steadySince >= 0.28
    }
    private mutating func arm(_ b:BodySample,at t:Double) {
        let previous = lastCount
        reset()
        lastCount = previous
        top = b
        changed = t
        lastSeen = t
        hint = "Готово · опускайся"
    }
    mutating func feed(_ body:BodySample?,dy:Int,at t:Double,headY:Double? = nil) {
        if lastSeen >= 0 && t-lastSeen > 1.65 { reset() }
        if calibrated && flow.update(dy,at:t) { returned = t }
        guard let b = body,b.width > 0.035 else {
            if calibrated { lost = t }
            // A head by itself cannot start a rep. Bridge missing shoulders only
            // after the torso has already started descending.
            if let base = top,let nose = base.nose,let y = headY,
               !bottom,t-lastSeen < 0.45,t-corroborated < 0.45,
               lastDrop > 0.042,y-nose > max(0.11,base.width*0.36) {
                headFrames += 1
                if headFrames >= 2 && t-changed >= 0.16 {
                    bottom = true
                    changed = t
                    deepest = lastDrop
                }
            } else { headFrames = 0 }
            candidate = nil
            stable = 0
            high = 0
            hint = calibrated ? "Вернись в исходную позу" : "Покажи голову и плечи"
            return
        }
        headFrames = 0
        lastSeen = t
        let steady = steadyTop(b,at:t)
        guard let base = top else {
            hint = "Замри на прямых руках"
            if steady { arm(b,at:t) }
            return
        }
        let drop = b.shoulders-base.shoulders
        let depth = min(0.18,max(0.075,base.width*0.29))
        let head = b.nose.flatMap { v in base.nose.map { v-$0 } }
        let bent = (b.angle ?? 180) < 138
        let compressed = (b.height ?? 1) < (base.height ?? 0)*0.78
        lastDrop = drop
        let scale = b.width/base.width
        let movedHands = handShift(base,b) > 0.085
        let shifted = movedHands || scale < 0.68 || scale > 1.48
        if shifted && !bottom && steady {
            arm(b,at:t)
            return
        }
        let follows = (head ?? 0) > depth*0.78
        let enough = !movedHands && ((drop > depth && (follows || bent || compressed || drop > depth*1.38))
            || (drop > depth*0.65 && follows && (bent || compressed)))
        if drop > depth*0.46 || bent && compressed { corroborated = t }
        let straight = (b.angle ?? 0) >= 145
        let nearTop = drop < depth*0.46 && (straight || (head ?? 0) < depth*0.9)
        let recovered = straight && deepest-drop > depth*0.88 && drop < depth*0.85
        let backUp = !movedHands && scale > 0.52 && scale < 1.8 && (nearTop || recovered)
        // If the initial pose was captured while setting up, re-arm on a
        // stationary extended hold. Never give credit for recalibrating.
        if steady && !backUp && (straight || (b.angle == nil && !compressed && drop < depth)) &&
            (!bottom || t-changed > 0.65) && t-steadySince >= 0.50 {
            arm(b,at:t)
            return
        }
        if !bottom {
            hint = "Опускайся"
            low = enough ? low+1 : 0
            if low >= 2 && t-changed >= 0.16 {
                bottom = true
                changed = t
                high = 0
            }
        }
        if bottom { deepest = max(deepest,drop); hint = "Поднимись" }
        high = backUp ? high+1 : 0
        let motionReturn = t-returned < 0.95 && (t-corroborated < 2.3 || t-lost < 1.2)
        if high >= 2 && (motionReturn || (bottom && t-changed >= 0.14)) && t-lastCount > 0.5 {
            count += 1
            lastCount = t
            arm(b,at:t)
            hint = "Засчитано"
        } else if !bottom && steady && backUp && abs(drop) > 0.015 && t-steadySince >= 0.42 {
            arm(b,at:t)
        }
    }
}

enum Exercise:String,Codable,CaseIterable,Identifiable {
    case push, crunch, pull, plank
    var id:String { rawValue }
    var name:String {
        switch self {
        case .push: return "Отжимания"
        case .crunch: return "Скручивания"
        case .pull: return "Подтягивания"
        case .plank: return "Планка"
        }
    }
    var placement:String {
        switch self {
        case .push: return "Поставь iPhone перед собой или сбоку. Замри на прямых руках."
        case .crunch: return "Поставь iPhone сбоку или у стоп чуть выше колен. Ляг на спину, покажи плечи и таз или колени."
        case .pull: return "Поставь iPhone за собой. Покажи кисти и плечи. Начни с короткой паузы в висе."
        case .plank: return "Поставь iPhone на пол перед собой. Покажи оба плеча и локти. Встань на предплечья — время пойдёт само."
        }
    }
}
struct ExerciseGoal:Codable,Identifiable,Equatable {
    let kind:Exercise
    var target:Int
    var id:Exercise { kind }
    init(_ kind:Exercise,_ amount:Int? = nil) {
        self.kind = kind
        target = kind == .plank ? min(300,max(10,amount ?? 30)) : min(100,max(1,amount ?? (kind == .pull ? 5 : 10)))
    }
    static func resolve(_ list:[Self]?,legacy:Int?) -> [Self] {
        guard let list,!list.isEmpty else { return [Self(.push,min(30,max(5,legacy ?? 10)))] }
        return list.map { Self($0.kind,$0.target) }
    }
}

// Normalized image coordinates, y grows down. Never integrate time across missing frames.
struct CrunchFace {
    let x:Double
    let y:Double
    let size:Double
}
struct WorkoutFrame {
    var body:BodySample
    var elbow:Double? = nil
    var hips:Double? = nil
    var knees:Double? = nil
    var torsoX:Double? = nil
    var pairedArms = false
    var aligned = false
    var shoulderX = 0.5
    var hasGrip = false
}
struct WorkoutCounter {
    let kind:Exercise
    var push = BodyCounter()
    var count:Int { push.count }
    var hint = "Покажись в кадре"
    private var base:WorkoutFrame?
    private var since:Double?
    private var last:Double?
    private var raised = false
    private var changed = 0.0
    private var streak = 0
    private var held = 0.0
    private var faceBase:CrunchFace?
    private var faceLast = -10.0
    private var validHold = -10.0
    private var gripLast = -10.0

    // A frontal crunch frequently hides shoulders and hips behind the knees.
    // Lock one signal per cycle so two detectors cannot credit the same rise.
    private mutating func frontCrunch(_ face:CrunchFace?,at t:Double) {
        guard let current = face else {
            streak = 0
            hint = "Покажи лицо между коленями"
            return
        }
        faceLast = t
        guard let start = faceBase else {
            faceBase = current
            changed = t
            hint = "Ляг на спину и подними плечи"
            return
        }
        if abs(start.x-current.x) > 0.17 { reset(); return }
        if !raised && current.y > start.y {
            faceBase = current
            streak = 0
            return
        }
        let lift = start.y-current.y
        let depth = max(0.078,start.size*0.9)
        let high = lift > depth && (current.size > start.size*1.08 || lift > depth*1.5)
        let low = abs(lift) < depth*0.45
        streak = (raised ? low : high) ? streak+1 : 0
        hint = raised ? "Опусти плечи" : "Подними плечи"
        guard streak >= 2,t-changed >= 0.24 else { return }
        raised.toggle()
        streak = 0
        changed = t
        if !raised {
            push.count += 1
            faceBase = current
            hint = "Засчитано"
        }
    }
    init(_ kind:Exercise = .push,saved:Int = 0) {
        self.kind = kind
        push.count = saved
        held = Double(saved)
    }
    mutating func reset() { self = Self(kind,saved:count) }
    mutating func feed(_ frame:WorkoutFrame?,dy:Int,at t:Double,face:CrunchFace? = nil,headY:Double? = nil) {
        if kind == .push {
            var b = frame?.body
            // A side profile can project both shoulders onto a single point.
            if let f = frame,f.body.width < 0.10,(f.torsoX ?? 0) > 0.12 {
                b = BodySample(shoulders:f.body.shoulders,width:0.16,nose:f.body.nose,anchor:f.body.anchor,angle:f.body.angle)
            }
            push.feed(b,dy:dy,at:t,headY:headY)
            hint = push.hint
            return
        }
        if kind == .crunch {
            if faceBase != nil && t-faceLast > 1.25 { reset() }
            if faceBase != nil || (face != nil && !raised && (frame?.torsoX ?? 0) <= 0.11) {
                if faceBase == nil { reset() }
                frontCrunch(face,at:t)
                return
            }
        }
        let dt = t - (last ?? t)
        if dt > 1.0 { reset() }
        guard let f = frame else {
            if kind == .plank { last = t; if t-validHold > 0.35 { since = nil } }
            else if base == nil { since = nil }
            streak = 0
            hint = "Пауза · вернись в кадр"
            return
        }
        let b = f.body
        if kind == .plank {
            last = t
            let recent = t-validHold <= 0.35
            let supported = f.pairedArms && f.aligned
            guard (supported || (recent && f.elbow != nil)),b.width > 0.135,let elbows = f.elbow,
                  elbows-b.shoulders > max(0.045,b.width*0.12),
                  elbows-b.shoulders < b.width*0.86,
                  (b.angle ?? 90) < 158 || abs((b.anchor ?? 2)-elbows) < 0.095,
                  (f.knees ?? 0) < elbows+0.055,
                  (f.hips ?? 0) < elbows-0.025 else {
                if !recent { since = nil }
                hint = f.pairedArms ? "Пауза · подними корпус" : "Покажи оба локтя"
                return
            }
            if supported { validHold = t }
            if !recent || since == nil { since = t }
            guard t-(since ?? t) >= 0.55 else { hint = "Замри на предплечьях"; return }
            held += max(0,dt)
            push.count = Int(held)
            hint = "Держи так"
            return
        }
        let pull = kind == .pull
        if pull {
            if (f.hasGrip || f.pairedArms),let wrists = b.anchor,wrists < b.shoulders+0.08,
               abs(wrists-(base?.body.anchor ?? wrists)) < 0.09 {
                gripLast = t
            }
            guard t-gripLast < 0.65,abs(f.shoulderX-0.5) < 0.34 else {
                if dt > 0.35 { since = nil }
                streak = 0
                hint = "Покажи обе руки и турник"
                return
            }
        } else if f.hips == nil && f.knees == nil {
            since = nil
            streak = 0
            hint = "Покажи плечи и таз или колени"
            return
        }
        last = t
        if since == nil && !raised { base = nil }
        guard let start = base, let began = since else {
            if raised { since = t; return }
            if pull && ((b.angle ?? 160) < 128 || (b.height ?? 0) > -0.095) {
                hint = "Повисни на прямых руках"
                return
            }
            base = f
            since = t
            hint = pull ? "Замри в висе" : "Ляг на спину и замри"
            return
        }
        let a = start.body
        let lift = a.shoulders-b.shoulders
        let delay = pull ? 0.45 : 0.3
        if t-began < delay && !raised {
            if abs(lift) > 0.035 || (pull && (b.angle ?? 160) < 125) { since = nil }
            return
        }
        var high:Bool
        var low:Bool
        if pull {
            guard abs(f.shoulderX-start.shoulderX) < 0.16 else { reset(); return }
            let distance = max(0.062,abs(a.height ?? 0)*0.38)
            let elbowBent = (b.angle ?? 180) < 124
            let torsoRise = (start.hips ?? 0)-(f.hips ?? 1)
            high = lift > distance && (elbowBent || torsoRise > distance*0.60 || lift > distance*1.4)
            low = abs(lift) < distance*0.40 && (b.angle ?? 160) > 120
        } else {
            let side = (start.torsoX ?? 0) > 0.11
            let reference = side ? start.hips : (start.knees ?? start.hips)
            let current = side ? f.hips : (start.knees != nil ? f.knees : f.hips)
            guard let reference,let current,abs(reference-current) < 0.12 else { streak = 0; return }
            let depth = side ? min(0.105,max(0.048,(start.torsoX ?? 0)*0.22)) : 0.065
            let rise = lift+current-reference
            high = rise > depth && lift > depth*0.7 && abs(f.shoulderX-start.shoulderX) < 0.33
            low = rise < depth*0.43 && abs(lift) < depth*0.6
        }
        hint = raised ? (pull ? "Вернись в вис" : "Опусти плечи") : (pull ? "Подтянись" : "Подними плечи")
        streak = (raised ? low : high) ? streak+1 : 0
        guard streak >= 2,t-changed >= 0.22 else { return }
        changed = t
        streak = 0
        raised.toggle()
        if !raised {
            push.count += 1
            if !pull || b.anchor != nil { base = f }
            hint = "Засчитано"
        }
    }
}

struct QuietWindow {
    var level = 0
    private var progress = 0.0
    mutating func advance(at t:Double) { progress = t }
    mutating func cycle(at t:Double) {
        if level == 0 { advance(at:t) }
        level = (level+1)%3
    }
    mutating func remaining(at t:Double) -> Int {
        let left = max(0,Int(ceil(60-(t-progress))))
        if left == 0 { level = 0 }
        return level == 0 ? 0 : left
    }
}
