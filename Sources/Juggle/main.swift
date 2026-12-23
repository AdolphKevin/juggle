import AppKit

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
#if SELFTEST
SelfTest.start(delegate)
#endif
app.run()
