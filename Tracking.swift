import AppKit
import Vision

private let palmJoints: [Joint] = [.wrist,.indexMCP,.middleMCP,.ringMCP,.littleMCP]
func distance(_ a:CGPoint, _ b:CGPoint) -> CGFloat { hypot(a.x-b.x,a.y-b.y) }

private func median(_ values:[CGFloat]) -> CGFloat {
    let v = values.sorted()
    if v.isEmpty { return 0 }
    return (v[(v.count-1)/2] + v[v.count/2])/2
}

extension Hand {
    func pixels(_ size:CGSize) -> [Joint:CGPoint] {
        points.mapValues { CGPoint(x:(1-$0.x)*size.width, y:(1-$0.y)*size.height) }
    }
}

// Match the same bones across frames. A changing set of visible fingers
// must not shift the palm centre or change a hand's identity.
struct Palm {
    let points: [Joint:CGPoint]
    var scale: CGFloat
    init?(_ pixels:[Joint:CGPoint], height:CGFloat) {
        points = pixels.filter { palmJoints.contains($0.key) }
        var lengths: [CGFloat] = []
        if let w = points[.wrist] {
            for j in palmJoints.dropFirst() {
                if let p = points[j] { lengths.append(distance(w,p) * (j == .littleMCP ? 1.15 : 1)) }
            }
        }
        let span: CGFloat
        if let i = points[.indexMCP], let l = points[.littleMCP] { span = distance(i,l)*1.08 }
        else { span = 0 }
        scale = max(median(lengths), span)
        guard scale > height*0.046, scale < height*0.85 else { return nil }
    }
    func change(from previous:Palm) -> CGPoint? {
        var x = [CGFloat](), y = [CGFloat]()
        for (key,p) in points {
            if let old = previous.points[key] { x.append(p.x-old.x); y.append(p.y-old.y) }
        }
        guard x.count >= 2 else { return nil }
        return CGPoint(x:median(x),y:median(y))
    }
}

private struct Track {
    let id:Int
    var palm:Palm
    var time:Double
    var velocity = CGPoint.zero
    var votes = [Int]()
    var side = VNChirality.unknown

    func cost(_ next:Palm, at now:Double) -> CGFloat {
        let dt = now-time
        guard dt >= 0, dt <= 0.23, let d = next.change(from:palm) else { return .infinity }
        let size = (next.scale+palm.scale)/2
        let expected = CGPoint(x:velocity.x*min(dt,0.075),y:velocity.y*min(dt,0.075))
        let sizeChange = abs(log(next.scale/palm.scale))
        let error = distance(d,expected)/size
        guard error < min(1.45,0.55+dt*8), sizeChange < 0.60 else { return .infinity }
        return error + 0.4*sizeChange + dt*0.7
    }

    mutating func observe(_ hand:Hand, palm next:Palm, at now:Double) -> Hand {
        if let d = next.change(from:palm), now > time {
            let dt = max(0.016,now-time)
            let keep = pow(0.45,dt*30)
            velocity.x = keep*velocity.x + (1-keep)*d.x/dt
            velocity.y = keep*velocity.y + (1-keep)*d.y/dt
        }
        let oldScale = palm.scale
        palm = next
        palm.scale = oldScale*0.75 + next.scale*0.25
        time = now
        votes.append(hand.side == .left ? -1 : hand.side == .right ? 1 : 0)
        if votes.count > 9 { votes.removeFirst() }
        let sum = votes.reduce(0,+)
        let threshold = side == .unknown ? 3 : 5
        if sum >= threshold { side = .right }
        if sum <= -threshold { side = .left }
        if votes.suffix(6).count == 6 && votes.suffix(6).allSatisfy({ $0 == 0 }) { side = .unknown }
        var result = hand
        result.side = side
        result.trackID = id
        result.palmSize = palm.scale
        return result
    }
}

struct HandTracker {
    private var tracks = [Track]()
    private var nextID = 1
    mutating func update(_ hands:[Hand], size:CGSize, time:Double, locked:[Int:VNChirality] = [:]) -> [Hand] {
        tracks.removeAll { time-$0.time > 0.23 || time < $0.time }
        let observations = Array(hands.prefix(2))
        guard !observations.isEmpty else { return [] }
        let palms = observations.map { Palm($0.pixels(size),height:size.height) }
        let costs = palms.map { p in tracks.map { t in p.map { t.cost($0,at:time) } ?? .infinity } }
        // Minimise the combined distance so both detections cannot claim one track.
        var options = [(score:CGFloat, ids:[Int])]()
        for a in -1..<tracks.count {
            for b in -1..<(observations.count == 2 ? tracks.count : 0) {
                if a == b && a >= 0 { continue }
                let first:CGFloat = a < 0 ? 1.65 : costs[0][a]
                let second:CGFloat = b < 0 ? 1.65 : costs[1][b]
                if (first+second).isFinite { options.append((first+second,[a,b])) }
            }
        }
        options.sort { $0.score < $1.score }
        let best = options[0]
        var output = observations
        for i in observations.indices {
            output[i].side = .unknown
            guard let palm = palms[i] else { continue }
            if options.dropFirst().contains(where: { $0.score-best.score < 0.12 && $0.ids[i] != best.ids[i] }) {
                continue
            }
            var index = best.ids[i]
            if index < 0 {
                index = tracks.count
                tracks.append(Track(id:nextID,palm:palm,time:time))
                nextID += 1
            }
            var current = observations[i]
            if let role = locked[tracks[index].id] { current.side = role }
            output[i] = tracks[index].observe(current,palm:palm,at:time)
        }
        if output.count == 2, output[0].side == output[1].side {
            output[0].side = .unknown
            output[1].side = .unknown
        }
        return output
    }
}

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
