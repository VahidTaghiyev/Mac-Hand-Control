import AppKit
import Vision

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
