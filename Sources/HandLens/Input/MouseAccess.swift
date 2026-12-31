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
