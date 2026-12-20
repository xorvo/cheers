import Darwin
import Foundation

if Bundle.main.bundleIdentifier == MenuLauncher.identifier { MenuLauncher.run() }

// When the user clicks a notification after the sending process exited,
// macOS relaunches cheers.app with no arguments from launchd. Route that
// launch to the click handler; everything else goes through the CLI.
if CommandLine.arguments.count == 1 && getppid() == 1 && isatty(STDIN_FILENO) == 0 {
    ClickHandler.runAndExit()
}

Cheers.main()
