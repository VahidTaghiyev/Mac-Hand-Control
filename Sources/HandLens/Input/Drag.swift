import AppKit
import Vision

enum Steering: Int { case pinch, index }

// All coordinates are mirrored camera pixels, with positive y pointing down.
struct PointGate {
    private var lastID: Int?
    private var began: Double?
    private var lastTime = -Double.infinity
    private var confirmed = -Double.infinity
    private(set) var moving = false
    func recent(_ time:Double) -> Bool { time-confirmed <= 0.14 }
    private(set) var visible = false

    mutating func step(_ hand: Hand?, size:CGSize, time:Double) -> PointerSample? {
        // Preserve an already confirmed point across a short observation gap.
        // A visible curled finger or changed identity still cancels immediately.
        if recent(time), hand == nil || (hand?.trackID == lastID && hand?.points[.indexTip] == nil) {
            moving = false
            visible = hand != nil
            return nil
        }
        if time-lastTime > 0.14 || hand?.trackID != lastID { self = PointGate() }
        lastTime = time
        lastID = hand?.trackID
        visible = hand != nil
        guard let hand, let sample = pointing(hand,size:size) else {
            confirmed = -Double.infinity
            began = nil
            moving = false
            return nil
        }
        if began == nil { began = time }
        moving = time-(began ?? time) >= 0.028
        if moving { confirmed = time }
        return moving ? sample : nil
    }

    private func pointing(_ hand:Hand, size:CGSize) -> PointerSample? {
        let p = hand.pixels(size)
        guard let tip = p[.indexTip], let pip = p[.indexPIP], let base = p[.indexMCP],
              let wrist = p[.wrist], var palm = Palm(p,height:size.height),
              (hand.confidence[.indexTip] ?? 1) >= (moving ? 0.32 : 0.43) else { return nil }
        if hand.palmSize > 0 { palm.scale = hand.palmSize }
        let s = palm.scale
        let length = distance(base,tip)
        let path = distance(base,pip)+distance(pip,tip)
        guard length > s*(moving ? 0.49 : 0.58),
              length > path*(moving ? 0.85 : 0.91),
              base.y-tip.y > length*(moving ? 0.43 : 0.55),
              pip.y-tip.y > 0.12*s, distance(wrist,tip) > distance(wrist,base)+0.34*s
        else { return nil }

        var curled = 0
        let fingers: [(Joint,Joint,Joint)] = [(.middleMCP,.middlePIP,.middleTip),
                                               (.ringMCP,.ringPIP,.ringTip),
                                               (.littleMCP,.littlePIP,.littleTip)]
        for (knuckle,mid,end) in fingers {
            guard let b = p[knuckle], let k = p[mid], let t = p[end] else { continue }
            let reach = distance(wrist,t)-distance(wrist,k)
            let straight = distance(b,t) > 0.87*(distance(b,k)+distance(k,t))
            if straight && reach > s*0.12 && distance(b,t) > s*0.42 { return nil }
            if reach < s*0.07 || !straight { curled += 1 }
        }
        // One curled fingertip may be hidden by the palm.
        guard curled >= 2 else { return nil }
        return PointerSample(id:hand.trackID,center:tip,palm:palm)
    }
}

struct PointerSample {
    let id: Int
    let center: CGPoint
    let palm: Palm
}

struct MouseButton {
    private(set) var held = false
    private(set) var dragging = false
    private var pending = CGPoint.zero
    private var anchor = CGPoint.zero

    // Small movements while closing the pinch must still yield an ordinary click.
    mutating func next(hold:Bool, delta:CGPoint, origin:CGPoint) -> (CGEventType,CGPoint)? {
        if held != hold {
            held = hold
            dragging = false
            pending = .zero
            anchor = origin
            return (hold ? .leftMouseDown : .leftMouseUp, origin)
        }
        guard delta != .zero else { return nil }
        if held && !dragging {
            pending.x += delta.x
            pending.y += delta.y
            guard hypot(pending.x,pending.y) >= 4 else { return nil }
            dragging = true
            return (.leftMouseDragged, CGPoint(x:anchor.x+pending.x,y:anchor.y+pending.y))
        }
        return (held ? .leftMouseDragged : .mouseMoved,CGPoint(x:origin.x+delta.x,y:origin.y+delta.y))
    }
}

final class HandMouse {
    private let cursor: () -> CGPoint?
    private let screens: () -> [CGRect]
    private let send: (CGEvent) -> Void
    init(cursor:@escaping () -> CGPoint? = { CGEvent(source:nil)?.location },
         screens:@escaping () -> [CGRect] = displayRects,
         send:@escaping (CGEvent) -> Void = { postInput($0) }) {
        self.cursor = cursor
        self.screens = screens
        self.send = send
    }
    private(set) var button = MouseButton()
    private var fraction = Remainder()
    private var lastPoint = CGPoint.zero
    private var lastFrame = -Double.infinity
    private var serial: Int64 = 0
    var held: Bool { button.held }
    var dragging: Bool { button.dragging }
    func expired(at time:Double) -> Bool { held && time-lastFrame > 0.30 }

    func resetMovement() { fraction = Remainder() }

    func release() {
        resetMovement()
        guard held else { return }
        let point = cursor() ?? lastPoint
        emit(.leftMouseUp,point,from:point)
        button = MouseButton()
    }

    func update(hold:Bool, delta:CGPoint, width:CGFloat, time:Double) {
        lastFrame = time
        if held && !hold { release(); return }
        guard held != hold || delta != .zero else { return }
        guard let origin = cursor() else { release(); return }
        let screens = self.screens()
        guard let screen = screens.first(where:{ $0.contains(origin) }) ?? screens.first else {
            release(); return
        }
        let gain = screen.width / (width * 0.42)
        if hold != held { resetMovement() }
        let move = fraction.consume(CGPoint(x:delta.x*gain,y:delta.y*gain))
        guard let (type,point) = button.next(hold:hold,delta:move,origin:origin) else { return }
        let target = bounded(point,screen:screen,displays:screens)
        if type == .leftMouseDown { serial = (serial % 32000)+1 }
        if !emit(type,target,from:origin) && type == .leftMouseDown { button = MouseButton() }
    }

    @discardableResult private func emit(_ type:CGEventType,_ point:CGPoint,from origin:CGPoint) -> Bool {
        guard let event = CGEvent(mouseEventSource:nil,mouseType:type,mouseCursorPosition:point,mouseButton:.left)
        else { return false }
        if type != .mouseMoved {
            event.setIntegerValueField(.mouseEventClickState,value:1)
            event.setIntegerValueField(.mouseEventNumber,value:serial)
        }
        event.setIntegerValueField(.mouseEventDeltaX,value:Int64((point.x-origin.x).rounded()))
        event.setIntegerValueField(.mouseEventDeltaY,value:Int64((point.y-origin.y).rounded()))
        send(event)
        lastPoint = point
        return true
    }
}
