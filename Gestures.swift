import AppKit
import Vision

struct Pinch {
    let id:Int
    let center:CGPoint
    let palm:Palm
    let ratio:CGFloat
    let confidence:Float
    init?(_ hand: Hand, _ size: CGSize) {
        let p = hand.pixels(size)
        guard let a = p[.thumbTip], let b = p[.indexTip],
              var palm = Palm(p,height:size.height) else { return nil }
        if hand.palmSize > 0 { palm.scale = hand.palmSize }
        let confidence = min(hand.confidence[.thumbTip] ?? 1, hand.confidence[.indexTip] ?? 1)
        guard confidence >= 0.28 else { return nil }
        id = hand.trackID
        self.palm = palm
        ratio = distance(a,b)/palm.scale
        center = CGPoint(x:(a.x+b.x)/2,y:(a.y+b.y)/2)
        self.confidence = confidence
    }
}

struct Gate {
    var held = false
    var armed = false
    var moving = false
    var visible = false
    private(set) var id:Int?
    var separating:Bool { opening != nil }
    func recentContact(_ time:Double) -> Bool { held && !separating && time-last <= 0.145 }
    private var last = -Double.infinity
    private var opening:Double?
    private var closing:Double?
    private var samples = 0
    private var clearContact = false
    private var quality: Float = 0

    mutating func step(_ pinch:Pinch?, time:Double, threshold:CGFloat,
                       grace:Double = 0.15, dragSteering:Bool = false) -> Bool {
        if time-last > grace || (pinch != nil && id != pinch?.id) { self = Gate() }
        visible = pinch != nil
        moving = false
        guard let pinch else {
            opening = nil; closing = nil
            return false
        }
        id = pinch.id
        last = time
        let release = max(dragSteering && held ? 0.43 : 0.38,threshold + 0.155)
        if pinch.ratio >= release {
            closing = nil
            if opening == nil { opening = time }
            if time - (opening ?? time) >= 0.026 { armed = true; held = false }
            return false
        }
        opening = nil
        if held {
            // Pause as the fingers begin to separate, before the hand re-arms.
            moving = dragSteering || pinch.ratio <= threshold+0.095
            return false
        }
        // Only steering may start already pinched during a left-button hold.
        // A previously unseen left hand must still open before it can click.
        guard (armed || dragSteering), pinch.ratio <= threshold else { closing = nil; return false }
        if closing == nil { closing = time; samples = 0; clearContact = false; quality = 0 }
        samples += 1
        quality += pinch.confidence
        clearContact = clearContact || pinch.confidence >= 0.43 ||
            (samples >= 3 && quality/Float(samples) >= 0.35)
        let duration = time - (closing ?? time)
        guard samples >= 2, duration >= 0.029, clearContact else { return false }
        if !armed && (samples < 3 || duration < 0.055) { return false }
        armed = false
        held = true
        moving = true
        closing = nil
        return true
    }
}

// The filter operates in camera pixels. Palm translation helps reject individual
// fingertip jumps. Slow motion gets fine gain, while a sweep crosses the display.
struct PointerFilter {
    private var last: PointerSample?
    private var target = CGPoint.zero
    private var filtered = CGPoint.zero
    private var sent = CGPoint.zero
    private var lastTime = 0.0
    private var speed:CGFloat = 0
    private var keyframe: PointerSample?
    private var base = CGPoint.zero
    // For a briefly occluded thumb, translate the last pinch by the median
    // movement of the same wrist and knuckles, never by another hand.
    func predict(_ hand:Hand, size:CGSize) -> PointerSample? {
        guard let last, last.id == hand.trackID,
              let palm = Palm(hand.pixels(size),height:size.height),
              let d = palm.change(from:last.palm),
              hypot(d.x,d.y) < last.palm.scale*0.65 else { return nil }
        return PointerSample(id:last.id, center:CGPoint(x:last.center.x+d.x,y:last.center.y+d.y),palm:palm)
    }
    mutating func advance(_ p:PointerSample, time:Double, pointing:Bool, dragging:Bool = false) -> CGPoint {
        defer { last = p; lastTime = time }
        guard let prev = last, prev.id == p.id, time-lastTime < (dragging ? 0.215 : 0.115),
              let ref = keyframe, let palmDelta = p.palm.change(from:ref.palm),
              let frameDelta = p.palm.change(from:prev.palm) else {
            self = PointerFilter()
            keyframe = p
            return .zero
        }
        let dt = max(0.012,time-lastTime)
        let scale = p.palm.scale
        let step = CGPoint(x:p.center.x-prev.center.x,y:p.center.y-prev.center.y)
        if distance(step,frameDelta) > scale*0.36 || distance(step,.zero) > scale*min(1.2,0.36+dt*11) {
            self = PointerFilter()
            keyframe = p
            return .zero
        }
        let mix:CGFloat = pointing ? 1 : 0.58
        target = CGPoint(x:base.x + mix*(p.center.x-ref.center.x) + (1-mix)*palmDelta.x,
                         y:base.y + mix*(p.center.y-ref.center.y) + (1-mix)*palmDelta.y)
        if distance(palmDelta,.zero) > scale {
            keyframe = p
            base = target
        }
        let noise = min(2.4,max(1,scale*0.014))
        let excess = max(0,distance(target,filtered)-noise)
        let v = min(1,excess / (max(60,scale)*dt*4))
        let response = 1-exp(-dt*(14+65*v))
        filtered.x += (target.x-filtered.x)*response
        filtered.y += (target.y-filtered.y)*response
        let d = distance(filtered,sent)
        guard d > noise else { speed *= 0.65; return .zero }
        let portion = (d-noise)/d
        let dx = (filtered.x-sent.x)*portion, dy = (filtered.y-sent.y)*portion
        sent.x += dx; sent.y += dy
        speed = speed*0.5 + min(1,hypot(dx,dy)/(dt*max(75,scale)*2.8))*0.5
        let gain = 0.50 + 0.70*speed
        return CGPoint(x:dx*gain,y:dy*gain)
    }
}

struct Gestures {
    var left = Gate(), right = Gate()
    var filter = PointerFilter()
    var last = -Double.infinity
    var point = PointGate()
    private var previous:Steering?
    var steeringActive:Bool { previous == .index ? point.moving : right.moving }
    // While both hands look alike, keep roles on the same physical tracks.
    // These assignments are scoped to the current left-hand press.
    func lockedSides(swap:Bool) -> [Int:VNChirality] {
        guard previous == .pinch, left.held else { return [:] }
        var sides = [Int:VNChirality]()
        if let id = left.id, id > 0 { sides[id] = swap ? .right : .left }
        if let id = right.id, id > 0, right.held { sides[id] = swap ? .left : .right }
        return sides
    }
    mutating func process(_ hands:[Hand], swap:Bool, size:CGSize, time:Double,
                          threshold:CGFloat = 0.225, speed:CGFloat = 1,
                          method:Steering = .pinch) -> (delta:CGPoint,click:Bool) {
        if time-last > 0.22 || time <= last || previous != method { self = Gestures() }
        previous = method
        last = time
        func unique(_ name:String) -> Hand? {
            let matches = hands.filter { $0.label(swap) == name }
            return matches.count == 1 ? matches[0] : nil
        }
        let l = unique("LEFT")
        let leftInput = l.flatMap { Pinch($0,size) }
        let down = left.step(leftInput,time:time,threshold:0.24,
                             grace:method == .pinch && left.held ? 0.24 : 0.15)
        let dragging = method == .pinch && left.held
        let r = unique("RIGHT")
        var sample:PointerSample?
        if method == .index {
            sample = point.step(r,size:size,time:time)
        } else {
            let pinch = r.flatMap { Pinch($0,size) }
            _ = right.step(pinch,time:time,threshold:threshold,
                           grace:dragging ? 0.22 : 0.15,dragSteering:dragging)
            if right.moving, let pinch {
                sample = PointerSample(id:pinch.id,center:pinch.center,palm:pinch.palm)
            } else if dragging, pinch == nil, right.recentContact(time),
                      let r, r.trackID == right.id {
                sample = filter.predict(r,size:size)
                right.moving = sample != nil
            }
        }
        // Only a real release, not slight fingertip separation, ends a hold.
        // If the left palm itself vanishes, pause until tracking recovers.
        if dragging && left.separating {
            filter = PointerFilter()
            return (.zero,down)
        }
        let pause = dragging ? (l == nil || l?.trackID != left.id)
                             : (left.held && !left.moving)
        guard let sample else {
            if !dragging || r == nil || !right.recentContact(time) { filter = PointerFilter() }
            return (.zero,down)
        }
        let d = filter.advance(sample,time:time,pointing:method == .index,dragging:dragging)
        if pause { return (.zero,down) }
        if down { return (.zero,true) }
        return (CGPoint(x:d.x*speed,y:d.y*speed),false)
    }
}

// Retain fractions that would otherwise be rounded away by the system cursor.
struct Remainder {
    var fraction = CGPoint.zero
    mutating func consume(_ delta:CGPoint) -> CGPoint {
        let x = fraction.x+delta.x, y = fraction.y+delta.y
        let move = CGPoint(x:x.rounded(),y:y.rounded())
        fraction = CGPoint(x:x-move.x,y:y-move.y)
        return move
    }
}
func displayRects() -> [CGRect] {
    NSScreen.screens.compactMap { screen -> CGRect? in
        guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
        return CGDisplayBounds(id.uint32Value)
    }
}
func bounded(_ point:CGPoint, screen:CGRect, displays:[CGRect]) -> CGPoint {
    if displays.contains(where:{ $0.contains(point) }) { return point }
    return CGPoint(x:max(screen.minX,min(screen.maxX-1,point.x)),y:max(screen.minY,min(screen.maxY-1,point.y)))
}
func postMouse(_ motion:(delta:CGPoint,click:Bool), width:CGFloat) {
    guard motion.click || motion.delta != .zero, let origin = CGEvent(source:nil)?.location else { return }
    let screens = displayRects()
    guard let screen = screens.first(where:{ $0.contains(origin) }) ?? screens.first else { return }
    let gain = screen.width / (width * 0.42)
    let point = bounded(CGPoint(x:origin.x+motion.delta.x*gain,y:origin.y+motion.delta.y*gain),
                        screen:screen,displays:screens)
    func event(_ type: CGEventType) -> CGEvent? {
        CGEvent(mouseEventSource:nil,mouseType:type,mouseCursorPosition:point,mouseButton:.left)
    }
    if motion.delta != .zero { event(.mouseMoved)?.post(tap:.cghidEventTap) }
    if motion.click, let down = event(.leftMouseDown), let up = event(.leftMouseUp) {
        for e in [down,up] {
            e.setIntegerValueField(.mouseEventClickState,value:1)
            e.post(tap:.cghidEventTap)
        }
    }
}
