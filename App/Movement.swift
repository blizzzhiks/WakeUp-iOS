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
    mutating func feed(_ body:BodySample?,dy:Int,at t:Double) {
        if lastSeen >= 0 && t-lastSeen > 1.65 { reset() }
        if calibrated && flow.update(dy,at:t) { returned = t }
        guard let b = body,b.width > 0.035 else {
            if calibrated { lost = t }
            stable = 0
            high = 0
            hint = calibrated ? "Вернись в исходную позу" : "Покажи голову и плечи"
            return
        }
        lastSeen = t
        guard let base = top else {
            hint = "Замри на прямых руках"
            if let a = b.angle,a < 123 { stable = 0; return }
            if stable == 0 { changed = t }
            stable += 1
            if stable >= 4 && t-changed >= 0.24 {
                top = b
                changed = t
                hint = "Готово · опускайся"
            }
            return
        }
        guard t-changed < 20,b.width/base.width > 0.47,b.width/base.width < 2.0 else {
            reset(); return
        }
        let drop = b.shoulders-base.shoulders
        let depth = min(0.18,max(0.075,base.width*0.29))
        let head = b.nose.flatMap { v in base.nose.map { v-$0 } }
        let bent = (b.angle ?? 180) < 138
        let compressed = (b.height ?? 1) < (base.height ?? 0)*0.78
        let follows = (head ?? 0) > depth*0.78
        let enough = drop > depth && (follows || bent || compressed || drop > depth*1.38)
        if drop > depth*0.46 || bent && compressed { corroborated = t }
        let backUp = drop < depth*0.43 && (head ?? 0) < depth*0.85
        if !bottom {
            hint = "Опускайся"
            low = enough ? low+1 : 0
            if low >= 2 && t-changed >= 0.16 {
                bottom = true
                changed = t
                high = 0
            }
        }
        if bottom { hint = "Поднимись" }
        high = backUp ? high+1 : 0
        let motionReturn = t-returned < 0.95 && (t-corroborated < 2.3 || t-lost < 1.2)
        if high >= 2 && (motionReturn || (bottom && t-changed >= 0.14)) && t-lastCount > 0.5 {
            count += 1
            lastCount = t
            top = b
            flow = MotionCycle()
            returned = -10
            lost = -10
            corroborated = -10
            bottom = false
            low = 0
            high = 0
            changed = t
            hint = "Засчитано"
        }
    }
}
