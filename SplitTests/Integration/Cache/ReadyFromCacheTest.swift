//
//  ReadyFromCacheTest.swift
//  SplitTests
//
//  Created by Javier Avrudsky on 25/02/2021.
//  Copyright © 2021 Split. All rights reserved.
//

import Foundation

import XCTest
@testable import Split

private let issue68DefaultKey = "issue68-default"
private let issue68AdditionalKey = "issue68-additional"
private let issue68PersistedAttributes = ["source": "persisted", "shared": "stored"]

class ReadyFromCacheTest: XCTestCase {
    var globalCacheReadyFired: Atomic<Bool>!
    var globalReadyFired : Atomic<Bool>!
    var jsonChanges: [String]!
    var changes: [TargetingRulesChange]!
    let splitName = "workm"
    var streamingBinding: TestStreamResponseBinding?
    var numbers = [500, 1000, 2000, 3000, 4000]
    var changeHitIndex: AtomicInt!
    var receivedChangeNumber: [Int64]!

    let dbqueue = DispatchQueue(label: "testqueue", target: DispatchQueue.test)

    override func setUp() {
        receivedChangeNumber = Array(repeating: 0, count: 100)
        globalCacheReadyFired = Atomic(false)
        globalReadyFired = Atomic(false)
        changeHitIndex = AtomicInt(0) // First hit will be with index == 0. Index == 0 if for cache
        changes = [TargetingRulesChange]()
        jsonChanges = [String]()
        loadChanges()
    }

    func testExistingSplitsAndConnectionOk() {
        // When feature flags and connection available, ready from cache and Ready should be fired
        let splitDatabase = TestingHelper.createTestDatabase(name: "ready_from_cache_test", queue: dbqueue)
        splitDatabase.splitDao.syncInsertOrUpdate(split: changes[0].featureFlags.splits[0])
        splitDatabase.generalInfoDao.update(info: .flagsSpec, stringValue: Spec.flagsSpec)
        splitDatabase.generalInfoDao.update(info: .cacheIntegrityVersion,
                                                  longValue: DefaultRolloutCacheManager.cacheIntegrityVersion)

        let session = HttpSessionMock()
        let reqManager = HttpRequestManagerTestDispatcher(dispatcher: buildTestDispatcher(),
                                                          streamingHandler: buildStreamingHandler())
        let httpClient = DefaultHttpClient(session: session, requestManager: reqManager)
        let splitConfig = basicSplitConfig()

        let readyExp = XCTestExpectation()
        let cacheReadyExp = XCTestExpectation()

        var readyFired = false
        var cacheReadyFired = false

        let key: Key = Key(matchingKey: IntegrationHelper.dummyUserKey)
        let builder = DefaultSplitFactoryBuilder()
        _ = builder.setHttpClient(httpClient)
        _ = builder.setReachabilityChecker(ReachabilityMock())
        _ = builder.setTestDatabase(splitDatabase)
        let factory = builder.setApiKey(IntegrationHelper.dummyApiKey).setKey(key)
            .setConfig(splitConfig).build()!

        let client = factory.client

        client.on(event: SplitEvent.sdkReadyFromCache) {
            cacheReadyExp.fulfill()
            cacheReadyFired = true
        }

        client.on(event: SplitEvent.sdkReady) {
            readyExp.fulfill()
            readyFired = true
        }

        client.on(event: SplitEvent.sdkReadyTimedOut) {
            readyExp.fulfill()
        }

        wait(for: [cacheReadyExp], timeout: 10)
        let treatmentCache = client.getTreatment(splitName)

        globalCacheReadyFired.set(true)

        ThreadUtils.delay(seconds: 5)
        wait(for: [readyExp], timeout: 10)
        let treatmentReady = client.getTreatment(splitName)

        XCTAssertTrue(cacheReadyFired)
        XCTAssertTrue(readyFired)
        XCTAssertEqual("on0", treatmentCache)
        XCTAssertEqual("on1", treatmentReady)

        client.destroy()
    }

    func testExistingSplitsAndNoConnection() {
        // When feature flags and connection not available, ready from cache should be fired and Ready should NOT be fired
        let splitDatabase = TestingHelper.createTestDatabase(name: "ready_from_cache_test", queue: dbqueue)
        splitDatabase.splitDao.syncInsertOrUpdate(split: changes[0].featureFlags.splits[0])
        splitDatabase.generalInfoDao.update(info: .flagsSpec, stringValue: Spec.flagsSpec)
        splitDatabase.generalInfoDao.update(info: .cacheIntegrityVersion,
                                                  longValue: DefaultRolloutCacheManager.cacheIntegrityVersion)

        let session = HttpSessionMock()
        let reqManager = HttpRequestManagerTestDispatcher(dispatcher: buildTestDispatcher(),
                                                          streamingHandler: buildStreamingHandler())
        let httpClient = DefaultHttpClient(session: session, requestManager: reqManager)
        let splitConfig = basicSplitConfig()

        let readyExp = XCTestExpectation()
        let cacheReadyExp = XCTestExpectation()

        var readyFired = false
        var cacheReadyFired = false
        var timeoutFired = false

        let key: Key = Key(matchingKey: IntegrationHelper.dummyUserKey)
        let builder = DefaultSplitFactoryBuilder()
        _ = builder.setHttpClient(httpClient)
        _ = builder.setReachabilityChecker(ReachabilityMock())
        _ = builder.setTestDatabase(splitDatabase)
        let factory = builder.setApiKey(IntegrationHelper.dummyApiKey).setKey(key)
            .setConfig(splitConfig).build()!

        let client = factory.client

        client.on(event: SplitEvent.sdkReadyFromCache) {
            cacheReadyExp.fulfill()
            cacheReadyFired = true
        }

        client.on(event: SplitEvent.sdkReady) {
            readyExp.fulfill()
            readyFired = true
        }

        client.on(event: SplitEvent.sdkReadyTimedOut) {
            readyExp.fulfill()
            timeoutFired = true
        }

        wait(for: [cacheReadyExp], timeout: 10)
        let treatmentCache = client.getTreatment(splitName)

        ThreadUtils.delay(seconds: 1)
        wait(for: [readyExp], timeout: 10)
        let treatmentReady = client.getTreatment(splitName)

        XCTAssertTrue(cacheReadyFired)
        XCTAssertFalse(readyFired)
        XCTAssertTrue(timeoutFired)
        XCTAssertEqual("on0", treatmentCache)
        XCTAssertEqual("on0", treatmentReady)

        client.destroy()
    }

    func testNotExistingSplitsAndConnectionOk() {
        // When NO feature flags and connection available, ready from cache should be fired alongside Ready
        let splitDatabase = TestingHelper.createTestDatabase(name: "ready_from_cache_test", queue: dbqueue)
        let session = HttpSessionMock()
        let reqManager = HttpRequestManagerTestDispatcher(dispatcher: buildTestDispatcher(),
                                                          streamingHandler: buildStreamingHandler())
        let httpClient = DefaultHttpClient(session: session, requestManager: reqManager)
        let splitConfig = basicSplitConfig()

        let readyExp = XCTestExpectation()

        var readyFired = false
        var cacheReadyFired = false
        var timeoutFired = false

        let key: Key = Key(matchingKey: IntegrationHelper.dummyUserKey)
        let builder = DefaultSplitFactoryBuilder()
        _ = builder.setHttpClient(httpClient)
        _ = builder.setReachabilityChecker(ReachabilityMock())
        _ = builder.setTestDatabase(splitDatabase)
        let factory = builder.setApiKey(IntegrationHelper.dummyApiKey).setKey(key)
            .setConfig(splitConfig).build()!

        let client = factory.client

        client.on(event: SplitEvent.sdkReadyFromCache) {
            cacheReadyFired = true
        }

        client.on(event: SplitEvent.sdkReady) {
            readyExp.fulfill()
            readyFired = true
        }

        client.on(event: SplitEvent.sdkReadyTimedOut) {
            readyExp.fulfill()
            timeoutFired = true
        }

        ThreadUtils.delay(seconds: 1)
        let treatmentCache = client.getTreatment(splitName)

        globalCacheReadyFired.set(true)

        ThreadUtils.delay(seconds: 1)
        wait(for: [readyExp], timeout: 3)
        let treatmentReady = client.getTreatment(splitName)

        XCTAssertTrue(cacheReadyFired)
        XCTAssertTrue(readyFired)
        XCTAssertFalse(timeoutFired)
        XCTAssertEqual("control", treatmentCache)
        XCTAssertEqual("on1", treatmentReady)

        client.destroy()
    }

    func testSplitsAndConnOk_FromNoSplitFilterToFilter() {
        // When feature flags and connection available, ready from cache and Ready should be fired
        let splitDatabase = TestingHelper.createTestDatabase(name: "ready_from_cache_test", queue: dbqueue)
        splitDatabase.splitDao.syncInsertOrUpdate(split: changes[0].featureFlags.splits[0])
        splitDatabase.generalInfoDao.update(info: .splitsChangeNumber, longValue: 100)
        splitDatabase.generalInfoDao.update(info: .flagsSpec, stringValue: Spec.flagsSpec)
        splitDatabase.generalInfoDao.update(info: .cacheIntegrityVersion,
                                                  longValue: DefaultRolloutCacheManager.cacheIntegrityVersion)

        let session = HttpSessionMock()
        let reqManager = HttpRequestManagerTestDispatcher(dispatcher: buildTestDispatcher(),
                                                          streamingHandler: buildStreamingHandler())
        let httpClient = DefaultHttpClient(session: session, requestManager: reqManager)
        let splitConfig = basicSplitConfig()

        let key: Key = Key(matchingKey: IntegrationHelper.dummyUserKey)
        let builder = DefaultSplitFactoryBuilder()
        _ = builder.setHttpClient(httpClient)
        _ = builder.setReachabilityChecker(ReachabilityMock())
        _ = builder.setTestDatabase(splitDatabase)

        var treatmentsCache = [String]()
        var treatmentsReady = [String]()

        for i in 0..<2 {

            let readyExp = XCTestExpectation()
            let cacheReadyExp = XCTestExpectation()

            if i == 1 {
                let syncConfig = SyncConfig.builder()
                    .addSplitFilter(SplitFilter.byName(["workm"]))
                    .build()

                splitConfig.sync = syncConfig
            }


            let factory = builder.setApiKey(IntegrationHelper.dummyApiKey).setKey(key)
                .setConfig(splitConfig).build()!

            let client = factory.client

            client.on(event: SplitEvent.sdkReadyFromCache) {
                cacheReadyExp.fulfill()
            }

            client.on(event: SplitEvent.sdkReady) {
                readyExp.fulfill()
            }

            client.on(event: SplitEvent.sdkReadyTimedOut) {
                readyExp.fulfill()
            }

            wait(for: [cacheReadyExp], timeout: 10)
            treatmentsCache.insert(client.getTreatment(splitName), at: i)

            globalCacheReadyFired.set(true)

            ThreadUtils.delay(seconds: 2)
            wait(for: [readyExp], timeout: 10)
            treatmentsReady.insert(client.getTreatment(splitName), at: i)

            globalCacheReadyFired.set(false)
            client.destroy()
            ThreadUtils.delay(seconds: 2)
        }

        XCTAssertEqual("on0", treatmentsCache[0])
        XCTAssertEqual("on1", treatmentsReady[0])
        XCTAssertEqual("on1", treatmentsCache[1])
        XCTAssertEqual("on2", treatmentsReady[1])

        XCTAssertEqual(100, receivedChangeNumber[1])
        // The filter changed between runs: the cache is reset, so the next sync is a full fetch.
        XCTAssertEqual(-1, receivedChangeNumber[2])

    }

    func testSplitsAndConnOk_FromSplitFilterToNoFilter() {
        // When feature flags and connection available, ready from cache and Ready should be fired
        changes = [TargetingRulesChange]()
        jsonChanges = [String]()
        loadChanges1()
        let splitDatabase = TestingHelper.createTestDatabase(name: "ready_from_cache_test", queue: dbqueue)
        splitDatabase.generalInfoDao.update(info: .flagsSpec, stringValue: Spec.flagsSpec)
        splitDatabase.generalInfoDao.update(info: .cacheIntegrityVersion,
                                                  longValue: DefaultRolloutCacheManager.cacheIntegrityVersion)

        let split =  changes[0].featureFlags.splits[0]
        let split1Name = "split1"
        let split1Treatment = "t1"
        splitDatabase.generalInfoDao.update(info: .splitsChangeNumber, longValue: 100) // querytrings changes so change# from 100 to -1
        let split1 = buildSplit(name: split1Name, treatment: split1Treatment)
        splitDatabase.splitDao.syncInsertOrUpdate(split: split)
        splitDatabase.splitDao.syncInsertOrUpdate(split: split1)


        let session = HttpSessionMock()
        let reqManager = HttpRequestManagerTestDispatcher(dispatcher: buildTestDispatcher(),
                                                          streamingHandler: buildStreamingHandler())
        let httpClient = DefaultHttpClient(session: session, requestManager: reqManager)
        let splitConfig = basicSplitConfig()

        var treatmentsCache = [Int: String]()
        var treatmentsReady = [Int: String]()
        var treatments1Cache = [Int: String]()
        var treatments1Ready = [Int: String]()

        for i in 0..<2 {
            let key: Key = Key(matchingKey: IntegrationHelper.dummyUserKey)
            let builder = DefaultSplitFactoryBuilder()
            _ = builder.setHttpClient(httpClient)
            _ = builder.setReachabilityChecker(ReachabilityMock())
            _ = builder.setTestDatabase(splitDatabase)
            let readyExp = XCTestExpectation()
            let cacheReadyExp = XCTestExpectation()

            if i == 0 {
                let syncConfig = SyncConfig.builder()
                    .addSplitFilter(SplitFilter.byName(["workm"]))
                    .build()

                splitConfig.sync = syncConfig
            }

            let factory = builder.setApiKey(IntegrationHelper.dummyApiKey).setKey(key)
                .setConfig(splitConfig).build()!

            let client = factory.client

            client.on(event: SplitEvent.sdkReadyFromCache) {
                cacheReadyExp.fulfill()
            }

            client.on(event: SplitEvent.sdkReady) {
                readyExp.fulfill()
            }

            client.on(event: SplitEvent.sdkReadyTimedOut) {
                readyExp.fulfill()
            }

            wait(for: [cacheReadyExp], timeout: 10)
            treatmentsCache[i] = client.getTreatment(splitName)
            treatments1Cache[i] = client.getTreatment(split1Name)

            globalCacheReadyFired.set(true)

            ThreadUtils.delay(seconds: 2)
            wait(for: [readyExp], timeout: 10)
            treatmentsReady[i] = client.getTreatment(splitName)
            treatments1Ready[i] = client.getTreatment(split1Name)

            globalCacheReadyFired.set(false)
            client.destroy()
            ThreadUtils.delay(seconds: 2)
        }

        XCTAssertEqual("on0", treatmentsCache[0])
        XCTAssertEqual("on1", treatmentsReady[0])
        XCTAssertEqual("on1", treatmentsCache[1])
        XCTAssertEqual("on2", treatmentsReady[1])

        XCTAssertEqual("control", treatments1Cache[0])
        XCTAssertEqual("control", treatments1Ready[0])
        XCTAssertEqual("control", treatments1Cache[1])
        XCTAssertEqual("t1", treatments1Ready[1])

        XCTAssertEqual(-1, receivedChangeNumber[1])
        XCTAssertEqual(1000, receivedChangeNumber[2])

    }

    func testPersistentAttributesEnabled() {
        persistentAttributes(enabled: true, treatment: "ta1")
    }

    func testPersistentAttributesDisabled() {
        persistentAttributes(enabled: false, treatment: "on")
    }

    func testLargeSegmentsEnabled() {
        persistentAttributes(enabled: true, treatment: "ta1", largeSegmentsEnabled: true)
    }

    func persistentAttributes(enabled: Bool, treatment: String, largeSegmentsEnabled: Bool = false) {
        loadChangesAttr()
        let userKey = "otherKey"
        // When splits and connection available, ready from cache and Ready should be fired
        let splitDatabase = TestingHelper.createTestDatabase(name: "ready_from_cache_test", queue: dbqueue)
        let split1 =  changes[5].featureFlags.splits[1]
        splitDatabase.attributesDao.syncUpdate(userKey: userKey, attributes: ["isEnabled": true])
        splitDatabase.splitDao.syncInsertOrUpdate(split: split1)
        splitDatabase.generalInfoDao.update(info: .flagsSpec, stringValue: Spec.flagsSpec)
        splitDatabase.generalInfoDao.update(info: .cacheIntegrityVersion,
                                                  longValue: DefaultRolloutCacheManager.cacheIntegrityVersion)

        let session = HttpSessionMock()
        let reqManager = HttpRequestManagerTestDispatcher(dispatcher: buildTestDispatcher(),
                                                          streamingHandler: buildStreamingHandler())
        let httpClient = DefaultHttpClient(session: session, requestManager: reqManager)
        let splitConfig = basicSplitConfig()
        splitConfig.persistentAttributesEnabled = enabled

        let readyExp = XCTestExpectation()
        let cacheReadyExp = XCTestExpectation()

        var readyFired = false
        var cacheReadyFired = false

        let key: Key = Key(matchingKey: userKey)
        let builder = DefaultSplitFactoryBuilder()
        _ = builder.setHttpClient(httpClient)
        _ = builder.setReachabilityChecker(ReachabilityMock())
        _ = builder.setTestDatabase(splitDatabase)

        let factory = builder.setApiKey(IntegrationHelper.dummyApiKey).setKey(key)
            .setConfig(splitConfig).build()!

        let client = factory.client

        client.on(event: SplitEvent.sdkReadyFromCache) {
            if enabled {
                XCTAssertEqual(client.getAttribute(name: "isEnabled") as? Bool, true)
            }
            cacheReadyExp.fulfill()
            cacheReadyFired = true
        }

        client.on(event: SplitEvent.sdkReady) {
            readyExp.fulfill()
            readyFired = true
        }

        client.on(event: SplitEvent.sdkReadyTimedOut) {
            readyExp.fulfill()
        }

        wait(for: [cacheReadyExp], timeout: 10)
        let treatmentCache = client.getTreatment("split1")

        globalCacheReadyFired.set(true)

        ThreadUtils.delay(seconds: 5)
        wait(for: [readyExp], timeout: 10)

        XCTAssertTrue(cacheReadyFired)
        XCTAssertTrue(readyFired)
        XCTAssertEqual(treatment, treatmentCache)

        client.destroy()
    }

    func testDefaultKeyBuildReturnsWhilePersistentAttributesReadIsPending() {
        let attributesDao = Issue68ControlledAttributesDao(persistedAttributes: [
            issue68DefaultKey: issue68PersistedAttributes,
            issue68AdditionalKey: issue68PersistedAttributes
        ])
        attributesDao.arm(controlledKey: issue68DefaultKey)
        let splitDatabase = makeIssue68Database(attributesDao: attributesDao)
        let builder = makeIssue68Builder(database: splitDatabase)
        let result = Issue68ControlledCallResult()
        let callGroup = DispatchGroup()
        defer {
            attributesDao.releaseControlledRead()
            _ = callGroup.wait(timeout: .now() + 15)
            XCTAssertEqual(result.destroyClients(), .success, "Clients must be destroyed after releasing the read")
        }

        DispatchQueue.global().async(group: callGroup) {
            result.setFactory(builder.build())
        }
        observeIssue68NonBlockingCall(path: .defaultKey,
                                      attributesDao: attributesDao,
                                      callGroup: callGroup,
                                      result: result)
    }

    func testAdditionalKeyClientReturnsWhilePersistentAttributesReadIsPending() {
        let attributesDao = Issue68ControlledAttributesDao(persistedAttributes: [
            issue68DefaultKey: issue68PersistedAttributes,
            issue68AdditionalKey: issue68PersistedAttributes
        ])
        let defaultReadStarted = attributesDao.readStartedSemaphore(forKey: issue68DefaultKey)
        let splitDatabase = makeIssue68Database(attributesDao: attributesDao)
        let builder = makeIssue68Builder(database: splitDatabase)
        let result = Issue68ControlledCallResult()
        let buildGroup = DispatchGroup()
        let callGroup = DispatchGroup()
        defer {
            attributesDao.releaseControlledRead()
            _ = callGroup.wait(timeout: .now() + 15)
            _ = buildGroup.wait(timeout: .now() + 15)
            XCTAssertEqual(result.destroyClients(), .success, "Clients must be destroyed after releasing the read")
        }

        DispatchQueue.global().async(group: buildGroup) {
            result.setFactory(builder.build())
        }
        let buildResult = buildGroup.wait(timeout: .now() + 15)
        let defaultReadResult = defaultReadStarted.wait(timeout: .now() + 10)
        XCTAssertEqual(buildResult, .success, "The default-key build must complete before the additional-key call")
        XCTAssertEqual(defaultReadResult, .success, "The default-key persisted read must start")
        XCTAssertNotNil(result.factory)
        XCTAssertEqual(attributesDao.readCount(forKey: issue68DefaultKey), 1,
                       "The default-key persisted read must be reached exactly once")
        guard buildResult == .success, defaultReadResult == .success, result.factory != nil else {
            return
        }
        assertIssue68DummyCache(on: result.factory?.client)

        attributesDao.arm(controlledKey: issue68AdditionalKey)
        DispatchQueue.global().async(group: callGroup) {
            result.createClient(matchingKey: issue68AdditionalKey)
        }
        observeIssue68NonBlockingCall(path: .additionalKey,
                                      attributesDao: attributesDao,
                                      callGroup: callGroup,
                                      result: result)
    }

    func testAdditionalKeyReadinessWaitsForBlockedPersistentAttributesRead() {
        let attributesDao = Issue68ControlledAttributesDao(persistedAttributes: [
            issue68DefaultKey: issue68PersistedAttributes,
            issue68AdditionalKey: issue68PersistedAttributes
        ])
        let defaultReadStarted = attributesDao.readStartedSemaphore(forKey: issue68DefaultKey)
        let splitDatabase = makeIssue68Database(attributesDao: attributesDao)
        let builder = makeIssue68Builder(database: splitDatabase)
        let result = Issue68ControlledCallResult()
        let recorder = Issue68ReadyRecorder()
        let readReleased = Atomic(false)
        let buildGroup = DispatchGroup()
        let callGroup = DispatchGroup()
        defer {
            readReleased.set(true)
            attributesDao.releaseControlledRead()
            _ = callGroup.wait(timeout: .now() + 15)
            _ = buildGroup.wait(timeout: .now() + 15)
            XCTAssertEqual(result.destroyClients(), .success, "Clients must be destroyed after releasing the read")
        }

        DispatchQueue.global().async(group: buildGroup) {
            result.setFactory(builder.build())
        }
        XCTAssertEqual(buildGroup.wait(timeout: .now() + 15), .success)
        XCTAssertEqual(defaultReadStarted.wait(timeout: .now() + 10), .success)
        assertIssue68DummyCache(on: result.factory?.client)

        globalCacheReadyFired.set(true)
        attributesDao.arm(controlledKey: issue68AdditionalKey)
        DispatchQueue.global().async(group: callGroup) {
            result.createClient(matchingKey: issue68AdditionalKey)
        }
        XCTAssertEqual(attributesDao.controlledReadStarted.wait(timeout: .now() + 10), .success)
        XCTAssertEqual(callGroup.wait(timeout: .now() + 10), .success)
        guard let client = result.client else {
            XCTFail("The additional client must be created")
            return
        }

        let prematureReady = XCTestExpectation(description: "Ready before persistent attributes loaded")
        prematureReady.isInverted = true
        let cacheReadyExp = XCTestExpectation(description: "Additional client cache ready")
        let readyExp = XCTestExpectation(description: "Additional client ready")
        client.on(event: .sdkReadyFromCache) {
            recorder.record(event: "cache", attributes: client.getAttributes())
            if !readReleased.value {
                prematureReady.fulfill()
            }
            cacheReadyExp.fulfill()
        }
        client.on(event: .sdkReady) {
            recorder.record(event: "ready", attributes: client.getAttributes())
            if !readReleased.value {
                prematureReady.fulfill()
            }
            readyExp.fulfill()
        }

        wait(for: [prematureReady], timeout: 3)
        readReleased.set(true)
        attributesDao.releaseControlledRead()
        wait(for: [cacheReadyExp, readyExp], timeout: 10)

        XCTAssertEqual(recorder.events, ["cache", "ready"])
        XCTAssertEqual(recorder.attributeSnapshots.count, 2)
        for attributes in recorder.attributeSnapshots {
            XCTAssertEqual(attributes as? [String: String], issue68PersistedAttributes)
        }
        XCTAssertEqual(attributesDao.controlledReadCount, 1)
    }

    private func observeIssue68NonBlockingCall(path: Issue68ControlledPath,
                                               attributesDao: Issue68ControlledAttributesDao,
                                               callGroup: DispatchGroup,
                                               result: Issue68ControlledCallResult) {
        let readStartedResult = attributesDao.controlledReadStarted.wait(timeout: .now() + 10)
        XCTAssertEqual(readStartedResult, .success, "The selected persisted attribute read must start")
        guard readStartedResult == .success else {
            return
        }

        let earlyCallResult = callGroup.wait(timeout: .now() + 0.5)
        XCTAssertEqual(earlyCallResult, .success,
                       "The public call must return within 0.5 seconds while the persisted read is pending")

        attributesDao.releaseControlledRead()
        let callCompletionResult = callGroup.wait(timeout: .now() + 15)
        XCTAssertEqual(callCompletionResult, .success, "The public call must complete within 15 seconds after release")
        XCTAssertEqual(attributesDao.controlledReadCount, 1, "The selected persisted read must be reached exactly once")

        let returnedClient: SplitClient?
        switch path {
        case .defaultKey:
            XCTAssertNotNil(result.factory, "build() must return a non-nil factory")
            returnedClient = result.factory?.client
        case .additionalKey:
            XCTAssertNotNil(result.client, "client(matchingKey:) must return a non-nil client")
            returnedClient = result.client
        }

        assertIssue68DummyCache(on: returnedClient)
    }

    private func assertIssue68DummyCache(on client: SplitClient?) {
        let attributesLoadedExp = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in
                let attributes = client?.getAttributes()
                return attributes?.count == 2
                    && attributes?["source"] as? String == "persisted"
                    && attributes?["shared"] as? String == "stored"
            }, object: nil)
        wait(for: [attributesLoadedExp], timeout: 15)

        let attributes = client?.getAttributes()
        XCTAssertEqual(attributes?.count, 2)
        XCTAssertEqual(attributes?["source"] as? String, "persisted")
        XCTAssertEqual(attributes?["shared"] as? String, "stored")
    }

    private func makeIssue68Database(attributesDao: AttributesDao) -> SplitDatabase {
        let splitDatabase = TestingHelper.createTestDatabase(
            name: "issue68-ready-from-cache-\(UUID().uuidString)", queue: dbqueue) as! CoreDataSplitDatabase
        splitDatabase.attributesDao = attributesDao
        splitDatabase.generalInfoDao.update(info: .flagsSpec, stringValue: Spec.flagsSpec)
        splitDatabase.generalInfoDao.update(info: .cacheIntegrityVersion,
                                            longValue: DefaultRolloutCacheManager.cacheIntegrityVersion)
        return splitDatabase
    }

    private func makeIssue68Builder(database: SplitDatabase) -> DefaultSplitFactoryBuilder {
        let session = HttpSessionMock()
        let requestManager = HttpRequestManagerTestDispatcher(dispatcher: buildTestDispatcher(),
                                                              streamingHandler: buildStreamingHandler())
        let httpClient = DefaultHttpClient(session: session, requestManager: requestManager)
        let splitConfig = basicSplitConfig()
        splitConfig.persistentAttributesEnabled = true

        let builder = DefaultSplitFactoryBuilder()
        _ = builder.setHttpClient(httpClient)
        _ = builder.setReachabilityChecker(ReachabilityMock())
        _ = builder.setTestDatabase(database)
        _ = builder.setApiKey(IntegrationHelper.dummyApiKey)
            .setKey(Key(matchingKey: issue68DefaultKey))
            .setConfig(splitConfig)
        return builder
    }

    private func getChanges(for hitNumber: Int) -> Data {
        if hitNumber < jsonChanges.count {
            return Data(self.jsonChanges[hitNumber].utf8)
        }
        return Data(IntegrationHelper.emptySplitChanges(since: 999999, till: 999999).utf8)
    }

    private func buildTestDispatcher() -> HttpClientTestDispatcher {
        self.changeHitIndex.set(1)
        return { request in
            if request.isSplitEndpoint() {
                if self.globalCacheReadyFired.value {
                    let changesIndex = self.changeHitIndex.getAndAdd(1)
                    self.receivedChangeNumber[changesIndex] = request.parameters?["since"] as? Int64 ?? 0
                    return TestDispatcherResponse(code: 200, data: self.getChanges(for: changesIndex))
                }
                return TestDispatcherResponse(code: 500, data: self.getChanges(for: 99999))
            }
            if request.isMySegmentsEndpoint() {
                return TestDispatcherResponse(code: 200, data: Data(IntegrationHelper.emptyMySegments.utf8))
            }

            if request.isAuthEndpoint() {
                return TestDispatcherResponse(code: 200, data: Data(IntegrationHelper.dummySseResponse().utf8))
            }
            return TestDispatcherResponse(code: 500)
        }
    }

    private func buildStreamingHandler() -> TestStreamResponseBindingHandler {
        return { request in
            self.streamingBinding = TestStreamResponseBinding.createFor(request: request, code: 200)
            DispatchQueue.global().asyncAfter(deadline: .now() + 1) {
            }
            return self.streamingBinding!
        }
    }

    private func getChanges(withIndex index: Int, since: Int, till: Int) -> TargetingRulesChange {
        let change = IntegrationHelper.getChanges(fileName: "simple_split_change")
        change?.since = Int64(since)
        change?.till = Int64(till)
        let split = change?.splits[0]
        if let partitions = split?.conditions?[2].partitions {
            for (i, partition) in partitions.enumerated() {
                partition.treatment = "on\(i)"
                if index == i {
                    partition.size = 100

                } else {
                    partition.size = 0
                }
            }
        }
        return TargetingRulesChange(featureFlags: change!, ruleBasedSegments: RuleBasedSegmentChange(segments: [], since: -1, till: -1))
    }

    private func buildSplit(name: String, treatment: String) -> Split {
        let change = IntegrationHelper.getChanges(fileName: "simple_split_change")
        change?.since = Int64(1)
        change?.till = Int64(1)
        let split = change!.splits[0]
        split.name = name
        if let partitions = split.conditions?[2].partitions {
            for (i, partition) in partitions.enumerated() {
                if 1 == i {
                    partition.treatment = treatment
                    partition.size = 100
                } else {
                    partition.treatment = "off"
                    partition.size = 0
                }
            }
        }
        return split
    }

    private func buildSplitWithAttrEval(name: String, treatment: String) -> Split {
        let change = IntegrationHelper.getChanges(fileName: "simple_split_change")
        change?.since = Int64(1)
        change?.till = Int64(1)
        let split = change!.splits[0]
        split.name = name

        let condition = split.conditions![2]

        condition.conditionType = .rollout
        let matcher = Matcher()
        matcher.matcherType = .equalToBoolean
        matcher.booleanMatcherData = true
        let keySelector = KeySelector()
        keySelector.attribute = "isEnabled"
        matcher.keySelector = keySelector
        let matcherGroup = MatcherGroup()
        matcherGroup.matcherCombiner = .and
        matcherGroup.matchers = [matcher]
        condition.matcherGroup = matcherGroup
        split.conditions![0] = condition

        if let partitions = split.conditions?[0].partitions {
            for (i, partition) in partitions.enumerated() {
                if 1 == i {
                    partition.treatment = treatment
                    partition.size = 100
                } else {
                    partition.treatment = "off"
                    partition.size = 0
                }
            }
        }
        return split
    }

    private func loadChanges() {
        for i in 0..<5 {
            let change = getChanges(withIndex: i,
                                    since: numbers[i],
                                    till: numbers[i])

            changes.append(change)
            let json =  (try? Json.encodeToJson(change)) ?? ""
            jsonChanges.insert(json, at: i)
        }
    }

    private func loadChanges1() {
        for i in 0..<5 {
            let change = getChanges(withIndex: i,
                                    since: numbers[i],
                                    till: numbers[i])

            if i==2 {
                change.featureFlags.splits.append(buildSplit(name: "split1", treatment: "t1"))
            }
            changes.append(change)
            let json =  (try? Json.encodeToJson(change)) ?? ""
            jsonChanges.insert(json, at: i)
        }
    }

    private func loadChangesAttr() {
        for i in 0..<5 {
            let change = getChanges(withIndex: i,
                                    since: numbers[i],
                                    till: numbers[i])

            if i==0 {
                change.featureFlags.splits.append(buildSplitWithAttrEval(name: "split1", treatment: "ta1"))
            }
            changes.append(change)
            let json =  (try? Json.encodeToJson(change)) ?? ""
            jsonChanges.insert(json, at: i)
        }
    }

    private func basicSplitConfig() -> SplitClientConfig {
        let splitConfig: SplitClientConfig = SplitClientConfig()
        splitConfig.featuresRefreshRate = 9999
        splitConfig.segmentsRefreshRate = 9999
        splitConfig.impressionRefreshRate = 999999
        splitConfig.sdkReadyTimeOut = 3000
        splitConfig.eventsPushRate = 999999
        splitConfig.logLevel = .verbose
        return splitConfig
    }
    
}

private enum Issue68ControlledPath {
    case defaultKey
    case additionalKey
}

private final class Issue68ReadyRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var recordedEvents = [String]()
    private var recordedAttributes = [[String: Any]]()

    var events: [String] {
        lock.lock()
        defer { lock.unlock() }
        return recordedEvents
    }

    var attributeSnapshots: [[String: Any]] {
        lock.lock()
        defer { lock.unlock() }
        return recordedAttributes
    }

    func record(event: String, attributes: [String: Any]?) {
        lock.lock()
        recordedEvents.append(event)
        recordedAttributes.append(attributes ?? [:])
        lock.unlock()
    }
}

private final class Issue68ControlledCallResult: @unchecked Sendable {
    private let lock = NSLock()
    private var storedFactory: SplitFactory?
    private var storedClient: SplitClient?

    var factory: SplitFactory? {
        lock.lock()
        defer { lock.unlock() }
        return storedFactory
    }

    var client: SplitClient? {
        lock.lock()
        defer { lock.unlock() }
        return storedClient
    }

    func setFactory(_ factory: SplitFactory?) {
        lock.lock()
        storedFactory = factory
        lock.unlock()
    }

    func createClient(matchingKey: String) {
        let newClient = factory?.client(matchingKey: matchingKey)
        lock.lock()
        storedClient = newClient
        lock.unlock()
    }

    func destroyClients() -> DispatchTimeoutResult {
        lock.lock()
        let clients = [storedFactory?.client, storedClient].compactMap { $0 }
        lock.unlock()

        let destroyGroup = DispatchGroup()
        for client in clients {
            destroyGroup.enter()
            client.destroy {
                destroyGroup.leave()
            }
        }
        return destroyGroup.wait(timeout: .now() + 15)
    }
}

private final class Issue68ControlledAttributesDao: AttributesDao, @unchecked Sendable {
    let controlledReadStarted = DispatchSemaphore(value: 0)
    private let controlledReadRelease = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var storedAttributes: [String: [String: Any]]
    private var controlledKey: String?
    private var controlledReadReleased = false
    private var readCounts = [String: Int]()
    private var readStartSemaphores = [String: DispatchSemaphore]()

    init(persistedAttributes: [String: [String: Any]]) {
        storedAttributes = persistedAttributes
    }

    var controlledReadCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return readCounts[controlledKey ?? ""] ?? 0
    }

    func arm(controlledKey: String) {
        lock.lock()
        self.controlledKey = controlledKey
        lock.unlock()
    }

    func releaseControlledRead() {
        lock.lock()
        if controlledReadReleased {
            lock.unlock()
            return
        }
        controlledReadReleased = true
        lock.unlock()
        controlledReadRelease.signal()
    }

    func readCount(forKey userKey: String) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return readCounts[userKey] ?? 0
    }

    func readStartedSemaphore(forKey userKey: String) -> DispatchSemaphore {
        lock.lock()
        defer { lock.unlock() }
        if let semaphore = readStartSemaphores[userKey] {
            return semaphore
        }
        let semaphore = DispatchSemaphore(value: 0)
        readStartSemaphores[userKey] = semaphore
        return semaphore
    }

    func getBy(userKey: String) -> [String: Any]? {
        lock.lock()
        let attributes = storedAttributes[userKey]
        let shouldControlRead = userKey == controlledKey
        let readStartedSemaphore = readStartSemaphores[userKey]
        readCounts[userKey, default: 0] += 1
        lock.unlock()

        readStartedSemaphore?.signal()
        if shouldControlRead {
            controlledReadStarted.signal()
            _ = controlledReadRelease.wait(timeout: .now() + 20)
        }
        return attributes
    }

    func update(userKey: String, attributes: [String: Any]?) {
        lock.lock()
        if let attributes = attributes {
            storedAttributes[userKey] = attributes
        } else {
            storedAttributes.removeValue(forKey: userKey)
        }
        lock.unlock()
    }

    func syncUpdate(userKey: String, attributes: [String: Any]?) {
        update(userKey: userKey, attributes: attributes)
    }
}

