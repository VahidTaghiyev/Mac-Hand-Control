import AppKit
import ApplicationServices
import Vision
import AVFoundation
import CoreImage

final class Display: NSView {
    var nose: FaceInput?
    var blinking = false
    var faceBox: CGRect?
    var faceColor = NSColor.systemTeal
    var frameImage: CGImage?
    var hands = [Hand]()
    var swap = false
    var gripping = false
    var holding = false
    var pointing = false
    var message = "Waiting for camera access…"
    override func draw(_ dirtyRect: NSRect) {
        NSColor(white: 0.055, alpha: 1).setFill()
        bounds.fill()
        guard let image = frameImage, let ctx = NSGraphicsContext.current?.cgContext else {
            let text = NSAttributedString(string: message, attributes: [
                .foregroundColor:NSColor.white, .font:NSFont.systemFont(ofSize:16,weight:.medium)])
            text.draw(at: CGPoint(x:bounds.midX-text.size().width/2,y:bounds.midY-10))
            return
        }
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let scale = min(bounds.width/w,bounds.height/h)
        let rect = CGRect(x:bounds.midX-w*scale/2,y:bounds.midY-h*scale/2,width:w*scale,height:h*scale)
        ctx.saveGState()
        ctx.translateBy(x:bounds.width,y:0)
        ctx.scaleBy(x:-1,y:1)
        ctx.draw(image,in:rect)
        Metrics.shared.record("preview")
        ctx.restoreGState()
        if let box = faceBox {
            let origin = mirrored(CGPoint(x:box.maxX,y:box.minY),in:rect)
            let region = CGRect(origin:origin,size:CGSize(width:box.width*rect.width,height:box.height*rect.height))
            let outline = NSBezierPath(roundedRect:region,xRadius:16,yRadius:16)
            faceColor.setStroke()
            outline.lineWidth = 2.5
            outline.stroke()
        }
        if let nose {
            func project(_ p:CGPoint) -> CGPoint {
                CGPoint(x:rect.minX+p.x*scale,y:rect.maxY-p.y*scale)
            }
            let tip = project(nose.tip)
            let color: NSColor = blinking ? .systemOrange : .cyan
            color.setFill()
            for eye in nose.eyes {
                let point = project(eye)
                NSBezierPath(ovalIn:CGRect(x:point.x-1.8,y:point.y-1.8,width:3.6,height:3.6)).fill()
            }
            let circle = NSBezierPath(ovalIn:CGRect(x:tip.x-7,y:tip.y-7,width:14,height:14))
            NSColor.black.setStroke()
            circle.lineWidth = 4
            circle.stroke()
            color.setStroke()
            circle.lineWidth = 2.5
            circle.stroke()
            NSBezierPath(ovalIn:CGRect(x:tip.x-2,y:tip.y-2,width:4,height:4)).fill()
        }
        var labels = [CGRect]()
        for hand in hands {
            let name = hand.label(swap)
            let color: NSColor = name == "LEFT" ? .init(red:0.24,green:1,blue:0.81,alpha:1) :
                name == "RIGHT" ? .init(red:1,green:0.71,blue:0.24,alpha:1) : .white
            let pts = hand.points.mapValues { mirrored($0,in:rect) }
            let path = NSBezierPath()
            for row in chains {
                for (a,b) in zip(row,row.dropFirst()) {
                    if let p = pts[a], let q = pts[b] { path.move(to:p); path.line(to:q) }
                }
            }
            NSColor.black.withAlphaComponent(0.6).setStroke()
            path.lineWidth = 5
            path.stroke()
            color.setStroke()
            path.lineWidth = 2.5
            path.stroke()
            var box = CGRect.null
            for p in pts.values {
                let circle = NSBezierPath(ovalIn:CGRect(x:p.x-4,y:p.y-4,width:8,height:8))
                color.setFill()
                circle.fill()
                NSColor.black.setStroke()
                circle.stroke()
                box = box.union(circle.bounds)
            }
            let activeTip = (gripping && name == "RIGHT") || (holding && name == "LEFT")
            let useIndex = name == "RIGHT" && pointing
            if activeTip, let b = pts[.indexTip], let a = useIndex ? pts[.indexTip] : pts[.thumbTip] {
                let mid = CGPoint(x:(a.x+b.x)/2,y:(a.y+b.y)/2)
                let radius = max(11,distance(a,b)/2+6)
                let ring = NSBezierPath(ovalIn:CGRect(x:mid.x-radius,y:mid.y-radius,width:radius*2,height:radius*2))
                NSColor.black.setStroke()
                ring.lineWidth = 5
                ring.stroke()
                color.setStroke()
                ring.lineWidth = 3
                ring.stroke()
            }
            let badgeText = holding && name == "LEFT" ? "LEFT  •  HOLD" : name
            let title = NSAttributedString(string:badgeText,attributes:[
                .foregroundColor:NSColor.black,.font:NSFont.systemFont(ofSize:17,weight:.heavy)])
            let width = title.size().width+28
            var badge = CGRect(x:max(rect.minX+5,min(box.midX-width/2,rect.maxX-width-5)),
                               y:min(rect.maxY-40,box.maxY+10),width:width,height:34)
            if labels.contains(where: { $0.intersects(badge) }) {
                badge.origin.y = max(rect.minY+5,box.minY-44)
            }
            labels.append(badge)
            color.setFill()
            NSBezierPath(roundedRect:badge,xRadius:10,yRadius:10).fill()
            title.draw(at:CGPoint(x:badge.minX+14,y:badge.midY-title.size().height/2))
        }
    }
}
