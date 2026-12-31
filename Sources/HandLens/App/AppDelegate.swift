import AppKit
import ApplicationServices
import Vision
import AVFoundation
import CoreImage

final class App: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let previewToggle = NSButton(checkboxWithTitle:"Show preview",target:nil,action:nil)
    let performance = NSPopUpButton()
    var ready = false
    private var previewActive = false
    private var previewSince = 0.0
    private func updatePreview() {
        let mode = PowerMode(rawValue:performance.indexOfSelectedItem) ?? .balanced
        let requested = previewToggle.state == .on
        previewActive = PreviewPlan.visible(requested,running:active,minimized:window.isMiniaturized,
                                            exposed:window.occlusionState.contains(.visible))
        previewSince = ProcessInfo.processInfo.systemUptime
        camera.preview.configure(previewActive,mode:mode)
        view.frameImage = nil
        view.hands = []
        view.nose = nil
        view.faceBox = nil
        if active { view.message = requested ? "Waiting for live preview…" : "Preview hidden • Camera on" }
        view.needsDisplay = true
    }
    func windowDidChangeOcclusionState(_ notification:Notification) { updatePreview() }
    func windowDidMiniaturize(_ notification:Notification) { updatePreview() }
    func windowDidDeminiaturize(_ notification:Notification) { updatePreview() }
    @objc func changePerformance() {
        UserDefaults.standard.set(previewToggle.state == .on,forKey:"showPreview")
        UserDefaults.standard.set(performance.indexOfSelectedItem,forKey:"powerMode")
        updatePreview()
    }
    func installPerformance(_ root:NSView) {
        let prefs = UserDefaults.standard
        prefs.register(defaults:["showPreview":true])
        previewToggle.state = prefs.bool(forKey:"showPreview") ? .on : .off
        previewToggle.frame = NSRect(x:18,y:139,width:155,height:26)
        previewToggle.toolTip = "Only hides the image. Stop camera ends tracking."
        let label = NSTextField(labelWithString:"Performance")
        label.frame = NSRect(x:187,y:141,width:105,height:21)
        performance.frame = NSRect(x:288,y:137,width:182,height:30)
        performance.addItems(withTitles:PowerMode.allCases.map { $0.label })
        performance.selectItem(at:(PowerMode(rawValue:prefs.integer(forKey:"powerMode")) ?? .balanced).rawValue)
        performance.setAccessibilityLabel("Performance")
        performance.toolTip = "Preview caps: 10, 30 or 60 FPS. Tracking runs independently."
        root.addSubview(label)
        for control:NSControl in [previewToggle,performance] {
            control.target = self
            control.action = #selector(changePerformance)
            root.addSubview(control)
        }
        camera.preview.display = { [weak self] image,time in
            guard let self, self.previewActive, time >= self.previewSince else { return }
            self.view.frameImage = image
            self.view.needsDisplay = true
        }
    }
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
            button.title = selected && access.pending ? "Cancel request" : (option == .hand ? "Hand control" : "Nose control")
            button.state = selected && controlling ? .on : .off
            button.bezelColor = selected ? (controlling ? .systemTeal : .systemOrange) : nil
        }
        swap.isEnabled = mode != .nose
        tuning.isHidden = mode != .hand
        let bottom:CGFloat = mode == .hand ? 214 : 172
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
        tuning.frame = NSRect(x:0,y:172,width:960,height:42)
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
    private var access = MouseAccess.idle
    private var controlling:Bool { access == .controlling }
    private var globalKey: Any?
    private var localKey: Any?
    private var permissionTimer: Timer?
    private var requested = false
    private var stopHint = "Esc in Hand Lens stops"
    private let settingsButton = NSButton()
    private let revealButton = NSButton()
    private var privacyPane:String {
        if #available(macOS 27, *) { return "Device Control and Data Access" }
        return "Accessibility"
    }
    private func installAccessHelp(_ root:NSView) {
        settingsButton.title = "Mouse access…"
        settingsButton.action = #selector(openPrivacy)
        settingsButton.frame = NSRect(x:474,y:136,width:137,height:32)
        settingsButton.toolTip = "Open Privacy & Security → " + privacyPane
        revealButton.title = "Show this app"
        revealButton.action = #selector(revealBuild)
        revealButton.frame = NSRect(x:611,y:136,width:128,height:32)
        revealButton.toolTip = "If already enabled, remove the old Hand Lens entry and add this copy. " + Bundle.main.bundlePath
        for control in [settingsButton,revealButton] {
            control.target = self
            control.bezelStyle = .rounded
            root.addSubview(control)
        }
    }
    @objc private func openPrivacy() {
        guard let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else { return }
        NSWorkspace.shared.open(url)
    }
    @objc private func revealBuild() {
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }
    private func displayAccess(_ granted:Bool) {
        for button in [settingsButton,revealButton] { button.isHidden = granted || !active }
        switch access {
        case .idle:
            hint.stringValue = !active ? "Start the camera to use mouse control" :
                granted ? "Mouse access ready • Select Hand control or Nose control" : "Mouse access required • Select a mode to request access"
        case .blocked:
            hint.stringValue = "Allow this app in " + privacyPane + ". Already on? Remove the old entry and add this copy."
        case .returnToApp:
            hint.stringValue = "Mouse access granted. Return to Hand Lens to start."
        case .controlling: break
        }
    }
    func stopMouse() {
        access = .idle
        resetHands()
        permissionTimer?.invalidate()
        permissionTimer = nil
        if let key = globalKey { NSEvent.removeMonitor(key); globalKey = nil }
        if let key = localKey { NSEvent.removeMonitor(key); localKey = nil }
        mode = nil
        camera.useNose(false)
        updatePreview()
        tilt.reset()
        view.nose = nil
        noseTracker = NoseControl()
        showMode()
        displayAccess(CGPreflightPostEventAccess())
    }
    @objc func toggleMouse(_ sender:NSButton) {
        let choice: Mode = sender === noseButton ? .nose : .hand
        let wasSelected = choice == mode
        stopMouse()
        guard !wasSelected, active, ready else { return }
        mode = choice
        modeSince = ProcessInfo.processInfo.systemUptime
        camera.useNose(choice == .nose)
        updatePreview()
        access = .blocked
        showMode()
        let timer = Timer(timeInterval:0.6,repeats:true) { [weak self] _ in self?.refreshAccess() }
        permissionTimer = timer
        RunLoop.main.add(timer,forMode:.common)
        if !CGPreflightPostEventAccess() && !requested {
            requested = true
            _ = CGRequestPostEventAccess()
        }
        refreshAccess()
    }
    func applicationDidBecomeActive(_ notification:Notification) { refreshAccess() }
    func windowDidBecomeKey(_ notification:Notification) { refreshAccess() }
    func refreshAccess() {
        guard active else { return }
        let granted = CGPreflightPostEventAccess()
        let next = access.checked(granted:granted,foreground:NSApp.isActive && window.isKeyWindow,ready:ready)
        if next == .idle && access != .idle { stopMouse(); return }
        let starting = next == .controlling && !controlling
        access = next
        displayAccess(granted)
        if starting { startMouse() }
    }
    private func startMouse() {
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
        window = NSWindow(contentRect:NSRect(x:0,y:0,width:960,height:712),
                          styleMask:[.titled,.closable,.resizable,.miniaturizable],backing:.buffered,defer:false)
        window.title = "Hand Lens " + (Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "")
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named:.darkAqua)
        window.contentMinSize = NSSize(width:745,height:400)
        let root = window.contentView!
        view.frame = NSRect(x:0,y:172,width:960,height:540)
        view.autoresizingMask = [.width,.height]
        root.addSubview(view)
        tilt.install(root,display:view)
        tilt.changed = { [weak self] flag in self?.camera.settings.configure(head:flag) }
        camera.settings.configure(head:tilt.enabled.state == .on)
        installTuning(root)
        installPerformance(root)
        installAccessHelp(root)
        window.delegate = self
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
        camera.onNose = { [weak self] input,time in
            guard let self, self.active, self.mode == .nose, time >= self.modeSince else { return }
            if self.previewActive { self.view.nose = input }
            let current = ProcessInfo.processInfo.systemUptime-time < 0.25 ? input : nil
            if ProcessInfo.processInfo.systemUptime-time >= 0.25 { Metrics.shared.record("staleNose") }
            let movement = self.noseTracker.step(current,time:time)
            self.view.blinking = self.noseTracker.closing
            self.status.stringValue = self.access.prefix + (self.controlling ? "Nose control" : "Nose preview") + "    ·    " + self.noseTracker.feedback
            if self.controlling {
                self.hint.stringValue = "Move your nose to steer    •    " + self.stopHint
                if let current {
                    postMouse(movement,width:current.width * 1.6)
                }
            }
        }
        camera.update = { [weak self] size,rawHands,message,captured in
            guard let self, self.active else { return }
            guard let size else { self.inactive(message); return }
            guard self.mode != .nose else { return }
            self.ready = true
            let fresh = ProcessInfo.processInfo.systemUptime-captured < 0.20
            if !fresh { Metrics.shared.record("staleHand") }
            let hands = self.tracker.update(fresh ? rawHands : [],size:size,time:captured,
                locked:self.gestures.lockedSides(swap:self.view.swap))
            self.handButton.isEnabled = true
            self.noseButton.isEnabled = true
            if self.controlling, self.mode == .hand, captured >= self.modeSince {
                self.track(hands,size,captured)
            }
            if self.previewActive { self.view.hands = hands }
            let uncertain = hands.contains { $0.side == .unknown }
            let note = !fresh ? "Waiting for live video" : uncertain ? "Checking hand identity…" : message
            self.status.stringValue = self.access.prefix + (self.mode == .hand ? (self.controlling ? "Hand control    ·    " : "Hand preview    ·    ") : "") + note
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
        ready = false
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
        camera.settings.configure(nose:false)
        active = true
        refreshAccess()
        updatePreview()
        button.title = "Stop camera"
        status.stringValue = "Starting camera…"
        if previewToggle.state == .on { view.message = "Starting camera…" }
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
