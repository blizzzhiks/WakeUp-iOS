#if targetEnvironment(simulator)
import UIKit

extension Store {
    func seedColors() {
        let args = ProcessInfo.processInfo.arguments
        guard args.contains(where: { $0.hasPrefix("wake-") }) else { return }
        // Simulator-only fixtures. No user photos leave the device.
        for warm in [true,false] {
            let canvas = UIGraphicsImageRenderer(size:CGSize(width:400,height:400))
            let image = canvas.image { ctx in
                let g = ctx.cgContext
                let sky = warm ? [0x331646,0xe43961,0xff983c,0x522247] : [0x06183b,0x036fac,0x55ded6,0x133875]
                func rgb(_ hex:Int) -> UIColor {
                    UIColor(red:CGFloat(hex>>16)/255,green:CGFloat((hex>>8)&255)/255,blue:CGFloat(hex&255)/255,alpha:1)
                }
                let colors = sky.map { rgb($0).cgColor } as CFArray
                let gradient = CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:colors,locations:[0,0.38,0.61,1])!
                g.drawLinearGradient(gradient,start:.zero,end:CGPoint(x:90,y:390),options:[.drawsAfterEndLocation])
                g.setFillColor(rgb(warm ? 0xffe6aa : 0xe7fbff).cgColor)
                g.fillEllipse(in:CGRect(x:245,y:125,width:90,height:90))
                for i in 0..<4 {
                    let tones = warm ? [0xd54848,0x9d2956,0x561943,0x261330] : [0x148b9c,0x176785,0x153769,0x081735]
                    g.setFillColor(rgb(tones[i]).cgColor)
                    g.beginPath()
                    g.move(to:CGPoint(x:0,y:400))
                    for x in 0...400 {
                        let t = Double(x)/54+Double(i)*2.1
                        let y = Double(196+i*35)+sin(t)*26+cos(t*2.7)*6+sin(t*12)*1.3
                        g.addLine(to:CGPoint(x:Double(x),y:y))
                    }
                    g.addLine(to:CGPoint(x:400,y:400))
                    g.fillPath()
                }
            }
            try? image.jpegData(compressionQuality:0.94)?.write(to:media(warm ? "wall-peach.jpg" : "wall-ocean.jpg"))
        }
        look.background = args.contains("wake-plan") || args.contains("wake-night") || args.contains("wake-sleep") || args.contains("wake-warm") || args.contains("wake-home") ? "wall-peach.jpg" : "wall-ocean.jpg"
        if args.contains("wake-plan") || args.contains("wake-night") {
            let group = UUID()
            entries = SleepPlan().dates(after:.now).map { day in
                Entry(time:day.wake,enabled:true,once:day.wake,batch:group,bedtime:day.bed,reminders:true)
            }
            return
        }
        entries = [Entry(days:Set(0...4),song:"Доброе утро.mp3",challenge:.push)]
        if args.contains("wake-stats") || args.contains("wake-profile") {
            activity = ActivityLog()
            let cal = activityCalendar
            for i in 0..<72 where i%7 != 5 && i%10 != 4 {
                let date = cal.date(byAdding:.day,value:-i,to:Date.now)!
                for j in 0...((i+1)%3) {
                    let id = UUID()
                    for (n,kind) in Exercise.allCases.enumerated() {
                        let amount = [20,10,5,30][n]
                        activity.record(id,preview:false,stage:n,goal:ExerciseGoal(kind,amount),count:amount,at:date,cal:cal)
                    }
                    activity.record(id,preview:false,at:date,cal:cal)
                }
            }
        }
    }
}
#endif
