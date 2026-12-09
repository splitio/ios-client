//
//  SplitEventsManagerTest.swift
//  Split_Tests
//
//  Created by Sebastian Arrubia on 4/24/18.
//  Copyright © 2018 CocoaPods. All rights reserved.
//

import Foundation
import XCTest

@testable import Split

class SplitEventsManagerTest: XCTestCase, @unchecked Sendable {
    
    let expectationTimeOut = 10.0
    let intervalExecutionTime = 1
    var queue = DispatchQueue(label: "test", attributes: .concurrent)
    let lock = DispatchQueue(label: "lock")
    var shouldStop = false
    
    func shouldStopGet() -> Bool {
        lock.sync { shouldStop }
    }

    func shouldStopSet(_ val: Bool) {
        lock.sync { shouldStop = val }
    }
    
    func testSdkReady() {
        shouldStopSet(false)
        let config: SplitClientConfig = SplitClientConfig()
        let eventManager: SplitEventsManager = DefaultSplitEventsManager(config: config, timeChecker: TimeChecker.forTesting())
        let updatedTask = TestTask(exp: nil)
        eventManager.register(event: .sdkUpdated, task: updatedTask)
        eventManager.start()
        
        eventManager.notifyInternalEvent(SplitInternalEvent.mySegmentsUpdated)
        eventManager.notifyInternalEvent(SplitInternalEvent.myLargeSegmentsUpdated)
        eventManager.notifyInternalEvent(SplitInternalEvent.splitsUpdated)
        eventManager.notifyInternalEvent(SplitInternalEvent.splitsUpdated)
        ThreadUtils.delay(seconds: 0.2)
        
        let expectation = XCTestExpectation(description: "SDK Readky triggered")
        queue.async {
            while !self.shouldStopGet() {
                sleep(UInt32(self.intervalExecutionTime))
                if eventManager.eventAlreadyTriggered(event: SplitEvent.sdkReady) {
                    self.shouldStopSet(true)
                    expectation.fulfill()
                }
            }
        }
        wait(for: [expectation], timeout: expectationTimeOut)
        
        XCTAssertTrue(eventManager.eventAlreadyTriggered(event: SplitEvent.sdkReady), "SDK Ready should be triggered");
        XCTAssertFalse(eventManager.eventAlreadyTriggered(event: SplitEvent.sdkUpdated), "SDK Update shouldn't be triggered");
        XCTAssertFalse(eventManager.eventAlreadyTriggered(event: SplitEvent.sdkReadyTimedOut), "SDK Time out shouldn't be triggered");

        eventManager.stop()
    }

    func testSdkReadyFromCacheAndReady() {

        let config: SplitClientConfig = SplitClientConfig()
        let eventManager: SplitEventsManager = DefaultSplitEventsManager(config: config, timeChecker: TimeChecker.forTesting())
        eventManager.start()

        eventManager.notifyInternalEvent(SplitInternalEvent.mySegmentsLoadedFromCache)
        eventManager.notifyInternalEvent(SplitInternalEvent.myLargeSegmentsLoadedFromCache)
        eventManager.notifyInternalEvent(SplitInternalEvent.splitsLoadedFromCache)
        eventManager.notifyInternalEvent(SplitInternalEvent.attributesLoadedFromCache)

        eventManager.notifyInternalEvent(SplitInternalEvent.mySegmentsUpdated)
        eventManager.notifyInternalEvent(SplitInternalEvent.myLargeSegmentsUpdated)
        eventManager.notifyInternalEvent(SplitInternalEvent.splitsUpdated)
        shouldStopSet(false)
        let expectation = XCTestExpectation(description: "SDK Readky from cache triggered")
        queue.async {
            while !self.shouldStopGet() {
                sleep(UInt32(self.intervalExecutionTime))
                if eventManager.eventAlreadyTriggered(event: SplitEvent.sdkReady) {
                    self.shouldStopSet(true)
                    expectation.fulfill()
                }
            }
        }
        wait(for: [expectation], timeout: expectationTimeOut)

        XCTAssertTrue(eventManager.eventAlreadyTriggered(event: SplitEvent.sdkReadyFromCache), "SDK Ready should from cache be triggered");
        XCTAssertTrue(eventManager.eventAlreadyTriggered(event: SplitEvent.sdkReady), "SDK Ready should be triggered");
        XCTAssertFalse(eventManager.eventAlreadyTriggered(event: SplitEvent.sdkReadyTimedOut), "SDK Time out shouldn't be triggered");

        eventManager.stop()
    }

    func testSdkReadyFromCacheAndReadyTimeout() {

        let config: SplitClientConfig = SplitClientConfig()
        config.sdkReadyTimeOut = 1000
        let eventManager: SplitEventsManager = DefaultSplitEventsManager(config: config, timeChecker: TimeChecker.forTesting())
        eventManager.start()

        let cacheExp = XCTestExpectation()
        eventManager.register(event: .sdkReadyFromCache, task: TestTask(exp: cacheExp))
        let timeoutExp = XCTestExpectation()
        eventManager.register(event: .sdkReadyTimedOut, task: TestTask(exp: timeoutExp))

        eventManager.notifyInternalEvent(SplitInternalEvent.mySegmentsLoadedFromCache)
        eventManager.notifyInternalEvent(SplitInternalEvent.myLargeSegmentsLoadedFromCache)
        eventManager.notifyInternalEvent(SplitInternalEvent.splitsLoadedFromCache)
        eventManager.notifyInternalEvent(SplitInternalEvent.attributesLoadedFromCache)
        eventManager.notifyInternalEvent(SplitInternalEvent.sdkReadyTimeoutReached)

        wait(for: [cacheExp, timeoutExp], timeout: expectationTimeOut)

        XCTAssertTrue(eventManager.eventAlreadyTriggered(event: SplitEvent.sdkReadyFromCache), "SDK Ready should from cache be triggered");
        XCTAssertFalse(eventManager.eventAlreadyTriggered(event: SplitEvent.sdkReady), "SDK Ready should not be triggered");
        XCTAssertTrue(eventManager.eventAlreadyTriggered(event: SplitEvent.sdkReadyTimedOut), "SDK Time out should be triggered");

        eventManager.stop()
    }
    
    func testSdkReadyTimeOut() {
        
        let config: SplitClientConfig = SplitClientConfig()
        config.sdkReadyTimeOut = 1000
        let eventManager: SplitEventsManager = DefaultSplitEventsManager(config: config, timeChecker: TimeChecker.forTesting())
        eventManager.start()

        let timeoutExp = XCTestExpectation()
        eventManager.register(event: .sdkReadyTimedOut, task: TestTask(exp: timeoutExp))
        wait(for: [timeoutExp], timeout: expectationTimeOut)
        
        XCTAssertTrue(eventManager.eventAlreadyTriggered(event: SplitEvent.sdkReadyTimedOut), "SDK Time out should be triggered")
        XCTAssertFalse(eventManager.eventAlreadyTriggered(event: SplitEvent.sdkReady), "SDK Ready shouldn't be triggered")

        eventManager.stop()
    }
    
    func testSdkReadyAndReadyTimeOut() {
        
        let config: SplitClientConfig = SplitClientConfig()
        config.sdkReadyTimeOut = 1000
        let eventManager: SplitEventsManager = DefaultSplitEventsManager(config: config, timeChecker: TimeChecker.forTesting())
        eventManager.start()

        let expectationTimeout = XCTestExpectation(description: "SDK Readky triggered")
        eventManager.register(event: .sdkReadyTimedOut, task: TestTask(exp: expectationTimeout))

        wait(for: [expectationTimeout], timeout: expectationTimeOut)
        
        //At this line timeout has been reached
        let timeoutTriggered  = eventManager.eventAlreadyTriggered(event: SplitEvent.sdkReadyTimedOut)

        let readyExp = XCTestExpectation(description: "SDK Readky triggered")
        eventManager.register(event: .sdkReady, task: TestTask(exp: readyExp))

        eventManager.notifyInternalEvent(SplitInternalEvent.mySegmentsUpdated)
        eventManager.notifyInternalEvent(SplitInternalEvent.myLargeSegmentsUpdated)
        eventManager.notifyInternalEvent(SplitInternalEvent.splitsUpdated)

        wait(for: [readyExp], timeout: expectationTimeOut)
        
        XCTAssertTrue(eventManager.eventAlreadyTriggered(event: SplitEvent.sdkReady), "SDK Ready should be triggered");
        XCTAssertTrue(timeoutTriggered)

        eventManager.stop()
    }

    func testSdkUpdateSplits() {
        let sdkUpdatedExp = XCTestExpectation()

        let config: SplitClientConfig = SplitClientConfig()
        let eventManager: SplitEventsManager = DefaultSplitEventsManager(config: config, timeChecker: TimeChecker.forTesting())
        eventManager.start()

        let readyExp = XCTestExpectation()
        let updatedTask = sdkTask(exp: sdkUpdatedExp)
        eventManager.register(event: .sdkReady, task: TestTask(exp: readyExp))
        eventManager.register(event: .sdkUpdated, task: updatedTask)

        eventManager.notifyInternalEvent(SplitInternalEvent.mySegmentsUpdated)
        eventManager.notifyInternalEvent(SplitInternalEvent.myLargeSegmentsUpdated)
        eventManager.notifyInternalEvent(SplitInternalEvent.splitsUpdated)
        ThreadUtils.delay(seconds: 0.5)
        eventManager.notifyInternalEvent(SplitInternalEvent.splitsUpdated)

        wait(for: [readyExp, sdkUpdatedExp], timeout: expectationTimeOut)

        XCTAssertTrue(eventManager.eventAlreadyTriggered(event: SplitEvent.sdkReady), "SDK Ready should be triggered");
        XCTAssertTrue(updatedTask.taskTriggered, "SDK Update should be triggered");
        XCTAssertFalse(eventManager.eventAlreadyTriggered(event: SplitEvent.sdkReadyTimedOut), "SDK Time out shouldn't be triggered");

        eventManager.stop()
    }

    func testSdkUpdateMySegments() {
        let sdkUpdatedExp = XCTestExpectation()

        let config: SplitClientConfig = SplitClientConfig()
        let eventManager: SplitEventsManager = DefaultSplitEventsManager(config: config, timeChecker: TimeChecker.forTesting())
        eventManager.start()
        let readyExp = XCTestExpectation()
        let updatedTask = sdkTask(exp: sdkUpdatedExp)
        eventManager.register(event: .sdkReady, task: TestTask(exp: readyExp))
        eventManager.register(event: .sdkUpdated, task: updatedTask)


        eventManager.notifyInternalEvent(SplitInternalEvent.splitsUpdated)
        eventManager.notifyInternalEvent(SplitInternalEvent.mySegmentsUpdated)
        eventManager.notifyInternalEvent(SplitInternalEvent.myLargeSegmentsUpdated)
        ThreadUtils.delay(seconds: 0.5)
        eventManager.notifyInternalEvent(SplitInternalEvent.mySegmentsUpdated)

        wait(for: [readyExp, sdkUpdatedExp], timeout: expectationTimeOut)

        XCTAssertTrue(eventManager.eventAlreadyTriggered(event: SplitEvent.sdkReady), "SDK Ready should be triggered");
        XCTAssertTrue(updatedTask.taskTriggered, "SDK Update should be triggered");
        XCTAssertFalse(eventManager.eventAlreadyTriggered(event: SplitEvent.sdkReadyTimedOut), "SDK Time out shouldn't be triggered");

        eventManager.stop()
    }

    func testSplitKilledWhenReady() {

        let config: SplitClientConfig = SplitClientConfig()
        let eventManager: SplitEventsManager = DefaultSplitEventsManager(config: config, timeChecker: TimeChecker.forTesting())
        eventManager.start()
        let readyExp = XCTestExpectation()
        let sdkUpdatedExp = XCTestExpectation()
        let updatedTask = sdkTask(exp: sdkUpdatedExp)
        eventManager.register(event: .sdkReady, task: TestTask(exp: readyExp))
        eventManager.register(event: .sdkUpdated, task: updatedTask)

        eventManager.notifyInternalEvent(SplitInternalEvent.mySegmentsUpdated)
        eventManager.notifyInternalEvent(SplitInternalEvent.myLargeSegmentsUpdated)
        eventManager.notifyInternalEvent(SplitInternalEvent.splitsUpdated)
        ThreadUtils.delay(seconds: 0.5)
        eventManager.notifyInternalEvent(SplitInternalEvent.splitKilledNotification)

        wait(for: [readyExp, sdkUpdatedExp], timeout: expectationTimeOut)

        XCTAssertTrue(eventManager.eventAlreadyTriggered(event: SplitEvent.sdkReady), "SDK Ready should be triggered");
        XCTAssertTrue(updatedTask.taskTriggered, "SDK Update should be triggered");
        XCTAssertFalse(eventManager.eventAlreadyTriggered(event: SplitEvent.sdkReadyTimedOut), "SDK Time out shouldn't be triggered");

        eventManager.stop()
    }

    func testSplitKilledNoSdkReady() {
        let sdkTiemoutExp = XCTestExpectation()
        let timeout = 3.0
        let config: SplitClientConfig = SplitClientConfig()
        config.sdkReadyTimeOut = Int(timeout) - 1
        let eventManager: SplitEventsManager = DefaultSplitEventsManager(config: config, timeChecker: TimeChecker.forTesting())
        let timeOutTask = sdkTask(exp: sdkTiemoutExp)
        let updatedTask = sdkTask(exp: sdkTiemoutExp)
        eventManager.register(event: .sdkUpdated, task: updatedTask)
        eventManager.register(event: .sdkReadyTimedOut, task: timeOutTask)
        eventManager.start()

        eventManager.notifyInternalEvent(SplitInternalEvent.mySegmentsUpdated)
        eventManager.notifyInternalEvent(SplitInternalEvent.splitKilledNotification)

        wait(for: [sdkTiemoutExp], timeout: timeout)

        XCTAssertFalse(updatedTask.taskTriggered);
        XCTAssertFalse(eventManager.eventAlreadyTriggered(event: SplitEvent.sdkReady));
        XCTAssertTrue(timeOutTask.taskTriggered);
        XCTAssertTrue(eventManager.eventAlreadyTriggered(event: SplitEvent.sdkReadyTimedOut));

        eventManager.stop()
    }

    func testSdkReadyFromCacheWithoutFlagCachedValues() {

        let config: SplitClientConfig = SplitClientConfig()
        let eventManager: SplitEventsManager = DefaultSplitEventsManager(config: config, timeChecker: TimeChecker.forTesting())
        eventManager.start()

        eventManager.notifyInternalEvent(SplitInternalEvent.mySegmentsLoadedFromCache)
        eventManager.notifyInternalEvent(SplitInternalEvent.myLargeSegmentsLoadedFromCache)
        eventManager.notifyInternalEvent(SplitInternalEvent.attributesLoadedFromCache)

        eventManager.notifyInternalEvent(SplitInternalEvent.mySegmentsUpdated)
        eventManager.notifyInternalEvent(SplitInternalEvent.myLargeSegmentsUpdated)
        eventManager.notifyInternalEvent(SplitInternalEvent.splitsUpdated)
        shouldStopSet(false)
        let expectation = XCTestExpectation(description: "SDK Ready triggered")
        queue.async {
            while !self.shouldStopGet() {
                sleep(UInt32(self.intervalExecutionTime))
                if eventManager.eventAlreadyTriggered(event: SplitEvent.sdkReady) {
                    self.shouldStopSet(true)
                    expectation.fulfill()
                }
            }
        }
        wait(for: [expectation], timeout: expectationTimeOut)

        XCTAssertTrue(eventManager.eventAlreadyTriggered(event: SplitEvent.sdkReadyFromCache), "SDK Ready should from cache be triggered");
        XCTAssertTrue(eventManager.eventAlreadyTriggered(event: SplitEvent.sdkReady), "SDK Ready should be triggered");
        XCTAssertFalse(eventManager.eventAlreadyTriggered(event: SplitEvent.sdkReadyTimedOut), "SDK Time out shouldn't be triggered");

        eventManager.stop()
    }
    
    func testSdkReadyWithMetadata() {
        let taskExp = XCTestExpectation()
        
        let timestamp: Int64 = 1000
        let freshInstall = true

        let metadata = SdkReadyMetadata(lastUpdateTimestamp: timestamp, isInitialCacheLoad: freshInstall)
        
        let handler: SplitActionWithMetadata<SdkReadyMetadata> = { handlerMetadata in
            XCTAssertEqual(handlerMetadata.lastUpdateTimestamp, timestamp)
            XCTAssertEqual(handlerMetadata.isInitialCacheLoad, freshInstall)
            taskExp.fulfill()
        }
        let task = SplitEventActionTask(action: handler,
                                        event: .sdkReady,
                                        runInBackground: false,
                                        queue: nil)

        // Run & test
        task.run(metadata)
        wait(for: [taskExp], timeout: 1)
    }
    
    func testSdkUpdateWithMetadata() {
        let taskExp = XCTestExpectation()
        
        let type: SdkUpdateMetadataType = .flagsUpdate
        let names = ["Flag1", "FLAG2"]

        let metadata = SdkUpdateMetadata(type: type, names: names)
        
        let handler: SplitActionWithMetadata<SdkUpdateMetadata> = { handlerMetadata in
            XCTAssertEqual(handlerMetadata.type, type)
            XCTAssertEqual(handlerMetadata.names, names)
            taskExp.fulfill()
        }
        let task = SplitEventActionTask(action: handler, event: .sdkReady, runInBackground: false, queue: nil)

        // Run & test
        task.run(metadata)
        wait(for: [taskExp], timeout: 1)
    }
    
    func testSdkReadyFromCacheWithMetadata() {
        let taskExp = XCTestExpectation()
        
        let freshInstall = true
        let metadata = SdkReadyFromCacheMetadata(isInitialCacheLoad: freshInstall)
        
        let handler: SplitActionWithMetadata<SdkReadyFromCacheMetadata> = { handlerMetadata in
            XCTAssertEqual(handlerMetadata.isInitialCacheLoad, freshInstall)
            taskExp.fulfill()
        }
        let task = SplitEventActionTask(action: handler, event: .sdkReady, runInBackground: false, queue: nil)

        // Run & test
        task.run(metadata)
        wait(for: [taskExp], timeout: 1)
    }
    
    func testEventAlreadyTriggeredDoesNotWaitForProcessQueue() {
        let eventManager = DefaultSplitEventsManager(config: SplitClientConfig(),
                                                      timeChecker: TimeChecker.forTesting())
        eventManager.start()

        let processQueue = Mirror(reflecting: eventManager).children
            .first { $0.label == "processQueue" }?.value as? DispatchQueue
        XCTAssertNotNil(processQueue, "The events manager process queue must exist")
        guard let processQueue = processQueue else {
            eventManager.stop()
            return
        }

        let processQueueStarted = DispatchSemaphore(value: 0)
        let releaseProcessQueue = DispatchSemaphore(value: 0)
        processQueue.async {
            processQueueStarted.signal()
            _ = releaseProcessQueue.wait(timeout: .now() + 10)
        }
        XCTAssertEqual(processQueueStarted.wait(timeout: .now() + 5), .success,
                       "The process queue block must start")

        let callerReturned = DispatchSemaphore(value: 0)
        let callerCompleted = DispatchSemaphore(value: 0)
        let workerQueue = DispatchQueue(label: "test-event-already-triggered-caller")
        workerQueue.async {
            _ = eventManager.eventAlreadyTriggered(event: .sdkReady)
            callerReturned.signal()
            callerCompleted.signal()
        }

        let callerReturnResult = callerReturned.wait(timeout: .now() + 1)
        releaseProcessQueue.signal()
        let callerCompletionResult = callerCompleted.wait(timeout: .now() + 5)
        eventManager.stop()

        XCTAssertEqual(callerReturnResult, .success,
                       "eventAlreadyTriggered must return while the process queue is occupied")
        XCTAssertEqual(callerCompletionResult, .success,
                       "The caller must complete after releasing the process queue")
    }

    // MARK: Helpers
    func currentTimestamp() -> Int {
        return Int(Date().unixTimestamp())
    }

    func sdkTask(exp: XCTestExpectation) -> TestTask {
        TestTask(exp: exp)
    }
}

class TestTask: SplitEventActionTask, @unchecked Sendable {
    
    var taskTriggered = false
    let label: String
    var exp: XCTestExpectation?
    init(exp: XCTestExpectation?, label: String = "", action: SplitActionWithMetadata<EventMetadata>? = nil, metadata: EventMetadata? = nil) {
        self.exp = exp
        self.label = label
        super.init(action: action ?? { _ in }, event: .sdkReady)
    }

    override func run(_ metadata: EventMetadata?) {
        print("run: \(self.label)")
        taskTriggered = true
        super.run(metadata)
        if let exp = self.exp {
            exp.fulfill()
        }
    }
}
