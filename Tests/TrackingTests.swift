import AppKit
import Vision

func testTracking() {
    let size = CGSize(width:1280,height:720)
    func pose(_ side:VNChirality,_ x:CGFloat,_ gap:CGFloat = 66,_ jitter:CGFloat = 0,
              _ certainty:Float = 0.95,_ radius:CGFloat = 100) -> Hand {
        func point(_ u:CGFloat,_ v:CGFloat) -> CGPoint {
            CGPoint(x:1-(x+u)/size.width,y:1-(400+v)/size.height)
        }
        return Hand(side:side,points:[
            .wrist:point(0,radius),.middleMCP:point(0,0),.indexMCP:point(-0.3*radius,0.05*radius),
            .ringMCP:point(0.25*radius,0.03*radius),.littleMCP:point(0.5*radius,0.2*radius),
            .indexTip:point(gap/2+jitter,-radius),.thumbTip:point(-gap/2+jitter,-radius)
        ],confidence:[.indexTip:certainty,.thumbTip:certainty])
    }
    var tracker = HandTracker(), g = Gestures()
    var clock = 0.0
    @discardableResult func frame(_ hands:[Hand]) -> (hands:[Hand],delta:CGPoint,click:Bool) {
        clock += 1.0/30
        let out = tracker.update(hands,size:size,time:clock)
        let move = g.process(out,swap:false,size:size,time:clock)
        return (out,move.delta,move.click)
    }
    for _ in 0..<12 { frame([pose(.left,200),pose(.right,850)]) }
    precondition(g.left.armed && g.right.armed)
    // Both labels flip for three frames while detection order also changes.
    for i in 0..<3 {
        let result = frame([pose(.left,850+CGFloat(i)*3,12),pose(.right,200)])
        precondition(result.hands[0].side == .right && result.hands[1].side == .left)
        precondition(!result.click)
    }
    precondition(g.right.held)
    precondition(frame([pose(.unknown,865,14)]).delta.x > 0)
    let missing = frame([])
    precondition(missing.delta == .zero && !missing.click && !g.right.moving)
    precondition(frame([pose(.right,883,13)]).delta == .zero)
    precondition(frame([pose(.right,890,12)]).delta.x > 0)
    for _ in 0..<10 { frame([]) }
    for _ in 0..<10 { frame([pose(.right,920,9)]) }
    precondition(!g.right.held)
    for _ in 0..<4 { frame([pose(.right,920)]) }
    for _ in 0..<6 { frame([pose(.right,920,12,0,0.29)]) }
    precondition(!g.right.held)
    frame([pose(.right,920)])
    frame([pose(.right,920,14)])
    frame([pose(.right,920,32)])
    precondition(!g.right.held)
    frame([pose(.right,920,11)])
    frame([pose(.right,920,11)])
    precondition(g.right.held)
    let lifted = frame([pose(.right,938,50)])
    precondition(lifted.delta == .zero)
    frame([pose(.right,940,55)])
    precondition(!g.right.held)
    for _ in 0..<8 { frame([pose(.left,940,13)]) }
    precondition(!g.left.held && !g.left.armed)
    for _ in 0..<5 { frame([pose(.left,940)]) }
    var clicks = 0
    for _ in 0..<15 { if frame([pose(.left,940,13)]).click { clicks += 1 } }
    precondition(clicks == 1)
    for _ in 0..<12 { frame([pose(.right,600),pose(.right,1000)]) }
    let ambiguous = frame([pose(.right,600,8),pose(.right,1000,10)])
    precondition(ambiguous.hands.allSatisfy { $0.side == .unknown } && !ambiguous.click)
    tracker = HandTracker()
    g = Gestures()
    for _ in 0..<10 { frame([pose(.right,600)]) }
    for _ in 0..<5 { frame([pose(.right,600,12)]) }
    var travel:CGFloat = 0
    for i in 0..<90 {
        let noise = CGFloat([3,-2,-3,2,1,-1][i%6])
        let m = frame([pose(.right,600,14,noise)])
        travel += distance(m.delta,.zero)
    }
    precondition(travel < 1)
    var fine:CGFloat = 0
    for i in 1...40 { fine += frame([pose(.right,600+0.25*CGFloat(i),12)]).delta.x }
    precondition(fine > 2 && fine < 7)
    for scale: CGFloat in [60,100,160] {
        var gate = Gate()
        for j in 0...4 {
            _ = gate.step(Pinch(pose(.right,500,scale*(j < 3 ? 0.65 : 0.18),0,1,scale),size),time:Double(j)*0.04,threshold:0.225)
        }
        precondition(gate.held)
    }
    var residue = Remainder()
    var total = CGPoint.zero
    for _ in 0..<100 {
        let d = residue.consume(CGPoint(x:0.17,y:-0.08))
        total.x += d.x
        total.y += d.y
    }
    precondition(total == CGPoint(x:17,y:-8))
    for limit:CGFloat in [0.17,0.225,0.29] {
        var gate = Gate()
        for j in 0...5 {
            _ = gate.step(Pinch(pose(.right,500,j < 3 ? 70 : 26,0,0.38),size),
                          time:Double(j)*0.04,threshold:limit)
        }
        precondition(gate.held == (limit == 0.29))
    }
    print("Hand tracking tests passed: label reversals, order changes, missing points, low confidence, quick release, scale, held click and fine motion")
}
