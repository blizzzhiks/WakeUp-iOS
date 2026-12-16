import SwiftUI
import WidgetKit
import UIKit

struct Forecast: TimelineEntry {
    let date: Date
    let snapshot: Snapshot?
    var cached: Date? = nil
}
struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Forecast {
        Forecast(date:.now,snapshot:Snapshot(alarms:[Moment(hour:9,minute:58,days:[],once:Date.now.addingTimeInterval(3600),track:"Wake Up")],photo:nil,look:ClockLook()))
    }
    private var cache: URL {
        FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask)[0].appendingPathComponent("WakeUp.cache")
    }
    func read() -> Forecast {
        if let snapshot = Snapshot.read() { return Forecast(date:.now,snapshot:snapshot) }
        if let bytes = try? Data(contentsOf:cache),
           let stamp = try? cache.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate,
           Date.now.timeIntervalSince(stamp) < 86400,
           let saved = try? JSONDecoder().decode(Snapshot.self,from:bytes) {
            return Forecast(date:.now,snapshot:saved,cached:stamp)
        }
        return Forecast(date:.now,snapshot:nil)
    }
    func getSnapshot(in context:Context,completion:@escaping (Forecast)->Void) {
        let current = read()
        completion(context.isPreview && current.snapshot == nil ? placeholder(in:context) : current)
    }
    func getTimeline(in context:Context,completion:@escaping (Timeline<Forecast>)->Void) {
        if let shared = Snapshot.read() {
            completion(timeline(Forecast(date:.now,snapshot:shared)))
            return
        }
        LocalSync.receive { bytes in
            if let bytes, let fresh = try? JSONDecoder().decode(Snapshot.self,from:bytes) {
                try? bytes.write(to:cache,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
                completion(timeline(Forecast(date:.now,snapshot:fresh,cached:.now)))
            } else {
                completion(timeline(read()))
            }
        }
    }
    private func timeline(_ first:Forecast) -> Timeline<Forecast> {
        var entries = [first]
        if first.snapshot == nil {
            return Timeline(entries:[first],policy:.after(first.date.addingTimeInterval(900)))
        }
        let end = (first.cached ?? first.date).addingTimeInterval(86400)
        while entries.count < 32, let last = entries.last {
            let midnight = Calendar.current.startOfDay(for:last.date)
            let tomorrow = Calendar.current.date(byAdding:.day,value:1,to:midnight) ?? end
            let change = min(first.snapshot?.next(last.date)?.0 ?? end,tomorrow)
            guard change > last.date, change < end else { break }
            entries.append(Forecast(date:change,snapshot:first.snapshot,cached:first.cached))
        }
        if first.cached != nil { entries.append(Forecast(date:end,snapshot:nil)) }
        return Timeline(entries:entries,policy:.after(min(end,first.date.addingTimeInterval(3600))))
    }
}
struct RecordSleeve: View {
    let small: Bool
    var body: some View {
        GeometryReader { geo in
            let side = geo.size.height * (small ? 0.93 : 1.26)
            ZStack {
                LinearGradient(colors:[Color(red:0.03,green:0.06,blue:0.21),.indigo,.blue,.cyan],startPoint:.bottomLeading,endPoint:.topTrailing)
                Circle().fill(LinearGradient(colors:[.pink,.orange,.yellow],startPoint:.top,endPoint:.bottom))
                    .frame(width:side*1.14).offset(x:-side*0.07,y:side*0.1)
                ZStack {
                    Circle().fill(AngularGradient(colors:[.black,.indigo,.black,.black,.blue,.black,.black],center:.center))
                    ForEach(0..<14,id:\.self) { i in
                        Circle().stroke(.white.opacity(0.13),lineWidth:0.6).padding(side * (0.03+CGFloat(i)*0.021))
                    }
                    Circle().fill(LinearGradient(colors:[.cyan,.blue],startPoint:.topLeading,endPoint:.bottomTrailing)).padding(side*0.34)
                    Image(systemName:"sunrise.fill").font(.system(size:side*0.14)).foregroundStyle(.white)
                }.frame(width:side,height:side)
            }.frame(width:side,height:side)
                .position(x:geo.size.width*(small ? 0.93 : 0.85),y:geo.size.height*(small ? 0.32 : 0.54))
        }.clipped()
    }
}
struct Upcoming: View {
    @Environment(\.widgetFamily) var family
    let entry: Forecast
    var body: some View {
        let look = entry.snapshot?.look ?? ClockLook()
        let small = family == .systemSmall
        let accent = look.color
        let shade = look.photoHue.map { Color(hue:$0,saturation:0.72,brightness:0.19) } ?? Color.black
        VStack(alignment:.leading,spacing:4) {
            if let (date,track) = entry.snapshot?.next(entry.date) {
                let cal = Calendar.current
                let days = cal.dateComponents([.day],from:cal.startOfDay(for:entry.date),to:cal.startOfDay(for:date)).day ?? 0
                HStack {
                    Label(days == 0 ? "Сегодня" : days == 1 ? "Завтра" : date.formatted(.dateTime.weekday(.wide).locale(Locale(identifier:"ru_RU"))),systemImage:"alarm.fill").font(.caption.bold())
                    Spacer(minLength:0)
                    if !small, let stamp = entry.cached {
                        Label(stamp.formatted(date:.omitted,time:.shortened),systemImage:"arrow.triangle.2.circlepath").font(.caption2.bold())
                    }
                }
                Spacer(minLength:0)
                Text(date,format:.dateTime.hour(.twoDigits(amPM:.omitted)).minute(.twoDigits))
                    .font(look.font(small ? 40 : 54)).foregroundStyle(look.color).lineLimit(1).minimumScaleFactor(0.55)
                if small {
                    Text(date,style:.relative).font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.65)
                } else {
                    Label(track,systemImage:"waveform").font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.75)
                        .padding(.horizontal,10).padding(.vertical,6).background(shade.opacity(0.76),in:Capsule())
                }
            } else {
                Label("WAKE UP",systemImage:"sunrise.fill").font(.caption.bold()).tracking(1)
                Spacer()
                Text(entry.date,format:.dateTime.day().month(.abbreviated).locale(Locale(identifier:"ru_RU")))
                    .font(look.font(small ? 30 : 42)).lineLimit(1).minimumScaleFactor(0.65)
                Label(entry.snapshot == nil ? "Открыть Wake Up" : "Нет будильников",systemImage:"arrow.up.right")
                    .font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.7)
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading).foregroundStyle(accent)
        .shadow(color:.black.opacity(0.65),radius:3,y:1)
        .containerBackground(for:.widget) {
            ZStack {
                LinearGradient(colors:[.black,.indigo,.blue,.cyan],startPoint:.bottomLeading,endPoint:.topTrailing)
                if let data = entry.snapshot?.photo, let photo = UIImage(data:data) {
                    GeometryReader { g in
                        Image(uiImage:photo).resizable().scaledToFill().frame(width:g.size.width,height:g.size.height).clipped()
                    }
                } else { RecordSleeve(small:small) }
                LinearGradient(colors:[shade.opacity(0.9),shade.opacity(0.46),.clear],startPoint:.bottomLeading,endPoint:.topTrailing)
            }
        }
    }
}
@main struct WakeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind:"UpcomingWake",provider:Provider()) { Upcoming(entry:$0) }
            .configurationDisplayName("Wake Up")
            .description("Ближайший будильник, время до звонка или песня.")
            .supportedFamilies([.systemSmall,.systemMedium])
    }
}
