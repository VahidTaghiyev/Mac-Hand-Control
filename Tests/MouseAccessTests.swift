import AppKit
import Vision

func testMouseAccess() {
    func update(_ state:MouseAccess,_ granted:Bool,_ foreground:Bool = true,_ ready:Bool = true) -> MouseAccess {
        state.checked(granted:granted,foreground:foreground,ready:ready)
    }
    precondition(update(.idle,true) == .idle)
    precondition(update(.blocked,false) == .blocked)
    precondition(update(.blocked,true,false) == .returnToApp)
    precondition(update(.returnToApp,false) == .blocked)
    precondition(update(.returnToApp,true) == .controlling)
    precondition(update(.blocked,true) == .controlling)
    precondition(update(.controlling,true,false) == .controlling)
    precondition(update(.controlling,false) == .idle)
    precondition(update(.blocked,true,true,false) == .idle)
    precondition(update(.controlling,true,true,false) == .idle)
    print("Mouse access: denied, reauthorization, return to app, cancellation, background use and revocation passed")
}
