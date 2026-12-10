//
//  SplitClientTests.swift
//  SplitTests
//
//  Created by Javier Avrudsky on 10/04/2024.
//  Copyright © 2024 Split. All rights reserved.
//

import Foundation
import XCTest
@testable import Split

class SplitClientTests: XCTestCase {

    var client: SplitClient!
    let key = Key(matchingKey: "key1")
    var treatmentManager: TreatmentManager!
    var apiFacade: SplitApiFacade!
    var storageContainer: SplitStorageContainer!
    var eventsManager: SplitEventsManagerMock!
    var eventsTracker: EventsTrackerStub!
    var clientManager: ClientManagerMock!
    let events: [SplitEvent] = [.sdkReadyFromCache, .sdkReady, .sdkUpdated, .sdkReadyTimedOut]

    override func setUp() {
        storageContainer = TestingHelper.createStorageContainer()
        eventsManager = SplitEventsManagerMock()
        clientManager = ClientManagerMock()
        treatmentManager = TreatmentManagerMock()
        apiFacade = TestingHelper.createApiFacade()
        let config = SplitClientConfig()
        config.logLevel = .verbose
        eventsTracker = EventsTrackerStub()

        client = DefaultSplitClient(config: config, key: key,
                                    treatmentManager: treatmentManager, apiFacade: apiFacade,
                                    storageContainer: storageContainer,
                                    eventsManager: eventsManager,
                                    eventsTracker: eventsTracker, clientManager: clientManager)
    }

    func testOnMain() {
        for event in events {
            client.on(event: event, execute: { print("exec")})
        }

        for event in events {
            guard let task = eventsManager.registeredEvents.first(where: { $0.key.type == event })?.value else {
                XCTAssertTrue(false)
                continue
            }

            XCTAssertEqual(false, task.runInBackground)
            XCTAssertNil(task.takeQueue())
        }
    }

    func testOnBg() {
        for event in events {
            client.on(event: event, runInBackground: true, execute: { print("exec")})
        }

        for event in events {
            guard let task = eventsManager.registeredEvents.first(where: { $0.key.type == event })?.value else {
                XCTAssertTrue(false)
                continue
            }

            XCTAssertEqual(true, task.runInBackground)
            XCTAssertNil(task.takeQueue())
        }
    }

    func testOnQueue() {
        for event in events {
            client.on(event: event, queue: DispatchQueue(label: "queue1"), execute: { print("exec")})
        }

        for event in events {
            guard let task = eventsManager.registeredEvents.first(where: { $0.key.type == event })?.value else {
                XCTAssertTrue(false)
                continue
            }

            XCTAssertEqual(true, task.runInBackground)
            XCTAssertNotNil(task.takeQueue())
        }
    }

    func testOnSdkReadyDoesNotExecuteCallbackForEventQueuedBeforeRegistration() {
        assertQueuedOneTimeEventDoesNotExecuteLateCallback(event: .sdkReady) { eventsManager in
            eventsManager.notifyInternalEvent(.mySegmentsUpdated)
            eventsManager.notifyInternalEvent(.myLargeSegmentsUpdated)
            eventsManager.notifyInternalEvent(.splitsUpdated)
        }
    }

    func testOnSdkReadyTimedOutDoesNotExecuteCallbackForEventQueuedBeforeRegistration() {
        assertQueuedOneTimeEventDoesNotExecuteLateCallback(event: .sdkReadyTimedOut) { eventsManager in
            eventsManager.notifyInternalEvent(.sdkReadyTimeoutReached)
        }
    }

    func testAddEventListenerRegistersAllMetadataEvents() {
        let listener = SplitEventListenerAllEvents()
        client.addEventListener(listener: listener)

        let types = Set(eventsManager.registeredEvents.keys.map { $0.type })
        XCTAssertEqual(types, Set([.sdkReady, .sdkReadyFromCache, .sdkUpdated]))

        for event in types {
            guard let task = eventsManager.registeredEvents.first(where: { $0.key.type == event })?.value else {
                XCTFail("Expected task for \(event)")
                continue
            }

            XCTAssertTrue(task.runInBackground)
            XCTAssertNil(task.takeQueue())
        }
    }

    func testAddEventListenerRegistersOnlyImplementedCallbacks() {
        let listener = SplitEventListenerReadyOnly()
        client.addEventListener(listener: listener)

        let types = Set(eventsManager.registeredEvents.keys.map { $0.type })
        XCTAssertEqual(types, Set([.sdkReady]))
    }

    func testAddEventListenerCallsMultipleListenersOnSdkReady() {
        let config = SplitClientConfig()
        config.logLevel = .verbose
        let localEventsManager = DefaultSplitEventsManager(config: config, timeChecker: TimeChecker.forTesting())
        localEventsManager.start()

        let localClient = DefaultSplitClient(config: config, key: key,
                                             treatmentManager: treatmentManager, apiFacade: apiFacade,
                                             storageContainer: storageContainer,
                                             eventsManager: localEventsManager,
                                             eventsTracker: eventsTracker, clientManager: clientManager)

        let exp1 = XCTestExpectation(description: "listener 1 called")
        let exp2 = XCTestExpectation(description: "listener 2 called")

        let listener1 = SplitEventListenerReadyClosure(onReady: { exp1.fulfill() })
        let listener2 = SplitEventListenerReadyClosure(onReady: { exp2.fulfill() })

        localClient.addEventListener(listener: listener1)
        localClient.addEventListener(listener: listener2)

        localEventsManager.notifyInternalEvent(.mySegmentsUpdated)
        localEventsManager.notifyInternalEvent(.myLargeSegmentsUpdated)
        localEventsManager.notifyInternalEvent(.splitsUpdated)

        wait(for: [exp1, exp2], timeout: 3.0)
    }
    
    func testGetTreatmentWithEvaluationOptions() {
        testEvaluationOptionsPassedCorrectly(
            resetMock: { mock in
                mock.getTreatmentCalled = false
                mock.lastGetTreatmentEvaluationOptions = nil
            },
            callMethod: { options in
                _ = self.client.getTreatment("split1", attributes: nil, evaluationOptions: options)
            },
            verifyMethodCalled: { mock in
                return mock.getTreatmentCalled
            },
            getEvaluationOptions: { mock in
                return mock.lastGetTreatmentEvaluationOptions
            }
        )
    }
    
    func testGetTreatmentWithConfigAndEvaluationOptions() {
        testEvaluationOptionsPassedCorrectly(
            resetMock: { mock in
                mock.getTreatmentWithConfigCalled = false
                mock.lastGetTreatmentWithConfigEvaluationOptions = nil
            },
            callMethod: { options in
                _ = self.client.getTreatmentWithConfig("split1", attributes: nil, evaluationOptions: options)
            },
            verifyMethodCalled: { mock in
                return mock.getTreatmentWithConfigCalled
            },
            getEvaluationOptions: { mock in
                return mock.lastGetTreatmentWithConfigEvaluationOptions
            }
        )
    }
    
    func testGetTreatmentsWithEvaluationOptions() {
        testEvaluationOptionsPassedCorrectly(
            resetMock: { mock in
                mock.getTreatmentsCalled = false
                mock.lastGetTreatmentsEvaluationOptions = nil
            },
            callMethod: { options in
                _ = self.client.getTreatments(splits: ["split1", "split2"], attributes: nil, evaluationOptions: options)
            },
            verifyMethodCalled: { mock in
                return mock.getTreatmentsCalled
            },
            getEvaluationOptions: { mock in
                return mock.lastGetTreatmentsEvaluationOptions
            }
        )
    }
    
    func testGetTreatmentsWithConfigAndEvaluationOptions() {
        testEvaluationOptionsPassedCorrectly(
            resetMock: { mock in
                mock.getTreatmentsWithConfigCalled = false
                mock.lastGetTreatmentsWithConfigEvaluationOptions = nil
            },
            callMethod: { options in
                _ = self.client.getTreatmentsWithConfig(splits: ["split1", "split2"], attributes: nil, evaluationOptions: options)
            },
            verifyMethodCalled: { mock in
                return mock.getTreatmentsWithConfigCalled
            },
            getEvaluationOptions: { mock in
                return mock.lastGetTreatmentsWithConfigEvaluationOptions
            }
        )
    }
    
    func testGetTreatmentsByFlagSetWithEvaluationOptions() {
        testEvaluationOptionsPassedCorrectly(
            resetMock: { mock in
                mock.getTreatmentsByFlagSetCalled = false
                mock.lastGetTreatmentsByFlagSetEvaluationOptions = nil
            },
            callMethod: { options in
                _ = self.client.getTreatmentsByFlagSet("set1", attributes: nil, evaluationOptions: options)
            },
            verifyMethodCalled: { mock in
                return mock.getTreatmentsByFlagSetCalled
            },
            getEvaluationOptions: { mock in
                return mock.lastGetTreatmentsByFlagSetEvaluationOptions
            }
        )
    }
    
    func testGetTreatmentsByFlagSetsWithEvaluationOptions() {
        testEvaluationOptionsPassedCorrectly(
            resetMock: { mock in
                mock.getTreatmentsByFlagSetsCalled = false
                mock.lastGetTreatmentsByFlagSetsEvaluationOptions = nil
            },
            callMethod: { options in
                _ = self.client.getTreatmentsByFlagSets(["set1", "set2"], attributes: nil, evaluationOptions: options)
            },
            verifyMethodCalled: { mock in
                return mock.getTreatmentsByFlagSetsCalled
            },
            getEvaluationOptions: { mock in
                return mock.lastGetTreatmentsByFlagSetsEvaluationOptions
            }
        )
    }
    
    func testGetTreatmentsWithConfigByFlagSetWithEvaluationOptions() {
        testEvaluationOptionsPassedCorrectly(
            resetMock: { mock in
                mock.getTreatmentsWithConfigByFlagSetCalled = false
                mock.lastGetTreatmentsWithConfigByFlagSetEvaluationOptions = nil
            },
            callMethod: { options in
                _ = self.client.getTreatmentsWithConfigByFlagSet("set1", attributes: nil, evaluationOptions: options)
            },
            verifyMethodCalled: { mock in
                return mock.getTreatmentsWithConfigByFlagSetCalled
            },
            getEvaluationOptions: { mock in
                return mock.lastGetTreatmentsWithConfigByFlagSetEvaluationOptions
            }
        )
    }
    
    func testGetTreatmentsWithConfigByFlagSetsWithEvaluationOptions() {
        testEvaluationOptionsPassedCorrectly(
            resetMock: { mock in
                mock.getTreatmentsWithConfigByFlagSetsCalled = false
                mock.lastGetTreatmentsWithConfigByFlagSetsEvaluationOptions = nil
            },
            callMethod: { options in
                _ = self.client.getTreatmentsWithConfigByFlagSets(["set1", "set2"], attributes: nil, evaluationOptions: options)
            },
            verifyMethodCalled: { mock in
                return mock.getTreatmentsWithConfigByFlagSetsCalled
            },
            getEvaluationOptions: { mock in
                return mock.lastGetTreatmentsWithConfigByFlagSetsEvaluationOptions
            }
        )
    }

    override func tearDown() {
    }

    private func assertQueuedOneTimeEventDoesNotExecuteLateCallback(
        event: SplitEvent,
        queueEvent: (DefaultSplitEventsManager) -> Void
    ) {
        let config = SplitClientConfig()
        let realEventsManager = DefaultSplitEventsManager(config: config,
                                                          timeChecker: TimeChecker.forTesting())
        let readinessRead = DispatchSemaphore(value: 0)
        let eventsManager = ReadinessSignalingEventsManager(eventsManager: realEventsManager,
                                                            readinessRead: readinessRead)
        let localClient = DefaultSplitClient(config: config, key: key,
                                             treatmentManager: treatmentManager, apiFacade: apiFacade,
                                             storageContainer: storageContainer,
                                             eventsManager: eventsManager,
                                             eventsTracker: eventsTracker, clientManager: clientManager)
        realEventsManager.start()

        let processQueue = Mirror(reflecting: realEventsManager).children
            .first { $0.label == "processQueue" }?.value as? DispatchQueue
        XCTAssertNotNil(processQueue, "The events manager process queue must exist")
        guard let processQueue = processQueue else {
            realEventsManager.stop()
            return
        }

        let processQueueStarted = DispatchSemaphore(value: 0)
        let releaseProcessQueue = DispatchSemaphore(value: 0)
        processQueue.async {
            processQueueStarted.signal()
            _ = releaseProcessQueue.wait(timeout: .now() + 10)
        }
        defer {
            releaseProcessQueue.signal()
            realEventsManager.stop()
        }

        XCTAssertEqual(processQueueStarted.wait(timeout: .now() + 5), .success,
                       "The process queue block must start")
        queueEvent(realEventsManager)
        XCTAssertFalse(realEventsManager.eventAlreadyTriggered(event: event),
                       "The one-time event must still be queued")

        let callbackCount = Atomic<Int>(0)
        let callbackQueue = DispatchQueue(label: "test-client-on-callback-\(event)")
        let clientOnCompleted = DispatchSemaphore(value: 0)
        DispatchQueue(label: "test-client-on-caller-\(event)").async {
            localClient.on(event: event, queue: callbackQueue) {
                callbackCount.mutate { $0 += 1 }
            }
            clientOnCompleted.signal()
        }

        let readinessReadResult = readinessRead.wait(timeout: .now() + 5)
        releaseProcessQueue.signal()
        let clientOnResult = clientOnCompleted.wait(timeout: .now() + 5)

        let processQueueDrained = DispatchSemaphore(value: 0)
        processQueue.async {
            processQueueDrained.signal()
        }
        let processQueueDrainResult = processQueueDrained.wait(timeout: .now() + 5)

        let callbackQueueDrained = DispatchSemaphore(value: 0)
        callbackQueue.async {
            callbackQueueDrained.signal()
        }
        let callbackQueueDrainResult = callbackQueueDrained.wait(timeout: .now() + 5)

        XCTAssertEqual(readinessReadResult, .success, "The client must enter its readiness read")
        XCTAssertEqual(clientOnResult, .success, "The client listener registration must complete")
        XCTAssertEqual(processQueueDrainResult, .success, "The process queue must drain")
        XCTAssertEqual(callbackQueueDrainResult, .success, "The callback queue must drain")
        XCTAssertEqual(callbackCount.value, 0, "A late listener must not run for an already-queued one-time event")
    }

    private func verifyProperties(in evaluationOptions: EvaluationOptions?) {
        XCTAssertNotNil(evaluationOptions, "evaluationOptions should be passed to TreatmentManager")
        XCTAssertNotNil(evaluationOptions?.properties, "properties should be passed in evaluationOptions")

        if let properties = evaluationOptions?.properties {
            XCTAssertEqual(properties["string"] as? String, "test")
            XCTAssertEqual(properties["number"] as? Int, 123)
            XCTAssertEqual(properties["boolean"] as? Bool, true)
        }
    }

    private func createTestProperties() -> [String: Any] {
        return [
            "string": "test",
            "number": 123,
            "boolean": true
        ]
    }

    private func testEvaluationOptionsPassedCorrectly(
        resetMock: (TreatmentManagerMock) -> Void,
        callMethod: (EvaluationOptions) -> Void,
        verifyMethodCalled: (TreatmentManagerMock) -> Bool,
        getEvaluationOptions: (TreatmentManagerMock) -> EvaluationOptions?
    ) {
        // Create evaluation options with properties
        let evaluationOptions = EvaluationOptions(properties: createTestProperties())

        // Reset tracking in the mock
        let mockManager = treatmentManager as! TreatmentManagerMock
        resetMock(mockManager)

        // Call the method with evaluationOptions
        callMethod(evaluationOptions)

        // Verify that the TreatmentManager method was called
        XCTAssertTrue(verifyMethodCalled(mockManager))

        // Verify properties were passed correctly
        verifyProperties(in: getEvaluationOptions(mockManager))
    }
}

private final class ReadinessSignalingEventsManager: SplitEventsManager, @unchecked Sendable {
    private let eventsManager: DefaultSplitEventsManager
    private let readinessRead: DispatchSemaphore

    init(eventsManager: DefaultSplitEventsManager, readinessRead: DispatchSemaphore) {
        self.eventsManager = eventsManager
        self.readinessRead = readinessRead
    }

    func register(event: SplitEvent, task: SplitEventTask) {
        eventsManager.register(event: event, task: task)
    }

    func notifyInternalEvent(_ event: SplitInternalEvent) {
        eventsManager.notifyInternalEvent(event)
    }

    func notifyInternalEvent(_ event: SplitInternalEventWithMetadata) {
        eventsManager.notifyInternalEvent(event)
    }

    func start() {
        eventsManager.start()
    }

    func stop() {
        eventsManager.stop()
    }

    func eventAlreadyTriggered(event: SplitEvent) -> Bool {
        readinessRead.signal()
        return eventsManager.eventAlreadyTriggered(event: event)
    }

    func eventAlreadyTriggeredForSync(event: SplitEvent) -> Bool {
        readinessRead.signal()
        return eventsManager.eventAlreadyTriggeredForSync(event: event)
    }
}

final class SplitEventListenerAllEvents: SplitEventListener {
    func onReady(_ metadata: SdkReadyMetadata) {}

    func onReadyFromCache(_ metadata: SdkReadyFromCacheMetadata) {}

    func onUpdate(_ metadata: SdkUpdateMetadata) {}
}

final class SplitEventListenerReadyOnly: NSObject, SplitEventListener {
    func onReady(_ metadata: SdkReadyMetadata) {}
}

final class SplitEventListenerReadyClosure:  SplitEventListener {
    private let onReady: @Sendable () -> Void

    init(onReady: @escaping @Sendable () -> Void) {
        self.onReady = onReady
    }

    func onReady(_ metadata: SdkReadyMetadata) {
        onReady()
    }
}
