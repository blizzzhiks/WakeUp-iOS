import AVFoundation
import SwiftUI

struct ExerciseIcon:View {
    let kind:Exercise
    var body:some View {
        Canvas { ctx,_ in
            func line(_ width:CGFloat,_ coords:[CGFloat]) {
                var path = Path()
                path.move(to:CGPoint(x:coords[0],y:coords[1]))
                for i in stride(from:2,to:coords.count,by:2) {
                    path.addLine(to:CGPoint(x:coords[i],y:coords[i+1]))
                }
                ctx.stroke(path,with:.foreground,style:StrokeStyle(lineWidth:width,lineCap:.round,lineJoin:.round))
            }
            func head(_ x:CGFloat,_ y:CGFloat) {
                ctx.fill(Path(ellipseIn:CGRect(x:x-5,y:y-5,width:10,height:10)),with:.foreground)
            }
            switch kind {
            case .push:
                line(4,[2,39,4,33,27,27])
                line(7,[26,27,43,22])
                line(4,[44,22,34,28,36,39,41,39])
                line(3.3,[45,24,51,29,51,39,56,39])
                head(52,17)
            case .crunch:
                line(4.5,[28,39,42,20,52,39,58,39])
                var p = Path()
                p.move(to:CGPoint(x:28,y:39))
                p.addQuadCurve(to:CGPoint(x:10,y:27),control:CGPoint(x:17,y:39))
                ctx.stroke(p,with:.foreground,style:StrokeStyle(lineWidth:7,lineCap:.round))
                line(3.7,[11,27,23,18,13,14])
                head(5,18)
            case .pull:
                line(3,[3,2,53,2])
                line(4,[13,2,10,14,23,20,33,20,46,14,43,2])
                line(10,[28,23,28,30])
                line(4.4,[25,31,22,48,19,48])
                line(4.4,[31,31,34,48,37,48])
                head(28,11)
            case .plank:
                line(4,[2,39,25,32,38,28,42,39,56,39])
                line(7,[25,32,38,28])
                head(46,23)
            }
        }.frame(width:60,height:50).accessibilityHidden(true)
    }
}

struct ExercisePicker:View {
    @EnvironmentObject var store:Store
    @Binding var item:Entry
    @State private var trial:ExerciseGoal?
    private func toggle(_ kind:Exercise) {
        var list = item.workout
        if let i = list.firstIndex(where:{ $0.kind == kind }) {
            guard list.count > 1 else { item.challenge = item.mode.toggling(.push); return }
            list.remove(at:i)
        } else { list.append(ExerciseGoal(kind)) }
        item.exercises = list
    }
    private func amount(_ kind:Exercise) -> Binding<Int> {
        Binding(get:{item.workout.first { $0.kind == kind }?.target ?? ExerciseGoal(kind).target},set:{ value in
            item.exercises = item.workout.map { $0.kind == kind ? ExerciseGoal(kind,value) : $0 }
        })
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Text("Отметь упражнения в нужном порядке. Нажми ещё раз, чтобы убрать.").font(.footnote).foregroundStyle(.secondary)
            LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:10) {
                ForEach(Exercise.allCases) { kind in
                    let index = item.workout.firstIndex { $0.kind == kind }
                    Button { toggle(kind) } label: {
                        VStack(alignment:.leading,spacing:8) {
                            HStack(alignment:.top) {
                                ExerciseIcon(kind:kind)
                                Spacer()
                                if let index {
                                    Text("\(index+1)").font(.caption.bold()).frame(width:22,height:22)
                                        .foregroundStyle(.black).background(store.theme.accent,in:Circle())
                                }
                            }
                            Text(kind.name).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.7)
                        }.padding(12).frame(maxWidth:.infinity,alignment:.leading)
                        .background(store.theme.accent.opacity(index == nil ? 0.07 : 0.22),in:RoundedRectangle(cornerRadius:19))
                        .overlay(RoundedRectangle(cornerRadius:19).stroke(store.theme.accent.opacity(index == nil ? 0 : 1)))
                    }.buttonStyle(.plain)
                }
            }
            ForEach(item.workout) { goal in
                let timed = goal.kind == .plank
                VStack(alignment:.leading,spacing:7) {
                    Stepper(value:amount(goal.kind),in:timed ? 10...300 : 1...100,step:timed ? 5 : 1) {
                        Text(goal.kind.name + " · \(goal.target)" + (timed ? " с" : "")).font(.subheadline.bold())
                    }
                    Text(goal.kind.placement).font(.footnote).foregroundStyle(.secondary)
                    Button("Попробовать без будильника") { trial = goal }.font(.subheadline)
                }.padding(.vertical,4)
            }
        }.sheet(item:$trial) { ExerciseTrial(goal:$0) }
    }
}

struct ExerciseTrial:View {
    let goal:ExerciseGoal
    @StateObject private var coach = Coach()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    var body:some View {
        NavigationStack {
            VStack(spacing:16) {
                Text(goal.kind.placement).font(.subheadline)
                CameraTile(coach:coach).frame(maxHeight:370)
                Text("\(coach.count) / \(goal.target)" + (goal.kind == .plank ? " с" : "")).font(.largeTitle.bold())
                Text(coach.count >= goal.target ? "Готово!" : coach.message)
                Button("Начать заново") { coach.stop(); coach.start(.push,exercise:goal.kind,restart:true) }
            }.padding().navigationTitle(goal.kind.name).navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Готово") { dismiss() } }
        }.onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            coach.start(.push,exercise:goal.kind)
        }.onChange(of:coach.count) { _,n in if n >= goal.target { coach.stop() } }
        .onChange(of:phase) { _,p in
            if p == .background { coach.stop() }
            if p == .active && coach.count < goal.target && !coach.capture.isRunning { coach.start(.push,exercise:goal.kind) }
        }.onDisappear { coach.stop(); UIApplication.shared.isIdleTimerDisabled = false }
    }
}
