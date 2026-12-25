import SwiftUI
import AVFoundation
import UIKit

final class FrameView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var surface: AVPlayerLayer { layer as! AVPlayerLayer }
}
struct Film: UIViewRepresentable {
    let player: AVQueuePlayer
    func makeUIView(context: Context) -> FrameView {
        let view = FrameView()
        view.surface.videoGravity = .resizeAspectFill
        view.surface.player = player
        return view
    }
    func updateUIView(_ uiView: FrameView, context: Context) { uiView.surface.player = player }
}

@MainActor final class Playback: ObservableObject {
    let video = AVQueuePlayer()
    private var loop: AVPlayerLooper?
    private var audio: AVAudioPlayer?
    @Published var paused = false
    @Published var message = ""
    @Published var quiet = QuietWindow()
    @Published var left = 0
    private var normal:Float = 1
    private var timer:Task<Void,Never>?
    private var now:Double { ProcessInfo.processInfo.systemUptime }
    func progress() { quiet.advance(at:now) }
    func cycleSound() {
        quiet.cycle(at:now)
        timer?.cancel()
        if quiet.level == 0 { restore(); return }
        audio?.setVolume(quiet.level == 1 ? normal*0.1 : 0,fadeDuration:0.2)
        tick()
        timer = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for:.milliseconds(500)) } catch { return }
                guard let self,self.quiet.level != 0 else { return }
                self.tick()
            }
        }
    }
    func tick() {
        guard quiet.level != 0 else { return }
        left = quiet.remaining(at:now)
        if left == 0 { restore() }
    }
    private func restore() {
        left = 0
        timer?.cancel()
        audio?.setVolume(normal,fadeDuration:4)
    }
    var temporary: URL?
    func start(_ session: Session) {
        let entry = session.entry
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback,mode:.default)
            try AVAudioSession.sharedInstance().setActive(true)
            if !entry.movie.isEmpty {
                video.isMuted = true
                loop = AVPlayerLooper(player:video,templateItem:AVPlayerItem(url:media(entry.movie)))
            }
            func play(_ url:URL) -> Bool {
                guard let sound = try? AVAudioPlayer(contentsOf:url) else { return false }
                sound.numberOfLoops = -1
                normal = session.preview ? 0.35 : 1
                sound.volume = normal
                guard sound.prepareToPlay(),sound.play() else { return false }
                audio = sound
                return true
            }
            video.play()
            if !entry.song.isEmpty && play(media(entry.song)) { return }
            if session.preview && !entry.song.isEmpty {
                message = "Не удалось запустить выбранную песню."
                return
            }
            let url = files.temporaryDirectory.appendingPathComponent("chime.caf")
            try Self.chime(url)
            temporary = url
            if !play(url) { message = "Не удалось запустить звук." }
        } catch { message = error.localizedDescription }
    }
    static func chime(_ url: URL) throws {
        let rate = 44100.0
        guard let fmt = AVAudioFormat(standardFormatWithSampleRate:rate,channels:1),
              let buf = AVAudioPCMBuffer(pcmFormat:fmt,frameCapacity:88200),
              let channel = buf.floatChannelData?[0] else { throw issue("Нет аудиовыхода.") }
        buf.frameLength = 88200
        let notes = [523.25,659.25,783.99,1046.5]
        for i in 0..<88200 {
            let time = Double(i)/rate
            let local = time.truncatingRemainder(dividingBy:0.5)
            let angle = 2*Double.pi*notes[min(3,Int(time*2))]*local
            channel[i] = Float(0.42*sin(angle)*min(1,local*90)*exp(-6*local))
        }
        let output = try AVAudioFile(forWriting:url,settings:fmt.settings)
        try output.write(from:buf)
    }
    func toggle() {
        paused.toggle()
        if paused { video.pause(); audio?.pause() }
        else { video.play(); audio?.play() }
    }
    func stop() {
        timer?.cancel()
        video.pause()
        loop?.disableLooping()
        video.removeAllItems()
        audio?.stop()
        try? AVAudioSession.sharedInstance().setActive(false,options:.notifyOthersOnDeactivation)
    }
}

struct Ring: View {
    @EnvironmentObject var store: Store
    let session: Session
    @Environment(\.dismiss) var dismiss
    @StateObject private var player = Playback()
    @StateObject private var coach = Coach()



    @Environment(\.scenePhase) private var phase
    @State private var step:Challenge
    @State private var exerciseIndex = 0
    private var goal:ExerciseGoal { session.entry.workout[exerciseIndex] }
    private var heading:String {
        let entry = session.entry
        let extra = entry.mode.reps ? entry.workout.count-1 : 0
        let total = entry.mode.steps.count+extra
        let index = step == .push ? exerciseIndex : (entry.mode.steps.firstIndex(of:step) ?? 0)+extra
        let name = step == .push ? goal.kind.name : (step == .math ? "Реши задачу" : step.name)
        return total > 1 ? "\(index+1) / \(total) · "+name : name
    }
    private var math:Bool { step == .math }
    private var camera:Bool { step == .push || step == .qr }
    private func startCamera() {
        coach.start(step,expected:session.entry.expectedCode,exercise:goal.kind)
    }
    private func complete(_ completed:Challenge) {
        guard step == completed else { return }
        guard session.entry.mode.canComplete(step:step,count:coach.count,target:goal.target,
            answer:Int(response),solution:puzzle.answer,code:coach.code,expected:session.entry.expectedCode) else {
            if math { incorrect = true; response = ""; focused = true }
            if step == .qr { coach.message = "Другой код. Попробуй ещё раз" }
            return
        }
        if camera { coach.stop() }
        player.progress()
        if completed == .push && exerciseIndex+1 < session.entry.workout.count {
            let nextIndex = exerciseIndex+1
            exerciseIndex = nextIndex
            coach.start(.push,exercise:session.entry.workout[nextIndex].kind,restart:true)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            return
        }
        guard let next = session.entry.mode.next(after:completed) else { store.record(session); dismiss(); return }
        focused = false
        hideControls = false
        response = ""
        incorrect = false
        step = next
        if next == .qr { coach.start(.qr,expected:session.entry.expectedCode) }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
    @State private var hideControls = false
    @State private var response = ""
    @State private var incorrect = false
    @State private var puzzle: Puzzle
    @FocusState private var focused: Bool
    init(session:Session) {
        self.session = session
        _step = State(initialValue:session.entry.mode.steps.first ?? .plain)
        _puzzle = State(initialValue:Puzzle(max(1,session.entry.level)))
    }
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if session.entry.movie.isEmpty {
                PhotoBackdrop()
            } else {
                Film(player:player.video)
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                    .clipped().ignoresSafeArea(.all)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if focused { focused = false; return }
                        guard session.preview, player.message.isEmpty else { return }
                        withAnimation(.easeInOut(duration:0.18)) { hideControls.toggle() }
                    }
            }
            VStack(alignment:.leading,spacing:12) {
                HStack {
                    Label(session.preview ? "Предпросмотр" : "Wake Up",systemImage:"sunrise.fill").font(.headline)
                    Spacer()
                    if session.entry.mode.requiresTask {
                        Button { player.cycleSound() } label: {
                            Label(player.quiet.level == 0 ? "Звук" : (player.quiet.level == 1 ? "Тихо" : "Без звука"),
                                  systemImage:["speaker.wave.3.fill","speaker.wave.1.fill","speaker.slash.fill"][player.quiet.level])
                            .font(.caption.bold()).padding(11).glassEffect(.regular.interactive(),in:Capsule())
                        }
                    }
                    if session.preview {
                        Button { dismiss() } label: { Image(systemName:"xmark.circle.fill").font(.title) }
                    }
                }.shadow(color:.black.opacity(0.9),radius:3,y:1)
                if session.entry.movie.isEmpty { Spacer(minLength:0) }
                Text(session.preview ? session.entry.clock : Date.now.formatted(date:.omitted,time:.shortened))
                    .font(store.look.font(focused ? 40 : 72)).foregroundStyle(store.look.color).minimumScaleFactor(0.7).lineLimit(1)
                    .shadow(color:.black.opacity(0.85),radius:4,y:2).allowsHitTesting(false)
                if !focused {
                    HStack {
                        if !session.entry.song.isEmpty { Art(path:session.entry.song) }
                        Text(session.entry.song.isEmpty ? "Wake Up" : title(session.entry.song))
                            .font(.system(size:18,weight:.medium,design:store.look.design)).lineLimit(2)
                    }.padding(7).padding(.trailing,7)
                        .background(.black.opacity(0.58),in:RoundedRectangle(cornerRadius:16))
                        .allowsHitTesting(false)
                }
                if !session.entry.movie.isEmpty { Spacer(minLength:0) }
                if camera { MotionCard(coach:coach,item:session.entry,step:step,goal:goal,heading:heading) }
                if math {
                    VStack(alignment:.leading,spacing:10) {
                        Text(incorrect ? "Попробуй ещё раз" : heading).font(.subheadline)
                        HStack {
                            Text(puzzle.text).font(.title2.bold()).minimumScaleFactor(0.65).lineLimit(1)
                            Spacer()
                            TextField(session.entry.level == 4 ? "x" : "Ответ",text:$response)
                                .keyboardType(.numberPad).focused($focused)
                                .multilineTextAlignment(.center).frame(width:90).padding(10)
                                .background(.white.opacity(0.12),in:RoundedRectangle(cornerRadius:12))
                        }
                    }.padding().glassPanel(20)
                }
                if !session.entry.movie.isEmpty && (math || camera) { Spacer(minLength:0) }
                if player.left > 0 {
                    Text("Без прогресса звук вернётся через \(player.left) с")
                        .font(.caption.bold()).padding(7).background(.black.opacity(0.65),in:Capsule())
                }
                if !player.message.isEmpty { Text(player.message).font(.footnote).padding(6).background(ink) }
                HStack {
                    if session.preview {
                        Button { player.toggle() } label: {
                            Image(systemName:player.paused ? "play.fill":"pause.fill").frame(width:58,height:54).glassEffect(.regular.interactive(),in:Capsule())
                        }
                    }
                    if step == .push {
                        Button {
                            if coach.unavailable { startCamera() }
                            else { coach.resetPose() }
                        } label: {
                            Label(coach.unavailable ? "Повторить" : "Настроить позу заново",systemImage:"viewfinder")
                                .font(.subheadline.bold()).frame(maxWidth:.infinity,minHeight:52)
                                .glassEffect(.regular.interactive(),in:Capsule())
                        }
                    } else if camera {
                        if coach.unavailable {
                            Button("Повторить") { startCamera() }
                        } else {
                            Text(session.entry.acceptsAnyCode ? "Покажи любой код" : "Покажи сохранённый код").frame(maxWidth:.infinity)
                        }
                    } else {
                        Button {
                            complete(math ? .math : .plain)
                        } label: {
                            Text(math ? "Проверить" : session.preview ? "Завершить" : "Выключить")
                                .font(.headline).frame(maxWidth:.infinity,minHeight:52).background(store.theme.solid,in:Capsule())
                        }
                    }
                }
            }.foregroundStyle(.white).padding(.horizontal,20).padding(.top,12).padding(.bottom,5)
                .opacity(hideControls ? 0 : 1)
                .allowsHitTesting(!hideControls)
                .accessibilityHidden(hideControls)
        }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            player.start(session)
            if camera { startCamera() }
        }
        .onChange(of:phase) { _,state in
            if state == .background {
                coach.stop()
                if session.preview && !player.paused { player.toggle() }
            }
            if state == .active { player.tick() }
            if state == .active && camera && !coach.capture.isRunning { startCamera() }
        }
        .onChange(of:coach.count) { old,n in
            if step == .push && n > old {
                store.record(session,stage:exerciseIndex,goal:goal,count:n)
                player.progress()
            }
            if step == .push && n >= goal.target { complete(.push) }
        }
        .onChange(of:coach.code) { _,value in
            guard step == .qr,!value.isEmpty else { return }
            complete(.qr)
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false; coach.stop(); player.stop() }
        .interactiveDismissDisabled()
    }
}
