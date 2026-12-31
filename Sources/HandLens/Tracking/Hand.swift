import AppKit
import ApplicationServices
import Vision
import AVFoundation
import CoreImage

typealias Joint = VNHumanHandPoseObservation.JointName
let chains: [[Joint]] = [
    [.wrist,.thumbCMC,.thumbMP,.thumbIP,.thumbTip],
    [.wrist,.indexMCP,.indexPIP,.indexDIP,.indexTip],
    [.wrist,.middleMCP,.middlePIP,.middleDIP,.middleTip],
    [.wrist,.ringMCP,.ringPIP,.ringDIP,.ringTip],
    [.wrist,.littleMCP,.littlePIP,.littleDIP,.littleTip],
    [.indexMCP,.middleMCP,.ringMCP,.littleMCP]
]

struct Hand {
    var side: VNChirality
    let points: [Joint:CGPoint]
    var confidence: [Joint:Float] = [:]
    var trackID = 0
    var palmSize: CGFloat = 0
    func label(_ swap: Bool) -> String {
        switch side {
        case .left: return swap ? "RIGHT" : "LEFT"
        case .right: return swap ? "LEFT" : "RIGHT"
        default: return "UNCERTAIN"
        }
    }
}

func mirrored(_ p: CGPoint, in rect: CGRect) -> CGPoint {
    CGPoint(x: rect.maxX - p.x * rect.width, y: rect.minY + p.y * rect.height)
}
