import AVFoundation

// Only aggregate counts and bounded timing samples leave the processing queues.
final class Metrics {
    static let shared = Metrics()
    let enabled = CommandLine.arguments.contains("--diagnostics")
    private let lock = NSLock()
    private var counts = [String:Int]()
    private var samples = [String:[Double]]()
    private var start = ProcessInfo.processInfo.systemUptime
    private var framePTS: Double? // main queue only
    func record(_ name:String, seconds:Double? = nil) {
        guard enabled else { return }
        lock.lock()
        defer { lock.unlock() }
        counts[name,default:0] += 1
        if let seconds, seconds.isFinite, seconds >= 0, samples[name,default:[]].count < 8192 {
            samples[name,default:[]].append(seconds*1000)
        }
        let now = ProcessInfo.processInfo.systemUptime
        let interval = now-start
        guard interval >= 10 else { return }
        var fields = ["capture","processed","preview"].map {
            String(format:"%@FPS=%.2f",$0,Double(counts[$0] ?? 0)/interval)
        }
        for key in counts.keys.sorted() {
            fields.append("\(key)=\(counts[key]!)")
            if let values = samples[key]?.sorted(), !values.isEmpty {
                fields.append(String(format:"%@_ms(p50,p95)=%.2f,%.2f",key,values[values.count/2],values[(values.count-1)*95/100]))
            }
        }
        counts.removeAll(keepingCapacity:true)
        samples.removeAll(keepingCapacity:true)
        start = now
        fputs(fields.joined(separator:" ")+"\n",stderr)
    }
    func timed(_ name:String, _ work:() throws -> Void) rethrows {
        guard enabled else { return try work() }
        let begin = ProcessInfo.processInfo.systemUptime
        defer { record(name,seconds:ProcessInfo.processInfo.systemUptime-begin) }
        try work()
    }
    func onMain(_ pts:Double?, _ work:@escaping ()->Void) {
        let queued = ProcessInfo.processInfo.systemUptime
        DispatchQueue.main.async {
            self.record("mainQueue",seconds:ProcessInfo.processInfo.systemUptime-queued)
            self.framePTS = pts
            defer { self.framePTS = nil }
            work()
        }
    }
    static var host:Double { CMClockGetTime(CMClockGetHostTimeClock()).seconds }
    func posted() {
        if enabled, let pts = framePTS { record("captureToPost",seconds:Self.host-pts) }
    }
}
func postInput(_ event:CGEvent) {
    event.post(tap:.cghidEventTap)
    Metrics.shared.posted()
}

// The capture, face and main queues share only this small, locked snapshot.
struct DetectionPlan: Equatable {
    var epoch = 0
    var head = false
    var nose = false
    func postureDue(_ now:Double, after last:Double) -> Bool {
        head && now-last >= 0.12
    }
}
final class DetectionSettings {
    private let lock = NSLock()
    private var plan = DetectionPlan()
    func snapshot() -> DetectionPlan {
        lock.lock()
        defer { lock.unlock() }
        return plan
    }
    func configure(head:Bool? = nil, nose:Bool? = nil) {
        lock.lock()
        defer { lock.unlock() }
        plan.epoch += 1
        if let head { plan.head = head }
        if let nose { plan.nose = nose }
    }
}

func testPlan() {
    let settings = DetectionSettings()
    let key = "HandLensTests."+UUID().uuidString
    let prefs = UserDefaults(suiteName:key)!
    defer { prefs.removePersistentDomain(forName:key) }
    precondition(!TiltPanel.preference(prefs))
    var counts = [Int]()
    for flag in [false,true,false] {
        prefs.set(flag,forKey:"postureEnabled")
        settings.configure(head:TiltPanel.preference(prefs))
        let p = settings.snapshot()
        var last = -1.0, jobs = 0, hands = 0
        for i in 0..<1800 {
            let now = Double(i)/30
            if p.postureDue(now,after:last) { jobs += 1; last = now }
            if !p.nose { hands += 1 }
        }
        precondition(jobs == (flag ? 450 : 0) && hands == 1800)
        counts.append(jobs)
        settings.configure(nose:true)
        precondition(settings.snapshot().nose && settings.snapshot().head == flag)
        settings.configure(nose:false)
        precondition(settings.snapshot() != p && !settings.snapshot().nose)
    }
    var state = Tilt()
    state.ringing = true
    let timer = Timer(timeInterval:10,repeats:true) { _ in }
    var pending:Timer? = timer
    TiltPanel.cancel(&pending,state:&state)
    precondition(!state.ringing && !timer.isValid && pending == nil)
    print("Simulated 60s at 30 FPS, posture off/on/off",counts,"hand frames per run 1800. Preferences, epochs, mode and alert reset passed")
}
