import AppKit
import Vision

struct Head {
    let box: CGRect
    let roll: Double?
    let pitch: Double?
    init?(_ face: VNFaceObservation) {
        guard face.roll != nil || face.pitch != nil else { return nil }
        box = face.boundingBox
        roll = face.roll.map { $0.doubleValue * 180 / .pi }
        pitch = face.pitch.map { $0.doubleValue * 180 / .pi }
    }
    var angle: Double { max(abs(roll ?? 0), abs(pitch ?? 0)) }
    var description: String {
        let side = roll.map { "Side \(Int(abs($0).rounded()))°" }
        let nod = pitch.map { "Nod \(Int(abs($0).rounded()))°" }
        return [side,nod].compactMap { $0 }.joined(separator:"   ")
    }
}

struct Tilt {
    var since: Double?
    var upright: Double?
    var ringing = false
    var last = -Double.infinity
    mutating func step(_ degrees: Double?, at now: Double) {
        if now-last > 0.6 { since = nil; upright = nil }
        last = now
        guard let degrees else { since = nil; upright = nil; return }
        if ringing {
            if degrees < 18 {
                if upright == nil { upright = now }
                if now - (upright ?? now) >= 0.5 { self = Tilt() }
            } else { upright = nil }
        } else {
            if degrees >= 30 && since == nil { since = now }
            if degrees < 25 { since = nil }
            if let since, now-since >= 3 { ringing = true }
        }
    }
}

final class TiltPanel {
    let enabled = NSButton(checkboxWithTitle:"Head tracking",target:nil,action:nil)
    let test = NSButton(title:"Test sound",target:nil,action:nil)
    let label = NSTextField(labelWithString:"Waiting for face")
    let chime = NSSound(named:"Glass")
    var timer: Timer?
    var state = Tilt()
    weak var display: Display?
    var changed: ((Bool)->Void)?
    static func preference(_ prefs:UserDefaults) -> Bool { prefs.bool(forKey:"postureEnabled") }
    @objc func toggle() {
        let flag = enabled.state == .on
        UserDefaults.standard.set(flag,forKey:"postureEnabled")
        changed?(flag)
        reset()
    }
    func install(_ root:NSView, display:Display) {
        self.display = display
        enabled.state = Self.preference(.standard) ? .on : .off
        enabled.target = self
        enabled.action = #selector(toggle)
        enabled.frame = NSRect(x:18,y:100,width:133,height:26)
        enabled.toolTip = "Controls posture alerts. Nose control uses separate landmarks. Starts at 30° of sideways or forward/backward tilt for 3 seconds. Uncheck to silence."
        label.frame = NSRect(x:157,y:101,width:643,height:22)
        label.font = .monospacedDigitSystemFont(ofSize:13,weight:.medium)
        label.autoresizingMask = [.width]
        test.frame = NSRect(x:812,y:95,width:136,height:36)
        test.autoresizingMask = [.minXMargin]
        test.target = self
        test.action = #selector(play)
        for element in [enabled,test,label] { root.addSubview(element) }
        reset()
    }
    @objc func play() {
        chime?.stop()
        if chime?.play() != true { NSSound.beep() }
    }
    static func cancel(_ timer: inout Timer?, state: inout Tilt) {
        timer?.invalidate()
        timer = nil
        state = Tilt()
    }
    func silence() {
        Self.cancel(&timer,state:&state)
        chime?.stop()
    }
    @objc func reset() {
        silence()
        display?.faceBox = nil
        if display?.frameImage != nil { display?.needsDisplay = true }
        label.textColor = .secondaryLabelColor
        label.stringValue = enabled.state == .on ? "Waiting for face" : "Posture alerts off • Nose control still uses face landmarks"
    }
    func update(_ head:Head?) {
        guard enabled.state == .on else { return }
        let now = ProcessInfo.processInfo.systemUptime
        state.step(head?.angle,at:now)
        display?.faceBox = head?.box
        let details = head?.description ?? "Face angle unavailable"
        if state.ringing {
            if timer == nil {
                play()
                let repeatSound = Timer(timeInterval:1.25,repeats:true) { [weak self] _ in self?.play() }
                RunLoop.main.add(repeatSound,forMode:.common)
                timer = repeatSound
            }
            label.stringValue = "TILT ALERT   •   Sit upright or disable Head tracking   •   " + details
            label.textColor = .systemRed
        } else if let since = state.since {
            label.stringValue = details + String(format:"     •     Alert in %.1f s",max(0,3-(now-since)))
            label.textColor = .systemOrange
        } else {
            if timer != nil { silence() }
            label.stringValue = details + "     •     30° for 3 seconds"
            label.textColor = head == nil ? .secondaryLabelColor : .systemTeal
        }
        display?.faceColor = label.textColor ?? .white
        if display?.frameImage != nil { display?.needsDisplay = true }
    }
}
