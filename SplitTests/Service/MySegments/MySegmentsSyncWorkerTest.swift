//
//  MySegmentsSyncWorkerTest.swift
//  SplitTests
//
//  Created by Javier L. Avrudsky on 16/09/2020.
//  Copyright © 2020 Split. All rights reserved.
//

import Foundation

import XCTest
@testable import Split

class MySegmentsSyncWorkerTest: XCTestCase {

    var mySegmentsStorage: ByKeyMySegmentsStorageStub!
    var myLargeSegmentsStorage: ByKeyMySegmentsStorageStub!
    var eventsManager: SplitEventsManagerMock!
    var backoffCounter: BackoffCounterStub!
    var mySegmentsSyncWorker: RetryableMySegmentsSyncWorker!
    var changeNumbers: SegmentsChangeNumber!
    var syncHelper: SegmentsSyncHelperMock!

    override func setUp() {
        mySegmentsStorage = ByKeyMySegmentsStorageStub()
        myLargeSegmentsStorage = ByKeyMySegmentsStorageStub()
        eventsManager = SplitEventsManagerMock()
        backoffCounter = BackoffCounterStub()

        eventsManager.isSegmentsReadyFired = false
        changeNumbers = SegmentsChangeNumber(msChangeNumber: -1, mlsChangeNumber: 100)
        syncHelper = SegmentsSyncHelperMock()

        mySegmentsSyncWorker = RetryableMySegmentsSyncWorker(
                                                             telemetryProducer: TelemetryStorageStub(),
                                                             eventsManager: eventsManager,
                                                             backoffCounter: backoffCounter,
                                                             avoidCache: false,
                                                             changeNumbers: changeNumbers,
                                                             syncHelper: syncHelper)
    }

    func testOneTimeFetchSuccess() {
        syncHelper.results = [TestingHelper.segmentsSyncResult()]

        var resultIsSuccess = false
        let exp = XCTestExpectation(description: "exp")
        mySegmentsSyncWorker.completion = { success in
            resultIsSuccess = success
            exp.fulfill()
        }
        mySegmentsSyncWorker.start()

        wait(for: [exp], timeout: 3)

        XCTAssertTrue(resultIsSuccess)
        XCTAssertEqual(0, backoffCounter.retryCallCount)
        XCTAssertTrue(eventsManager.isSegmentsReadyFired)
        XCTAssertEqual(0, syncHelper.lastHeadersParam?.count ?? 0)
    }

    func testRetryAndSuccess() {
        syncHelper.results = [TestingHelper.segmentsSyncResult(false),
                              TestingHelper.segmentsSyncResult(false),
                              TestingHelper.segmentsSyncResult(false),
                              TestingHelper.segmentsSyncResult(true)]

        var resultIsSuccess = false
        let exp = XCTestExpectation(description: "exp")
        mySegmentsSyncWorker.completion = { success in
            resultIsSuccess = success
            exp.fulfill()
        }
        mySegmentsSyncWorker.start()

        wait(for: [exp], timeout: 3)

        XCTAssertTrue(resultIsSuccess)
        XCTAssertEqual(2, backoffCounter.retryCallCount)
        XCTAssertTrue(eventsManager.isSegmentsReadyFired)
    }

    func testStopNoSuccess() {

        var resultIsSuccess = false
        syncHelper.results = [TestingHelper.segmentsSyncResult(false)]
        let exp = XCTestExpectation(description: "exp")
        mySegmentsSyncWorker.completion = { success in
            resultIsSuccess = success
            exp.fulfill()
        }
        mySegmentsSyncWorker.start()
        sleep(3)
        mySegmentsSyncWorker.stop()

        wait(for: [exp], timeout: 3)

        XCTAssertFalse(resultIsSuccess)
        XCTAssertTrue(1 < backoffCounter.retryCallCount)
        XCTAssertFalse(eventsManager.isSegmentsReadyFired)
    }

    func testNoCacheHeader() {
        mySegmentsSyncWorker = RetryableMySegmentsSyncWorker(
            telemetryProducer: TelemetryStorageStub(),
            eventsManager: eventsManager,
            backoffCounter: backoffCounter,
            avoidCache: true,
            changeNumbers: changeNumbers(mlsChangeNumber: 100),
            syncHelper: syncHelper)

        syncHelper.results = [TestingHelper.segmentsSyncResult()]

        var resultIsSuccess = false
        let exp = XCTestExpectation(description: "exp")
        mySegmentsSyncWorker.completion = { success in
            resultIsSuccess = success
            exp.fulfill()
        }
        mySegmentsSyncWorker.start()

        wait(for: [exp], timeout: 3)

        XCTAssertTrue(resultIsSuccess)
        XCTAssertEqual(0, backoffCounter.retryCallCount)
        XCTAssertTrue(eventsManager.isSegmentsReadyFired)
        XCTAssertEqual(ServiceConstants.cacheControlNoCache, syncHelper.lastHeadersParam?[ServiceConstants.cacheControlHeader])
    }

    func testNoChangeSyncDuringQueuedCoordinatorReadinessDoesNotEmitSdkUpdate() {
        let eventManager = DefaultSplitEventsManager(config: SplitClientConfig(),
                                                      timeChecker: TimeChecker.forTesting())
        let coordinator: MainSplitEventsManager? = MainSplitEventsManager()
        XCTAssertNotNil(coordinator, "The real coordinator must be used")
        guard let coordinator = coordinator else { return }
        coordinator.add(eventManager, forKey: Key(matchingKey: "coordinator-fanout"))

        let coordinatorQueue = reflectedQueue(named: "queue", from: coordinator)
        let processQueue = reflectedQueue(named: "processQueue", from: eventManager)
        let dataAccessQueue = reflectedQueue(named: "dataAccessQueue", from: eventManager)
        XCTAssertNotNil(coordinatorQueue, "The coordinator queue must exist")
        XCTAssertNotNil(processQueue, "The events manager process queue must exist")
        XCTAssertNotNil(dataAccessQueue, "The events manager data-access queue must exist")
        guard let coordinatorQueue = coordinatorQueue,
              let processQueue = processQueue,
              let dataAccessQueue = dataAccessQueue else {
            coordinator.stop()
            return
        }

        let callbacks = SyncProducerEventCallbackRecorder()
        let callbackQueue = DispatchQueue(label: "test-coordinator-no-change-callbacks")
        eventManager.register(event: .sdkUpdated,
                              task: SplitEventActionTask(action: {
                                  callbacks.record("update")
                              }, event: .sdkUpdated, runInBackground: true, queue: callbackQueue))
        let registrationProcessDrain = drain(processQueue)
        let registrationDataDrain = drain(dataAccessQueue)
        let registrationCallbackDrain = drain(callbackQueue)

        eventManager.notifyInternalEvent(.mySegmentsUpdated)
        eventManager.notifyInternalEvent(.myLargeSegmentsUpdated)
        let prerequisitesDrain = drain(processQueue)

        let coordinatorQueueStarted = DispatchSemaphore(value: 0)
        let releaseCoordinatorQueue = DispatchSemaphore(value: 0)
        let coordinatorQueueGroup = DispatchGroup()
        coordinatorQueue.async(group: coordinatorQueueGroup) {
            coordinatorQueueStarted.signal()
            _ = releaseCoordinatorQueue.wait(timeout: .now() + 10)
        }
        let coordinatorQueueStartResult = coordinatorQueueStarted.wait(timeout: .now() + 5)

        let syncHelper = SegmentsSyncHelperMock()
        syncHelper.results = [TestingHelper.segmentsSyncResult(msUpd: false, mlsUpd: false)]
        let readinessReturned = DispatchSemaphore(value: 0)
        let allowReadinessReturn = DispatchSemaphore(value: 0)
        let readinessResult = Atomic<Bool?>(nil)
        let worker: RetryableMySegmentsSyncWorker? = GatedReadinessWorker(
            telemetryProducer: nil,
            eventsManager: eventManager,
            backoffCounter: BackoffCounterStub(),
            avoidCache: false,
            changeNumbers: changeNumbers,
            syncHelper: syncHelper,
            readinessResult: readinessResult,
            readinessReturned: readinessReturned,
            allowReadinessReturn: allowReadinessReturn)
        XCTAssertNotNil(worker, "The real retryable membership worker must be used")
        guard let worker = worker else {
            releaseCoordinatorQueue.signal()
            coordinator.stop()
            return
        }
        let workerResult = Atomic<Bool?>(nil)
        let workerCompleted = DispatchSemaphore(value: 0)
        worker.completion = { success in
            workerResult.set(success)
            workerCompleted.signal()
        }
        let producerQueue = DispatchQueue(label: "test-coordinator-no-change-producer")
        producerQueue.async {
            coordinator.notifyInternalEvent(.splitsUpdated)
            worker.start()
        }

        _ = readinessReturned.wait(timeout: .now() + 1)
        releaseCoordinatorQueue.signal()

        let coordinatorDrain = drain(coordinatorQueue)
        let readinessProcessDrain = drain(processQueue)
        allowReadinessReturn.signal()
        let workerCompletionResult = workerCompleted.wait(timeout: .now() + 5)
        let finalProcessDrain = drain(processQueue)
        let callbackDrain = drain(callbackQueue)
        let coordinatorQueueCleanupResult = coordinatorQueueGroup.wait(timeout: .now() + 5)
        coordinator.stop()
        let stopCoordinatorDrain = drain(coordinatorQueue)
        let stopDataDrain = drain(dataAccessQueue)

        XCTAssertEqual(registrationProcessDrain, .success)
        XCTAssertEqual(registrationDataDrain, .success)
        XCTAssertEqual(registrationCallbackDrain, .success)
        XCTAssertEqual(prerequisitesDrain, .success)
        XCTAssertEqual(coordinatorQueueStartResult, .success)
        XCTAssertEqual(workerCompletionResult, .success)
        XCTAssertEqual(workerResult.value, true)
        XCTAssertEqual(coordinatorDrain, .success)
        XCTAssertEqual(readinessProcessDrain, .success)
        XCTAssertEqual(finalProcessDrain, .success)
        XCTAssertEqual(callbackDrain, .success)
        XCTAssertEqual(coordinatorQueueCleanupResult, .success)
        XCTAssertEqual(stopCoordinatorDrain, .success)
        XCTAssertEqual(stopDataDrain, .success)
        XCTAssertEqual(callbacks.values(), [])
        XCTAssertEqual(callbacks.count("update"), 0)
    }

    func testNoChangeSyncDuringQueuedReadinessDoesNotEmitSdkUpdate() {
        let eventManager = DefaultSplitEventsManager(config: SplitClientConfig(),
                                                      timeChecker: TimeChecker.forTesting())
        eventManager.start()

        let processQueue = reflectedQueue(named: "processQueue", from: eventManager)
        let dataAccessQueue = reflectedQueue(named: "dataAccessQueue", from: eventManager)
        XCTAssertNotNil(processQueue, "The events manager process queue must exist")
        XCTAssertNotNil(dataAccessQueue, "The events manager data-access queue must exist")
        guard let processQueue = processQueue, let dataAccessQueue = dataAccessQueue else {
            eventManager.stop()
            return
        }

        let callbacks = SyncProducerEventCallbackRecorder()
        let callbackQueue = DispatchQueue(label: "test-no-change-membership-callbacks")
        eventManager.register(event: .sdkUpdated,
                              task: SplitEventActionTask(action: {
                                  callbacks.record("update")
                              }, event: .sdkUpdated, runInBackground: true, queue: callbackQueue))
        let registrationProcessDrain = drain(processQueue)
        let registrationDataDrain = drain(dataAccessQueue)

        eventManager.notifyInternalEvent(.mySegmentsUpdated)
        eventManager.notifyInternalEvent(.myLargeSegmentsUpdated)
        let prerequisitesDrain = drain(processQueue)

        let processQueueStarted = DispatchSemaphore(value: 0)
        let releaseProcessQueue = DispatchSemaphore(value: 0)
        let processQueueGroup = DispatchGroup()
        processQueue.async(group: processQueueGroup) {
            processQueueStarted.signal()
            _ = releaseProcessQueue.wait(timeout: .now() + 10)
        }
        let processQueueStartResult = processQueueStarted.wait(timeout: .now() + 5)
        eventManager.notifyInternalEvent(.splitsUpdated)

        let syncHelper = SegmentsSyncHelperMock()
        syncHelper.results = [TestingHelper.segmentsSyncResult(msUpd: false, mlsUpd: false)]
        let secondNotification = DispatchSemaphore(value: 0)
        let worker = SecondMembershipNotificationWorker(
            telemetryProducer: nil,
            eventsManager: eventManager,
            backoffCounter: BackoffCounterStub(),
            avoidCache: false,
            changeNumbers: changeNumbers,
            syncHelper: syncHelper,
            secondNotification: secondNotification)
        let workerResult = Atomic<Bool?>(nil)
        let workerCompleted = DispatchSemaphore(value: 0)
        worker.completion = { success in
            workerResult.set(success)
            workerCompleted.signal()
        }
        worker.start()

        _ = secondNotification.wait(timeout: .now() + 1)
        releaseProcessQueue.signal()

        let workerCompletionResult = workerCompleted.wait(timeout: .now() + 5)
        let finalProcessDrain = drain(processQueue)
        let callbackDrain = drain(callbackQueue)
        let processQueueCleanupResult = processQueueGroup.wait(timeout: .now() + 5)
        eventManager.stop()

        XCTAssertEqual(registrationProcessDrain, .success)
        XCTAssertEqual(registrationDataDrain, .success)
        XCTAssertEqual(prerequisitesDrain, .success)
        XCTAssertEqual(processQueueStartResult, .success)
        XCTAssertEqual(workerCompletionResult, .success)
        XCTAssertEqual(workerResult.value, true)
        XCTAssertEqual(finalProcessDrain, .success)
        XCTAssertEqual(callbackDrain, .success)
        XCTAssertEqual(processQueueCleanupResult, .success)
        XCTAssertEqual(callbacks.values(), [])
        XCTAssertEqual(callbacks.count("update"), 0)
    }

    func testSyncProducerReadinessThroughCoordinatorWaitsForQueuedReady() {
        for producer in SyncProducer.allCases {
            let eventManager = DefaultSplitEventsManager(config: SplitClientConfig(),
                                                          timeChecker: TimeChecker.forTesting())
            let coordinator = MainSplitEventsManager()
            coordinator.add(eventManager, forKey: Key(matchingKey: producer.rawValue))

            let coordinatorQueue = reflectedQueue(named: "queue", from: coordinator)
            let processQueue = reflectedQueue(named: "processQueue", from: eventManager)
            XCTAssertNotNil(coordinatorQueue, "\(producer.rawValue) coordinator queue must exist")
            XCTAssertNotNil(processQueue, "\(producer.rawValue) process queue must exist")
            guard let coordinatorQueue = coordinatorQueue, let processQueue = processQueue else {
                coordinator.stop()
                continue
            }

            eventManager.notifyInternalEvent(.mySegmentsUpdated)
            eventManager.notifyInternalEvent(.myLargeSegmentsUpdated)
            let prerequisitesDrain = drain(processQueue)

            let coordinatorQueueStarted = DispatchSemaphore(value: 0)
            let releaseCoordinatorQueue = DispatchSemaphore(value: 0)
            let coordinatorQueueGroup = DispatchGroup()
            coordinatorQueue.async(group: coordinatorQueueGroup) {
                coordinatorQueueStarted.signal()
                _ = releaseCoordinatorQueue.wait(timeout: .now() + 10)
            }
            let coordinatorQueueStartResult = coordinatorQueueStarted.wait(timeout: .now() + 5)

            let readinessResult = Atomic<Bool?>(nil)
            let readinessReturned = DispatchSemaphore(value: 0)
            let readinessGroup = DispatchGroup()
            let workerQueue = DispatchQueue(label: "test-\(producer.rawValue)-readiness")
            workerQueue.async(group: readinessGroup) {
                coordinator.notifyInternalEvent(.splitsUpdated)
                let isReady: Bool
                switch producer {
                case .retryable:
                    isReady = BaseRetryableSyncWorker(eventsManager: coordinator,
                                                      backoffCounter: BackoffCounterStub()).isSdkReadyTriggered()
                case .periodic:
                    isReady = BasePeriodicSyncWorker(timer: PeriodicTimerStub(),
                                                     eventsManager: coordinator).isSdkReadyFired()
                }
                readinessResult.set(isReady)
                readinessReturned.signal()
            }

            let preReleaseResult = readinessReturned.wait(timeout: .now() + 1)
            releaseCoordinatorQueue.signal()
            let postReleaseResult = readinessGroup.wait(timeout: .now() + 5)
            let coordinatorDrain = drain(coordinatorQueue)
            let finalProcessDrain = drain(processQueue)
            let coordinatorQueueCleanupResult = coordinatorQueueGroup.wait(timeout: .now() + 5)
            coordinator.stop()
            let stopCoordinatorDrain = drain(coordinatorQueue)

            XCTAssertEqual(prerequisitesDrain, .success, "\(producer.rawValue) prerequisites must drain")
            XCTAssertEqual(coordinatorQueueStartResult, .success, "\(producer.rawValue) coordinator queue must start")
            XCTAssertEqual(preReleaseResult, .timedOut,
                           "\(producer.rawValue) readiness must wait for queued ready processing")
            XCTAssertEqual(postReleaseResult, .success,
                           "\(producer.rawValue) readiness must complete after release")
            XCTAssertEqual(coordinatorDrain, .success, "\(producer.rawValue) coordinator queue must drain")
            XCTAssertEqual(finalProcessDrain, .success, "\(producer.rawValue) process queue must drain")
            XCTAssertEqual(coordinatorQueueCleanupResult, .success,
                           "\(producer.rawValue) coordinator queue cleanup must complete")
            XCTAssertEqual(stopCoordinatorDrain, .success, "\(producer.rawValue) coordinator stop must drain")
            XCTAssertEqual(readinessResult.value, true, "\(producer.rawValue) readiness must be true after release")
        }
    }

    func changeNumbers(_ msChangeNumber: Int64 = -1, mlsChangeNumber: Int64) -> SegmentsChangeNumber {
        return SegmentsChangeNumber(msChangeNumber: msChangeNumber, mlsChangeNumber: mlsChangeNumber)
    }

    private func reflectedQueue(named name: String, from eventManager: Any) -> DispatchQueue? {
        return Mirror(reflecting: eventManager).children
            .first { $0.label == name }?.value as? DispatchQueue
    }

    private func drain(_ queue: DispatchQueue) -> DispatchTimeoutResult {
        let drained = DispatchSemaphore(value: 0)
        queue.async {
            drained.signal()
        }
        return drained.wait(timeout: .now() + 5)
    }
}

private enum SyncProducer: String, CaseIterable, Sendable {
    case retryable
    case periodic
}

private final class SyncProducerEventCallbackRecorder: @unchecked Sendable {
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

private final class GatedReadinessWorker: RetryableMySegmentsSyncWorker, @unchecked Sendable {
    private let readinessResult: Atomic<Bool?>
    private let readinessReturned: DispatchSemaphore
    private let allowReadinessReturn: DispatchSemaphore

    init(telemetryProducer: TelemetryRuntimeProducer?,
         eventsManager: SplitEventsManager,
         backoffCounter: BackoffCounter,
         avoidCache: Bool,
         changeNumbers: SegmentsChangeNumber,
         syncHelper: SegmentsSyncHelper,
         readinessResult: Atomic<Bool?>,
         readinessReturned: DispatchSemaphore,
         allowReadinessReturn: DispatchSemaphore) {
        self.readinessResult = readinessResult
        self.readinessReturned = readinessReturned
        self.allowReadinessReturn = allowReadinessReturn
        super.init(telemetryProducer: telemetryProducer,
                   eventsManager: eventsManager,
                   backoffCounter: backoffCounter,
                   avoidCache: avoidCache,
                   changeNumbers: changeNumbers,
                   syncHelper: syncHelper)
    }

    override func isSdkReadyTriggered() -> Bool {
        let result = super.isSdkReadyTriggered()
        readinessResult.set(result)
        readinessReturned.signal()
        _ = allowReadinessReturn.wait(timeout: .now() + 10)
        return result
    }
}

private final class SecondMembershipNotificationWorker: RetryableMySegmentsSyncWorker, @unchecked Sendable {
    private let secondNotification: DispatchSemaphore

    init(telemetryProducer: TelemetryRuntimeProducer?,
         eventsManager: SplitEventsManager,
         backoffCounter: BackoffCounter,
         avoidCache: Bool,
         changeNumbers: SegmentsChangeNumber,
         syncHelper: SegmentsSyncHelper,
         secondNotification: DispatchSemaphore) {
        self.secondNotification = secondNotification
        super.init(telemetryProducer: telemetryProducer,
                   eventsManager: eventsManager,
                   backoffCounter: backoffCounter,
                   avoidCache: avoidCache,
                   changeNumbers: changeNumbers,
                   syncHelper: syncHelper)
    }

    override func notifyUpdate(_ event: SplitInternalEventWithMetadata) {
        super.notifyUpdate(event)
        if event.type == .myLargeSegmentsUpdated {
            secondNotification.signal()
        }
    }
}
