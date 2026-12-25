import SwiftUI
import AVFoundation
import Vision
final class Coach:NSObject,ObservableObject,AVCaptureVideoDataOutputSampleBufferDelegate,@unchecked Sendable {
    let capture = AVCaptureSession()
    private let queue = DispatchQueue(label:"WakeUp.pose",qos:.userInitiated)
    private var running = false
    private var mode = Challenge.push
    private var tracker = WorkoutCounter()
    private var activeID = UUID()
    private var prior = [UInt8]()
    private var last = 0.0
    private var token = UUID()
    @Published var count = 0
    @Published var message = "Подготовка камеры…"
    @Published var joints = [CGPoint]()
    @Published var code = ""
    @Published var unavailable = false
    private var expected:String?
    func start(_ challenge:Challenge,expected:String? = nil,exercise:Exercise = .push,restart:Bool = false) {
        code = ""
        joints = []
        let id = UUID()
        token = id
        unavailable = false
        message = "Подготовка камеры…"
        if restart { count = 0 }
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
                    self.activeID = id
                    self.tracker = WorkoutCounter(exercise,saved:saved)
                    self.prior = []
                    self.last = 0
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
                        self.message = challenge == .qr ? "Наведи камеру на QR-код или штрихкод" : exercise.placement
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
        let id = activeID
        let handler = VNImageRequestHandler(cvPixelBuffer:buffer,orientation:.up)
        if mode == .qr {
            if let digest = try? CodeReader.scan(handler,expected:expected) {
                DispatchQueue.main.async { if self.token == id { self.code = digest } }
            }
            return
        }
        let grid = thumbnailLuma(buffer)
        let dy = VerticalMotion.shift(prior,grid)
        prior = grid
        let req = VNDetectHumanBodyPoseRequest()
        let faceRequest = VNDetectFaceRectanglesRequest()
        if tracker.kind == .crunch {
            try? handler.perform([req,faceRequest])
        } else { try? handler.perform([req]) }
        let people = req.results ?? []
        // Prefer the person in the middle over partial reflections near the edges.
        func centrality(_ person:VNHumanBodyPoseObservation) -> Double {
            guard let points = try? person.recognizedPoints(.all) else { return -10 }
            let torso:[VNHumanBodyPoseObservation.JointName] = [.neck,.leftShoulder,.rightShoulder,.leftHip,.rightHip]
            let xs = torso.compactMap { points[$0] }.filter { $0.confidence >= 0.18 }.map { Double($0.location.x) }
            guard !xs.isEmpty else { return -10 }
            return Double(xs.count)*0.024-abs(xs.reduce(0,+)/Double(xs.count)-0.5)
        }
        let main = tracker.kind == .push ? (people.count == 1 ? people.first : nil) :
            people.max { centrality($0) < centrality($1) }
        var marks = [CGPoint]()
        var sample:WorkoutFrame?
        var headY:Double?
        if let pose = main,
           let found = try? pose.recognizedPoints(.all) {
            typealias Joint = VNHumanBodyPoseObservation.JointName
            func point(_ key:Joint) -> CGPoint? {
                guard let p = found[key], p.confidence >= (tracker.kind == .push ? 0.22 : 0.16) else { return nil }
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
            headY = nose.map { Double($0.y) }
            if tracker.kind == .push,let nose { marks = [nose] }
            if let y = mid(.leftShoulder,.rightShoulder) ?? point(.neck).map({ Double($0.y) }) {
                let width = left.flatMap { a in right.map { Double(abs(a.x-$0.x)) } } ?? 0.24
                let body = BodySample(shoulders:y,width:width,nose:nose.map { Double($0.y) },
                    anchor:mid(.leftWrist,.rightWrist),angle:tracker.kind == .pull ? angles.min() : angles.max())
                let le = point(.leftElbow), re = point(.rightElbow)
                let hips = [point(.leftHip),point(.rightHip)].compactMap { $0 }
                let shoulders = [left,right].compactMap { $0 }
                let cx = shoulders.isEmpty ? (point(.neck)?.x ?? 0.5) : shoulders.map { $0.x }.reduce(0,+)/Double(shoulders.count)
                let hipX = hips.isEmpty ? nil : hips.map { $0.x }.reduce(0,+)/Double(hips.count)
                let pair = shoulders.count == 2 && le != nil && re != nil
                let hands = point(.leftWrist) != nil || point(.rightWrist) != nil
                let even = abs((left?.y ?? 0)-(right?.y ?? 0)) < 0.105 && abs((le?.y ?? 0)-(re?.y ?? 0)) < 0.11
                sample = WorkoutFrame(body:body,elbow:mid(.leftElbow,.rightElbow),
                    hips:mid(.leftHip,.rightHip),knees:mid(.leftKnee,.rightKnee),
                    torsoX:hipX.map { abs($0-cx)*ratio },
                    pairedArms:pair,aligned:even,shoulderX:cx,hasGrip:hands)
                marks = [left,right,nose,le,re,point(.leftWrist),point(.rightWrist)].compactMap { $0 } + hips
            }
        } else if tracker.kind == .push && people.count > 1 { tracker.reset() }
        var face:CrunchFace?
        if tracker.kind == .crunch {
            var closest = 0.26
            for observation in faceRequest.results ?? [] {
                let box = observation.boundingBox
                let distance = abs(Double(box.midX)-0.5)
                guard distance < closest,box.height > 0.035,box.height < 0.32 else { continue }
                closest = distance
                face = CrunchFace(x:Double(box.midX),y:1-Double(box.midY),size:Double(box.height))
            }
            if let face { marks.append(CGPoint(x:face.x,y:face.y)) }
        }
        tracker.feed(sample,dy:dy,at:now,face:face,headY:headY)
        let state = tracker
        let visible = marks
        DispatchQueue.main.async {
            guard self.token == id else { return }
            self.joints = visible
            self.message = state.hint
            if self.count != state.count {
                if state.kind != .plank { UIImpactFeedbackGenerator(style:.medium).impactOccurred() }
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
