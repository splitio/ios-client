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

    func testUpdateDrivenReadyWaitsForAttributesWhenRequired() {
        assertReadyWaitsForAttributes(sendCachePrerequisites: false, expectedInitialCacheLoad: true)
        assertReadyWaitsForAttributes(sendCachePrerequisites: true, expectedInitialCacheLoad: false)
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
    
    func testEventAlreadyTriggeredTransitionsForEverySplitEvent() {
        let eventManager = DefaultSplitEventsManager(config: SplitClientConfig(),
                                                      timeChecker: TimeChecker.forTesting())
        eventManager.start()

        XCTAssertFalse(eventManager.eventAlreadyTriggered(event: .sdkReadyFromCache))
        XCTAssertFalse(eventManager.eventAlreadyTriggered(event: .sdkReady))
        XCTAssertFalse(eventManager.eventAlreadyTriggered(event: .sdkUpdated))
        XCTAssertFalse(eventManager.eventAlreadyTriggered(event: .sdkReadyTimedOut))

        notifyCachePrerequisites(eventManager)
        XCTAssertEqual(drainQueue(named: "processQueue", from: eventManager), .success)
        XCTAssertTrue(eventManager.eventAlreadyTriggered(event: .sdkReadyFromCache))
        XCTAssertFalse(eventManager.eventAlreadyTriggered(event: .sdkReady))
        XCTAssertFalse(eventManager.eventAlreadyTriggered(event: .sdkUpdated))
        XCTAssertFalse(eventManager.eventAlreadyTriggered(event: .sdkReadyTimedOut))

        notifyReadyPrerequisites(eventManager)
        XCTAssertEqual(drainQueue(named: "processQueue", from: eventManager), .success)
        XCTAssertTrue(eventManager.eventAlreadyTriggered(event: .sdkReadyFromCache))
        XCTAssertTrue(eventManager.eventAlreadyTriggered(event: .sdkReady))
        XCTAssertFalse(eventManager.eventAlreadyTriggered(event: .sdkUpdated))
        XCTAssertFalse(eventManager.eventAlreadyTriggered(event: .sdkReadyTimedOut))

        eventManager.notifyInternalEvent(.splitsUpdated)
        XCTAssertEqual(drainQueue(named: "processQueue", from: eventManager), .success)
        XCTAssertTrue(eventManager.eventAlreadyTriggered(event: .sdkReadyFromCache))
        XCTAssertTrue(eventManager.eventAlreadyTriggered(event: .sdkReady))
        XCTAssertFalse(eventManager.eventAlreadyTriggered(event: .sdkUpdated))
        XCTAssertEqual(eventManager.executionTimes(for: SplitEvent.sdkUpdated.toString()), -1)
        XCTAssertFalse(eventManager.eventAlreadyTriggered(event: .sdkReadyTimedOut))
        eventManager.stop()

        let timeoutManager = DefaultSplitEventsManager(config: SplitClientConfig(),
                                                        timeChecker: TimeChecker.forTesting())
        timeoutManager.start()
        timeoutManager.notifyInternalEvent(.sdkReadyTimeoutReached)
        XCTAssertEqual(drainQueue(named: "processQueue", from: timeoutManager), .success)
        XCTAssertFalse(timeoutManager.eventAlreadyTriggered(event: .sdkReadyFromCache))
        XCTAssertFalse(timeoutManager.eventAlreadyTriggered(event: .sdkReady))
        XCTAssertFalse(timeoutManager.eventAlreadyTriggered(event: .sdkUpdated))
        XCTAssertTrue(timeoutManager.eventAlreadyTriggered(event: .sdkReadyTimedOut))
        timeoutManager.stop()
    }

    func testEventSubscriptionOrderingAndMaximumTriggerCounts() {
        let eventManager = DefaultSplitEventsManager(config: SplitClientConfig(),
                                                      timeChecker: TimeChecker.forTesting())
        eventManager.start()

        let callbacks = EventCallbackRecorder()
        let cacheExp = XCTestExpectation(description: "cache callback")
        let readyExp = XCTestExpectation(description: "ready callback")
        let updateExp = XCTestExpectation(description: "update callbacks")
        cacheExp.expectedFulfillmentCount = 1
        readyExp.expectedFulfillmentCount = 1
        updateExp.expectedFulfillmentCount = 8

        eventManager.register(event: .sdkReadyFromCache,
                              task: SplitEventActionTask(action: {
                                  callbacks.record("cache")
                                  cacheExp.fulfill()
                              }, event: .sdkReadyFromCache, runInBackground: false, queue: nil))
        eventManager.register(event: .sdkReady,
                              task: SplitEventActionTask(action: {
                                  callbacks.record("ready")
                                  readyExp.fulfill()
                              }, event: .sdkReady, runInBackground: false, queue: nil))
        eventManager.register(event: .sdkUpdated,
                              task: SplitEventActionTask(action: {
                                  callbacks.record("update")
                                  updateExp.fulfill()
                              }, event: .sdkUpdated, runInBackground: false, queue: nil))
        XCTAssertEqual(drainQueue(named: "processQueue", from: eventManager), .success)
        XCTAssertEqual(drainQueue(named: "dataAccessQueue", from: eventManager), .success)

        notifyCachePrerequisites(eventManager)
        notifyReadyPrerequisites(eventManager)
        for _ in 0..<2 {
            notifyCachePrerequisites(eventManager)
            notifyReadyPrerequisites(eventManager)
        }
        // Two repeated ready sequences produce six updates; two more updates produce eight total.
        eventManager.notifyInternalEvent(.splitsUpdated)
        eventManager.notifyInternalEvent(.mySegmentsUpdated)

        XCTAssertEqual(drainQueue(named: "processQueue", from: eventManager), .success)
        wait(for: [cacheExp, readyExp, updateExp], timeout: expectationTimeOut)
        XCTAssertEqual(callbacks.values(), ["cache", "ready", "update", "update", "update",
                                            "update", "update", "update", "update", "update"])
        XCTAssertEqual(callbacks.count("cache"), 1)
        XCTAssertEqual(callbacks.count("ready"), 1)
        XCTAssertEqual(callbacks.count("update"), 8)
        eventManager.stop()

        let timeoutManager = DefaultSplitEventsManager(config: SplitClientConfig(),
                                                        timeChecker: TimeChecker.forTesting())
        timeoutManager.start()
        let timeoutCallbacks = EventCallbackRecorder()
        let timeoutExp = XCTestExpectation(description: "timeout callback")
        timeoutExp.expectedFulfillmentCount = 1
        timeoutManager.register(event: .sdkReadyTimedOut,
                                task: SplitEventActionTask(action: {
                                    timeoutCallbacks.record("timeout")
                                    timeoutExp.fulfill()
                                }, event: .sdkReadyTimedOut, runInBackground: false, queue: nil))
        XCTAssertEqual(drainQueue(named: "processQueue", from: timeoutManager), .success)
        XCTAssertEqual(drainQueue(named: "dataAccessQueue", from: timeoutManager), .success)
        timeoutManager.notifyInternalEvent(.sdkReadyTimeoutReached)
        timeoutManager.notifyInternalEvent(.sdkReadyTimeoutReached)
        XCTAssertEqual(drainQueue(named: "processQueue", from: timeoutManager), .success)
        wait(for: [timeoutExp], timeout: expectationTimeOut)
        XCTAssertEqual(timeoutCallbacks.values(), ["timeout"])
        XCTAssertEqual(timeoutCallbacks.count("timeout"), 1)
        timeoutManager.stop()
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

    func testEventAlreadyTriggeredDoesNotWaitForDataAccessQueue() {
        let eventManager = DefaultSplitEventsManager(config: SplitClientConfig(),
                                                      timeChecker: TimeChecker.forTesting())
        eventManager.start()

        let dataAccessQueue = Mirror(reflecting: eventManager).children
            .first { $0.label == "dataAccessQueue" }?.value as? DispatchQueue
        XCTAssertNotNil(dataAccessQueue, "The events manager data-access queue must exist")
        guard let dataAccessQueue = dataAccessQueue else {
            eventManager.stop()
            return
        }

        let dataAccessQueueStarted = DispatchSemaphore(value: 0)
        let releaseDataAccessQueue = DispatchSemaphore(value: 0)
        let cleanupGroup = DispatchGroup()
        dataAccessQueue.async(group: cleanupGroup) {
            dataAccessQueueStarted.signal()
            _ = releaseDataAccessQueue.wait(timeout: .now() + 10)
        }
        XCTAssertEqual(dataAccessQueueStarted.wait(timeout: .now() + 5), .success,
                       "The data-access queue block must start")

        let callerReturned = DispatchSemaphore(value: 0)
        let callerResult = Atomic<Bool?>(nil)
        let workerQueue = DispatchQueue(label: "test-event-already-triggered-data-access-caller")
        workerQueue.async(group: cleanupGroup) {
            callerResult.set(eventManager.eventAlreadyTriggered(event: .sdkReady))
            callerReturned.signal()
        }

        let callerReturnResult = callerReturned.wait(timeout: .now() + 1)
        releaseDataAccessQueue.signal()
        let cleanupResult = cleanupGroup.wait(timeout: .now() + 5)
        eventManager.stop()

        XCTAssertEqual(callerReturnResult, .success,
                       "eventAlreadyTriggered must return while the data-access queue is occupied")
        XCTAssertEqual(cleanupResult, .success,
                       "The occupied queue and caller must complete after releasing the data-access queue")
        XCTAssertEqual(callerResult.value, false)
    }

    func testMembershipSyncCompletionUsesSingleReadinessSnapshot() throws {
        let eventManager = DefaultSplitEventsManager(config: SplitClientConfig(),
                                                      timeChecker: TimeChecker.forTesting())
        eventManager.start()
        let callbacks = EventCallbackRecorder()
        let callbackQueue = DispatchQueue(label: "test-membership-sync-snapshot-callbacks")
        registerPinnedCallbacks(on: eventManager, callbacks: callbacks, queue: callbackQueue)
        let registrationProcessDrain = drainQueue(named: "processQueue", from: eventManager)
        let registrationDataDrain = drainQueue(named: "dataAccessQueue", from: eventManager)

        eventManager.notifyInternalEvent(.myLargeSegmentsUpdated)
        eventManager.notifyInternalEvent(.splitsUpdated)
        let prerequisitesDrain = drainQueue(named: "processQueue", from: eventManager)
        let readyBeforeCompletion = eventManager.eventAlreadyTriggered(event: .sdkReady)

        eventManager.notifyInternalEvent(membershipSyncCompleted(changed: false))
        let completionDrain = drainQueue(named: "processQueue", from: eventManager)
        let callbackDrain = drain(callbackQueue)
        let triggeredTypes = triggeredInternalTypes(of: eventManager)
        eventManager.stop()

        XCTAssertEqual(registrationProcessDrain, .success)
        XCTAssertEqual(registrationDataDrain, .success)
        XCTAssertEqual(prerequisitesDrain, .success)
        XCTAssertFalse(readyBeforeCompletion, "SDK must not be ready before membership completion")
        XCTAssertEqual(completionDrain, .success)
        XCTAssertEqual(callbackDrain, .success)
        XCTAssertTrue(eventManager.eventAlreadyTriggered(event: .sdkReady))
        XCTAssertEqual(triggeredTypes, [.myLargeSegmentsUpdated, .splitsUpdated, .mySegmentsSyncCompleted,
                                        .mySegmentsUpdated, .myLargeSegmentsUpdated])
        XCTAssertEqual(callbacks.values(), ["ready"])
        XCTAssertEqual(callbacks.count("ready"), 1)
        XCTAssertEqual(callbacks.count("update"), 0)
        let readyMetadata = callbacks.metadata(for: "ready")
        XCTAssertEqual(readyMetadata.count, 1, "SDK_READY must deliver its metadata exactly once")
        let ready = try XCTUnwrap(readyMetadata.first.flatMap { $0 as? SdkReadyMetadata },
                                  "SDK_READY must receive SdkReadyMetadata")
        XCTAssertNil(ready.lastUpdateTimestamp)
        XCTAssertEqual(ready.isInitialCacheLoad, true)
    }

    func testMembershipSyncCompletionWhenReadyUpdatesOnlyOnChange() throws {
        let eventManager = DefaultSplitEventsManager(config: SplitClientConfig(),
                                                      timeChecker: TimeChecker.forTesting())
        eventManager.start()
        let callbacks = EventCallbackRecorder()
        let callbackQueue = DispatchQueue(label: "test-membership-sync-ready-callbacks")
        registerPinnedCallbacks(on: eventManager, callbacks: callbacks, queue: callbackQueue)
        let registrationProcessDrain = drainQueue(named: "processQueue", from: eventManager)
        let registrationDataDrain = drainQueue(named: "dataAccessQueue", from: eventManager)

        notifyReadyPrerequisites(eventManager)
        let readyDrain = drainQueue(named: "processQueue", from: eventManager)
        let readyCallbackDrain = drain(callbackQueue)
        let readyBeforeCompletion = eventManager.eventAlreadyTriggered(event: .sdkReady)
        let typesBeforeCompletion = triggeredInternalTypes(of: eventManager)

        let changedCompletion = membershipSyncCompleted(changed: true)
        eventManager.notifyInternalEvent(changedCompletion)
        let changedDrain = drainQueue(named: "processQueue", from: eventManager)
        let changedCallbackDrain = drain(callbackQueue)
        let callbacksAfterChange = callbacks.values()
        let updateMetadataAfterChange = callbacks.metadata(for: "update")
        let typesAfterChange = triggeredInternalTypes(of: eventManager)

        eventManager.notifyInternalEvent(membershipSyncCompleted(changed: false))
        let unchangedDrain = drainQueue(named: "processQueue", from: eventManager)
        let unchangedCallbackDrain = drain(callbackQueue)
        let typesAfterNoChange = triggeredInternalTypes(of: eventManager)
        let updateMetadataAfterNoChange = callbacks.metadata(for: "update")
        eventManager.stop()

        XCTAssertEqual(registrationProcessDrain, .success)
        XCTAssertEqual(registrationDataDrain, .success)
        XCTAssertEqual(readyDrain, .success)
        XCTAssertEqual(readyCallbackDrain, .success)
        XCTAssertTrue(readyBeforeCompletion, "SDK must be ready before membership completion")
        XCTAssertEqual(changedDrain, .success)
        XCTAssertEqual(changedCallbackDrain, .success)
        XCTAssertEqual(callbacksAfterChange, ["ready", "update"])
        XCTAssertEqual(typesAfterChange, typesBeforeCompletion + [.mySegmentsSyncCompleted, .mySegmentsUpdated])
        XCTAssertEqual(unchangedDrain, .success)
        XCTAssertEqual(unchangedCallbackDrain, .success)
        XCTAssertEqual(callbacks.values(), ["ready", "update"])
        XCTAssertEqual(callbacks.count("update"), 1)
        XCTAssertEqual(typesAfterNoChange, typesAfterChange + [.mySegmentsSyncCompleted])
        XCTAssertEqual(updateMetadataAfterChange.count, 1, "SDK_UPDATE must deliver its metadata exactly once")
        XCTAssertEqual(updateMetadataAfterNoChange.count, 1, "A no-change completion must not deliver update metadata")
        let update = try XCTUnwrap(updateMetadataAfterChange.first.flatMap { $0 as? SdkUpdateMetadata },
                                   "SDK_UPDATE must receive SdkUpdateMetadata")
        XCTAssertTrue(update === changedCompletion.metadata as? SdkUpdateMetadata,
                      "SDK_UPDATE must receive the supplied completion metadata")
        XCTAssertEqual(update.type, .segmentsUpdate)
        XCTAssertEqual(update.names, [])
    }

    // MARK: Helpers
    private func membershipSyncCompleted(changed: Bool) -> SplitInternalEventWithMetadata {
        return SplitInternalEventWithMetadata(.mySegmentsSyncCompleted,
                                              metadata: SdkUpdateMetadata(type: .segmentsUpdate, names: []),
                                              extra: changed)
    }

    private func registerPinnedCallbacks(on eventManager: DefaultSplitEventsManager,
                                         callbacks: EventCallbackRecorder,
                                         queue: DispatchQueue) {
        eventManager.register(event: .sdkReady,
                              task: QueuePinnedEventTask(event: .sdkReady, queue: queue) { metadata in
                                  callbacks.record("ready", metadata: metadata)
                              })
        eventManager.register(event: .sdkUpdated,
                              task: QueuePinnedEventTask(event: .sdkUpdated, queue: queue) { metadata in
                                  callbacks.record("update", metadata: metadata)
                              })
    }

    private func triggeredInternalTypes(of eventManager: DefaultSplitEventsManager) -> [SplitInternalEvent] {
        let triggered = Mirror(reflecting: eventManager).children
            .first { $0.label == "triggered" }?.value as? [SplitInternalEventWithMetadata]
        XCTAssertNotNil(triggered, "The events manager triggered list must exist")
        return triggered?.map { $0.type } ?? []
    }

    private func drain(_ queue: DispatchQueue) -> DispatchTimeoutResult {
        let drained = DispatchSemaphore(value: 0)
        queue.async {
            drained.signal()
        }
        return drained.wait(timeout: .now() + 5)
    }

    private func assertReadyWaitsForAttributes(sendCachePrerequisites: Bool,
                                               expectedInitialCacheLoad: Bool,
                                               file: StaticString = #filePath,
                                               line: UInt = #line) {
        let eventManager = DefaultSplitEventsManager(config: SplitClientConfig(),
                                                      timeChecker: TimeChecker.forTesting(),
                                                      requiresAttributesLoadedFromCache: true)
        let callbacks = EventCallbackRecorder()
        let prematureEvent = XCTestExpectation(description: "Ready before attributes loaded")
        prematureEvent.isInverted = true
        let cacheExp = XCTestExpectation(description: "Cache ready after attributes loaded")
        let readyExp = XCTestExpectation(description: "Ready after attributes loaded")
        let attributesSent = Atomic(false)
        defer { eventManager.stop() }

        eventManager.register(event: .sdkReadyFromCache,
                              task: SplitEventActionTask(action: { (metadata: SdkReadyFromCacheMetadata) in
                                  XCTAssertEqual(metadata.isInitialCacheLoad, expectedInitialCacheLoad,
                                                 file: file, line: line)
                                  callbacks.record("cache")
                                  if !attributesSent.value {
                                      prematureEvent.fulfill()
                                  }
                                  cacheExp.fulfill()
                              }, event: .sdkReadyFromCache, runInBackground: false, queue: nil))
        eventManager.register(event: .sdkReady,
                              task: SplitEventActionTask(action: { (_: SdkReadyMetadata) in
                                  callbacks.record("ready")
                                  if !attributesSent.value {
                                      prematureEvent.fulfill()
                                  }
                                  readyExp.fulfill()
                              }, event: .sdkReady, runInBackground: false, queue: nil))
        eventManager.start()

        if sendCachePrerequisites {
            eventManager.notifyInternalEvent(.mySegmentsLoadedFromCache)
            eventManager.notifyInternalEvent(.myLargeSegmentsLoadedFromCache)
            eventManager.notifyInternalEvent(.splitsLoadedFromCache)
        }
        notifyReadyPrerequisites(eventManager)
        wait(for: [prematureEvent], timeout: 0.5)
        XCTAssertFalse(eventManager.eventAlreadyTriggered(event: .sdkReadyFromCache), file: file, line: line)
        XCTAssertFalse(eventManager.eventAlreadyTriggered(event: .sdkReady), file: file, line: line)

        attributesSent.set(true)
        eventManager.notifyInternalEvent(.attributesLoadedFromCache)
        wait(for: [cacheExp, readyExp], timeout: expectationTimeOut)
        XCTAssertEqual(callbacks.values(), ["cache", "ready"], file: file, line: line)
    }

    private func notifyCachePrerequisites(_ eventManager: DefaultSplitEventsManager) {
        eventManager.notifyInternalEvent(.mySegmentsLoadedFromCache)
        eventManager.notifyInternalEvent(.myLargeSegmentsLoadedFromCache)
        eventManager.notifyInternalEvent(.splitsLoadedFromCache)
        eventManager.notifyInternalEvent(.attributesLoadedFromCache)
    }

    private func notifyReadyPrerequisites(_ eventManager: DefaultSplitEventsManager) {
        eventManager.notifyInternalEvent(.mySegmentsUpdated)
        eventManager.notifyInternalEvent(.myLargeSegmentsUpdated)
        eventManager.notifyInternalEvent(.splitsUpdated)
    }

    private func drainQueue(named queueName: String,
                            from eventManager: DefaultSplitEventsManager) -> DispatchTimeoutResult {
        guard let queue = Mirror(reflecting: eventManager).children
            .first(where: { $0.label == queueName })?.value as? DispatchQueue else {
            XCTFail("The events manager \(queueName) must exist")
            return .timedOut
        }
        let drained = DispatchSemaphore(value: 0)
        queue.async {
            drained.signal()
        }
        return drained.wait(timeout: .now() + 5)
    }

    func currentTimestamp() -> Int {
        return Int(Date().unixTimestamp())
    }

    func sdkTask(exp: XCTestExpectation) -> TestTask {
        TestTask(exp: exp)
    }
}

private final class EventCallbackRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var callbacks = [String]()
    private var callbackMetadata = [(callback: String, metadata: EventMetadata?)]()

    func record(_ callback: String) {
        lock.lock()
        callbacks.append(callback)
        lock.unlock()
    }

    func record(_ callback: String, metadata: EventMetadata?) {
        lock.lock()
        callbacks.append(callback)
        callbackMetadata.append((callback: callback, metadata: metadata))
        lock.unlock()
    }

    func values() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return callbacks
    }

    func count(_ callback: String) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return callbacks.filter { $0 == callback }.count
    }

    func metadata(for callback: String) -> [EventMetadata?] {
        lock.lock()
        defer { lock.unlock() }
        return callbackMetadata.filter { $0.callback == callback }.map { $0.metadata }
    }
}

private final class QueuePinnedEventTask: SplitEventTask, @unchecked Sendable {
    let event: SplitEvent
    let runInBackground = true
    private let queue: DispatchQueue
    private let action: @Sendable (EventMetadata?) -> Void

    init(event: SplitEvent, queue: DispatchQueue, action: @escaping @Sendable (EventMetadata?) -> Void) {
        self.event = event
        self.queue = queue
        self.action = action
    }

    func takeQueue() -> DispatchQueue? {
        return queue
    }

    func run(_ metadata: EventMetadata?) {
        action(metadata)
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
