//
//  ByKeyFacadeTest.swift
//  SplitTests
//
//  Created by Javier Avrudsky on 13-Mar-2022.
//  Copyright © 2022 Split. All rights reserved.
//

import Foundation
import XCTest
@testable import Split

class ByKeyFacadeTest: XCTestCase {

    var byKeyFacade: ByKeyFacade!
    var componentGroups: [Key: ByKeyComponentGroup]!

    override func setUp() {
        byKeyFacade = DefaultByKeyFacade(timeChecker: TimeChecker.forTesting())
        componentGroups = [Key: ByKeyComponentGroup]()
        for i in 0..<10 {
            let key = buildKey(i)
            let attrStorage = ByKeyAttributesStorageStub(userKey: key.matchingKey,
                                                         attributesStorage: AttributesStorageStub())
            let group = ByKeyComponentGroup(splitClient: SplitClientStub(),
                eventsManager: SplitEventsManagerStub(),
                                           mySegmentsSynchronizer: MySegmentsSynchronizerStub(),
                                           attributesStorage: attrStorage)
            componentGroups[key] = group
            byKeyFacade.append(group, forKey: key)
        }
    }

    func testAppendRemove() {

        // Add the group, start periodic fetching. Values should be true
        // Then remove synchronizer, reset stub and test again.
        // Values should be false because synchronizer is not in group anymore
        let key = Key(matchingKey: "someKey")
        let attributesStorage = ByKeyAttributesStorageStub(userKey: key.matchingKey,
                                                           attributesStorage: AttributesStorageStub())
        let group = ByKeyComponentGroup(splitClient: SplitClientStub(),
                                        eventsManager: SplitEventsManagerStub(),
                                        mySegmentsSynchronizer: MySegmentsSynchronizerStub(),
                                        attributesStorage: attributesStorage)
        byKeyFacade.append(group, forKey: key)
        byKeyFacade.startPeriodicSync()
        byKeyFacade.stopPeriodicSync()



        var res = [String: Bool]()
        for (gkey, gvalue) in componentGroups {
            res[buildMapKey(key: gkey, function: "started")] = stub(gvalue.mySegmentsSynchronizer).startPeriodicFetchingCalled
            res[buildMapKey(key: gkey, function: "stopped")] = stub(gvalue.mySegmentsSynchronizer).stopPeriodicFetchingCalled
        }

        for (_, gvalue) in componentGroups {
            let syncStub = stub(gvalue.mySegmentsSynchronizer)
            syncStub.startPeriodicFetchingCalled = false
            syncStub.stopPeriodicFetchingCalled = false
        }

        _ = byKeyFacade.removeAndCount(forKey: key)

        byKeyFacade.startPeriodicSync()
        byKeyFacade.stopPeriodicSync()

        var res1 = [String: Bool]()
        for (gkey, gvalue) in componentGroups {
            res1[buildMapKey(key: gkey, function: "started")] = stub(gvalue.mySegmentsSynchronizer).startPeriodicFetchingCalled
            res1[buildMapKey(key: gkey, function: "stopped")] = stub(gvalue.mySegmentsSynchronizer).stopPeriodicFetchingCalled
        }

        for (_, value) in res {
            XCTAssertTrue(value)
            XCTAssertTrue(value)
        }
    }

    func testLoadDataFromCache() {

        setupTest { key in
            byKeyFacade.loadMySegmentsFromCache(forKey: key.matchingKey)
            byKeyFacade.loadAttributesFromCache(forKey: key.matchingKey)
        }
        sleep(1)
        assertThis { keyNum, group in
            if keyNum < 5 {
                XCTAssertTrue(stub(group.mySegmentsSynchronizer).loadMySegmentsFromCacheCalled)
                XCTAssertTrue(stub(group.attributesStorage).loadLocalCalled)
            } else {
                XCTAssertFalse(stub(group.mySegmentsSynchronizer).loadMySegmentsFromCacheCalled)
                XCTAssertFalse(stub(group.attributesStorage).loadLocalCalled)
            }
        }
    }

    func testSynchronize() {

        setupTest { key in
            byKeyFacade.syncMySegments(forKey: key.matchingKey)
        }

        assertThis { keyNum, group in
            if keyNum < 5 {
                XCTAssertTrue(stub(group.mySegmentsSynchronizer).synchronizeMySegmentsCalled)
            } else {
                XCTAssertFalse(stub(group.mySegmentsSynchronizer).synchronizeMySegmentsCalled)
            }
        }
    }

    func testForceSync() {
        setupTest { key, i in
            let cn = i * 100
            let cns = SegmentsChangeNumber(msChangeNumber: cn.asInt64(), mlsChangeNumber: cn.asInt64() + 100)
            let delay = i * 10
            byKeyFacade.forceMySegmentsSync(forKey: key.matchingKey, changeNumbers: cns, delay: delay.asInt64())
        }

        assertThis { keyNum, group in
            let sync = stub(group.mySegmentsSynchronizer)
            let params: ForceMySegmentsParams? = sync.forceMySegmentsSyncParams
            if keyNum < 5 {
                XCTAssertEqual(params?.segmentsCn.msChangeNumber, (keyNum * 100).asInt64())
                XCTAssertEqual(params?.segmentsCn.mlsChangeNumber, (keyNum * 100 + 100).asInt64())
                XCTAssertEqual(params?.delay, (keyNum * 10).asInt64())
                XCTAssertTrue(sync.forceMySegmentsSyncCalled)
            } else {
                XCTAssertFalse(sync.forceMySegmentsSyncCalled)
            }
        }
    }

    func testNoPeriodicSync() {
        assertThis { keyNum, group in
            XCTAssertFalse(stub(group.mySegmentsSynchronizer).startPeriodicFetchingCalled)
            XCTAssertFalse(stub(group.mySegmentsSynchronizer).stopPeriodicFetchingCalled)
        }
    }

    func testPeriodicStartStop() {
        
        byKeyFacade.startPeriodicSync()
        byKeyFacade.stopPeriodicSync()

        assertThis { keyNum, group in
            XCTAssertTrue(stub(group.mySegmentsSynchronizer).startPeriodicFetchingCalled)
            XCTAssertTrue(stub(group.mySegmentsSynchronizer).stopPeriodicFetchingCalled)

        }
    }

    func testPeriodicStartPauseResumeStop() {

        byKeyFacade.startPeriodicSync()
        byKeyFacade.pause()
        byKeyFacade.resume()
        byKeyFacade.stopPeriodicSync()

        assertThis { keyNum, group in
            XCTAssertTrue(stub(group.mySegmentsSynchronizer).startPeriodicFetchingCalled)
            XCTAssertTrue(stub(group.mySegmentsSynchronizer).pauseCalled)
            XCTAssertTrue(stub(group.mySegmentsSynchronizer).resumeCalled)
            XCTAssertTrue(stub(group.mySegmentsSynchronizer).stopPeriodicFetchingCalled)
        }
    }

    func testDestroy() {

        byKeyFacade.startPeriodicSync()
        byKeyFacade.stop()

        assertThis { keyNum, group in
            XCTAssertTrue(stub(group.mySegmentsSynchronizer).startPeriodicFetchingCalled)
            XCTAssertTrue(stub(group.mySegmentsSynchronizer).stopPeriodicFetchingCalled)
            XCTAssertTrue(stub(group.mySegmentsSynchronizer).destroyCalled)
            XCTAssertTrue(stub(group.attributesStorage).destroyCalled)
            XCTAssertTrue(stub(group.eventsManager).stopCalled)
        }
    }

    func testStartSyncForKey() {
        let attributesLoaded = expectation(description: "Attributes loaded from cache")
        attributesLoaded.expectedFulfillmentCount = 5
        setupTest { key in
            stub(componentGroups[key]!.attributesStorage).loadLocalCallback = {
                attributesLoaded.fulfill()
            }
            byKeyFacade.startSync(forKey: key)
        }
        wait(for: [attributesLoaded], timeout: 1)

        assertThis { keyNum, group in
            if keyNum < 5 {
                XCTAssertTrue(stub(group.mySegmentsSynchronizer).loadMySegmentsFromCacheCalled)
                XCTAssertTrue(stub(group.mySegmentsSynchronizer).synchronizeMySegmentsCalled)
                XCTAssertTrue(stub(group.attributesStorage).loadLocalCalled)
                XCTAssertFalse(stub(group.mySegmentsSynchronizer).startPeriodicFetchingCalled)
            } else {
                XCTAssertFalse(stub(group.attributesStorage).loadLocalCalled)
            }
        }
    }

    func testStartSyncForKeyPolling() {
        byKeyFacade.startPeriodicSync()
        let attributesLoaded = expectation(description: "Attributes loaded from cache")
        attributesLoaded.expectedFulfillmentCount = 5
        setupTest { key in
            stub(componentGroups[key]!.attributesStorage).loadLocalCallback = {
                attributesLoaded.fulfill()
            }
            byKeyFacade.startSync(forKey: key)
        }
        wait(for: [attributesLoaded], timeout: 1)

        assertThis { keyNum, group in
            if keyNum < 5 {
                XCTAssertTrue(stub(group.mySegmentsSynchronizer).loadMySegmentsFromCacheCalled)
                XCTAssertTrue(stub(group.mySegmentsSynchronizer).synchronizeMySegmentsCalled)
                XCTAssertTrue(stub(group.attributesStorage).loadLocalCalled)
                XCTAssertTrue(stub(group.mySegmentsSynchronizer).startPeriodicFetchingCalled)
            } else {
                XCTAssertFalse(stub(group.attributesStorage).loadLocalCalled)
            }
        }
    }

    func testLoadAttributesFromCacheNotifiesAfterLoad() {
        let key = buildKey(0)
        let group = componentGroups[key]!
        let recorder = AttributeLoadingOrderRecorder()
        let attributesLoaded = expectation(description: "Attributes loaded notification")
        stub(group.attributesStorage).loadLocalCallback = {
            recorder.record("load")
        }
        stub(group.eventsManager).notifyInternalEventCallback = { event in
            guard case .attributesLoadedFromCache = event else { return }
            recorder.record("attributesLoadedFromCache")
            attributesLoaded.fulfill()
        }

        byKeyFacade.loadAttributesFromCache(forKey: key.matchingKey)

        wait(for: [attributesLoaded], timeout: 1)
        XCTAssertEqual(recorder.events, ["load", "attributesLoadedFromCache"])
    }

    func testLoadAttributesFromCacheDoesNotRetainFacadeOrNotifyAfterDestroy() {
        let key = buildKey(0)
        let attributesStorage = ByKeyAttributesStorageStub(userKey: key.matchingKey,
                                                           attributesStorage: AttributesStorageStub())
        let eventsManager = SplitEventsManagerStub()
        let group = ByKeyComponentGroup(splitClient: SplitClientStub(),
                                        eventsManager: eventsManager,
                                        mySegmentsSynchronizer: MySegmentsSynchronizerStub(),
                                        attributesStorage: attributesStorage)
        let loadStarted = DispatchSemaphore(value: 0)
        let loadRelease = DispatchSemaphore(value: 0)
        let loadFinished = DispatchSemaphore(value: 0)
        let attributesNotification = expectation(description: "Attributes notification after destroy")
        attributesNotification.isInverted = true
        weak var weakFacade: DefaultByKeyFacade?
        defer { loadRelease.signal() }

        attributesStorage.loadLocalCallback = {
            loadStarted.signal()
            _ = loadRelease.wait(timeout: .now() + 5)
            loadFinished.signal()
        }
        eventsManager.notifyInternalEventCallback = { event in
            guard case .attributesLoadedFromCache = event else { return }
            attributesNotification.fulfill()
        }

        autoreleasepool {
            let facade = DefaultByKeyFacade(timeChecker: TimeChecker.forTesting())
            weakFacade = facade
            facade.append(group, forKey: key)
            facade.loadAttributesFromCache(forKey: key.matchingKey)
            XCTAssertEqual(loadStarted.wait(timeout: .now() + 10), .success)
            _ = facade.removeAndCount(forKey: key)
        }

        XCTAssertNil(weakFacade)
        loadRelease.signal()
        XCTAssertEqual(loadFinished.wait(timeout: .now() + 15), .success)
        wait(for: [attributesNotification], timeout: 0.5)
        XCTAssertTrue(attributesStorage.loadLocalCalled)
    }

    func testLoadAttributesFromCacheDoesNotLogWhenFacadeReleased() {
        withCapturedLogs { printer in
            let key = buildKey(0)
            let group = componentGroups[key]!
            let gateStarted = DispatchSemaphore(value: 0)
            let gateRelease = DispatchSemaphore(value: 0)
            defer { gateRelease.signal() }
            DispatchQueue.general.async(flags: .barrier) {
                gateStarted.signal()
                _ = gateRelease.wait(timeout: .now() + 5)
            }
            XCTAssertEqual(gateStarted.wait(timeout: .now() + 5), .success)

            weak var weakFacade: DefaultByKeyFacade?
            autoreleasepool {
                let facade = DefaultByKeyFacade(timeChecker: TimeChecker.forTesting())
                weakFacade = facade
                facade.append(group, forKey: key)
                facade.loadAttributesFromCache(forKey: key.matchingKey)
            }
            gateRelease.signal()
            drainGeneralQueue()

            XCTAssertNil(weakFacade)
            XCTAssertFalse(stub(group.attributesStorage).loadLocalCalled)
            XCTAssertEqual(attributeLoadLogCount(in: printer), 0)
        }
    }

    func testLoadAttributesFromCacheDoesNotLogWhenGroupsUnregistered() {
        withCapturedLogs { printer in
            let key = buildKey(0)
            let group = componentGroups[key]!
            let facade = DefaultByKeyFacade(timeChecker: TimeChecker.forTesting())
            facade.append(group, forKey: key)
            let gateStarted = DispatchSemaphore(value: 0)
            let gateRelease = DispatchSemaphore(value: 0)
            defer { gateRelease.signal() }
            DispatchQueue.general.async(flags: .barrier) {
                gateStarted.signal()
                _ = gateRelease.wait(timeout: .now() + 5)
            }
            XCTAssertEqual(gateStarted.wait(timeout: .now() + 5), .success)

            facade.loadAttributesFromCache(forKey: key.matchingKey)
            _ = facade.removeAndCount(forKey: key)
            gateRelease.signal()
            drainGeneralQueue()

            XCTAssertFalse(stub(group.attributesStorage).loadLocalCalled)
            XCTAssertEqual(attributeLoadLogCount(in: printer), 0)
        }
    }

    func testLoadAttributesFromCacheLogsWhenLoadRuns() {
        withCapturedLogs { printer in
            let key = buildKey(0)
            let group = componentGroups[key]!
            let facade = DefaultByKeyFacade(timeChecker: TimeChecker.forTesting())
            facade.append(group, forKey: key)

            facade.loadAttributesFromCache(forKey: key.matchingKey)
            drainGeneralQueue()

            XCTAssertTrue(stub(group.attributesStorage).loadLocalCalled)
            XCTAssertEqual(attributeLoadLogCount(in: printer), 1)
        }
    }

    private func withCapturedLogs(_ test: (LogPrinterStub) -> Void) {
        let savedPrinter = Logger.shared.printer
        let savedLevel = Logger.shared.level
        let printer = LogPrinterStub()
        Logger.shared.printer = printer
        Logger.shared.level = .verbose
        defer {
            Logger.shared.printer = savedPrinter
            Logger.shared.level = savedLevel
        }
        test(printer)
    }

    private func drainGeneralQueue() {
        let drained = DispatchSemaphore(value: 0)
        DispatchQueue.general.async(flags: .barrier) {
            drained.signal()
        }
        XCTAssertEqual(drained.wait(timeout: .now() + 10), .success)
    }

    private func attributeLoadLogCount(in printer: LogPrinterStub) -> Int {
        printer.logsSnapshot().filter {
            $0.contains("Time until attributes loaded from cache")
        }.count
    }

    private func setupTest(_ test: (Key) -> Void) {
        for i in 0..<5 {
            test(buildKey(i))
        }
    }

    private func setupTest(_ test: (Key, Int) -> Void) {
        for i in 0..<5 {
            test(buildKey(i), i)
        }
    }


    private func buildKey(_ num: Int) -> Key {
        return Key(matchingKey: "key_\(num)")
    }

    private func assertThis(_ test: (Int, ByKeyComponentGroup) -> Void) {
        for i in 0..<10 {
            let sync = componentGroups[buildKey(i)]!
            test(i, sync)
        }
    }

    func stub(_ mySegmentsSynchronizer: MySegmentsSynchronizer) -> MySegmentsSynchronizerStub {
        return mySegmentsSynchronizer as! MySegmentsSynchronizerStub
    }

    func stub(_ eventsManager: SplitEventsManager) -> SplitEventsManagerStub {
        return eventsManager as! SplitEventsManagerStub
    }

    func stub(_ attributesStorage: ByKeyAttributesStorage) -> ByKeyAttributesStorageStub {
        return attributesStorage as! ByKeyAttributesStorageStub
    }

    private func buildMapKey(key: Key, function: String) -> String {
        return "\(key.matchingKey)_\(function)"
    }
}

private final class AttributeLoadingOrderRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var recordedEvents = [String]()

    var events: [String] {
        lock.lock()
        defer { lock.unlock() }
        return recordedEvents
    }

    func record(_ event: String) {
        lock.lock()
        recordedEvents.append(event)
        lock.unlock()
    }
}

