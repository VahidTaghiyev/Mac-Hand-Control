import AppKit

if CommandLine.arguments.contains("--self-test") {
    runSelfTests()
    exit(0)
}

let application = NSApplication.shared
let delegate = App()
application.setActivationPolicy(.regular)
application.delegate = delegate
application.run()
