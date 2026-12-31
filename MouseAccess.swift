import Foundation

// Only the current process's event-posting preflight authorizes control.
// A prior build can have the same name and an enabled switch in Settings.
enum MouseAccess:Equatable {
    case idle, blocked, returnToApp, controlling

    func checked(granted:Bool, foreground:Bool, ready:Bool) -> MouseAccess {
        guard ready else { return .idle }
        switch self {
        case .idle: return .idle
        case .controlling: return granted ? .controlling : .idle
        case .blocked, .returnToApp:
            guard granted else { return .blocked }
            return foreground ? .controlling : .returnToApp
        }
    }

    var pending:Bool { self == .blocked || self == .returnToApp }
    var prefix:String {
        switch self {
        case .blocked: return "Mouse access required • "
        case .returnToApp: return "Return to Hand Lens to start • "
        case .idle, .controlling: return ""
        }
    }
}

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
