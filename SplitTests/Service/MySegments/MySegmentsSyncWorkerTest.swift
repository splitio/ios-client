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

    func testNoChangeReadinessFalseBeforeCoordinatorFanOutDoesNotEmitSdkUpdate() {
        assertNoChangePublicationAfterReadinessEmitsNoUpdate(splitsRoute: .coordinator)
    }

    func testNoChangeReadinessFalseBeforeDirectReadinessDoesNotEmitSdkUpdate() {
        assertNoChangePublicationAfterReadinessEmitsNoUpdate(splitsRoute: .direct)
    }

    func testChangedSyncPublishesSingleCompletionFlaggedAsChanged() {
        var executedCases = 0

        let membershipOnly = runMembershipSync(msUpdated: true, mlsUpdated: false, executedCases: &executedCases)
        XCTAssertEqual(membershipOnly.publicationCount, 1, "ms-only change must publish one completion")
        XCTAssertEqual(membershipOnly.publishedTypes, [.mySegmentsSyncCompleted], "ms-only change publication type")
        XCTAssertEqual(membershipOnly.publishedChangeFlags, [true], "ms-only change must be flagged as changed")

        let largeMembershipOnly = runMembershipSync(msUpdated: false, mlsUpdated: true, executedCases: &executedCases)
        XCTAssertEqual(largeMembershipOnly.publicationCount, 1, "mls-only change must publish one completion")
        XCTAssertEqual(largeMembershipOnly.publishedTypes, [.mySegmentsSyncCompleted], "mls-only change publication type")
        XCTAssertEqual(largeMembershipOnly.publishedChangeFlags, [true], "mls-only change must be flagged as changed")

        let bothMemberships = runMembershipSync(msUpdated: true, mlsUpdated: true, executedCases: &executedCases)
        XCTAssertEqual(bothMemberships.publicationCount, 1, "ms and mls change must publish one completion")
        XCTAssertEqual(bothMemberships.publishedTypes, [.mySegmentsSyncCompleted], "ms and mls change publication type")
        XCTAssertEqual(bothMemberships.publishedChangeFlags, [true], "ms and mls change must be flagged as changed")

        XCTAssertEqual(executedCases, 3, "All three changed-membership cases must run to completion")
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

    private func assertNoChangePublicationAfterReadinessEmitsNoUpdate(splitsRoute: SplitsRoute,
                                                                       file: StaticString = #filePath,
                                                                       line: UInt = #line) {
        let eventManager = DefaultSplitEventsManager(config: SplitClientConfig(),
                                                      timeChecker: TimeChecker.forTesting())
        let coordinator = MainSplitEventsManager()
        switch splitsRoute {
        case .coordinator:
            coordinator.add(eventManager, forKey: Key(matchingKey: "membership-publication-coordinator"))
        case .direct:
            eventManager.start()
        }

        let coordinatorQueue = reflectedQueue(named: "queue", from: coordinator)
        let processQueue = reflectedQueue(named: "processQueue", from: eventManager)
        let dataAccessQueue = reflectedQueue(named: "dataAccessQueue", from: eventManager)
        XCTAssertNotNil(coordinatorQueue, "The coordinator queue must exist", file: file, line: line)
        XCTAssertNotNil(processQueue, "The events manager process queue must exist", file: file, line: line)
        XCTAssertNotNil(dataAccessQueue, "The events manager data-access queue must exist", file: file, line: line)
        guard let coordinatorQueue = coordinatorQueue,
              let processQueue = processQueue,
              let dataAccessQueue = dataAccessQueue else {
            coordinator.stop()
            eventManager.stop()
            return
        }

        let callbacks = SyncProducerEventCallbackRecorder()
        let callbackQueue = DispatchQueue(label: "test-membership-publication-callbacks-\(splitsRoute.rawValue)")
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

        let syncHelper = SegmentsSyncHelperMock()
        syncHelper.results = [TestingHelper.segmentsSyncResult(msUpd: false, mlsUpd: false)]
        let publicationEntered = DispatchSemaphore(value: 0)
        let releasePublication = DispatchSemaphore(value: 0)
        defer { releasePublication.signal() }
        let worker = PublicationGatedMembershipWorker(
            telemetryProducer: nil,
            eventsManager: eventManager,
            backoffCounter: BackoffCounterStub(),
            avoidCache: false,
            changeNumbers: changeNumbers,
            syncHelper: syncHelper,
            publicationEntered: publicationEntered,
            releasePublication: releasePublication)
        let workerResult = Atomic<Bool?>(nil)
        let workerCompleted = DispatchSemaphore(value: 0)
        worker.completion = { success in
            workerResult.set(success)
            workerCompleted.signal()
        }
        worker.start()

        let publicationEntryResult = publicationEntered.wait(timeout: .now() + 5)
        let readinessAtPublicationEntry = eventManager.eventAlreadyTriggeredForSync(event: .sdkReady)

        switch splitsRoute {
        case .coordinator:
            coordinator.notifyInternalEvent(.splitsUpdated)
        case .direct:
            eventManager.notifyInternalEvent(.splitsUpdated)
        }
        let readinessProcessDrain = drain(processQueue)
        let readinessBeforeRelease = eventManager.eventAlreadyTriggeredForSync(event: .sdkReady)

        releasePublication.signal()
        let workerCompletionResult = workerCompleted.wait(timeout: .now() + 5)
        let finalProcessDrain = drain(processQueue)
        let callbackDrain = drain(callbackQueue)
        coordinator.stop()
        eventManager.stop()
        let stopCoordinatorDrain = drain(coordinatorQueue)
        let stopDataDrain = drain(dataAccessQueue)

        XCTAssertEqual(registrationProcessDrain, .success, file: file, line: line)
        XCTAssertEqual(registrationDataDrain, .success, file: file, line: line)
        XCTAssertEqual(registrationCallbackDrain, .success, file: file, line: line)
        XCTAssertEqual(prerequisitesDrain, .success, file: file, line: line)
        XCTAssertEqual(publicationEntryResult, .success, "Publication must start before readiness", file: file, line: line)
        XCTAssertFalse(readinessAtPublicationEntry, "SDK must not be ready when publication starts", file: file, line: line)
        XCTAssertEqual(readinessProcessDrain, .success, file: file, line: line)
        XCTAssertTrue(readinessBeforeRelease, "SDK must become ready before publication is released", file: file, line: line)
        XCTAssertEqual(workerCompletionResult, .success, file: file, line: line)
        XCTAssertEqual(workerResult.value, true, file: file, line: line)
        XCTAssertEqual(finalProcessDrain, .success, file: file, line: line)
        XCTAssertEqual(callbackDrain, .success, file: file, line: line)
        XCTAssertEqual(stopCoordinatorDrain, .success, file: file, line: line)
        XCTAssertEqual(stopDataDrain, .success, file: file, line: line)
        XCTAssertEqual(callbacks.values(), [], file: file, line: line)
        XCTAssertEqual(callbacks.count("update"), 0, file: file, line: line)
        XCTAssertEqual(worker.publicationCount, 1, "Membership sync must publish one completion", file: file, line: line)
        XCTAssertEqual(worker.publicationGateResult, .success,
                       "The publication gate must be released within its bound", file: file, line: line)
        XCTAssertEqual(worker.publishedTypes, [.mySegmentsSyncCompleted], file: file, line: line)
        XCTAssertEqual(worker.publishedChangeFlags, [false], file: file, line: line)
    }

    private func runMembershipSync(msUpdated: Bool,
                                   mlsUpdated: Bool,
                                   executedCases: inout Int,
                                   file: StaticString = #filePath,
                                   line: UInt = #line) -> PublicationGatedMembershipWorker {
        let caseName = "ms: \(msUpdated), mls: \(mlsUpdated)"
        let eventsManager = SplitEventsManagerMock()
        let syncHelper = SegmentsSyncHelperMock()
        syncHelper.results = [TestingHelper.segmentsSyncResult(msUpd: msUpdated, mlsUpd: mlsUpdated)]
        let publicationEntered = DispatchSemaphore(value: 0)
        let releasePublication = DispatchSemaphore(value: 0)
        releasePublication.signal()
        let worker = PublicationGatedMembershipWorker(
            telemetryProducer: nil,
            eventsManager: eventsManager,
            backoffCounter: BackoffCounterStub(),
            avoidCache: false,
            changeNumbers: changeNumbers,
            syncHelper: syncHelper,
            publicationEntered: publicationEntered,
            releasePublication: releasePublication)
        let workerResult = Atomic<Bool?>(nil)
        let workerCompleted = DispatchSemaphore(value: 0)
        worker.completion = { success in
            workerResult.set(success)
            workerCompleted.signal()
        }
        worker.start()

        let publicationEntryResult = publicationEntered.wait(timeout: .now() + 5)
        let workerCompletionResult = workerCompleted.wait(timeout: .now() + 5)

        XCTAssertEqual(publicationEntryResult, .success, "\(caseName) publication must start", file: file, line: line)
        XCTAssertEqual(workerCompletionResult, .success, "\(caseName) worker must complete", file: file, line: line)
        XCTAssertEqual(workerResult.value, true, "\(caseName) worker must succeed", file: file, line: line)
        XCTAssertEqual(worker.publicationGateResult, .success,
                       "\(caseName) publication gate must pass within its bound", file: file, line: line)
        XCTAssertEqual(syncHelper.syncCallCount, 1, "\(caseName) must sync exactly once", file: file, line: line)
        XCTAssertTrue(eventsManager.isSegmentsReadyFired,
                      "\(caseName) completion must reach the events manager", file: file, line: line)
        executedCases += 1
        return worker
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

private enum SplitsRoute: String {
    case coordinator
    case direct
}

private final class PublicationGatedMembershipWorker: RetryableMySegmentsSyncWorker, @unchecked Sendable {
    private let publicationEntered: DispatchSemaphore
    private let releasePublication: DispatchSemaphore
    private let publications = AtomicInt(0)
    private let gateResult = Atomic<DispatchTimeoutResult?>(nil)
    private let published = Atomic<[SplitInternalEventWithMetadata]>([])

    var publicationCount: Int {
        return publications.value
    }

    var publicationGateResult: DispatchTimeoutResult? {
        return gateResult.value
    }

    var publishedTypes: [SplitInternalEvent] {
        return published.value.map { $0.type }
    }

    var publishedChangeFlags: [Bool?] {
        return published.value.map { $0.extra as? Bool }
    }

    init(telemetryProducer: TelemetryRuntimeProducer?,
         eventsManager: SplitEventsManager,
         backoffCounter: BackoffCounter,
         avoidCache: Bool,
         changeNumbers: SegmentsChangeNumber,
         syncHelper: SegmentsSyncHelper,
         publicationEntered: DispatchSemaphore,
         releasePublication: DispatchSemaphore) {
        self.publicationEntered = publicationEntered
        self.releasePublication = releasePublication
        super.init(telemetryProducer: telemetryProducer,
                   eventsManager: eventsManager,
                   backoffCounter: backoffCounter,
                   avoidCache: avoidCache,
                   changeNumbers: changeNumbers,
                   syncHelper: syncHelper)
    }

    override func notifyUpdate(_ event: SplitInternalEventWithMetadata) {
        published.mutate { $0.append(event) }
        if publications.addAndGet(1) == 1 {
            publicationEntered.signal()
            gateResult.set(releasePublication.wait(timeout: .now() + 10))
        }
        super.notifyUpdate(event)
    }
}
