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

    // MARK: Helpers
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

    func record(_ callback: String) {
        lock.lock()
        callbacks.append(callback)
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
