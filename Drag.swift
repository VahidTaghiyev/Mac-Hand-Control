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

func testDrag() {
    let size = CGSize(width:1280,height:720)
    func hand(_ side:VNChirality, at x:CGFloat, closed:Bool = false,
              point:Bool = false, spread:Bool = false, offset:CGFloat = 0) -> Hand {
        func p(_ u:CGFloat,_ v:CGFloat) -> CGPoint {
            CGPoint(x:1-(x+u)/size.width,y:1-(400+v)/size.height)
        }
        var joints:[Joint:CGPoint] = [
            .wrist:p(0,100),.middleMCP:p(0,0),.ringMCP:p(25,5),.littleMCP:p(49,10),
            .indexMCP:p(-30,4),.indexPIP:p(-30,-36),.indexTip:p(-30+offset,point ? -93 : -10),
            .thumbTip:p(closed ? -41 : -95,-10),
            .middlePIP:p(0,-23),.middleTip:p(1,35),
            .ringPIP:p(24,-20),.ringTip:p(25,40),
            .littlePIP:p(47,-11),.littleTip:p(44,40)
        ]
        if spread { joints[.middleTip] = p(0,-92) }
        if point { joints.removeValue(forKey:.thumbTip) }
        return Hand(side:side,points:joints,trackID:side == .left ? 1 : 2)
    }
    for method in [Steering.pinch,.index] {
        var g = Gestures(), mouse = MouseButton()
        var now = 0.0
        var origin = CGPoint(x:100,y:150)
        var log = [CGEventType]()
        func frame(_ left:Bool?,_ x:CGFloat?,active:Bool = true, spread:Bool = false,offset:CGFloat = 0) {
            var hands = [Hand]()
            if let left { hands.append(hand(.left,at:300,closed:left)) }
            if let x { hands.append(hand(.right,at:x,closed:active,point:method == .index && active,spread:spread,offset:offset)) }
            now += 0.04
            let m = g.process(hands,swap:false,size:size,time:now,method:method)
            if let (type,position) = mouse.next(hold:g.left.held,delta:m.delta,origin:origin) {
                log.append(type)
                origin = position
            }
        }
        for _ in 0..<6 { frame(false,830,active:false) }
        for _ in 0..<4 { frame(false,830) }
        precondition(g.steeringActive)
        for _ in 0..<4 { frame(true,830) }
        precondition(log == [.leftMouseDown] && mouse.held)
        for i in 1...10 { frame(true,830+CGFloat(i)*8) }
        precondition(log.count > 2 && log.dropFirst().allSatisfy { $0 == .leftMouseDragged })
        let stationary = origin
        for _ in 0..<6 { frame(true,nil) }
        precondition(mouse.held && origin == stationary)
        for _ in 0..<4 { frame(true,750) }
        precondition(mouse.held && origin == stationary)
        for _ in 0..<3 { frame(false,750) }
        precondition(!mouse.held && log.last == .leftMouseUp && log.filter { $0 == .leftMouseUp }.count == 1)
        log.removeAll()
        for _ in 0..<4 { frame(true,750) }
        for _ in 0..<4 { frame(false,750) }
        precondition(log == [.leftMouseDown,.leftMouseUp])
        for _ in 0..<4 { frame(true,750) }
        frame(nil,750)
        precondition(mouse.held)
        for _ in 0..<8 { frame(nil,750) }
        precondition(!mouse.held && log.last == .leftMouseUp)
        if method == .index {
            log.removeAll()
            for i in 1...8 { frame(false,750+CGFloat(i)*4,spread:true) }
            precondition(!g.steeringActive && log.isEmpty)
            for _ in 0..<4 { frame(false,750) }
            for i in 1...8 { frame(false,750,offset:CGFloat(i)*2) }
            precondition(log.contains(.mouseMoved))
        }
    }
    var button = MouseButton()
    let start = CGPoint(x:100,y:100)
    precondition(button.next(hold:true,delta:.zero,origin:start)?.0 == .leftMouseDown)
    precondition(button.next(hold:true,delta:CGPoint(x:1,y:1),origin:start) == nil)
    precondition(button.next(hold:false,delta:.zero,origin:start)?.0 == .leftMouseUp)
    precondition(button.next(hold:false,delta:.zero,origin:start) == nil)
    // Capture real CGEvents in memory. No events from this test reach the desktop.
    var events = [CGEvent]()
    var location = start
    let driver = HandMouse(cursor:{ location },screens:{ [CGRect(x:0,y:0,width:1280,height:800)] },
                           send:{ events.append($0); location = $0.location })
    driver.update(hold:true,delta:.zero,width:1280,time:1)
    driver.update(hold:true,delta:CGPoint(x:8,y:5),width:1280,time:1.05)
    driver.update(hold:true,delta:.zero,width:1280,time:1.10)
    precondition(driver.dragging && driver.expired(at:1.45))
    driver.release()
    driver.release()
    precondition(events.map { $0.type } == [.leftMouseDown,.leftMouseDragged,.leftMouseUp])
    precondition(events[1].location == events[2].location && events[1].location != start)
    precondition(Set(events.map { $0.getIntegerValueField(.mouseEventNumber) }).count == 1)
    driver.update(hold:true,delta:.zero,width:1280,time:2)
    driver.update(hold:false,delta:.zero,width:1280,time:2.1)
    precondition(events.count == 5 && events.last?.type == .leftMouseUp && !driver.held)
    print("Mouse event sequence, drop location, timeout and double release checks passed")
    print("Both steering modes passed click, hold, drag, pause, drop, tracking loss and finger pose tests")
}

func testTwoPinches() {
    let size = CGSize(width:1280,height:720)
    func make(_ side:VNChirality,_ x:CGFloat,_ gap:CGFloat,missing:Bool = false) -> Hand {
        func pt(_ dx:CGFloat, _ dy:CGFloat)-> CGPoint {
            CGPoint(x:1-(x+dx)/1280,y:1-(375+dy)/720)
        }
        var p:[Joint:CGPoint] = [.wrist:pt(0,100),.indexMCP:pt(-30,4),.middleMCP:pt(0,0),
                               .ringMCP:pt(25,4),.littleMCP:pt(47,15),.indexTip:pt(gap/2,-70),.thumbTip:pt(-gap/2,-70)]
        if missing { p.removeValue(forKey:.thumbTip) }
        return Hand(side:side,points:p)
    }
    let cases = ["steady","left gap fluctuates","alternating right tip loss","right hand enters pinched","alternating left tip loss","noisy right gap","slow frames","temporary same label","occasional right hand loss"]
    for test in cases {
        var gest = Gestures(), tracker = HandTracker()
        var clock = 0.0, cursor = CGPoint(x:150,y:140)
        var events = [CGEventType]()
        let driver = HandMouse(cursor:{ cursor },screens:{ [CGRect(x:0,y:0,width:1280,height:800)] },
                               send:{ events.append($0.type); cursor = $0.location })
        func frame(_ l:Hand?,_ r:Hand?,interval:Double = 1/30) {
            clock += interval
            let input = [l,r].compactMap { $0 }
            let hands = tracker.update(input,size:size,time:clock,locked:gest.lockedSides(swap:false))
            let m = gest.process(hands,swap:false,size:size,time:clock)
            driver.update(hold:gest.left.held,delta:m.delta,width:size.width,time:clock)
        }
        for _ in 0..<12 {
            frame(make(.left,250,75),test == "right hand enters pinched" ? nil : make(.right,710,70))
        }
        for _ in 0..<6 { frame(make(.left,250,12),make(.right,710,12)) }
        for i in 1...24 {
            let l = make(.left,250,test == "left gap fluctuates" ? 37 : 12,
                         missing:test == "alternating left tip loss" && i%2 == 1)
            let r = make(test == "temporary same label" && i <= 14 ? .left : .right,710+CGFloat(i)*6,
                         test == "noisy right gap" ? 35 : 12,
                         missing:test == "alternating right tip loss" && i%2 == 1)
            frame(l,test == "occasional right hand loss" && i%4 == 1 ? nil : r,interval:test == "slow frames" ? 0.125 : 1/30)
        }
        let held = driver.held, travel = cursor.x-150
        for _ in 0..<5 { frame(make(.left,250,77),make(.right,854,12)) }
        let drags = events.filter { $0 == .leftMouseDragged }.count
        let ok = held && !driver.held && travel > 65 && events.first == .leftMouseDown && events.last == .leftMouseUp &&
            events.count == drags+2 && drags >= 7
        print(test,ok ? "PASS" : "FAIL","drag events",drags,"distance",Int(travel))
        precondition(ok,test)
    }
}

func testDragRelease() {
    let size = CGSize(width:1280,height:720)
    func pose(_ side:VNChirality, _ x:CGFloat, gap:CGFloat, hide:Bool = false) -> Hand {
        func p(_ dx:CGFloat,_ dy:CGFloat) -> CGPoint { CGPoint(x:1-(x+dx)/1280,y:1-(360+dy)/720) }
        var joints:[Joint:CGPoint] = [.wrist:p(0,100),.middleMCP:p(0,0),.indexMCP:p(-30,5),
                                     .indexTip:p(0,-68),.thumbTip:p(gap,-68)]
        if hide { joints.removeValue(forKey:.thumbTip) }
        return Hand(side:side,points:joints,trackID:side == .left ? 1 : 2)
    }
    var clock = 0.0, g = Gestures()
    func frame(_ gap:CGFloat, _ x:CGFloat, lost:Bool=false) -> CGFloat {
        clock += 0.04
        let m = g.process([pose(.left,200,gap:12),pose(.right,x,gap:gap,hide:lost)],
                          swap:false,size:size,time:clock)
        return m.delta.x
    }
    for i in 0..<5 {
        clock += 0.04
        _ = g.process([pose(.left,200,gap:65),pose(.right,700,gap:i<3 ? 68 : 12)],
                      swap:false,size:size,time:clock)
    }
    for _ in 0..<5 { _ = frame(12,700) }
    precondition(g.left.held && frame(12,710)>0)
    for i in 1...6 { precondition(frame(65,710+CGFloat(i)*6) == 0 && g.left.held) }
    for _ in 0..<5 { _ = frame(12,746) }
    precondition(frame(12,758)>0)
    for i in 1...12 {
        let d = frame(12,758+CGFloat(i)*5,lost:true)
        if i >= 4 { precondition(d == 0 && g.left.held) }
    }
    for _ in 0..<6 { _ = frame(12,820) }
    precondition(frame(12,830)>0)
    for _ in 0..<8 {
        clock += 0.04
        _ = g.process([pose(.right,830,gap:12)],swap:false,size:size,time:clock)
    }
    precondition(!g.left.held)
    print("Explicit right release, bounded palm fallback, re-grip and left-hand timeout passed")
}
