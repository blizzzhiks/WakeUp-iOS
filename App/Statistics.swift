import SwiftUI

var activityCalendar:Calendar {
    var cal = Calendar(identifier:.gregorian)
    cal.locale = Locale(identifier:"ru_RU")
    cal.timeZone = .autoupdatingCurrent
    cal.firstWeekday = 2
    cal.minimumDaysInFirstWeek = 4
    return cal
}
private func dateText(_ date:Date,_ pattern:String) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier:"ru_RU")
    f.calendar = activityCalendar
    f.dateFormat = pattern
    return f.string(from:date)
}
private func valueLabel(_ n:Int,_ kind:Exercise) -> String {
    guard kind == .plank else { return String(n) }
    return n >= 3600 ? String(format:"%d:%02d:%02d",n/3600,n/60%60,n%60) : String(format:"%d:%02d",n/60,n%60)
}
private func daysLabel(_ n:Int) -> String {
    let unit = (11...14).contains(n%100) ? "дней" : n%10 == 1 ? "день" : (2...4).contains(n%10) ? "дня" : "дней"
    return "\(n) \(unit) подряд"
}

struct StatisticsScreen:View {
    @EnvironmentObject var store:Store
    let active:Bool
    @State private var period = StatPeriod.week
    @State private var kind = Exercise.push
    @State private var page = 0
    @State private var now = Date.now
    @Environment(\.scenePhase) private var phase
    private var cal:Calendar { activityCalendar }
    private var anchor:Date {
        let start = period.range(now,cal:cal)?.start ?? now
        return cal.date(byAdding:period.unit,value:page,to:start) ?? start
    }
    private var periodTitle:String {
        switch period {
        case .day: return dateText(anchor,"d MMMM yyyy")
        case .week:
            let end = cal.date(byAdding:.day,value:6,to:anchor) ?? anchor
            let start = dateText(anchor,cal.isDate(anchor,equalTo:end,toGranularity:.month) ? "d" : "d MMM")
            return start + " – " + dateText(end,"d MMM yyyy")
        case .month: return dateText(anchor,"LLLL yyyy").capitalized
        case .all: return "С начала учёта"
        }
    }
    private var paging:some View {
        HStack {
            if period != .all {
                Button { page -= 1 } label: { Image(systemName:"chevron.left").frame(width:42,height:38) }
                    .accessibilityLabel("Предыдущий период")
            }
            Text(periodTitle).font(.subheadline.bold()).frame(maxWidth:.infinity)
            if period != .all {
                Button { page += 1 } label: { Image(systemName:"chevron.right").frame(width:42,height:38) }
                    .disabled(page >= 0).accessibilityLabel("Следующий период")
            }
        }
    }
    private func cards(_ report:ActivityReport) -> some View {
        LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:10) {
            ForEach([Exercise.push,.pull,.crunch,.plank]) { exercise in
                let selected = kind == exercise
                Button { kind = exercise } label: {
                    VStack(alignment:.leading,spacing:4) {
                        Text(exercise.name).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.73)
                        Text(valueLabel(report.total[exercise],exercise))
                            .font(.system(size:31,weight:.bold,design:.rounded)).monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.55).foregroundStyle(store.theme.accent)
                    }.padding(14).frame(maxWidth:.infinity,alignment:.leading)
                    .background(store.theme.solid.opacity(selected ? 0.44 : 0),in:RoundedRectangle(cornerRadius:21))
                    .glassPanel(21)
                    .overlay(RoundedRectangle(cornerRadius:21).stroke(store.theme.accent.opacity(selected ? 0.85 : 0)))
                }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
    var body:some View {
        let report = store.activity.summary(period,anchor:anchor,now:now,cal:cal)
        NavigationStack {
            ScrollView {
                VStack(spacing:13) {
                    Picker("Период",selection:$period) {
                        ForEach(StatPeriod.allCases) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented).onChange(of:period) { _,_ in page = 0 }
                    paging
                    cards(report)
                    ActivityBars(report:report,kind:kind,period:period,active:active)
                        .id("\(period.id)-\(page)-\(kind.id)-\(active)")
                    HStack {
                        VStack(alignment:.leading,spacing:6) {
                            Label(daysLabel(report.streak),systemImage:"flame.fill").font(.headline)
                                .foregroundStyle(store.theme.accent)
                            Text("Выполнено будильников за период · \(report.total.alarms)").font(.subheadline)
                        }
                        Spacer()
                    }.padding().glassPanel()
                    ActivityCalendar(days:report.activeDays,now:now)
                    if !store.historyIssue.isEmpty { Text(store.historyIssue).foregroundStyle(.orange) }
                    Text("Учитываются упражнения во время звонка. Пробные запуски и предпросмотр не входят в статистику.")
                        .font(.footnote).foregroundStyle(.secondary)
                }.padding()
            }.photoSurface().navigationTitle("Статистика")
        }
        .onChange(of:active) { _,on in if on { now = .now } }
        .onChange(of:phase) { _,p in if p == .active { now = .now } }
        .onReceive(NotificationCenter.default.publisher(for:.NSCalendarDayChanged)) { _ in now = .now }
    }
}

private struct ActivityBars:View {
    @EnvironmentObject var store:Store
    @Environment(\.accessibilityReduceMotion) var reduced
    let report:ActivityReport
    let kind:Exercise
    let period:StatPeriod
    let active:Bool
    @State private var grown = false
    @State private var focus:Int?
    private func label(_ date:Date,_ i:Int,_ count:Int) -> String {
        switch period {
        case .day: return i%4 == 0 ? dateText(date,"HH") : ""
        case .week: return dateText(date,"EE").capitalized
        case .month: return i%5 == 0 ? dateText(date,"d") : ""
        case .all: return i%max(1,(count+5)/6) == 0 ? dateText(date,"LLL") : ""
        }
    }
    var body:some View {
        let dates = report.axis
        let values = dates.map { report.buckets[$0]?[kind] ?? 0 }
        let peak = values.max() ?? 0
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text(kind.name).font(.headline)
                Spacer()
                Text("Рекорд за день  " + valueLabel(report.records[kind.rawValue] ?? 0,kind))
                    .font(.caption.bold()).foregroundStyle(store.theme.accent)
            }.lineLimit(1).minimumScaleFactor(0.7)
            if peak == 0 {
                Text("За этот период пока нет данных").font(.subheadline).foregroundStyle(.secondary)
                    .frame(maxWidth:.infinity,minHeight:100)
            } else {
                GeometryReader { geo in
                    let step = geo.size.width/CGFloat(max(1,dates.count))
                    ZStack(alignment:.topLeading) {
                        ForEach(dates.indices,id:\.self) { i in
                            let h = 88*CGFloat(values[i])/CGFloat(max(1,peak))
                            RoundedRectangle(cornerRadius:min(6,step/3))
                                .fill(store.theme.accent.opacity(values[i] == 0 ? 0.22 : focus == nil || focus == i ? 1 : 0.42))
                                .frame(width:max(1,min(24,step*0.68)),height:max(3,h))
                                .scaleEffect(x:1,y:grown || reduced ? 1 : 0,anchor:.bottom)
                                .animation(reduced ? nil : .easeOut(duration:0.38).delay(0.28*Double(i)/Double(max(1,dates.count-1))),value:grown)
                                .position(x:step*(CGFloat(i)+0.5),y:92-max(3,h)/2)
                                .accessibilityLabel(dateText(dates[i],period == .day ? "HH:mm" : "d MMM yyyy"))
                                .accessibilityValue(valueLabel(values[i],kind))
                            let text = label(dates[i],i,dates.count)
                            if !text.isEmpty {
                                Text(text).font(.caption2).foregroundStyle(.secondary)
                                    .position(x:min(geo.size.width-14,max(14,step*(CGFloat(i)+0.5))),y:108)
                                    .accessibilityHidden(true)
                            }
                        }
                    }.frame(width:geo.size.width,height:geo.size.height)
                    .contentShape(Rectangle())
                    .onTapGesture { point in
                        let i = min(dates.count-1,max(0,Int(point.x/max(0.01,step))))
                        focus = focus == i ? nil : i
                    }
                }.frame(height:118)
                if let i = focus,dates.indices.contains(i) {
                    Text(dateText(dates[i],period == .day ? "HH:mm" : period == .all ? "LLLL yyyy" : "d MMMM") + "  ·  " + valueLabel(values[i],kind))
                        .font(.caption.bold()).foregroundStyle(store.theme.accent)
                }
            }
        }.padding().glassPanel()
        .task {
            guard active else { return }
            try? await Task.sleep(for:.milliseconds(75))
            if !Task.isCancelled { grown = true }
        }
    }
}

private struct ActivityCalendar:View {
    @EnvironmentObject var store:Store
    let days:Set<Date>
    let now:Date
    private var cal:Calendar { activityCalendar }
    var body:some View {
        let start = cal.dateInterval(of:.weekOfYear,for:now)?.start ?? cal.startOfDay(for:now)
        VStack(alignment:.leading,spacing:9) {
            Text("Активность за 12 недель").font(.headline)
            HStack(spacing:4) {
                VStack(spacing:4) {
                    ForEach(0..<7,id:\.self) { i in
                        Text(["Пн","","Ср","","Пт","","Вс"][i]).font(.caption2).frame(height:15)
                    }
                }
                ForEach(0..<12,id:\.self) { w in
                    VStack(spacing:4) {
                        ForEach(0..<7,id:\.self) { i in
                            let date = cal.date(byAdding:.day,value:(w-11)*7+i,to:start) ?? start
                            RoundedRectangle(cornerRadius:4)
                                .fill(days.contains(date) ? store.theme.accent : Color.white.opacity(date > now ? 0.035 : 0.13))
                                .frame(height:15)
                                .accessibilityLabel(dateText(date,"d MMMM") + (days.contains(date) ? " · тренировка" : ""))
                        }
                    }
                }
            }
            Text("Цветом отмечены дни с упражнениями").font(.caption).foregroundStyle(.secondary)
        }.padding().glassPanel()
    }
}

struct ProfileScreen:View {
    @EnvironmentObject var store:Store
    @Binding var styling:Bool
    @Binding var sleep:Bool
    @AppStorage("localProfileName") private var displayName = ""
    var body:some View {
        NavigationStack {
            TimelineView(.everyMinute) { ctx in
                let report = store.activity.summary(.all,anchor:ctx.date,now:ctx.date,cal:activityCalendar)
                ScrollView {
                    VStack(alignment:.leading,spacing:17) {
                        HStack(spacing:15) {
                            Text(String(displayName.first ?? "W").uppercased())
                                .font(.largeTitle.bold()).foregroundStyle(store.theme.accent)
                                .frame(width:64,height:64).background(store.theme.solid.opacity(0.45),in:Circle())
                            VStack(alignment:.leading,spacing:5) {
                                TextField("Мой профиль",text:$displayName).font(.title3.bold())
                                    .submitLabel(.done).onChange(of:displayName) { _,value in
                                        if value.count > 24 { displayName = String(value.prefix(24)) }
                                    }
                                Text(daysLabel(report.streak)).foregroundStyle(store.theme.accent)
                            }
                        }.padding().glassPanel()
                        Text("Личные рекорды за день").font(.title3.bold())
                        VStack(spacing:13) {
                            ForEach([Exercise.push,.pull,.crunch,.plank]) { kind in
                                HStack {
                                    Text(kind.name)
                                    Spacer()
                                    Text(valueLabel(report.records[kind.rawValue] ?? 0,kind))
                                        .bold().monospacedDigit().foregroundStyle(store.theme.accent)
                                }
                                if kind != .plank { Divider() }
                            }
                        }.padding().glassPanel()
                        Text("Настройки").font(.title3.bold())
                        VStack(spacing:14) {
                            Button { styling = true } label: {
                                HStack { Label("Оформление",systemImage:"photo.on.rectangle"); Spacer(); Image(systemName:"chevron.right") }.contentShape(Rectangle())
                            }
                            Divider()
                            Button { sleep = true } label: {
                                HStack { Label("Режим сна",systemImage:"moon.stars.fill"); Spacer(); Image(systemName:"chevron.right") }.contentShape(Rectangle())
                            }
                        }.padding().glassPanel()
                        Text("Профиль и статистика хранятся на этом iPhone.").font(.footnote).foregroundStyle(.secondary)
                    }.padding()
                }
            }.photoSurface().navigationTitle("Профиль")
        }
    }
}
