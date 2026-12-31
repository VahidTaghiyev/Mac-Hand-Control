import AppKit
import Vision

func testNose() {
    var tracker = NoseControl()
    var clock = 0.0
    let eyes = [CGPoint(x:0,y:0),CGPoint(x:10,y:3),CGPoint(x:20,y:0),
                CGPoint(x:15,y:-2),CGPoint(x:10,y:-3),CGPoint(x:5,y:-2)]
    let rolled = eyes.map { CGPoint(x:-2*$0.y, y:2*$0.x) }
    precondition(FaceInput.openness(eyes) == FaceInput.openness(rolled))
    var pose = FaceInput(tip:CGPoint(x:200,y:170),width:180,left:0.2,right:0.2)
    func run(_ n:Int, _ left:CGFloat = 0.2, _ right:CGFloat = 0.2) -> Int {
        var clicks = 0
        pose.left = left
        pose.right = right
        for _ in 0..<n {
            clock += 0.04
            let result = tracker.step(pose,time:clock)
            if result.click { clicks += 1 }
            if max(left,right) < 0.1 { precondition(result.delta == .zero) }
        }
        return clicks
    }
    precondition(run(35) == 0 && tracker.baseline != nil)
    pose.tip.x += 9
    pose.tip.y -= 7
    clock += 0.04
    let moved = tracker.step(pose,time:clock)
    precondition(moved.delta.x > 0 && moved.delta.y < 0 && !moved.click)
    precondition(run(4,0.04,0.04)+run(10) == 0)
    precondition(run(12,0.04,0.2)+run(10) == 0)
    precondition(run(12,0.04,0.04) == 0)
    precondition(run(25) == 1)
    precondition(run(45,0.04,0.04)+run(12) == 0)
    precondition(run(10,0.04,0.04) == 0)
    clock += 0.04
    precondition(!tracker.step(nil,time:clock).click)
    precondition(run(10) == 0)
    clock += 1
    pose.tip.x += 120
    let resumed = tracker.step(pose,time:clock)
    precondition(resumed.delta == .zero && !resumed.click && tracker.baseline == nil)
    print("Nose movement, eye geometry, deliberate blink, quick blink, wink, prolonged closure and lost face tests passed")
}
