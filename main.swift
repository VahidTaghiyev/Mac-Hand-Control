import AppKit
import ApplicationServices
import Vision
import AVFoundation
import CoreImage

typealias Joint = VNHumanHandPoseObservation.JointName
let chains: [[Joint]] = [
    [.wrist,.thumbCMC,.thumbMP,.thumbIP,.thumbTip],
    [.wrist,.indexMCP,.indexPIP,.indexDIP,.indexTip],
    [.wrist,.middleMCP,.middlePIP,.middleDIP,.middleTip],
    [.wrist,.ringMCP,.ringPIP,.ringDIP,.ringTip],
    [.wrist,.littleMCP,.littlePIP,.littleDIP,.littleTip],
    [.indexMCP,.middleMCP,.ringMCP,.littleMCP]
]

struct Hand {
    var side: VNChirality
    let points: [Joint:CGPoint]
    var confidence: [Joint:Float] = [:]
    var trackID = 0
    var palmSize: CGFloat = 0
    func label(_ swap: Bool) -> String {
        switch side {
        case .left: return swap ? "RIGHT" : "LEFT"
        case .right: return swap ? "LEFT" : "RIGHT"
        default: return "UNCERTAIN"
        }
    }
}

func mirrored(_ p: CGPoint, in rect: CGRect) -> CGPoint {
    CGPoint(x: rect.maxX - p.x * rect.width, y: rect.minY + p.y * rect.height)
}

final class Display: NSView {
    var nose: FaceInput?
    var blinking = false
    var faceBox: CGRect?
    var faceColor = NSColor.systemTeal
    var frameImage: CGImage?
    var hands = [Hand]()
    var swap = false
    var gripping = false
    var holding = false
    var pointing = false
    var message = "Waiting for camera access…"
    override func draw(_ dirtyRect: NSRect) {
        NSColor(white: 0.055, alpha: 1).setFill()
        bounds.fill()
        guard let image = frameImage, let ctx = NSGraphicsContext.current?.cgContext else {
            let text = NSAttributedString(string: message, attributes: [
                .foregroundColor:NSColor.white, .font:NSFont.systemFont(ofSize:16,weight:.medium)])
            text.draw(at: CGPoint(x:bounds.midX-text.size().width/2,y:bounds.midY-10))
            return
        }
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let scale = min(bounds.width/w,bounds.height/h)
        let rect = CGRect(x:bounds.midX-w*scale/2,y:bounds.midY-h*scale/2,width:w*scale,height:h*scale)
        ctx.saveGState()
        ctx.translateBy(x:bounds.width,y:0)
        ctx.scaleBy(x:-1,y:1)
        ctx.draw(image,in:rect)
        ctx.restoreGState()
        if let box = faceBox {
            let origin = mirrored(CGPoint(x:box.maxX,y:box.minY),in:rect)
            let region = CGRect(origin:origin,size:CGSize(width:box.width*rect.width,height:box.height*rect.height))
            let outline = NSBezierPath(roundedRect:region,xRadius:16,yRadius:16)
            faceColor.setStroke()
            outline.lineWidth = 2.5
            outline.stroke()
        }
        if let nose {
            func project(_ p:CGPoint) -> CGPoint {
                CGPoint(x:rect.minX+p.x*scale,y:rect.maxY-p.y*scale)
            }
            let tip = project(nose.tip)
            let color: NSColor = blinking ? .systemOrange : .cyan
            color.setFill()
            for eye in nose.eyes {
                let point = project(eye)
                NSBezierPath(ovalIn:CGRect(x:point.x-1.8,y:point.y-1.8,width:3.6,height:3.6)).fill()
            }
            let circle = NSBezierPath(ovalIn:CGRect(x:tip.x-7,y:tip.y-7,width:14,height:14))
            NSColor.black.setStroke()
            circle.lineWidth = 4
            circle.stroke()
            color.setStroke()
            circle.lineWidth = 2.5
            circle.stroke()
            NSBezierPath(ovalIn:CGRect(x:tip.x-2,y:tip.y-2,width:4,height:4)).fill()
        }
        var labels = [CGRect]()
        for hand in hands {
            let name = hand.label(swap)
            let color: NSColor = name == "LEFT" ? .init(red:0.24,green:1,blue:0.81,alpha:1) :
                name == "RIGHT" ? .init(red:1,green:0.71,blue:0.24,alpha:1) : .white
            let pts = hand.points.mapValues { mirrored($0,in:rect) }
            let path = NSBezierPath()
            for row in chains {
                for (a,b) in zip(row,row.dropFirst()) {
                    if let p = pts[a], let q = pts[b] { path.move(to:p); path.line(to:q) }
                }
            }
            NSColor.black.withAlphaComponent(0.6).setStroke()
            path.lineWidth = 5
            path.stroke()
            color.setStroke()
            path.lineWidth = 2.5
            path.stroke()
            var box = CGRect.null
            for p in pts.values {
                let circle = NSBezierPath(ovalIn:CGRect(x:p.x-4,y:p.y-4,width:8,height:8))
                color.setFill()
                circle.fill()
                NSColor.black.setStroke()
                circle.stroke()
                box = box.union(circle.bounds)
            }
            let activeTip = (gripping && name == "RIGHT") || (holding && name == "LEFT")
            let useIndex = name == "RIGHT" && pointing
            if activeTip, let b = pts[.indexTip], let a = useIndex ? pts[.indexTip] : pts[.thumbTip] {
                let mid = CGPoint(x:(a.x+b.x)/2,y:(a.y+b.y)/2)
                let radius = max(11,distance(a,b)/2+6)
                let ring = NSBezierPath(ovalIn:CGRect(x:mid.x-radius,y:mid.y-radius,width:radius*2,height:radius*2))
                NSColor.black.setStroke()
                ring.lineWidth = 5
                ring.stroke()
                color.setStroke()
                ring.lineWidth = 3
                ring.stroke()
            }
            let badgeText = holding && name == "LEFT" ? "LEFT  •  HOLD" : name
            let title = NSAttributedString(string:badgeText,attributes:[
                .foregroundColor:NSColor.black,.font:NSFont.systemFont(ofSize:17,weight:.heavy)])
            let width = title.size().width+28
            var badge = CGRect(x:max(rect.minX+5,min(box.midX-width/2,rect.maxX-width-5)),
                               y:min(rect.maxY-40,box.maxY+10),width:width,height:34)
            if labels.contains(where: { $0.intersects(badge) }) {
                badge.origin.y = max(rect.minY+5,box.minY-44)
            }
            labels.append(badge)
            color.setFill()
            NSBezierPath(roundedRect:badge,xRadius:10,yRadius:10).fill()
            title.draw(at:CGPoint(x:badge.minX+14,y:badge.midY-title.size().height/2))
        }
    }
}

final class Camera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()
    let queue = DispatchQueue(label:"HandLens.video",qos:.userInitiated)
    let request = VNDetectHumanHandPoseRequest()
    let faceQueue = DispatchQueue(label:"HandLens.face",qos:.utility)
    let faceSlot = DispatchSemaphore(value:1)
    let faceRequest = VNDetectFaceRectanglesRequest()
    let landmarkRequest = VNDetectFaceLandmarksRequest()
    private var noseMode = false
    var onNose: ((CGImage,FaceInput?,Double)->Void)?
    func useNose(_ value: Bool) {
        queue.async { self.noseMode = value }
    }
    var lastFace = 0.0
    var onHead: ((Head?)->Void)?
    let context = CIContext()
    var update: ((CGImage?,[Hand],String,Double)->Void)?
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
    func report(_ frame:CGImage?,_ hands:[Hand],_ status:String) {
        let captured = lastTime
        DispatchQueue.main.async { self.update?(frame,hands,status,captured) }
    }
    func captureOutput(_ output:AVCaptureOutput,didOutput sample:CMSampleBuffer,from connection:AVCaptureConnection) {
        let now = ProcessInfo.processInfo.systemUptime
        guard (!noseMode || now-lastTime >= 1.0/30.5), let pixel = CMSampleBufferGetImageBuffer(sample) else { return }
        lastTime = now
        autoreleasepool {
            let source = CIImage(cvPixelBuffer:pixel)
            guard let image = context.createCGImage(source,from:source.extent) else { return }
            // Use the same roll and pitch detector in both modes, without blocking the cursor.
            if now-lastFace >= 0.12, faceSlot.wait(timeout:.now()) == .success {
                lastFace = now
                faceQueue.async { [self] in
                    defer { faceSlot.signal() }
                    var result: Head?
                    do {
                        try VNImageRequestHandler(cvPixelBuffer:pixel,orientation:.up).perform([faceRequest])
                        if let face = faceRequest.results?.max(by:{ $0.boundingBox.width < $1.boundingBox.width }) {
                            result = Head(face)
                        }
                    } catch { result = nil }
                    let sample = result
                    DispatchQueue.main.async { self.onHead?(sample) }
                }
            }
            if noseMode {
                let size = CGSize(width:image.width,height:image.height)
                var input: FaceInput?
                do {
                    try VNImageRequestHandler(cvPixelBuffer:pixel,orientation:.up).perform([landmarkRequest])
                    let faces = landmarkRequest.results ?? []
                    if faces.count == 1, let face = faces.first {
                        input = FaceInput.read(face,size:size)
                    }
                } catch { input = nil }
                let sample = input
                DispatchQueue.main.async { self.onNose?(image,sample,now) }
                return
            }
            do {
                try VNImageRequestHandler(cvPixelBuffer:pixel,orientation:.up).perform([request])
                let hands = try (request.results ?? []).compactMap { observation -> Hand? in
                    let points = try observation.recognizedPoints(.all).filter { key,point in
                        point.confidence >= ((key == .thumbTip || key == .indexTip) ? 0.28 : 0.35)
                    }
                    guard points.count >= 4 else { return nil }
                    return Hand(side:observation.chirality,points:points.mapValues { $0.location },
                                confidence:points.mapValues { $0.confidence })
                }
                report(image,hands,hands.isEmpty ? "Show one or both hands" : hands.count == 1 ? "1 hand detected" : "2 hands detected")
            } catch { report(image,[],"Hand detection unavailable") }
        }
    }
}

final class App: NSObject, NSApplicationDelegate {
    let camera = Camera()
    let tilt = TiltPanel()
    let view = Display()
    let status = NSTextField(labelWithString:"Starting…")
    let button = NSButton()
    var window: NSWindow!
    var active = false
    enum Mode { case hand, nose }
    var mode: Mode?
    var modeSince = 0.0
    var noseTracker = NoseControl()
    let handButton = NSButton()
    let noseButton = NSButton()
    let swap = NSButton()
    func showMode() {
        for (button, option) in [(handButton,Mode.hand),(noseButton,Mode.nose)] {
            let selected = mode == option
            button.state = selected ? .on : .off
            button.bezelColor = selected ? (waiting ? .systemOrange : .systemTeal) : nil
        }
        swap.isEnabled = mode != .nose
        tuning.isHidden = mode != .hand
        let bottom:CGFloat = mode == .hand ? 178 : 136
        if let root = window.contentView {
            view.frame = NSRect(x:0,y:bottom,width:root.bounds.width,height:root.bounds.height-bottom)
        }
    }
    let hint = NSTextField(labelWithString:"")
    var gestures = Gestures()
    var tracker = HandTracker()
    let handMouse = HandMouse()
    var safetyTimer: Timer?
    let steering = NSPopUpButton()
    var method:Steering { steering.indexOfSelectedItem == 1 ? .index : .pinch }
    let guide = NSTextField(labelWithString:"")
    func resetHands() {
        handMouse.release()
        gestures = Gestures()
        view.gripping = false
        view.holding = false
        view.needsDisplay = true
    }
    func showSteering() {
        view.pointing = method == .index
        sensitivity.isHidden = view.pointing
        guide.isHidden = !view.pointing
    }
    @objc func chooseSteering() {
        resetHands()
        modeSince = ProcessInfo.processInfo.systemUptime
        UserDefaults.standard.set(method.rawValue,forKey:"steering")
        showSteering()
    }
    let tuning = NSView()
    let sensitivity = NSPopUpButton()
    let speedSlider = NSSlider()
    let speedLabel = NSTextField(labelWithString:"")
    let thresholds:[CGFloat] = [0.17,0.225,0.29]
    func installTuning(_ root:NSView) {
        tuning.frame = NSRect(x:0,y:136,width:960,height:42)
        tuning.autoresizingMask = [.width]
        root.addSubview(tuning)
        let prefs = UserDefaults.standard
        let label = NSTextField(labelWithString:"Right hand")
        label.frame = NSRect(x:16,y:11,width:78,height:21)
        tuning.addSubview(label)
        steering.frame = NSRect(x:95,y:7,width:135,height:29)
        steering.addItems(withTitles:["Pinch","Index finger"])
        steering.selectItem(at:prefs.integer(forKey:"steering") == 1 ? 1 : 0)
        steering.setAccessibilityLabel("Right hand movement")
        steering.target = self
        steering.action = #selector(chooseSteering)
        steering.toolTip = "Select how your right hand moves the pointer. Hold a left pinch to drag."
        tuning.addSubview(steering)
        guide.frame = NSRect(x:238,y:11,width:137,height:21)
        guide.stringValue = "Point index up"
        guide.toolTip = "Extend only the index finger, with the other fingers curled into your palm."
        guide.textColor = .secondaryLabelColor
        tuning.addSubview(guide)
        sensitivity.frame = NSRect(x:234,y:7,width:123,height:29)
        sensitivity.setAccessibilityLabel("Pinch sensitivity")
        sensitivity.addItems(withTitles:["Tight","Balanced","Easy"])
        sensitivity.selectItem(at:min(2,max(0,prefs.object(forKey:"rightPinch") as? Int ?? 1)))
        sensitivity.toolTip = "Choose Tight for accidental pinches or Easy if contact is missed."
        sensitivity.target = self
        sensitivity.action = #selector(tune(_:))
        tuning.addSubview(sensitivity)
        let speedTitle = NSTextField(labelWithString:"Pointer speed")
        speedTitle.frame = NSRect(x:373,y:11,width:102,height:21)
        tuning.addSubview(speedTitle)
        speedSlider.frame = NSRect(x:474,y:10,width:116,height:24)
        speedSlider.minValue = 0.4
        speedSlider.maxValue = 1.8
        speedSlider.doubleValue = prefs.object(forKey:"pointerSpeed") as? Double ?? 1
        speedSlider.setAccessibilityLabel("Hand pointer speed")
        speedSlider.target = self
        speedSlider.action = #selector(tune(_:))
        speedSlider.isContinuous = true
        tuning.addSubview(speedSlider)
        speedLabel.frame = NSRect(x:596,y:11,width:60,height:21)
        speedLabel.font = .monospacedDigitSystemFont(ofSize:13,weight:.medium)
        speedLabel.stringValue = String(format:"%.2f×",speedSlider.doubleValue)
        tuning.addSubview(speedLabel)
        let reset = NSButton(title:"Reset",target:self,action:#selector(tune(_:)))
        reset.frame = NSRect(x:651,y:6,width:72,height:31)
        tuning.addSubview(reset)
        showSteering()
        tuning.isHidden = true
    }
    @objc func tune(_ sender:NSControl) {
        if sender !== speedSlider && sender !== sensitivity {
            sensitivity.selectItem(at:1)
            speedSlider.doubleValue = 1
        }
        UserDefaults.standard.set(sensitivity.indexOfSelectedItem,forKey:"rightPinch")
        UserDefaults.standard.set(speedSlider.doubleValue,forKey:"pointerSpeed")
        speedLabel.stringValue = String(format:"%.2f×",speedSlider.doubleValue)
        gestures.right = Gate()
        gestures.point = PointGate()
        gestures.filter = PointerFilter()
        handMouse.resetMovement()
        view.gripping = false
    }
    var controlling = false
    var globalKey: Any?
    var localKey: Any?
    var permissionTimer: Timer?
    var waiting = false
    var requested = false
    var stopHint = "Esc in Hand Lens stops"
    func stopMouse() {
        waiting = false
        controlling = false
        resetHands()
        permissionTimer?.invalidate()
        if let key = globalKey { NSEvent.removeMonitor(key); globalKey = nil }
        if let key = localKey { NSEvent.removeMonitor(key); localKey = nil }
        mode = nil
        camera.useNose(false)
        view.nose = nil
        noseTracker = NoseControl()
        showMode()
        hint.stringValue = CGPreflightPostEventAccess()
            ? "Select Hand control or Nose control to start"
            : "Select a mode to request mouse access"
    }
    @objc func toggleMouse(_ sender:NSButton) {
        let choice: Mode = sender === noseButton ? .nose : .hand
        let wasSelected = choice == mode
        stopMouse()
        guard !wasSelected, active, view.frameImage != nil else { return }
        mode = choice
        modeSince = ProcessInfo.processInfo.systemUptime
        camera.useNose(choice == .nose)
        if CGPreflightPostEventAccess() { startMouse(); return }
        waiting = true
        showMode()
        hint.stringValue = "Allow Hand Lens in Device Control and Data Access."
        if !requested {
            requested = true
            _ = CGRequestPostEventAccess()
        } else if let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        guard waiting else { return }
        permissionTimer = Timer.scheduledTimer(withTimeInterval:0.6,repeats:true) { [weak self] _ in
            self?.refreshAccess()
        }
        refreshAccess()
    }
    func applicationDidBecomeActive(_ notification:Notification) {
        refreshAccess()
    }
    func refreshAccess() {
        guard active, !controlling, CGPreflightPostEventAccess() else { return }
        if waiting {
            if NSApp.isActive, window.isKeyWindow { startMouse() }
            else { hint.stringValue = "Mouse access granted. Return to Hand Lens to start." }
        } else {
            hint.stringValue = "Select Hand control or Nose control to start"
        }
    }
    func startMouse() {
        guard !controlling, active, view.frameImage != nil, CGPreflightPostEventAccess() else { return }
        waiting = false
        permissionTimer?.invalidate()
        controlling = true
        gestures = Gestures()
        noseTracker = NoseControl()
        modeSince = ProcessInfo.processInfo.systemUptime
        showMode()
        hint.stringValue = mode == .nose ? "Look ahead with both eyes open" : "Show open hands"
        if AXIsProcessTrusted() {
            globalKey = NSEvent.addGlobalMonitorForEvents(matching:.keyDown) { [weak self] event in
                if event.keyCode == 53 { self?.stopMouse() }
            }
        }
        stopHint = globalKey == nil ? "Esc in Hand Lens stops" : "Esc to stop"
        localKey = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
            if event.keyCode == 53 { self?.stopMouse(); return nil }
            return event
        }
        permissionTimer = Timer.scheduledTimer(withTimeInterval:1,repeats:true) { [weak self] _ in
            if !CGPreflightPostEventAccess() { self?.stopMouse() }
        }
    }
    func track(_ hands:[Hand], _ size:CGSize, _ now:Double) {
        let motion = gestures.process(hands,swap:view.swap,size:size,time:now,
            threshold:thresholds[sensitivity.indexOfSelectedItem],speed:speedSlider.doubleValue,method:method)
        let l = gestures.left, r = gestures.right
        view.gripping = gestures.steeringActive
        if !view.gripping { handMouse.resetMovement() }
        handMouse.update(hold:l.held,delta:motion.delta,width:size.width,time:now)
        view.holding = handMouse.held
        let left = handMouse.dragging ? "Dragging" : handMouse.held ? "Holding" : !l.visible ? "—" : l.armed ? "Ready" : "Open fingers"
        let right: String
        if method == .index {
            right = gestures.point.moving ? "Pointing" : gestures.point.visible ? "Index up" : "—"
        } else {
            right = r.moving ? "Pinched" : !r.visible ? "—" : r.held ? "Paused" : r.armed || l.held ? "Ready" : "Open fingers"
        }
        hint.stringValue = "Left  ·  \(left)       Right  ·  \(right)       \(stopHint)"
    }
    func applicationWillTerminate(_ notification:Notification) {
        safetyTimer?.invalidate()
        handMouse.release()
    }
    func applicationDidFinishLaunching(_ notification:Notification) {
        let timer = Timer(timeInterval:0.06,repeats:true) { [weak self] _ in
            guard let self, self.handMouse.expired(at:ProcessInfo.processInfo.systemUptime) else { return }
            self.resetHands()
            self.hint.stringValue = "Button released. Show open hands to resume."
        }
        safetyTimer = timer
        RunLoop.main.add(timer,forMode:.common)
        let menu = NSMenu()
        let item = menu.addItem(withTitle:"Hand Lens",action:nil,keyEquivalent:"")
        item.submenu = NSMenu()
        item.submenu?.addItem(withTitle:"Quit Hand Lens",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        NSApp.mainMenu = menu
        window = NSWindow(contentRect:NSRect(x:0,y:0,width:960,height:676),
                          styleMask:[.titled,.closable,.resizable,.miniaturizable],backing:.buffered,defer:false)
        window.title = "Hand Lens"
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named:.darkAqua)
        window.contentMinSize = NSSize(width:745,height:400)
        let root = window.contentView!
        view.frame = NSRect(x:0,y:136,width:960,height:540)
        view.autoresizingMask = [.width,.height]
        root.addSubview(view)
        tilt.install(root,display:view)
        installTuning(root)
        camera.onHead = { [weak self] head in
            guard let self, self.active else { return }
            self.tilt.update(head)
        }
        status.frame = NSRect(x:18,y:57,width:650,height:22)
        status.font = .systemFont(ofSize:15,weight:.medium)
        status.autoresizingMask = [.width]
        root.addSubview(status)
        swap.setButtonType(.switch)
        swap.title = "Swap labels"
        swap.target = self
        swap.action = #selector(reverseLabels(_:))
        swap.frame = NSRect(x:692,y:56,width:120,height:24)
        swap.autoresizingMask = [.minXMargin]
        root.addSubview(swap)
        button.frame = NSRect(x:812,y:50,width:136,height:36)
        button.autoresizingMask = [.minXMargin]
        button.bezelStyle = .rounded
        button.target = self
        button.action = #selector(toggle)
        root.addSubview(button)
        for (i,opt) in [handButton,noseButton].enumerated() {
            opt.frame = NSRect(x:654+i*149,y:7,width:145,height:36)
            opt.autoresizingMask = [.minXMargin]
            opt.bezelStyle = .rounded
            opt.setButtonType(.pushOnPushOff)
            opt.title = i == 0 ? "Hand control" : "Nose control"
            opt.image = NSImage(systemSymbolName:i == 0 ? "hand.raised" : "face.smiling",accessibilityDescription:nil)
            opt.imagePosition = .imageLeading
            opt.toolTip = i == 0 ? "Move with your right hand. Pinch left to click, hold to drag, open to drop." : "Move your nose to steer. Blink for half a second to click. Press again to stop."
            opt.target = self
            opt.action = #selector(toggleMouse(_:))
            opt.isEnabled = false
            root.addSubview(opt)
        }
        hint.frame = NSRect(x:18,y:14,width:630,height:21)
        hint.autoresizingMask = [.width]
        hint.font = .systemFont(ofSize:13,weight:.medium)
        root.addSubview(hint)
        stopMouse()
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
        camera.onNose = { [weak self] image,input,time in
            guard let self, self.active, self.mode == .nose, time >= self.modeSince else { return }
            self.view.frameImage = image
            self.view.hands = []
            self.view.nose = input
            self.view.needsDisplay = true
            let current = ProcessInfo.processInfo.systemUptime-time < 0.25 ? input : nil
            let movement = self.noseTracker.step(current,time:time)
            self.view.blinking = self.noseTracker.closing
            self.status.stringValue = (self.controlling ? "Nose control" : "Nose preview") + "    ·    " + self.noseTracker.feedback
            if self.controlling {
                self.hint.stringValue = "Move your nose to steer    •    " + self.stopHint
                if let current {
                    postMouse(movement,width:current.width * 1.6)
                }
            }
        }
        camera.update = { [weak self] frame,rawHands,message,captured in
            guard let self, self.active else { return }
            guard let frame else { self.inactive(message); return }
            guard self.mode != .nose else { return }
            let size = CGSize(width:frame.width,height:frame.height)
            let fresh = ProcessInfo.processInfo.systemUptime-captured < 0.20
            let hands = self.tracker.update(fresh ? rawHands : [],size:size,time:captured,
                locked:self.gestures.lockedSides(swap:self.view.swap))
            self.handButton.isEnabled = true
            self.noseButton.isEnabled = true
            if self.controlling, self.mode == .hand, captured >= self.modeSince {
                self.track(hands,size,captured)
            }
            self.view.frameImage = frame
            self.view.hands = hands
            self.view.needsDisplay = true
            let uncertain = hands.contains { $0.side == .unknown }
            let note = !fresh ? "Waiting for live video" : uncertain ? "Checking hand identity…" : message
            self.status.stringValue = (self.mode == .hand ? (self.controlling ? "Hand control    ·    " : "Hand preview    ·    ") : "") + note
        }
        toggle()
    }
    @objc func reverseLabels(_ sender:NSButton) {
        resetHands()
        view.swap = sender.state == .on
        view.needsDisplay = true
    }
    func inactive(_ message:String) {
        active = false
        tracker = HandTracker()
        tilt.reset()
        stopMouse()
        handButton.isEnabled = false
        noseButton.isEnabled = false
        camera.stop()
        view.frameImage = nil
        view.hands = []
        view.message = message
        view.needsDisplay = true
        status.stringValue = "Camera off"
        button.title = "Start camera"
        button.isEnabled = true
    }
    @objc func toggle() {
        if active { inactive("Camera paused"); return }
        active = true
        button.title = "Stop camera"
        status.stringValue = "Starting camera…"
        view.message = "Starting camera…"
        view.needsDisplay = true
        switch AVCaptureDevice.authorizationStatus(for:.video) {
        case .authorized: camera.start()
        case .notDetermined:
            button.isEnabled = false
            AVCaptureDevice.requestAccess(for:.video) { granted in
                DispatchQueue.main.async {
                    self.button.isEnabled = true
                    if granted { self.camera.start() } else { self.denied() }
                }
            }
        default: denied()
        }
    }
    func denied() { inactive("Enable Hand Lens in System Settings → Privacy & Security → Camera.") }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication) -> Bool { true }
}

if CommandLine.arguments.contains("--self-test") {
    let rect = CGRect(x:10,y:15,width:800,height:450)
    precondition(mirrored(CGPoint(x:0.25,y:0.5),in:rect) == CGPoint(x:610,y:240))
    precondition(Set(chains.flatMap { $0 }).count == 21)
    for side: VNChirality in [.left,.right,.unknown] {
        let hand = Hand(side:side,points:[:])
        precondition(hand.label(false) == (side == .left ? "LEFT" : side == .right ? "RIGHT" : "UNCERTAIN"))
        precondition(hand.label(true) == (side == .left ? "RIGHT" : side == .right ? "LEFT" : "UNCERTAIN"))
    }
    print("Mirror geometry, joint map and label tests passed")
    var g = Gestures()
    var t = 0.0
    func pose(_ side:VNChirality, _ gap:CGFloat, _ x:CGFloat = 0.5) -> Hand {
        Hand(side:side,points:[.thumbTip:CGPoint(x:x,y:0.6),.indexTip:CGPoint(x:x+gap,y:0.6),
             .wrist:CGPoint(x:x,y:0.2),.middleMCP:CGPoint(x:x,y:0.4)])
    }
    func step(_ hands:[Hand], _ swap:Bool = false) -> (delta:CGPoint,click:Bool) {
        t += 0.04
        return g.process(hands,swap:swap,size:CGSize(width:1000,height:500),time:t)
    }
    let open = [pose(.left,0.07),pose(.right,0.07)]
    let closed = [pose(.left,0.01),pose(.right,0.01)]
    for _ in 0..<3 { precondition(!step(closed).click) }
    _ = step(open); _ = step(open)
    precondition(!step(closed).click)
    let first = step(closed)
    precondition(first.click && first.delta == .zero)
    let move = step([closed[0],pose(.right,0.01,0.45)])
    precondition(!move.click && move.delta.x > 0)
    for _ in 0..<20 { precondition(!step(closed).click) }
    _ = step(open); _ = step(open); _ = step(closed)
    precondition(step(closed).click)
    _ = step([])
    for _ in 0..<4 { let a = step(closed); precondition(!a.click && a.delta == .zero) }
    _ = step([]); _ = step([open[1]],true); _ = step([open[1]],true)
    _ = step([closed[1]],true); precondition(step([closed[1]],true).click)
    print("Pinch, hold, release, movement, tracking loss and swap tests passed")
    var tilt = Tilt()
    for i in 0...24 { tilt.step(35,at:Double(i)/10) }
    precondition(!tilt.ringing)
    tilt.step(nil,at:2.5)
    precondition(tilt.since == nil)
    for i in 30...59 { tilt.step(31,at:Double(i)/10) }
    precondition(!tilt.ringing)
    tilt.step(31,at:6)
    precondition(tilt.ringing)
    tilt.step(nil,at:6.1)
    precondition(tilt.ringing)
    for i in 62...69 { tilt.step(5,at:Double(i)/10) }
    precondition(!tilt.ringing)
    tilt.step(40,at:7)
    tilt.step(40,at:11)
    precondition(!tilt.ringing)
    precondition(NSSound(named:"Glass") != nil)
    print("Tilt delay, missing face, recovery, frame gap and sound loading passed")
    testNose()
    testTracking()
    testDrag()
    testTwoPinches()
    testDragRelease()
    exit(0)
}

let application = NSApplication.shared
let delegate = App()
application.setActivationPolicy(.regular)
application.delegate = delegate
application.run()
