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
            if entry.song.isEmpty {
                let url = files.temporaryDirectory.appendingPathComponent("chime.caf")
                try Self.chime(url)
                temporary = url
            }
            audio = try AVAudioPlayer(contentsOf:temporary ?? media(entry.song))
            audio?.numberOfLoops = -1
            audio?.volume = session.preview ? 0.35 : 1
            audio?.prepareToPlay()
            video.play()
            if audio?.play() != true { message = "Не удалось запустить звук." }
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

    @State private var emergency = false

    @Environment(\.scenePhase) private var phase
    @State private var step:Challenge
    private var math:Bool { step == .math }
    private var camera:Bool { step == .push || step == .qr }
    private func startCamera() {
        coach.start(step,expected:session.entry.expectedCode)
    }
    private func complete(_ completed:Challenge) {
        guard step == completed else { return }
        if camera { coach.stop() }
        guard let next = session.entry.mode.next(after:completed) else { dismiss(); return }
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
                if camera { MotionCard(coach:coach,item:session.entry,step:step) }
                if math {
                    VStack(alignment:.leading,spacing:10) {
                        Text(incorrect ? "Попробуй ещё раз" : session.entry.mode.title(for:.math)).font(.subheadline)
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
                            if math && Int(response) != puzzle.answer {
                                incorrect = true; response = ""; focused = true; return
                            }
                            complete(math ? .math : .plain)
                        } label: {
                            Text(math ? "Проверить" : session.preview ? "Завершить" : "Выключить")
                                .font(.headline).frame(maxWidth:.infinity,minHeight:52).background(store.theme.solid,in:Capsule())
                        }
                    }
                    if session.entry.mode == .math || session.entry.mode == .qr {
                        Button { emergency = true } label: {
                            Image(systemName:"power").frame(width:50,height:52).glassEffect(.regular.interactive(),in:Capsule())
                        }.accessibilityLabel("Экстренное отключение")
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
            if state == .background { coach.stop() }
            if state == .active && camera && !coach.capture.isRunning { startCamera() }
        }
        .onChange(of:coach.count) { _,n in
            if step == .push && n >= session.entry.target { complete(.push) }
        }
        .onChange(of:coach.code) { _,value in
            guard step == .qr,!value.isEmpty else { return }
            if Challenge.accepts(value,expected:session.entry.expectedCode) { complete(.qr) }
            else { coach.message = "Другой код. Попробуй ещё раз" }
        }
        .confirmationDialog("Выключить без задания?",isPresented:$emergency,titleVisibility:.visible) {
            Button("Выключить",role:.destructive) { dismiss() }
            Button("Продолжить",role:.cancel) {}
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false; coach.stop(); player.stop() }
        .interactiveDismissDisabled()
    }
}
