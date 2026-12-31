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
