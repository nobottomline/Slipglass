import AppKit

let application = NSApplication.shared
#if SETUP_CHECK
  if CommandLine.arguments.contains("--probe-shortcuts") { probeShortcuts() }
#endif
let delegate = Assistant()
application.delegate = delegate
application.run()
