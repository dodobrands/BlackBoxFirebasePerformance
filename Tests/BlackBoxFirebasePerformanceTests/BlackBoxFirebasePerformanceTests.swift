//
//  BlackBoxFirebasePerformanceTests.swift
//  BlackBoxFirebaseTests
//
//  Created by Алексей Берёзка on 30.03.2021.
//

#if (os(iOS) || os(tvOS)) && !targetEnvironment(macCatalyst)

import XCTest
import BlackBox
import FirebaseCore
import FirebasePerformance
@testable import BlackBoxFirebasePerformance

class BlackBoxFirebasePerformanceTests: XCTestCase {
    override class func setUp() {
        super.setUp()
        guard FirebaseApp.app() == nil else { return }

        let options = FirebaseOptions(googleAppID: "1:1234567890:ios:1234567890abcdef", gcmSenderID: "1234567890")
        options.apiKey = "A" + String(repeating: "0", count: 38)
        options.projectID = "test"
        FirebaseApp.configure(options: options)
    }

    // MARK: - Trace name

    func test_shortTraceName_isNotChanged() throws {
        let trace = try startTrace("Message")

        XCTAssertEqual(trace.name, "[BlackBoxFirebasePerformanceTests.BlackBoxFirebasePerformanceTests] Message")
    }

    func test_longTraceName_isTruncatedToFirebaseLimit() throws {
        let trace = try startTrace("Message that makes the whole trace name longer than one hundred characters")

        XCTAssertEqual(trace.name.utf16.count, 100)
        XCTAssertTrue(trace.name.hasPrefix("[BlackBoxFirebasePerformanceTests.BlackBoxFirebasePerformanceTests] Message that"))
    }

    func test_longTraceNameWithEmoji_isTruncatedByWholeCharacters() throws {
        // Firebase counts UTF-16 units: each of these emojis takes 11
        let trace = try startTrace("👨‍👩‍👧‍👦👨‍👩‍👧‍👦👨‍👩‍👧‍👦👨‍👩‍👧‍👦👨‍👩‍👧‍👦")

        XCTAssertTrue(trace.name.hasSuffix("] 👨‍👩‍👧‍👦👨‍👩‍👧‍👦"), trace.name)
    }

    // MARK: - Levels

    func test_startEventOfOtherLevel_doesNotStartTrace() {
        let logger = FirebasePerformanceLogger(levels: [.error])

        logger.logStart(BlackBox.StartEvent("Message", level: .debug))

        XCTAssertTrue(logger.traces.read { $0.isEmpty })
    }

    func test_onlyEventsOfGivenLevels_incrementParentMetric() throws {
        let logger = FirebasePerformanceLogger(levels: [.info])
        let parent = BlackBox.StartEvent("Parent", level: .info)
        logger.logStart(parent)
        let trace = try XCTUnwrap(logger.traces.read { $0[parent.id] })

        let error = BlackBox.ErrorEvent(error: CancellationError(), parentEvent: parent)
        logger.log(BlackBox.GenericEvent("Debug", level: .debug, parentEvent: parent))
        logger.log(BlackBox.GenericEvent("Info", level: .info, parentEvent: parent))
        logger.log(error)
        logger.logStart(BlackBox.StartEvent("Debug", level: .debug, parentEvent: parent))
        logger.logStart(BlackBox.StartEvent("Info", level: .info, parentEvent: parent))

        XCTAssertEqual(trace.valueForMetric("Debug"), 0)
        XCTAssertEqual(trace.valueForMetric("Info"), 1)
        XCTAssertEqual(trace.valueForMetric(error.message), 0)
        XCTAssertEqual(trace.valueForMetric("Start: Debug"), 0)
        XCTAssertEqual(trace.valueForMetric("Start: Info"), 1)
    }

    func test_endEventOfOtherLevel_stopsTrace() throws {
        let logger = FirebasePerformanceLogger(levels: [.info])
        let start = BlackBox.StartEvent("Message", level: .info)
        logger.logStart(start)
        let trace = try XCTUnwrap(logger.traces.read { $0[start.id] })

        logger.logEnd(BlackBox.EndEvent(startEvent: start, level: .error))

        // Firebase ignores metrics of a stopped trace
        trace.incrementMetric("After stop", by: 1)
        XCTAssertEqual(trace.valueForMetric("After stop"), 0)
        XCTAssertTrue(logger.traces.read { $0.isEmpty })
    }
    
    // MARK: - Metrics
    
    func test_unsignedValueAboveInt64_isSentAsAttribute() throws {
        let trace = try startTrace("Message", userInfo: ["big": UInt.max, "small": UInt(1)])
        
        XCTAssertEqual(trace.value(forAttribute: "big"), "18446744073709551615")
        XCTAssertEqual(trace.valueForMetric("small"), 1)
    }
}

#if compiler(>=6.4)
// MARK: - Spans
extension BlackBoxFirebasePerformanceTests {
    func test_eventsInsideSpan_incrementItsMetrics() throws {
        let logger = FirebasePerformanceLogger(levels: .allCases)
        
        try withLoggers([logger]) {
            try withSpan("Span") {
                let trace = try onlyTrace(of: logger)
                let error = BlackBox.ErrorEvent(error: CancellationError())
                logger.log(BlackBox.GenericEvent("Event"))
                logger.log(error)
                
                XCTAssertEqual(trace.valueForMetric("Event"), 1)
                XCTAssertEqual(trace.valueForMetric(error.message), 1)
            }
        }
    }
    
    func test_nestedSpan_incrementsParentMetricAndHasItsOwnTrace() throws {
        let logger = FirebasePerformanceLogger(levels: .allCases)
        
        try withLoggers([logger]) {
            try withSpan("Outer") {
                let outer = try onlyTrace(of: logger)
                
                withSpan("Inner") {
                    XCTAssertEqual(logger.traces.read { $0.count }, 2)
                    logger.log(BlackBox.GenericEvent("Event"))
                }
                
                XCTAssertEqual(outer.valueForMetric("Start: Inner"), 1)
                XCTAssertEqual(outer.valueForMetric("Event"), 0)
            }
        }
        
        XCTAssertTrue(logger.traces.read { $0.isEmpty })
    }
    
    func test_eventWithParentInsideItsSpan_isCountedOnce() throws {
        let logger = FirebasePerformanceLogger(levels: .allCases)
        let parent = BlackBox.StartEvent("Span")
        logger.logStart(parent)
        let trace = try onlyTrace(of: logger)
        
        logger.log(BlackBox.GenericEvent("Event", parentEvent: parent, trace: parent.trace))
        
        XCTAssertEqual(trace.valueForMetric("Event"), 1)
    }
    
    func test_eventWithParentInsideOtherSpan_isCountedForParentOnly() throws {
        let logger = FirebasePerformanceLogger(levels: .allCases)
        let parent = BlackBox.StartEvent("Parent")
        logger.logStart(parent)
        let parentTrace = try onlyTrace(of: logger)
        let span = BlackBox.StartEvent("Span")
        logger.logStart(span)
        let spanTrace = try XCTUnwrap(logger.traces.read { $0[span.id] })
        
        logger.log(BlackBox.GenericEvent("Event", parentEvent: parent, trace: span.trace))
        
        XCTAssertEqual(parentTrace.valueForMetric("Event"), 1)
        XCTAssertEqual(spanTrace.valueForMetric("Event"), 0)
    }
    
    func test_onlyEventsOfGivenLevels_incrementSpanMetric() throws {
        let logger = FirebasePerformanceLogger(levels: [.info])
        
        try withLoggers([logger]) {
            try withSpan("Span", level: .info) {
                let trace = try onlyTrace(of: logger)
                logger.log(BlackBox.GenericEvent("Debug", level: .debug))
                logger.log(BlackBox.GenericEvent("Info", level: .info))
                withSpan("Nested", level: .debug) {}
                
                XCTAssertEqual(trace.valueForMetric("Debug"), 0)
                XCTAssertEqual(trace.valueForMetric("Info"), 1)
                XCTAssertEqual(trace.valueForMetric("Start: Nested"), 0)
            }
        }
    }
    
    func test_eventWithEndedParentInsideSpan_isCountedForSpan() throws {
        let logger = FirebasePerformanceLogger(levels: .allCases)
        let parent = BlackBox.StartEvent("Parent")
        logger.logStart(parent)
        logger.logEnd(BlackBox.EndEvent(startEvent: parent))
        let span = BlackBox.StartEvent("Span")
        logger.logStart(span)
        let trace = try onlyTrace(of: logger)
        
        logger.log(BlackBox.GenericEvent("Event", parentEvent: parent, trace: span.trace))
        
        XCTAssertEqual(trace.valueForMetric("Event"), 1)
    }
    
    func test_endedSpan_isNotStored() {
        let logger = FirebasePerformanceLogger(levels: .allCases)
        let start = BlackBox.StartEvent("Span")
        logger.logStart(start)
        XCTAssertEqual(logger.spanTraces.read { $0.count }, 1)
        
        logger.logEnd(BlackBox.EndEvent(startEvent: start))
        
        XCTAssertTrue(logger.spanTraces.read { $0.isEmpty })
    }
    
    func test_moreMetricsThanFirebaseLimit_doNotCrash() throws {
        let logger = FirebasePerformanceLogger(levels: .allCases)
        let start = BlackBox.StartEvent("Span")
        logger.logStart(start)
        let trace = try onlyTrace(of: logger)
        
        // Firebase documents up to 32 metrics per trace
        for index in 1...33 {
            logger.log(BlackBox.GenericEvent("Event \(index)", trace: start.trace))
        }
        logger.logEnd(BlackBox.EndEvent(startEvent: start))
        
        XCTAssertEqual(trace.valueForMetric("Event 33"), 1)
    }
    
    func test_spanOutcome_isSentAsAttribute() throws {
        XCTAssertEqual(try outcomeAttribute(.success), "success")
        XCTAssertEqual(try outcomeAttribute(.failure(URLError(.badURL))), "failure")
        XCTAssertEqual(try outcomeAttribute(.cancellation(CancellationError())), "cancellation")
        XCTAssertNil(try outcomeAttribute(nil))
    }
    
    func test_spanOutcome_doesNotReplaceUserAttributes() throws {
        XCTAssertEqual(try outcomeAttribute(.success, userInfo: ["outcome": "mine"]), "mine")
        
        let logger = FirebasePerformanceLogger(levels: .allCases)
        let start = BlackBox.StartEvent("Span", userInfo: ["a": "1", "b": "1", "c": "1", "d": "1"])
        logger.logStart(start)
        let trace = try onlyTrace(of: logger)
        logger.logEnd(BlackBox.EndEvent(startEvent: start, userInfo: ["e": "1"], outcome: .success))
        
        XCTAssertEqual(trace.attributes, ["a": "1", "b": "1", "c": "1", "d": "1", "e": "1"])
    }
    
    private func onlyTrace(of logger: FirebasePerformanceLogger) throws -> Trace {
        XCTAssertEqual(logger.traces.read { $0.count }, 1)
        return try XCTUnwrap(logger.traces.read { $0.values.first })
    }
    
    private func outcomeAttribute(_ outcome: BlackBox.EndEvent.Outcome?, userInfo: BBUserInfo? = nil) throws -> String? {
        let logger = FirebasePerformanceLogger(levels: .allCases)
        let start = BlackBox.StartEvent("Span", userInfo: userInfo)
        logger.logStart(start)
        let trace = try onlyTrace(of: logger)
        logger.logEnd(BlackBox.EndEvent(startEvent: start, outcome: outcome))
        
        return trace.value(forAttribute: "outcome")
    }
}
#endif

extension BlackBoxFirebasePerformanceTests {
    private func startTrace(_ message: StaticString, userInfo: BBUserInfo? = nil) throws -> Trace {
        let logger = FirebasePerformanceLogger(levels: .allCases)
        let event = BlackBox.StartEvent(message, userInfo: userInfo)
        logger.logStart(event)

        return try XCTUnwrap(logger.traces.read { $0[event.id] })
    }
}

#endif
