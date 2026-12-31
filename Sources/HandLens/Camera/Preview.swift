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
