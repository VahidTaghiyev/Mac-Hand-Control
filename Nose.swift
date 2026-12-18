import AppKit
import Vision

// Image pixels, top-left origin, mirrored like the on-screen preview.
struct FaceInput {
    var tip: CGPoint
    var width: CGFloat
    var left: CGFloat
    var right: CGFloat
    var eyes: [CGPoint] = []

    // Eye contour area divided by squared eye width is insensitive to camera
    // distance and head roll, and doesn't assume a particular first vertex.
    static func openness(_ points: [CGPoint]) -> CGFloat? {
        guard points.count >= 5, let origin = points.first else { return nil }
        var twiceArea: CGFloat = 0
        var span2: CGFloat = 0
        for (i, a) in points.enumerated() {
            let b = points[(i+1) % points.count]
            twiceArea += (a.x-origin.x)*(b.y-origin.y) - (a.y-origin.y)*(b.x-origin.x)
            for c in points {
                let dx = c.x-a.x, dy = c.y-a.y
                span2 = max(span2, dx*dx + dy*dy)
            }
        }
        guard span2 >= 100 else { return nil }
        return abs(twiceArea) / (2 * span2)
    }

    static func read(_ face: VNFaceObservation, size: CGSize) -> FaceInput? {
        let box = face.boundingBox
        guard let landmarks = face.landmarks, box.width * size.width >= 90,
              abs(face.yaw?.doubleValue ?? 0) < 0.85 else { return nil }
        func pixels(_ region: VNFaceLandmarkRegion2D?) -> [CGPoint] {
            guard let region else { return [] }
            return region.normalizedPoints.map { p in
                CGPoint(x:(1-box.minX-p.x*box.width)*size.width,
                        y:(1-box.minY-p.y*box.height)*size.height)
            }
        }
        let left = pixels(landmarks.leftEye), right = pixels(landmarks.rightEye)
        let crest = pixels(landmarks.noseCrest)
        guard let l = openness(left), let r = openness(right),
              let tip = crest.max(by: { $0.y < $1.y }) else { return nil }
        return FaceInput(tip:tip,width:box.width*size.width,left:l,right:r,eyes:left+right)
    }
}

struct NoseControl {
    var baseline: (left:CGFloat,right:CGFloat)?
    private var samples = [FaceInput]()
    private var began = 0.0
    private var previous = -Double.infinity
    private var anchor: CGPoint?
    private var span: CGFloat = 0
    private var closedAt: Double?
    private var closedFrames = 0
    private var openFrames = 0
    private var freezeUntil = -Double.infinity
    private var clicked = -Double.infinity
    var feedback = "Look ahead with eyes open"
    var closing: Bool { closedAt != nil }

    mutating func step(_ face: FaceInput?, time: Double) -> (delta:CGPoint,click:Bool) {
        let still = (CGPoint.zero,false)
        let gap = time-previous
        if gap > 0.28 { self = NoseControl() }
        guard let face else {
            // Missing landmarks never count as a blink or a reopening.
            closedAt = nil
            openFrames = 0
            anchor = nil
            samples.removeAll()
            feedback = "Keep one face and both eyes in view"
            return still
        }
        previous = time
        guard let base = baseline else {
            if samples.isEmpty { began = time }
            samples.append(face)
            feedback = "Look ahead with eyes open…"
            if time-began >= 0.85, samples.count >= 8 {
                let idx = samples.count*3/4
                let l = samples.map { $0.left }.sorted()[idx]
                let r = samples.map { $0.right }.sorted()[idx]
                if min(l,r) > 0.065 {
                    baseline = (l,r)
                    span = face.width
                    anchor = face.tip
                }
                samples.removeAll()
            }
            return still
        }
        let l = face.left/base.left, r = face.right/base.right
        let shut = max(l,r) < 0.65
        let open = min(l,r) > 0.77
        let dx = face.tip.x-(anchor ?? face.tip).x
        let dy = face.tip.y-(anchor ?? face.tip).y
        let distance = hypot(dx,dy)
        if distance > span*0.22 || abs(face.width-span) > span*0.40 {
            self = NoseControl()
            return still
        }
        if let start = closedAt {
            anchor = face.tip
            let duration = time-start
            if shut { closedFrames += 1 }
            if duration > 1.2 {
                closedAt = nil
                openFrames = 0
                feedback = "Open both eyes"
            } else if open {
                closedAt = nil
                openFrames = 0
                freezeUntil = time+0.13
                if duration >= 0.32, closedFrames >= 3, time-clicked > 0.75 {
                    clicked = time
                    feedback = "Clicked"
                    return (.zero,true)
                }
                feedback = "Ready"
            } else {
                feedback = duration >= 0.32 ? "Open eyes to click" : "Blink…"
            }
            return still
        }
        if shut && openFrames >= 3 && time > freezeUntil {
            closedAt = time
            closedFrames = 1
        }
        if !open || time < freezeUntil {
            anchor = face.tip
            if time < freezeUntil { openFrames = 0 }
            feedback = time-clicked < 0.45 ? "Clicked" : "Pointer paused"
            return still
        }
        openFrames += 1
        feedback = time-clicked < 0.45 ? "Clicked" : "Blink for ½ second to click"
        if anchor == nil { anchor = face.tip; return still }
        // Filter tiny movements and allow faster travel for large motions.
        let noise = max(1.0,span*0.006)
        guard distance > noise else { return still }
        let weight = min(0.8,0.24+distance/span*7)*(1-noise/distance)
        let delta = CGPoint(x:dx*weight,y:dy*weight)
        anchor = CGPoint(x:face.tip.x-dx+delta.x,y:face.tip.y-dy+delta.y)
        return (delta,false)
    }
}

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
