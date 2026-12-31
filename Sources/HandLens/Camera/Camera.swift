import AppKit
import ApplicationServices
import Vision
import AVFoundation
import CoreImage

final class Camera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()
    let queue = DispatchQueue(label:"HandLens.video",qos:.userInitiated)
    let request = VNDetectHumanHandPoseRequest()
    let faceQueue = DispatchQueue(label:"HandLens.face",qos:.utility)
    let faceSlot = DispatchSemaphore(value:1)
    let faceRequest = VNDetectFaceRectanglesRequest()
    let landmarkRequest = VNDetectFaceLandmarksRequest()
    let settings = DetectionSettings()
    var onNose: ((FaceInput?,Double)->Void)?
    func useNose(_ value: Bool) {
        settings.configure(nose:value)
    }
    var lastFace = 0.0
    var onHead: ((Head?)->Void)?
    let preview = Preview()
    // Apply backpressure only on the serial capture queue. AVFoundation discards
    // late buffers upstream. Every accepted control update reaches the main queue.
    private let delivery = DispatchSemaphore(value:1)
    private func deliver(_ work:@escaping ()->Void) {
        delivery.wait()
        Metrics.shared.onMain(pts) { [self] in
            defer { delivery.signal() }
            work()
        }
    }
    var update: ((CGSize?,[Hand],String,Double)->Void)?
    var pts:Double?
    func captureOutput(_ output:AVCaptureOutput,didDrop sample:CMSampleBuffer,from connection:AVCaptureConnection) {
        Metrics.shared.record("captureDrop")
    }
    var lastTime = 0.0
    func start() {
        queue.async {
            if self.session.inputs.isEmpty {
                let output = AVCaptureVideoDataOutput()
                guard let device = AVCaptureDevice.default(.builtInWideAngleCamera,for:.video,position:.unspecified)
                        ?? AVCaptureDevice.default(for:.video),
                      let input = try? AVCaptureDeviceInput(device:device),
                      self.session.canAddInput(input) else {
                    self.report(nil,[],"Camera unavailable. Check access and retry.")
                    return
                }
                if self.session.canSetSessionPreset(.hd1280x720) { self.session.sessionPreset = .hd1280x720 }
                self.session.addInput(input)
                output.alwaysDiscardsLateVideoFrames = true
                output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA]
                output.setSampleBufferDelegate(self,queue:self.queue)
                guard self.session.canAddOutput(output) else {
                    self.session.removeInput(input)
                    self.report(nil,[],"Could not configure video. Please retry.")
                    return
                }
                self.session.addOutput(output)
                if let c = output.connection(with:.video), c.isVideoMirroringSupported {
                    c.automaticallyAdjustsVideoMirroring = false
                    c.isVideoMirrored = false
                }
                self.request.maximumHandCount = 2
            }
            self.session.startRunning()
            if !self.session.isRunning { self.report(nil,[],"Camera could not start. Please retry.") }
        }
    }
    func stop() { queue.async { self.session.stopRunning() } }
    func report(_ size:CGSize?,_ hands:[Hand],_ status:String, plan:DetectionPlan? = nil, captured:Double = 0) {
        deliver {
            if let plan, self.settings.snapshot() != plan { return }
            self.update?(size,hands,status,captured)
        }
    }
    func captureOutput(_ output:AVCaptureOutput,didOutput sample:CMSampleBuffer,from connection:AVCaptureConnection) {
        let now = ProcessInfo.processInfo.systemUptime
        let plan = settings.snapshot()
        let noseMode = plan.nose
        let stats = Metrics.shared
        pts = CMSampleBufferGetPresentationTimeStamp(sample).seconds
        let age = Metrics.host - (pts ?? .nan)
        let captured = age.isFinite && age >= 0 && age < 60 ? now-age : now
        stats.record("capture",seconds:pts.map { Metrics.host-$0 })
        guard !noseMode || now-lastTime >= 1.0/30.5 else { stats.record("noseRateSkip"); return }
        guard let pixel = CMSampleBufferGetImageBuffer(sample) else { stats.record("missingBuffer"); return }
        defer { stats.record("processing",seconds:ProcessInfo.processInfo.systemUptime-now) }
        lastTime = now
        autoreleasepool {
            let size = CGSize(width:CVPixelBufferGetWidth(pixel),height:CVPixelBufferGetHeight(pixel))
            // Use the same roll and pitch detector in both modes, without blocking the cursor.
            if plan.postureDue(now,after:lastFace), faceSlot.wait(timeout:.now()) == .success {
                lastFace = now
                faceQueue.async { [self] in
                    defer { faceSlot.signal() }
                    guard settings.snapshot() == plan else { return }
                    var result: Head?
                    do {
                        try stats.timed("posture") { try VNImageRequestHandler(cvPixelBuffer:pixel,orientation:.up).perform([faceRequest]) }
                        if let face = faceRequest.results?.max(by:{ $0.boundingBox.width < $1.boundingBox.width }) {
                            result = Head(face)
                        }
                    } catch { result = nil }
                    let sample = result
                    DispatchQueue.main.async {
                        if self.settings.snapshot() == plan { self.onHead?(sample) }
                    }
                }
            }
            guard settings.snapshot() == plan else { stats.record("modeSkip"); return }
            stats.record("processed")
            defer { if settings.snapshot() == plan { preview.submit(pixel,time:captured) } }
            if noseMode {
                var input: FaceInput?
                do {
                    try stats.timed("nose") { try VNImageRequestHandler(cvPixelBuffer:pixel,orientation:.up).perform([landmarkRequest]) }
                    let faces = landmarkRequest.results ?? []
                    if faces.count == 1, let face = faces.first {
                        input = FaceInput.read(face,size:size)
                    }
                } catch { input = nil }
                let sample = input
                deliver {
                    if self.settings.snapshot() == plan { self.onNose?(sample,captured) }
                }
                return
            }
            do {
                try stats.timed("hands") { try VNImageRequestHandler(cvPixelBuffer:pixel,orientation:.up).perform([request]) }
                let hands = try (request.results ?? []).compactMap { observation -> Hand? in
                    let points = try observation.recognizedPoints(.all).filter { key,point in
                        point.confidence >= ((key == .thumbTip || key == .indexTip) ? 0.28 : 0.35)
                    }
                    guard points.count >= 4 else { return nil }
                    return Hand(side:observation.chirality,points:points.mapValues { $0.location },
                                confidence:points.mapValues { $0.confidence })
                }
                report(size,hands,hands.isEmpty ? "Show one or both hands" : hands.count == 1 ? "1 hand detected" : "2 hands detected",plan:plan,captured:captured)
            } catch { report(size,[],"Hand detection unavailable",plan:plan,captured:captured) }
        }
    }
}
