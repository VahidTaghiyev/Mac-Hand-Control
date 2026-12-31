import AppKit
import ApplicationServices
import Vision
import AVFoundation
import CoreImage

func runSelfTests() {
    let rect = CGRect(x:10,y:15,width:800,height:450)
    precondition(mirrored(CGPoint(x:0.25,y:0.5),in:rect) == CGPoint(x:610,y:240))
    precondition(Set(chains.flatMap { $0 }).count == 21)
    for side: VNChirality in [.left,.right,.unknown] {
        let hand = Hand(side:side,points:[:])
        precondition(hand.label(false) == (side == .left ? "LEFT" : side == .right ? "RIGHT" : "UNCERTAIN"))
        precondition(hand.label(true) == (side == .left ? "RIGHT" : side == .right ? "LEFT" : "UNCERTAIN"))
    }
    print("Mirror geometry, joint map and label tests passed")
    var g = Gestures()
    var t = 0.0
    func pose(_ side:VNChirality, _ gap:CGFloat, _ x:CGFloat = 0.5) -> Hand {
        Hand(side:side,points:[.thumbTip:CGPoint(x:x,y:0.6),.indexTip:CGPoint(x:x+gap,y:0.6),
             .wrist:CGPoint(x:x,y:0.2),.middleMCP:CGPoint(x:x,y:0.4)])
    }
    func step(_ hands:[Hand], _ swap:Bool = false) -> (delta:CGPoint,click:Bool) {
        t += 0.04
        return g.process(hands,swap:swap,size:CGSize(width:1000,height:500),time:t)
    }
    let open = [pose(.left,0.07),pose(.right,0.07)]
    let closed = [pose(.left,0.01),pose(.right,0.01)]
    for _ in 0..<3 { precondition(!step(closed).click) }
    _ = step(open); _ = step(open)
    precondition(!step(closed).click)
    let first = step(closed)
    precondition(first.click && first.delta == .zero)
    let move = step([closed[0],pose(.right,0.01,0.45)])
    precondition(!move.click && move.delta.x > 0)
    for _ in 0..<20 { precondition(!step(closed).click) }
    _ = step(open); _ = step(open); _ = step(closed)
    precondition(step(closed).click)
    _ = step([])
    for _ in 0..<4 { let a = step(closed); precondition(!a.click && a.delta == .zero) }
    _ = step([]); _ = step([open[1]],true); _ = step([open[1]],true)
    _ = step([closed[1]],true); precondition(step([closed[1]],true).click)
    print("Pinch, hold, release, movement, tracking loss and swap tests passed")
    var tilt = Tilt()
    for i in 0...24 { tilt.step(35,at:Double(i)/10) }
    precondition(!tilt.ringing)
    tilt.step(nil,at:2.5)
    precondition(tilt.since == nil)
    for i in 30...59 { tilt.step(31,at:Double(i)/10) }
    precondition(!tilt.ringing)
    tilt.step(31,at:6)
    precondition(tilt.ringing)
    tilt.step(nil,at:6.1)
    precondition(tilt.ringing)
    for i in 62...69 { tilt.step(5,at:Double(i)/10) }
    precondition(!tilt.ringing)
    tilt.step(40,at:7)
    tilt.step(40,at:11)
    precondition(!tilt.ringing)
    precondition(NSSound(named:"Glass") != nil)
    print("Tilt delay, missing face, recovery, frame gap and sound loading passed")
    testMouseAccess()
    testPreview()
    testPlan()
    testNose()
    testTracking()
    testDrag()
    testTwoPinches()
    testDragRelease()
    testMotion()
}
