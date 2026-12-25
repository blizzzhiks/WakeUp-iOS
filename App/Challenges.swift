import SwiftUI

struct ChallengeSettings:View {
    @EnvironmentObject var store:Store
    @Binding var item:Entry
    @State private var pairing = false
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Text(item.mode == .plain ? "Обычный звонок" : "Задания · \(item.mode.steps.count + (item.mode.reps ? item.workout.count-1 : 0))").font(.headline)
                Spacer()
                if item.mode != .plain { Button("Сбросить") { item.challenge = .plain } }
            }
            Text(item.mode == .plain ? "Выбери одно или несколько заданий. Без них звонок выключается кнопкой." : item.taskName)
                .font(.subheadline).foregroundStyle(store.theme.accent)
            ForEach(Challenge.tasks) { task in
                let selected = item.mode.steps.contains(task)
                Toggle(isOn:Binding(get:{ item.mode.steps.contains(task) },set:{ enabled in
                    guard enabled != item.mode.steps.contains(task) else { return }
                    item.challenge = item.mode.toggling(task)
                    if task == .math && enabled && item.level == 0 { item.level = 1 }
                })) {
                    HStack(spacing:10) {
                        Image(systemName:task.symbol).frame(width:36,height:36)
                            .foregroundStyle(selected ? .white : store.theme.accent)
                            .background(selected ? store.theme.solid : store.theme.base,in:RoundedRectangle(cornerRadius:12))
                        Text(task == .push ? "Упражнения" : task.name).font(.headline)
                    }
                }.tint(store.theme.solid)
            }
            if item.mode.reps { ExercisePicker(item:$item) }
            Divider()
            if item.mode.usesMath {
                Picker("Задача",selection:Binding(get:{max(1,item.level)},set:{item.level = $0})) {
                    ForEach([1,2,5,3,4],id:\.self) { i in Text(levels[i]).tag(i) }
                }
            }
            if item.mode.usesMath { Text(samples[max(1,item.level)]).foregroundStyle(store.theme.accent) }
            if item.mode.scans {
                Picker("Какой код",selection:Binding(get:{item.acceptsAnyCode},set:{item.anyCode = $0})) {
                    Text("Любой").tag(true)
                    Text("Конкретный").tag(false)
                }.pickerStyle(.segmented)
                if item.acceptsAnyCode {
                    Text("Подойдёт любой QR-код или штрихкод, например на банке напитка.").font(.footnote).foregroundStyle(.secondary)
                } else {
                    Button(item.digest == nil ? "Запомнить код" : "Код сохранён · заменить") { pairing = true }
                }
            }
        }.padding(16).glassPanel().sheet(isPresented:$pairing) { PairQR(digest:$item.digest) }
    }
}

struct MotionCard:View {
    @EnvironmentObject var store:Store
    @ObservedObject var coach:Coach
    let item:Entry
    let step:Challenge
    let goal:ExerciseGoal
    let heading:String
    var body:some View {
        HStack(spacing:12) {
            VStack(alignment:.leading,spacing:8) {
                Text(heading).font(.subheadline.bold()).foregroundStyle(store.theme.accent)
                if step == .push {
                    HStack(alignment:.firstTextBaseline,spacing:4) {
                        Text(goal.kind == .plank ? String(format:"%d:%02d",max(0,goal.target-coach.count)/60,max(0,goal.target-coach.count)%60) : "\(coach.count)").font(.system(size:44,weight:.bold,design:.rounded))
                        if goal.kind != .plank { Text("/ \(goal.target)").font(.title3.bold()).foregroundStyle(.secondary) }
                    }
                    ProgressView(value:Double(min(goal.target,coach.count)),total:Double(goal.target)).tint(store.theme.accent)
                }
                Text(coach.message).font(.caption).fixedSize(horizontal:false,vertical:true)
            }.frame(maxWidth:.infinity,alignment:.leading)
            if !coach.unavailable {
                CameraTile(coach:coach).frame(width:step == .qr ? 126 : 94,height:step == .qr ? 168 : 126)
            }
        }.padding(14).glassPanel()
    }
}
