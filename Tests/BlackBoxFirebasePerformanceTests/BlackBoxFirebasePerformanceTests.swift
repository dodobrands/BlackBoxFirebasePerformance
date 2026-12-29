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

extension BlackBoxFirebasePerformanceTests {
    private func startTrace(_ message: StaticString, userInfo: BBUserInfo? = nil) throws -> Trace {
        let logger = FirebasePerformanceLogger(levels: .allCases)
        let event = BlackBox.StartEvent(message, userInfo: userInfo)
        logger.logStart(event)

        return try XCTUnwrap(logger.traces.read { $0[event.id] })
    }
}

#endif
