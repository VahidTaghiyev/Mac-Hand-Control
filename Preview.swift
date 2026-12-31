import AppKit
import CoreImage

enum PowerMode:Int, CaseIterable {
    case balanced, saver, high
    var label:String {
        switch self {
        case .balanced: return "Balanced"
        case .saver: return "Battery Saver"
        case .high: return "High Performance"
        }
    }
    var fps:Double {
        switch self {
        case .balanced: return 30
        case .saver: return 10
        case .high: return 60
        }
    }
}

struct PreviewPlan: Equatable {
    var enabled = false
    var mode = PowerMode.balanced
    var generation = 0
    static func visible(_ requested:Bool, running:Bool, minimized:Bool, exposed:Bool) -> Bool {
        requested && running && !minimized && exposed
    }
}

// At most one preview may be converting or waiting for the main queue.
// Never hold the lock while converting, calling Vision or updating AppKit.
final class Preview {
    private let lock = NSLock()
    private var plan = PreviewPlan()
    private var next = -Double.infinity
    private var busy = false
    private let queue:DispatchQueue
    private let converter: ((CVPixelBuffer)->CGImage?)?
    init(queue:DispatchQueue = DispatchQueue(label:"HandLens.preview",qos:.utility),
         converter:((CVPixelBuffer)->CGImage?)? = nil) {
        self.queue = queue
        self.converter = converter
    }
    private func convert(_ pixel:CVPixelBuffer) -> CGImage? {
        if let converter { return converter(pixel) }
        let source = CIImage(cvPixelBuffer:pixel)
        return context.createCGImage(source,from:source.extent)
    }
    private lazy var context = CIContext(options:[.cacheIntermediates:false])
    var display: ((CGImage,Double)->Void)?
    func configure(_ enabled:Bool, mode:PowerMode) {
        lock.lock()
        defer { lock.unlock() }
        plan = PreviewPlan(enabled:enabled,mode:mode,generation:plan.generation+1)
        next = -.infinity
    }
    func reserve(_ time:Double) -> PreviewPlan? {
        lock.lock()
        defer { lock.unlock() }
        guard plan.enabled else { Metrics.shared.record("previewHidden"); return nil }
        guard !busy else { Metrics.shared.record("previewBusy"); return nil }
        guard time+0.0005 >= next else { Metrics.shared.record("previewRateSkip"); return nil }
        let period = 1/plan.mode.fps
        next = time-next > period*0.5 ? time+period : next+period
        busy = true
        return plan
    }
    func valid(_ ticket:PreviewPlan) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return ticket == plan && plan.enabled
    }
    func finish() {
        lock.lock()
        busy = false
        lock.unlock()
    }
    func submit(_ pixel:CVPixelBuffer, time:Double) {
        guard let ticket = reserve(time) else { return }
        queue.async { [self] in
            guard valid(ticket), ProcessInfo.processInfo.systemUptime-time < 0.2 else {
                Metrics.shared.record("previewStale")
                finish()
                return
            }
            Metrics.shared.record("conversion")
            guard let image = convert(pixel) else {
                Metrics.shared.record("conversionFailed")
                finish()
                return
            }
            DispatchQueue.main.async { [self] in
                defer { finish() }
                guard valid(ticket), ProcessInfo.processInfo.systemUptime-time < 0.2 else {
                    Metrics.shared.record("previewStale")
                    return
                }
                display?(image,time)
            }
        }
    }
}

func testPreview() {
    // Exercise actual submission with a generated buffer and a counting converter.
    // A nil result also verifies that conversion failure frees the slot.
    let worker = DispatchQueue(label:"test.preview")
    var conversions = 0
    let injected = Preview(queue:worker) { _ in conversions += 1; return nil }
    var buffer:CVPixelBuffer?
    precondition(CVPixelBufferCreate(nil,64,48,kCVPixelFormatType_32BGRA,nil,&buffer) == kCVReturnSuccess)
    for mode in PowerMode.allCases {
        injected.configure(true,mode:mode)
        let before = conversions
        injected.submit(buffer!,time:ProcessInfo.processInfo.systemUptime)
        worker.sync {}
        precondition(conversions == before+1)
        worker.suspend()
        injected.configure(true,mode:mode)
        injected.submit(buffer!,time:ProcessInfo.processInfo.systemUptime)
        injected.configure(false,mode:mode)
        worker.resume()
        worker.sync {}
        for _ in 0..<50 { injected.submit(buffer!,time:ProcessInfo.processInfo.systemUptime) }
        worker.sync {}
        precondition(conversions == before+1)
    }
    print("Injected converter calls: 3 visible, 0 hidden, 0 invalidated")
    let preview = Preview()
    for mode in PowerMode.allCases {
        for fps in [30,60] {
            var totals = [Int]()
            for visible in [true,false] {
                preview.configure(visible,mode:mode)
                var count = 0
                for i in 0..<(fps*60) {
                    let time = Double(i)/Double(fps)
                    if let ticket = preview.reserve(time) {
                        precondition(preview.valid(ticket))
                        count += 1
                        preview.finish()
                    }
                }
                precondition(count == (visible ? min(fps,Int(mode.fps))*60 : 0))
                totals.append(count)
            }
            print(mode.label,fps,"FPS simulated minute visible/hidden preview slots",totals)
        }
    }
    for mask in 0..<16 {
        let allowed = PreviewPlan.visible(mask&1 != 0,running:mask&2 != 0,minimized:mask&4 != 0,exposed:mask&8 != 0)
        precondition(allowed == (mask == 11))
    }
    preview.configure(true,mode:.balanced)
    let old = preview.reserve(0)!
    precondition(preview.reserve(1) == nil)
    preview.configure(false,mode:.balanced)
    preview.configure(true,mode:.high)
    precondition(!preview.valid(old))
    preview.finish()
    precondition(preview.reserve(0.01) != nil)
    preview.finish()
    var events = [CGEventType]()
    let driver = HandMouse(cursor:{CGPoint(x:50,y:50)},screens:{[CGRect(x:0,y:0,width:500,height:400)]},
                           send:{events.append($0.type)})
    driver.update(hold:true,delta:.zero,width:1280,time:0)
    for mode in PowerMode.allCases {
        preview.configure(false,mode:mode)
        driver.update(hold:true,delta:CGPoint(x:12,y:0),width:1280,time:0.1)
        precondition(driver.dragging)
    }
    driver.release()
    driver.release()
    precondition(events == [.leftMouseDown,.leftMouseDragged,.leftMouseDragged,.leftMouseDragged,.leftMouseUp])
    print("Preview visibility, stale tickets, bounded queue, mode changes and drag release passed")
}
