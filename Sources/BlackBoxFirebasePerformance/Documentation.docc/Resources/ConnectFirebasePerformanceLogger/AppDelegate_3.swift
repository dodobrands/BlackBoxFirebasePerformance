import BlackBox
import BlackBoxFirebasePerformance
import FirebaseCore
import UIKit

@main
class AppDelegate: UIResponder, UIApplicationDelegate {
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
