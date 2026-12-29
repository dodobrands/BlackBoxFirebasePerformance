# BlackBoxFirebasePerformance

[![Swift versions](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Fdodobrands%2FBlackBoxFirebasePerformance%2Fbadge%3Ftype%3Dswift-versions)](https://swiftpackageindex.com/dodobrands/BlackBoxFirebasePerformance)

Sends time measurements made with [BlackBox](https://github.com/dodobrands/BlackBox) to Firebase Performance Monitoring. BlackBox is a logging library that passes each log and measurement to the destinations you connect; this package is one of them.

**Works on iOS and tvOS only.** On macOS, Mac Catalyst, watchOS and visionOS the package builds, but using `FirebasePerformanceLogger` is a compile error.

## Install

Requires iOS 15 or tvOS 15, and Xcode 26.2 or later. `withSpan` needs BlackBox 6.2, which requires Xcode 27.

1. [Add Firebase to your app](https://firebase.google.com/docs/ios/setup), including `GoogleService-Info.plist`.
2. In Xcode, choose File > Add Package Dependencies, enter `https://github.com/dodobrands/BlackBoxFirebasePerformance` and add the `BlackBoxFirebasePerformance` product to your app target.

In `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/dodobrands/BlackBoxFirebasePerformance", from: "7.1.0")
],
targets: [
    .target(
        name: "YourTarget",
        dependencies: [
            .product(name: "BlackBoxFirebasePerformance", package: "BlackBoxFirebasePerformance")
        ]
    )
]
```

## Set up

Your app calls `FirebaseApp.configure()` once at launch, in `application(_:didFinishLaunchingWithOptions:)`. In SwiftUI it is the same method, in the app delegate that the Firebase guide has you create. If you followed the guide, the call is already there. Do not add another, a second call crashes the app. Set up BlackBox right after it:

```swift
BlackBox.instance = BlackBox(
    loggers: BlackBox.defaultLoggers + [
        FirebasePerformanceLogger(levels: .allCases)
    ]
)
```

The file needs `import BlackBox` and `import BlackBoxFirebasePerformance`.

If you connect several loggers, put them all in this list: a new `BlackBox.instance` replaces the previous one.

`levels` selects by level which measurements become traces and which events are counted in them. `withSpan` uses the `debug` level unless you set another. Without `.debug` in `levels` such measurements are not sent, and events inside them are not counted, even in an outer measurement.

> [!WARNING]
> Keep this order: `FirebaseApp.configure()`, then `BlackBox.instance`. With this logger connected, a measurement that starts before `configure()` crashes the app.

## Check that it works

```swift
withSpan("Parse menu", userInfo: ["items": 42, "source": "cache"]) {
    parseMenu()
}
```

With an Xcode older than 27, measure with `logStart` and `logEnd`:

```swift
let start = BlackBox.debugStart("Parse menu", userInfo: ["items": 42, "source": "cache"])
parseMenu()
BlackBox.logEnd(start)
```

Add the launch argument `-FIRDebugEnabled` and run the app. The Xcode console shows a line with `Logging trace metric` and the trace name, `[YourApp.MenuParser] Parse menu`. `YourApp` is the module and `MenuParser` is the file where you call `withSpan`. Firebase remembers this argument: to turn the debug output off, run the app once with `-FIRDebugDisabled`.

In the Firebase console the trace is in Performance, under Custom traces. By [Firebase's guide](https://firebase.google.com/docs/perf-mon/get-started-ios), the first data appears within a few minutes.

## What is sent

| In BlackBox | In Firebase |
| --- | --- |
| `withSpan`, or `logStart` with `logEnd` | Custom trace named `[Module.File] Name` |
| `Int` and `UInt` values of the measurement's `userInfo` | Metrics of the trace |
| Other values of the measurement's `userInfo` | Attributes of the trace, as text |
| Log or error inside `withSpan` | Metric of the span's trace, named after the message and increased by 1 |
| `withSpan` inside another `withSpan` | A trace of its own, and the metric `Start: Name` in the outer trace |
| How `withSpan` finished | Attribute `outcome` of the trace: `success`, `failure` or `cancellation` |

Logs outside of measurements are not sent. If you measure with `logStart` and `logEnd`, pass the result of `logStart` to a log as `parentEvent` to count it.

To send errors, use [BlackBoxFirebaseCrashlytics](https://github.com/dodobrands/BlackBoxFirebaseCrashlytics).

## Limits

- The trace name, `[Module.File]` prefix included, is cut to 100 characters, so put the distinguishing words first. Names with the same first 100 characters become one trace.
- A trace can record up to 32 metrics, duration included. Each different message inside a span takes one.
- With BlackBox 6.3, the message of a system error, such as `URLError`, includes its text in the language of the app, so the same error can become several metrics.
- A trace holds five attributes, and `outcome` takes one of them. If you pass five or set `outcome` yourself, your values stay and the outcome of `withSpan` is not sent. If you pass more than five, random ones are lost.
- Names of metrics and attributes and values of attributes have limits too. What doesn't fit is dropped, for example an attribute with a space in its name: see [custom code traces](https://firebase.google.com/docs/perf-mon/custom-code-traces?platform=ios).
- Names and `userInfo` of measurements and messages of the logs and errors counted in them leave the device. Do not put personal data in them. What Firebase collects itself is described in its [privacy documentation](https://firebase.google.com/docs/ios/app-store-data-collection).

[Documentation](https://dodobrands.github.io/BlackBoxFirebasePerformance/documentation/blackboxfirebaseperformance)
