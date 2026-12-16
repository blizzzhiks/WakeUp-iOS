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
