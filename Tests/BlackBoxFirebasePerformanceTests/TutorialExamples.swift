#if (os(iOS) || os(tvOS)) && !targetEnvironment(macCatalyst)
import BlackBox
import BlackBoxFirebasePerformance
import FirebaseCore
import UIKit

// Final code of the ConnectFirebasePerformanceLogger tutorial, without `@main`.
// It is compiled here to notice when an API change breaks it, and is never run.

private class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        FirebaseApp.configure()
        BlackBox.instance = BlackBox(
            loggers: BlackBox.defaultLoggers + [
                FirebasePerformanceLogger(levels: [.info, .warning, .error])
            ]
        )
        return true
    }
}

#if compiler(>=6.4) // withSpan needs BlackBox 6.2, which needs Swift 6.4
private struct MenuParser {
    func parse() {
        withSpan("Parse menu", userInfo: ["items": 42, "source": "cache"], level: .info) {
            BlackBox.debug("Cache miss")
            // Your code that parses the menu
        }
    }
}
#endif
#endif
