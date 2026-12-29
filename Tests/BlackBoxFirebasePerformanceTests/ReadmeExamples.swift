#if (os(iOS) || os(tvOS)) && !targetEnvironment(macCatalyst)
import BlackBox
import BlackBoxFirebasePerformance

// Code of the README and of the FirebasePerformanceLogger comment.
// It is compiled here to notice when an API change breaks them, and is never run.

private func setUp() {
    BlackBox.instance = BlackBox(
        loggers: BlackBox.defaultLoggers + [
            FirebasePerformanceLogger(levels: .allCases)
        ]
    )
}

#if compiler(>=6.4) // withSpan needs BlackBox 6.2, which needs Swift 6.4
private func measure(parseMenu: () -> Void) {
    withSpan("Parse menu", userInfo: ["items": 42, "source": "cache"]) {
        parseMenu()
    }
}
#endif

private func measureWithoutSpan(parseMenu: () -> Void) {
    let start = BlackBox.debugStart("Parse menu", userInfo: ["items": 42, "source": "cache"])
    parseMenu()
    BlackBox.logEnd(start)
}

private func countEvents() {
    let start = BlackBox.debugStart("Load menu")
    BlackBox.debug("Cache miss", parentEvent: start)
    BlackBox.logEnd(start, userInfo: ["items": 42])
}
#endif
