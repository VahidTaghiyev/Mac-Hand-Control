import AppKit
import Vision

func testMotion() {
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
    enum PathCase:String,CaseIterable { case clean, gap, tip, skip, jitter }
    func replay(_ method:Steering,_ drag:Bool,_ fps:Int,_ path:PathCase) -> Int {
        var tracker = HandTracker(), g = Gestures()
        var cursor = CGPoint(x:50,y:300), events = [CGEventType]()
        let mouse = HandMouse(cursor:{cursor},screens:{[CGRect(x:0,y:0,width:1280,height:720)]},
                              send:{events.append($0.type); cursor = $0.location})
        var peak = 0, recovery = 0, lost:Int?
        for i in -fps...2*fps {
            let moving = i > 0 && i <= fps
            let active = i > -fps/2 && i < fps+fps/2
            let t = Double(i)/Double(fps)
            let gap = moving && i%4 == 0
            if path == .skip && gap { continue }
            let left = hand(.left,at:200,closed:drag && active)
            let x = 650 + 180 * min(1,max(0,t))
            let jitter:CGFloat = path == .jitter && moving ? CGFloat([1,-1,0][i%3]) : 0
            var right = hand(.right,at:x,closed:active,point:active && method == .index,offset:jitter)
            if gap && path == .tip {
                right = Hand(side:.right,points:right.points.filter { $0.key != .indexTip })
            }
            let missing = gap && path == .gap
            let inputs = missing ? [left] : [left,right]
            let hands = tracker.update(inputs,size:size,time:t,locked:g.lockedSides(swap:false))
            let m = g.process(hands,swap:false,size:size,time:t,method:method)
            let old = cursor
            mouse.update(hold:g.left.held,delta:m.delta,width:size.width,time:t)
            let step = Int(distance(cursor,old))
            if missing { precondition(step == 0); lost = i }
            if step > 0, let start = lost { recovery = max(recovery,i-start); lost = nil }
            peak = max(step,peak)
        }
        let downs = events.filter{$0 == .leftMouseDown}.count
        let ups = events.filter{$0 == .leftMouseUp}.count
        precondition(downs == (drag ? 1 : 0) && ups == downs && !mouse.held)
        if drag { precondition(events.first == .leftMouseDown && events.last == .leftMouseUp) }
        let travel = Int(cursor.x)-50
        print(method,drag ? "drag":"free",fps,path.rawValue,"travel",travel,"peak",peak,"recoveryFrames",lost == nil ? recovery : -1,"down/up",downs,ups)
        precondition(peak <= Int(1100.0/Double(fps))+3)
        if path == .gap { precondition(lost == nil && recovery == 1) }
        return travel
    }
    for method in [Steering.pinch,.index] {
        for drag in [false,true] {
            let reference = replay(method,drag,30,.clean)
            precondition(abs(reference-395) <= 10)
            for fps in [15,24,30,60] {
                for path in PathCase.allCases {
                    let actual = replay(method,drag,fps,path)
                    let error = abs(Double(actual-reference))/Double(reference)
                    precondition(error <= (path == .clean ? 0.10 : 0.20))
                }
            }
        }
    }

    // Simultaneous crossing with identical palms has no unique assignment.
    var tracker = HandTracker()
    for i in 0..<12 {
        let x = CGFloat(i)*6
        _ = tracker.update([hand(.left,at:560+x),hand(.right,at:720-x)],size:size,time:Double(i)/30)
    }
    let crossed = tracker.update([hand(.left,at:640,closed:true),hand(.right,at:640,closed:true)],size:size,time:0.4)
    precondition(crossed.allSatisfy { $0.side == .unknown })
    for method in [Steering.pinch,.index] {
        var g = Gestures(), drift:CGFloat = 0
        for i in 0..<120 {
            let h = hand(.right,at:700,closed:i>=10,point:method == .index && i>=10,offset:i>20 ? CGFloat(i%3-1) : 0)
            let m = g.process([h],swap:false,size:size,time:Double(i)/30,method:method)
            drift += distance(m.delta,.zero)
        }
        precondition(drift < 1)
        let ambiguous = g.process(crossed,swap:false,size:size,time:4,method:method)
        precondition(!ambiguous.click && ambiguous.delta == .zero)
        var changed = hand(.right,at:755,closed:true,point:method == .index)
        changed.trackID = 9
        let back = g.process([changed],swap:false,size:size,time:4.04,method:method)
        precondition(!back.click && back.delta == .zero)
        print(method,"stationary drift",drift,"ambiguous crossing and identity reset passed")
    }
}
