import AppKit
import Vision

func testPreview() {
    // Exercise actual submission with a generated buffer and a counting converter.
    // A nil result also verifies that conversion failure frees the slot.
    let worker = DispatchQueue(label:"test.preview")
    var conversions = 0
    let injected = Preview(queue:worker) { _ in conversions += 1; return nil }
    var buffer:CVPixelBuffer?
    precondition(CVPixelBufferCreate(nil,64,48,kCVPixelFormatType_32BGRA,nil,&buffer) == kCVReturnSuccess)
    for mode in PowerMode.allCases {
        injected.configure(true,mode:mode)
        let before = conversions
        injected.submit(buffer!,time:ProcessInfo.processInfo.systemUptime)
        worker.sync {}
        precondition(conversions == before+1)
        worker.suspend()
        injected.configure(true,mode:mode)
        injected.submit(buffer!,time:ProcessInfo.processInfo.systemUptime)
        injected.configure(false,mode:mode)
        worker.resume()
        worker.sync {}
        for _ in 0..<50 { injected.submit(buffer!,time:ProcessInfo.processInfo.systemUptime) }
        worker.sync {}
        precondition(conversions == before+1)
    }
    print("Injected converter calls: 3 visible, 0 hidden, 0 invalidated")
    let preview = Preview()
    for mode in PowerMode.allCases {
        for fps in [30,60] {
            var totals = [Int]()
            for visible in [true,false] {
                preview.configure(visible,mode:mode)
                var count = 0
                for i in 0..<(fps*60) {
                    let time = Double(i)/Double(fps)
                    if let ticket = preview.reserve(time) {
                        precondition(preview.valid(ticket))
                        count += 1
                        preview.finish()
                    }
                }
                precondition(count == (visible ? min(fps,Int(mode.fps))*60 : 0))
                totals.append(count)
            }
            print(mode.label,fps,"FPS simulated minute visible/hidden preview slots",totals)
        }
    }
    for mask in 0..<16 {
        let allowed = PreviewPlan.visible(mask&1 != 0,running:mask&2 != 0,minimized:mask&4 != 0,exposed:mask&8 != 0)
        precondition(allowed == (mask == 11))
    }
    preview.configure(true,mode:.balanced)
    let old = preview.reserve(0)!
    precondition(preview.reserve(1) == nil)
    preview.configure(false,mode:.balanced)
    preview.configure(true,mode:.high)
    precondition(!preview.valid(old))
    preview.finish()
    precondition(preview.reserve(0.01) != nil)
    preview.finish()
    var events = [CGEventType]()
    let driver = HandMouse(cursor:{CGPoint(x:50,y:50)},screens:{[CGRect(x:0,y:0,width:500,height:400)]},
                           send:{events.append($0.type)})
    driver.update(hold:true,delta:.zero,width:1280,time:0)
    for mode in PowerMode.allCases {
        preview.configure(false,mode:mode)
        driver.update(hold:true,delta:CGPoint(x:12,y:0),width:1280,time:0.1)
        precondition(driver.dragging)
    }
    driver.release()
    driver.release()
    precondition(events == [.leftMouseDown,.leftMouseDragged,.leftMouseDragged,.leftMouseDragged,.leftMouseUp])
    print("Preview visibility, stale tickets, bounded queue, mode changes and drag release passed")
}
