import Foundation
var cal = Calendar(identifier:.gregorian)
cal.timeZone = TimeZone(secondsFromGMT:0)!
let now = cal.date(from:DateComponents(year:2026,month:12,day:15,hour:18,minute:35))!
let morning = cal.date(from:DateComponents(year:2026,month:12,day:16,hour:9,minute:58))!
func test(_ days:[Int], _ once:Date?, _ expected:Date?) {
    let alarm = Moment(hour:9,minute:58,days:days,once:once,track:"Test")
    precondition(alarm.next(now,calendar:cal) == expected)
}
test([],morning,morning)
test([],now,nil)
test([],nil,nil)
test([0,1,2,3,4],nil,morning)
test([6],nil,morning.addingTimeInterval(4*86400))
test([1],nil,morning.addingTimeInterval(6*86400))
test([0],nil,morning.addingTimeInterval(5*86400))
print("Schedule tests passed")
import Network
let sample = Data((0..<240000).map { UInt8($0 % 251) })
let testDone = DispatchSemaphore(value:0)
let server = try LocalSync.listen(payload:{ sample },ready:{ ok in
    precondition(ok)
    LocalSync.receive { result in
        precondition(result == sample)
        testDone.signal()
    }
},sent:{ data in
    precondition(data == sample)
    testDone.signal()
})
for _ in 0..<2 { precondition(testDone.wait(timeout:.now()+7) == .success) }
server.cancel()
print("Widget transport and acknowledgement passed")

let nights = SleepPlan().dates(after:now,cal:cal)
precondition(nights.count == 13)
precondition(cal.component(.hour,from:nights[0].wake) == 12)
precondition(cal.component(.hour,from:nights[1].wake) == 12)
precondition(cal.component(.minute,from:nights[2].wake) == 30)
precondition(cal.component(.hour,from:nights[12].wake) == 9)
precondition(cal.component(.hour,from:nights[12].bed) == 23)
precondition(nights.allSatisfy { $0.wake.timeIntervalSince($0.bed) == 36000 })
precondition(SleepPlan(goal:535).dates(after:now,cal:cal).count == 15)
precondition(SleepPlan(goal:810).dates(after:now,cal:cal).isEmpty)
let oldMode = try JSONDecoder().decode(Challenge.self,from:Data(#""squat""#.utf8))
precondition(oldMode == .push)
for mask in 0..<8 {
    var mode = Challenge.plain
    var expected = [Challenge]()
    for (index,task) in Challenge.tasks.enumerated() where mask & (1 << index) != 0 {
        mode = mode.toggling(task)
        expected.append(task)
    }
    precondition(mode.steps == expected)
    precondition(mode.requiresTask == (mask != 0))
    func allowed(_ step:Challenge,_ count:Int = 5,_ answer:Int? = 42,_ code:String = "abc") -> Bool {
        mode.canComplete(step:step,count:count,target:5,answer:answer,solution:42,code:code,expected:"abc")
    }
    precondition(allowed(.plain) == (mask == 0))
    precondition(!allowed(.math,5,41) && !allowed(.math,5,nil))
    precondition(!allowed(.push,4) && !allowed(.qr,5,42,"other"))
    for task in Challenge.tasks { precondition(allowed(task) == expected.contains(task)) }
    let saved = try JSONDecoder().decode(Challenge.self,from:JSONEncoder().encode(mode))
    precondition(saved == mode)
    var current = mode.steps.first
    for task in expected {
        precondition(current == task)
        current = mode.next(after:task)
    }
    precondition(current == nil)
    for task in Challenge.tasks { precondition(mode.toggling(task).toggling(task) == mode) }
}
precondition(!Challenge.accepts("",expected:nil))
precondition(Challenge.accepts("ean",expected:nil))
precondition(!Challenge.accepts("ean",expected:"qr"))
precondition(Challenge.accepts("qr",expected:"qr"))
print("All eight task combinations and code checks passed")
for _ in 0..<100 {
    let product = Puzzle(5)
    let terms = product.text.split(separator:" ").compactMap { Int($0) }
    precondition(terms.count == 2 && product.text.contains("×") && terms[0]*terms[1] == product.answer)
    precondition(Puzzle(4).text.contains("x"))
}
print("Push and combo tests passed")
let up = BodySample(shoulders:0.31,width:0.31,nose:0.2,anchor:nil,angle:nil)
let low = BodySample(shoulders:0.56,width:0.34,nose:0.48,anchor:nil,angle:nil)
let nod = BodySample(shoulders:0.32,width:0.30,nose:0.36,anchor:nil,angle:nil)
do {
    var tracker = BodyCounter()
    var tick = 0.0
    func feed(_ pose:BodySample?,_ frames:Int,_ displacement:Int = 0) {
        for _ in 0..<frames {
            tracker.feed(pose,dy:displacement,at:tick)
            tick += 0.083
        }
    }
    feed(up,10)
    feed(nod,6,3)
    feed(up,8,-3)
    precondition(tracker.count == 0)
    feed(low,5)
    feed(nil,6)
    precondition(tracker.count == 0)
    feed(up,10)
    precondition(tracker.count == 1)
    feed(low,5)
    tick += 2
    feed(up,9)
    precondition(tracker.count == 1)
    feed(nil,6,4)
    feed(nil,4,-4)
    feed(up,6)
    precondition(tracker.count == 2)
    tracker.reset()
    feed(up,10)
    feed(low,1)
    feed(up,9)
    precondition(tracker.count == 2)
    feed(low,3)
    feed(up,5)
    precondition(tracker.count == 3)
}
var grid = [UInt8]()
for index in 0..<3072 {
    let value:Int = index*13 + index/31
    grid.append(UInt8(value % 239))
}
precondition(VerticalMotion.shift(grid,grid) == 0)
for delta in [-4,3] {
    let moved = grid.indices.map { grid[($0-delta*48+3072)%3072] }
    precondition(VerticalMotion.shift(grid,moved) == delta)
}
print("Sleep schedule and motion tests passed")

precondition(Palette.hue([]) == nil)
precondition(Palette.hue([130,130,130,255]) == nil)
precondition(Palette.hue([255,0,0,255]) == 0)
precondition(abs(Palette.hue([0,255,255,255])! - 0.5) < 0.001)
precondition(Palette.hue([0,0,255,255,0,0,255,255,255,0,0,255])! > 0.6)
precondition(Palette.hue([255,128,0,255,255,255,255,255])! < 0.12)
print("Palette tests passed")

import Vision
import CryptoKit
import CoreImage
func testScan(_ image:CIImage, _ payload:String) throws {
    let cg = CIContext(options:[.useSoftwareRenderer:true]).createCGImage(image,from:image.extent)!
    let result = try CodeReader.scan(VNImageRequestHandler(cgImage:cg,options:[:]),expected:nil)
    precondition(result == Data(SHA256.hash(data:Data(payload.utf8))).base64EncodedString())
}
let qr = CIFilter(name:"CIQRCodeGenerator",parameters:["inputMessage":Data("WakeUp".utf8)])!.outputImage!
let padded = qr.composited(over:CIImage(color:.white).cropped(to:qr.extent.insetBy(dx:-6,dy:-6)))
try testScan(padded.transformed(by:CGAffineTransform(scaleX:14,y:14)),"WakeUp")
// EAN-13 sample 4006381333931 with LGLLGG parity on the left.
let bars = "101" + "0001101" + "0100111" + "0101111" + "0111101" + "0001001" + "0110011"
    + "01010" + "1000010" + "1000010" + "1000010" + "1110100" + "1000010" + "1100110" + "101"
var retail = CIImage(color:.white).cropped(to:CGRect(x:0,y:0,width:810,height:480))
for (i,bit) in bars.enumerated() where bit == "1" {
    let line = CIImage(color:.black).cropped(to:CGRect(x:120+6*i,y:60,width:6,height:360))
    retail = line.composited(over:retail)
}
try testScan(retail,"4006381333931")
print("QR and EAN-13 Vision tests passed")

let bedTest = BedCheck(bed:morning.addingTimeInterval(-8*3600),wake:morning)
let earlyTest = bedTest.bed.addingTimeInterval(-3600)
let lateTest = bedTest.bed.addingTimeInterval(300)
precondition(bedTest.reminders(after:now,confirmed:false) == [earlyTest,bedTest.bed.addingTimeInterval(-300),lateTest])
precondition(bedTest.reminders(after:now,confirmed:true).isEmpty)
precondition(bedTest.reminders(after:bedTest.bed,confirmed:false) == [lateTest])
precondition(bedTest.reminders(after:lateTest,confirmed:false).isEmpty)
precondition(bedTest.fits(previous:now,next:nil,now:now))
precondition(!bedTest.fits(previous:bedTest.bed,next:nil,now:now))
precondition(!bedTest.fits(previous:nil,next:morning,now:now))
precondition(!bedTest.fits(previous:nil,next:nil,now:morning))
precondition(bedTest.reminders(after:earlyTest,confirmed:false) == [bedTest.bed.addingTimeInterval(-300),lateTest])
precondition(BedMessage.identifiers("night") == ["night","night.before","night.soon","night.late"])
let messages = BedMessage.allCases.flatMap { $0.options(bed:"23:30") }
precondition(Set(messages).count == 10 && messages.first!.contains("23:30"))
for line in messages {
    precondition(line == line.lowercased())
    precondition(line.replacingOccurrences(of:"23:30",with:"").allSatisfy { $0.isLetter || $0 == " " })
}
for stage in BedMessage.allCases {
    var lastChoice:Int?
    for _ in 1...100 {
        let pick = stage.pick(previous:lastChoice,saved:nil)
        precondition(pick != lastChoice && stage.pick(previous:lastChoice,saved:pick) == pick)
        lastChoice = pick
    }
}
print("Ten message variants, three triggers, check-in and rotation tests passed")
let slot = AlarmSlot(fixed:nil,hour:8,minute:0,days:[4],song:"a")
precondition(slot.canReuse(slot,registered:true))
precondition(!slot.canReuse(slot,registered:false))
precondition(!slot.canReuse(nil,registered:true))
for other in [AlarmSlot(fixed:nil,hour:9,minute:0,days:[4],song:"a"),
              AlarmSlot(fixed:nil,hour:8,minute:0,days:[5],song:"a"),
              AlarmSlot(fixed:nil,hour:8,minute:0,days:[4],song:"b"),
              AlarmSlot(fixed:morning,hour:8,minute:0,days:[4],song:"a")] {
    precondition(!slot.canReuse(other,registered:true))
}
print("Bedtime reminders, message tone, check-ins, overlap and alarm edit tests passed")

let singleSlot = AlarmSlot(fixed:nil,hour:9,minute:58,days:[],song:"test")
precondition(!singleSlot.canReuse(singleSlot,registered:true))
precondition(singleSlot.fireDate(after:now,calendar:cal) == morning)
precondition(singleSlot.fireDate(after:morning.addingTimeInterval(-1),calendar:cal) == morning)
precondition(singleSlot.fireDate(after:morning,calendar:cal) == morning.addingTimeInterval(86400))
precondition(singleSlot.fireDate(after:morning.addingTimeInterval(200),calendar:cal) == morning.addingTimeInterval(86400))
precondition(slot.fireDate(after:now,calendar:cal) == nil)
let fixedSlot = AlarmSlot(fixed:morning,hour:9,minute:58,days:[],song:"test")
precondition(fixedSlot.fireDate(after:now,calendar:cal) == morning)
print("One-shot rearm, minute boundary and next-day tests passed")

import AVFoundation
func testTone(silence:Double,expected:Bool) throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
    defer { try? FileManager.default.removeItem(at:dir) }
    let source = dir.appendingPathComponent("test.caf")
    let target = dir.appendingPathComponent("alarm.caf")
    let rate = 44100.0
    let fmt = AVAudioFormat(standardFormatWithSampleRate:rate,channels:2)!
    let block = AVAudioPCMBuffer(pcmFormat:fmt,frameCapacity:4410)!
    block.frameLength = 4410
    do {
        let file = try AVAudioFile(forWriting:source,settings:fmt.settings)
        for i in 0..<300 {
            for j in 0..<4410 {
                let v:Float = Double(i)/10 < silence ? 0 : Float(sin(0.1*Double(j))*0.2)
                block.floatChannelData![0][j] = v
                block.floatChannelData![1][j] = v
            }
            try file.write(from:block)
        }
    }
    let valid = try WakeTone.render(from:source,to:target)
    precondition(valid == expected)
    if valid {
        let output = try AVAudioFile(forReading:target)
        precondition(output.length == 27*44100)
        let at = try WakeTone.onset(output)
        precondition(at != nil && at! < 44100)
    }
}
try testTone(silence:0,expected:true)
try testTone(silence:3,expected:true)
try testTone(silence:30,expected:false)
print("CAF playback data, silent intro and silent track fallback tests passed")

func testWorkout() throws {
    let legacy = ExerciseGoal.resolve(nil,legacy:15)
    precondition(legacy == [ExerciseGoal(.push,15)])
    let goals = [ExerciseGoal(.pull,3),ExerciseGoal(.plank,60),ExerciseGoal(.crunch,15)]
    let decoded = try JSONDecoder().decode([ExerciseGoal].self,from:JSONEncoder().encode(goals))
    precondition(decoded == goals)
    var tracker = WorkoutCounter(.pull)
    var t = 0.0
    func frames(_ pose:WorkoutFrame?,_ n:Int) {
        for _ in 0..<n { t += 0.1; tracker.feed(pose,dy:0,at:t) }
    }
    func pose(_ y:Double,_ angle:Double) -> WorkoutFrame {
        WorkoutFrame(body:BodySample(shoulders:y,width:0.36,nose:nil,anchor:0.16,angle:angle),
                     elbow:0.6,hips:0.5,knees:0.52,torsoX:0.2,pairedArms:true,aligned:true)
    }
    let hang = pose(0.52,168), peak = pose(0.23,74)
    frames(peak,6); frames(hang,15)
    precondition(tracker.count == 0)
    frames(peak,6); frames(hang,25)
    precondition(tracker.count == 1)
    tracker = WorkoutCounter(.crunch)
    frames(hang,8); frames(peak,4); frames(nil,2)
    precondition(tracker.count == 0)
    frames(hang,4)
    precondition(tracker.count == 1)
    tracker = WorkoutCounter(.plank)
    frames(pose(0.42,90),19)
    precondition(tracker.count == 1)
    frames(nil,25); frames(pose(0.58,90),12)
    precondition(tracker.count == 1)
    frames(pose(0.42,90),18)
    precondition(tracker.count == 2)
    var quiet = QuietWindow()
    quiet.cycle(at:0); quiet.cycle(at:30)
    precondition(quiet.remaining(at:59) == 1)
    quiet.advance(at:59)
    precondition(quiet.remaining(at:60) == 59)
    precondition(quiet.remaining(at:119) == 0 && quiet.level == 0)
}
try testWorkout()
print("Workout and audio tests passed")

func regressionPose() {
    var plank = WorkoutCounter(.plank)
    let top = BodySample(shoulders:0.43,width:0.44,nose:0.41,anchor:0.65,angle:170)
    let hold = WorkoutFrame(body:top,elbow:0.60,pairedArms:true,aligned:true)
    for i in 0..<32 { plank.feed(i%5 == 4 ? nil : hold,dy:0,at:Double(i)/10) }
    precondition(plank.count == 2)
    for i in 32..<55 { plank.feed(nil,dy:0,at:Double(i)/10) }
    precondition(plank.count == 2)
    var crunch = WorkoutCounter(.crunch)
    let down = CrunchFace(x:0.5,y:0.59,size:0.07)
    let up = CrunchFace(x:0.52,y:0.43,size:0.105)
    for i in 0..<24 {
        let f = i < 6 ? down : (i < 13 ? up : (i < 16 ? nil : down))
        crunch.feed(nil,dy:0,at:Double(i)/10,face:f)
        if i < 16 { precondition(crunch.count == 0) }
    }
    precondition(crunch.count == 1)
    var pull = WorkoutCounter(.pull)
    let hang = WorkoutFrame(body:BodySample(shoulders:0.47,width:0.2,nose:nil,anchor:0.31,angle:nil),hasGrip:true)
    let high = WorkoutFrame(body:BodySample(shoulders:0.35,width:0.2,nose:nil,anchor:nil,angle:nil))
    for i in 0..<18 {
        let pose = i < 8 || i >= 13 ? hang : high
        pull.feed(pose,dy:0,at:Double(i)/10)
    }
    precondition(pull.count == 1)
}
regressionPose()
print("Partial grip, face cycle and intermittent plank tests passed")

func testMorningPushups() {
    var tracker = BodyCounter()
    var t = 0.0
    func frames(_ pose:BodySample?,_ n:Int,_ nose:Double? = nil) {
        for _ in 0..<n {
            tracker.feed(pose,dy:0,at:t,headY:nose)
            t += 0.08
        }
    }
    let setup = BodySample(shoulders:0.16,width:0.33,nose:0.09,anchor:0.78,angle:163)
    let ready = BodySample(shoulders:0.32,width:0.31,nose:0.24,anchor:0.78,angle:167)
    let midway = BodySample(shoulders:0.38,width:0.32,nose:0.29,anchor:0.78,angle:140)
    let down = BodySample(shoulders:0.55,width:0.38,nose:0.58,anchor:0.78,angle:87)
    // Moving into frame with straight arms must not establish a moving baseline.
    for i in 0..<8 {
        frames(BodySample(shoulders:0.12+Double(i)*0.045,width:0.30,nose:nil,anchor:0.8,angle:160),1)
    }
    precondition(!tracker.calibrated)
    frames(setup,9)
    frames(ready,15)
    precondition(tracker.count == 0 && tracker.calibrated && tracker.hint == "Опускайся")
    for n in 1...20 {
        frames(midway,1); frames(down,3); frames(nil,2)
        frames(midway,1); frames(ready,6)
        precondition(tracker.count == n)
    }
    frames(ready,270)
    precondition(tracker.count == 20 && tracker.calibrated)
    frames(nil,3,0.52); frames(ready,6)
    precondition(tracker.count == 20)
    frames(midway,1); frames(nil,3,0.51); frames(ready,6)
    precondition(tracker.count == 21)
    let closer = BodySample(shoulders:0.27,width:0.48,nose:0.2,anchor:0.91,angle:155)
    frames(closer,12)
    precondition(tracker.count == 21)
    let bent = BodySample(shoulders:0.53,width:0.53,nose:0.58,anchor:0.91,angle:92)
    frames(bent,48)
    precondition(tracker.count == 21)
    frames(closer,6)
    precondition(tracker.count == 22)
    tracker.reset()
    frames(bent,10)
    precondition(!tracker.calibrated && tracker.count == 22)
}
testMorningPushups()
print("Morning setup, 20 pushups, head dropout, distance and hold tests passed")


func testActivity() throws {
    var cal = Calendar(identifier:.gregorian)
    cal.timeZone = TimeZone(secondsFromGMT:0)!
    cal.firstWeekday = 2
    let sun = cal.date(from:DateComponents(year:2026,month:12,day:27,hour:23,minute:59))!
    let mon = sun.addingTimeInterval(120)
    let id = UUID()
    var log = ActivityLog()
    let goal = ExerciseGoal(.push,20)
    precondition(!log.record(id,preview:true,goal:goal,count:20,at:sun,cal:cal))
    precondition(!log.record(id,preview:true,at:sun,cal:cal))
    log.record(id,preview:false,goal:goal,count:15,at:sun,cal:cal)
    log = try JSONDecoder().decode(ActivityLog.self,from:JSONEncoder().encode(log))
    precondition(!log.record(id,preview:false,goal:goal,count:15,at:sun,cal:cal))
    log.record(id,preview:false,goal:goal,count:21,at:mon,cal:cal)
    log.record(id,preview:false,stage:1,goal:ExerciseGoal(.plank,30),count:30,at:mon,cal:cal)
    log.record(id,preview:false,at:mon,cal:cal)
    precondition(!log.record(id,preview:false,at:mon,cal:cal))
    let week = log.summary(.week,anchor:mon,now:mon,cal:cal)
    precondition(week.total[.push] == 5 && week.total[.plank] == 30 && week.streak == 2 && week.axis.count == 7)
    let day = log.summary(.day,anchor:sun,now:mon,cal:cal)
    precondition(day.total[.push] == 15 && day.total.alarms == 0 && day.axis.count == 24)
    let all = log.summary(.all,anchor:mon,now:mon,cal:cal)
    precondition(all.total[.push] == 20 && all.total.alarms == 1 && all.records["push"] == 15)
    let month = log.summary(.month,anchor:mon,now:mon,cal:cal)
    precondition(month.axis.count == 31 && month.total[.push] == 20)
    let next = cal.date(byAdding:.day,value:6,to:mon)!
    precondition(log.summary(.month,anchor:next,now:next,cal:cal).streak == 0)
}
try testActivity()
print("Activity persistence, duplicates, previews, midnight, periods and streak tests passed")
