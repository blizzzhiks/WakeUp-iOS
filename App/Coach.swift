import SwiftUI
import AVFoundation
import Vision
final class Coach:NSObject,ObservableObject,AVCaptureVideoDataOutputSampleBufferDelegate,@unchecked Sendable {
    let capture = AVCaptureSession()
    private let queue = DispatchQueue(label:"WakeUp.pose",qos:.userInitiated)
    private var running = false
    private var mode = Challenge.push
    private var tracker = BodyCounter()
    private var prior = [UInt8]()
    private var last = 0.0
    private var token = UUID()
    @Published var count = 0
    @Published var message = "Подготовка камеры…"
    @Published var joints = [CGPoint]()
    @Published var code = ""
    @Published var unavailable = false
    private var expected:String?
    func start(_ challenge:Challenge,expected:String? = nil) {
        code = ""
        joints = []
        let id = UUID()
        token = id
        unavailable = false
        message = "Подготовка камеры…"
        let saved = count
        AVCaptureDevice.requestAccess(for:.video) { [weak self] allowed in
            DispatchQueue.main.async {
                guard let self, self.token == id else { return }
                guard allowed else {
                    self.message = "Разреши камеру в настройках iPhone"
                    self.unavailable = true
                    return
                }
                self.queue.async {
                    if self.mode != challenge {
                        self.capture.beginConfiguration()
                        for input in self.capture.inputs { self.capture.removeInput(input) }
                        for output in self.capture.outputs { self.capture.removeOutput(output) }
                        self.capture.commitConfiguration()
                    }
                    self.expected = expected
                    self.mode = challenge
                    self.tracker = BodyCounter()
                    self.prior = []
                    self.tracker.count = saved
                    self.running = true
                    if self.capture.inputs.isEmpty {
                        guard self.configure() else {
                            DispatchQueue.main.async {
                                self.message = "Камера недоступна"
                                self.unavailable = true
                            }
                            return
                        }
                    }
                    self.capture.startRunning()
                    DispatchQueue.main.async {
                        guard self.token == id else { return }
                        self.message = challenge == .qr ? "Наведи камеру на QR-код или штрихкод" : "Встань перед камерой"
                    }
                }
            }
        }
    }
    private func configure() -> Bool {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera,for:.video,position:mode == .qr ? .back : .front),
              let input = try? AVCaptureDeviceInput(device:device) else { return false }
        let output = AVCaptureVideoDataOutput()
        capture.beginConfiguration()
        defer { capture.commitConfiguration() }
        capture.automaticallyConfiguresApplicationAudioSession = false
        capture.sessionPreset = mode == .qr && capture.canSetSessionPreset(.hd1280x720) ? .hd1280x720 : .vga640x480
        guard capture.canAddInput(input) else { return false }
        capture.addInput(input)
        guard capture.canAddOutput(output) else { capture.removeInput(input); return false }
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self,queue:queue)
        capture.addOutput(output)
        if let c = output.connection(with:.video) {
            if c.isVideoRotationAngleSupported(90) { c.videoRotationAngle = 90 }
            if c.isVideoMirroringSupported {
                c.automaticallyAdjustsVideoMirroring = false
                c.isVideoMirrored = mode != .qr
            }
        }
        return true
    }
    func stop() {
        token = UUID()
        queue.async { [self] in
            running = false
            prior = []
            if capture.isRunning { capture.stopRunning() }
        }
    }
    func resetPose() { queue.async { self.tracker.reset(); self.prior = [] } }
    private func thumbnailLuma(_ pixel:CVPixelBuffer) -> [UInt8] {
        guard CVPixelBufferGetPlaneCount(pixel) > 0, CVPixelBufferLockBaseAddress(pixel,.readOnly) == kCVReturnSuccess else { return [] }
        defer { CVPixelBufferUnlockBaseAddress(pixel,.readOnly) }
        guard let raw = CVPixelBufferGetBaseAddressOfPlane(pixel,0) else { return [] }
        let src = raw.assumingMemoryBound(to:UInt8.self)
        let w = CVPixelBufferGetWidthOfPlane(pixel,0), h = CVPixelBufferGetHeightOfPlane(pixel,0)
        let stride = CVPixelBufferGetBytesPerRowOfPlane(pixel,0)
        var grid = [UInt8](repeating:0,count:3072)
        for j in 0..<64 {
            for i in 0..<48 {
                let x = i*w/48, y = j*h/64
                var sum = 0
                for a in 0..<3 {
                    let row = (y+(2*a+1)*h/384)*stride+x
                    for b in 0..<3 { sum += Int(src[row+(2*b+1)*w/288]) }
                }
                grid[j*48+i] = UInt8(sum/9)
            }
        }
        return grid
    }
    func captureOutput(_ output:AVCaptureOutput,didOutput sampleBuffer:CMSampleBuffer,from connection:AVCaptureConnection) {
        let now = ProcessInfo.processInfo.systemUptime
        guard running,now-last >= (mode == .qr ? 0.14 : 0.064), let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        last = now
        let handler = VNImageRequestHandler(cvPixelBuffer:buffer,orientation:.up)
        if mode == .qr {
            if let digest = try? CodeReader.scan(handler,expected:expected) {
                DispatchQueue.main.async { self.code = digest }
            }
            return
        }
        let grid = thumbnailLuma(buffer)
        let dy = VerticalMotion.shift(prior,grid)
        prior = grid
        let req = VNDetectHumanBodyPoseRequest()
        try? handler.perform([req])
        var marks = [CGPoint]()
        var sample:BodySample?
        if let results = req.results, results.count == 1, let pose = results.first,
           let found = try? pose.recognizedPoints(.all) {
            typealias Joint = VNHumanBodyPoseObservation.JointName
            func point(_ key:Joint) -> CGPoint? {
                guard let p = found[key], p.confidence >= 0.22 else { return nil }
                return CGPoint(x:p.location.x,y:1-p.location.y)
            }
            func mid(_ a:Joint,_ b:Joint) -> Double? {
                let ys = [point(a),point(b)].compactMap { $0?.y }
                return ys.isEmpty ? nil : ys.reduce(0,+)/Double(ys.count)
            }
            let ratio = Double(CVPixelBufferGetWidth(buffer))/Double(CVPixelBufferGetHeight(buffer))
            func angle(_ a:Joint,_ b:Joint,_ c:Joint) -> Double? {
                guard let pa = point(a),let pb = point(b),let pc = point(c) else { return nil }
                let ax = (pa.x-pb.x)*ratio, ay = pa.y-pb.y, bx = (pc.x-pb.x)*ratio, by = pc.y-pb.y
                return atan2(abs(ax*by-ay*bx),ax*bx+ay*by)*180 / .pi
            }
            let arms = [angle(.leftShoulder,.leftElbow,.leftWrist),angle(.rightShoulder,.rightElbow,.rightWrist)]
            let angles = arms.compactMap { $0 }
            let left = point(.leftShoulder), right = point(.rightShoulder)
            let nose = point(.nose)
            if let y = mid(.leftShoulder,.rightShoulder) ?? point(.neck).map({ Double($0.y) }) {
                let width = left.flatMap { a in right.map { Double(abs(a.x-$0.x)) } } ?? 0.24
                sample = BodySample(shoulders:y,width:width,nose:nose.map { Double($0.y) },
                    anchor:mid(.leftWrist,.rightWrist),angle:angles.max())
            }
            marks = [left,right,nose].compactMap { $0 }
        } else if (req.results?.count ?? 0) > 1 { tracker.reset() }
        tracker.feed(sample,dy:dy,at:now)
        let state = tracker
        let visible = marks
        DispatchQueue.main.async {
            self.joints = visible
            self.message = state.hint
            if self.count != state.count {
                UIImpactFeedbackGenerator(style:.medium).impactOccurred()
                self.count = state.count
            }
        }
    }
}
final class Lens:UIView {
    override class var layerClass:AnyClass { AVCaptureVideoPreviewLayer.self }
    var preview:AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
}
struct LensView:UIViewRepresentable {
    let coach:Coach
    func makeUIView(context:Context) -> Lens {
        let lens = Lens()
        lens.preview.videoGravity = .resizeAspect
        lens.preview.session = coach.capture
        return lens
    }
    func updateUIView(_ uiView:Lens,context:Context) {}
}
struct CameraTile:View {
    @ObservedObject var coach:Coach
    var body: some View {
        LensView(coach:coach).aspectRatio(0.75,contentMode:.fit)
            .background(.black)
            .overlay {
                Canvas { context,size in
                    for p in coach.joints {
                        let pt = CGPoint(x:p.x*size.width,y:p.y*size.height)

                        context.fill(Path(ellipseIn:CGRect(x:pt.x-3,y:pt.y-3,width:6,height:6)),with:.color(.cyan))
                    }

                }
            }.clipShape(RoundedRectangle(cornerRadius:15))
    }
}
struct PairQR:View {
    @Binding var digest:String?
    @Environment(\.dismiss) var dismiss
    @StateObject private var coach = Coach()
    var body:some View {
        NavigationStack {
            VStack(spacing:18) {
                CameraTile(coach:coach).frame(maxHeight:360)
                Text(coach.message)
                Text("Покажи один QR-код или штрихкод с упаковки. Wake Up запоминает только его цифровой отпечаток.").font(.footnote).foregroundStyle(.secondary)
            }.padding().navigationTitle("Запомнить код")
            .toolbar { Button("Отмена") { dismiss() } }
        }.onAppear { coach.start(.qr) }.onDisappear { coach.stop() }
        .onChange(of:coach.code) { _,value in if !value.isEmpty { digest = value; dismiss() } }
    }
}
