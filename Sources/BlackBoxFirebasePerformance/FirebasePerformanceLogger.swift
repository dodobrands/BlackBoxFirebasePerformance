//
//  FirebasePerformanceLogger.swift
//  DodoPizza
//
//  Created by Алексей Берёзка on 13.10.2021.
//  Copyright © 2021 Dodo Pizza. All rights reserved.
//

#if canImport(FirebasePerformance) && (os(iOS) || os(tvOS)) && !targetEnvironment(macCatalyst)

import Foundation
import BlackBox
import DBThreadSafe
import FirebasePerformance

/// Sends BlackBox measurements to Firebase Performance as custom traces
///
/// Works on iOS and tvOS only. On Mac Catalyst, macOS, watchOS and visionOS using it is a compile error.
///
/// > Warning: Call `FirebaseApp.configure()` before the first measurement. Otherwise Firebase raises an exception and the app crashes.
///
/// What becomes a trace, a metric or an attribute is described in the [README](https://github.com/dodobrands/BlackBoxFirebasePerformance#what-is-sent).
///
/// Logs, errors and nested spans inside [`withSpan`](https://dodobrands.github.io/BlackBox/documentation/blackbox/tracing) are counted in the metrics of its trace.
/// The metric is named after the message; for a nested span it is `Start: Name`.
///
/// If you measure with [`logStart`](https://dodobrands.github.io/BlackBox/documentation/blackbox/blackbox/logstart(_:userinfo:serviceinfo:level:category:parentevent:fileid:function:line:)) or its variants, pass the start to an event as [`parentEvent`](https://dodobrands.github.io/BlackBox/documentation/blackbox/blackbox/genericevent/parentevent):
/// ```swift
/// let start = BlackBox.debugStart("Load menu")
/// BlackBox.debug("Cache miss", parentEvent: start)
/// BlackBox.logEnd(start, userInfo: ["items": 42])
/// ```
/// This trace has the metric `Cache miss` equal to 1 and the metric `items` equal to 42.
///
/// An event with [`parentEvent`](https://dodobrands.github.io/BlackBox/documentation/blackbox/blackbox/genericevent/parentevent) is counted only in that trace, if it is still open. Otherwise it is counted in the span it is logged in.
///
/// A trace name is cut to 100 UTF-16 units, the limit of Firebase.
///
/// A measurement that never ends is never sent and stays in memory.
public class FirebasePerformanceLogger: BBLoggerProtocol {
    private let levels: [BBLogLevel]
    
    private(set) var traces = DBThreadSafeContainer([UUID: Trace]())
    
#if compiler(>=6.4) // Spans need BlackBox 6.2, which needs Swift 6.4
    let spanTraces = DBThreadSafeContainer([BlackBox.SpanID: Trace]())
#endif
    
    /// Creates a logger
    /// - Parameter levels: Levels of measurements to send and of events to count. A started trace ends whatever the level of its end.
    public init(levels: [BBLogLevel]) {
        self.levels = levels
    }
    
    public func log(_ event: BlackBox.ErrorEvent) {
        guard levels.contains(event.level) else { return }
        incrementMetricForParentEvent(of: event)
    }
    
    public func log(_ event: BlackBox.GenericEvent) {
        guard levels.contains(event.level) else { return }
        incrementMetricForParentEvent(of: event)
    }
    
    public func logStart(_ event: BlackBox.StartEvent) {
        guard levels.contains(event.level) else { return }
        let traceName = name(of: event, forMetric: false)
        guard let trace = Performance.startTrace(name: traceName) else { return }
        
        if let userInfo = event.userInfo {
            setMetricsOrAddAttributes(to: trace, from: userInfo)
        }
        incrementMetricForParentEvent(of: event)
        
        traces.write { $0[event.id] = trace }
#if compiler(>=6.4)
        if let spanID = event.trace?.spanID {
            spanTraces.write { $0[spanID] = trace }
        }
#endif
    }
    
    public func logEnd(_ event: BlackBox.EndEvent) {
        // No level check: a started trace must stop whatever the level of its end event
        let id = event.startEvent.id
        
        guard let trace = traces.read ({ $0[id] })  else { return }
        
        if let userInfo = event.userInfo {
            setMetricsOrAddAttributes(to: trace, from: userInfo)
        }
        
#if compiler(>=6.4)
        setOutcome(event.outcome, to: trace)
        if let spanID = event.startEvent.trace?.spanID {
            spanTraces.write { $0[spanID] = nil }
        }
#endif
        
        trace.stop()
        
        traces.write { $0[id] = nil }
    }
}

extension FirebasePerformanceLogger {
    func setMetricsOrAddAttributes(to trace: Trace, from userInfo: BBUserInfo) {
        userInfo.forEach { key, value in
            if let metric = Metric((key, value)) {
                trace.setValue(metric.value, forMetric: metric.name)
            } else if let attribute = Attribute((key, value)) {
                // https://firebase.google.com/docs/perf-mon/custom-code-traces?platform=ios
                trace.setValue(attribute.value, forAttribute: attribute.name)
            }
        }
    }
}

// MARK: - Attributes
extension FirebasePerformanceLogger {
    struct Attribute {
        let name: String
        let value: String
        
        init(name: String, value: String) {
            self.name = name
            self.value = value
        }
        
        init?(_ pair: (key: String, value: Any)) {
            let stringValue: String
            switch pair.value {
            case Optional<Any>.none:
                return nil
            case let value as String:
                stringValue = value
            case let value as Error:
                stringValue = String(reflecting: value)
            default:
                stringValue = String(describing: pair.value)
            }
            
            self.init(name: pair.key, value: stringValue)
        }
    }
}

#if compiler(>=6.4)
// MARK: - Outcome
extension FirebasePerformanceLogger {
    /// Set after user attributes, so it never takes their place: Firebase drops attributes above its limit of five
    private func setOutcome(_ outcome: BlackBox.EndEvent.Outcome?, to trace: Trace) {
        let name = "outcome"
        guard let outcome, trace.value(forAttribute: name) == nil else { return }
        
        let value = switch outcome {
        case .success: "success"
        case .failure: "failure"
        case .cancellation: "cancellation"
        }
        trace.setValue(value, forAttribute: name)
    }
}
#endif

// MARK: - Metrics
extension FirebasePerformanceLogger {
    struct Metric {
        let name: String
        let value: Int64
        
        init(name: String, value: Int64) {
            self.name = name
            self.value = value
        }
        
        init?(_ pair: (key: String, value: Any)) {
            let intValue: Int64
            switch pair.value {
            case let value as Int:
                intValue = Int64(value)
            case let value as UInt:
                // A value that doesn't fit is sent as an attribute
                guard let value = Int64(exactly: value) else { return nil }
                intValue = value
            default:
                return nil
            }
            
            self.init(name: pair.key, value: intValue)
        }
    }
}
 
// MARK: Parent Event Metrics
extension FirebasePerformanceLogger {
    private func incrementMetricForParentEvent(of event: BlackBox.GenericEvent) {
        guard let trace = parentTrace(of: event) else { return }
        
        let metricName = name(of: event, forMetric: true)
        
        trace.incrementMetric(metricName, by: 1)
    }
    
    /// Trace of the parent event or, without one, of the span the event was created in
    private func parentTrace(of event: BlackBox.GenericEvent) -> Trace? {
        if let parentEvent = event.parentEvent, let trace = traces.read({ $0[parentEvent.id] }) {
            return trace
        }
        
#if compiler(>=6.4)
        // Start event holds its own span
        let spanID = event is BlackBox.StartEvent ? event.trace?.parentSpanID : event.trace?.spanID
        guard let spanID else { return nil }
        return spanTraces.read { $0[spanID] }
#else
        return nil
#endif
    }
    
    private func name(of event: BlackBox.GenericEvent, forMetric: Bool) -> String {
        let message: String
        switch event {
        case let start as BlackBox.StartEvent:
            message = forMetric ? start.message : start.rawMessage.description
        case let start as BlackBox.EndEvent:
            message = forMetric ? start.message : start.rawMessage.description
        default:
            message = event.message
        }
        
        let name: String
        if forMetric {
            // Message
            name = message
        } else {
            // [TargetName.ClassName] Message
            let source = [event.source.module, event.source.filename].joined(separator: ".")
            name = truncatedToTraceNameLimit("[\(source)] \(message)")
        }
        
        return name
    }
    
    /// Firebase raises an exception for a trace name longer than 100 UTF-16 units
    private func truncatedToTraceNameLimit(_ name: String) -> String {
        let limit = 100
        var truncated = name.prefix(limit)
        while truncated.utf16.count > limit {
            truncated.removeLast()
        }
        return String(truncated)
    }
}

#else

import BlackBox

@available(*, unavailable, message: "FirebasePerformanceLogger is only available on iOS and tvOS when Firebase Performance SDK is present.")
public final class FirebasePerformanceLogger: BBLoggerProtocol {
    public init(levels: [BBLogLevel]) {}
    
    public func log(_ event: BlackBox.ErrorEvent) {}
    public func log(_ event: BlackBox.GenericEvent) {}
    public func logStart(_ event: BlackBox.StartEvent) {}
    public func logEnd(_ event: BlackBox.EndEvent) {}
}

#endif
