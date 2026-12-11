//
//  AttributesStorageTests.swift
//  SplitTests
//
//  Created by Javier L. Avrudsky on 8/11/2021.
//  Copyright © 2021 Split. All rights reserved.
//

import Foundation

import XCTest
@testable import Split
#if SWIFT_PACKAGE || SPLIT_MODULAR
@testable import SplitConcurrency
#endif

class AttributesStorageTests: XCTestCase {

    var attributesStorage: AttributesStorage!
    var persistentStorage: PersistentAttributesStorageStub!

    let testAttributes: [String: Any] = ["att1": "se1",
                                         "att2": true,
                                         "att3": 1]

    let otherAttributes: [String: Any] = ["oattr": "ov1"]

    let userKey = "dummyKey"
    let otherKey = "otherKey"
    
    override func setUp() {
        persistentStorage = PersistentAttributesStorageStub()
        attributesStorage = DefaultAttributesStorage(persistentAttributesStorage: persistentStorage,
                                                     timeChecker: TimeChecker.forTesting())
    }

    func testNoLoaded() {
        let attributes = attributesStorage.getAll(forKey: userKey)

        XCTAssertEqual(0, attributes.count)
    }

    func testGetAttributesAfterLoad() {
        persistentStorage.attributes = [userKey: testAttributes]
        attributesStorage.loadLocal(forKey: userKey)
        let attributes = attributesStorage.getAll(forKey: userKey)
        let otherAttributes = attributesStorage.getAll(forKey: otherKey)

        XCTAssertEqual(3, attributes.count)
        XCTAssertEqual("se1", attributes["att1"] as? String ?? "")
        XCTAssertEqual(true, attributes["att2"] as? Bool ?? false)
        XCTAssertEqual(1, attributes["att3"] as? Int ?? -1)
        XCTAssertEqual(0, otherAttributes.count)
    }

    func testUpdateAttributes() {
        persistentStorage.attributes = [userKey: testAttributes]
        attributesStorage.loadLocal(forKey: userKey)
        let attributes = attributesStorage.getAll(forKey: userKey)
        attributesStorage.set(["att1": "n1", "att2": 1], forKey: userKey)
        let newAttributes = attributesStorage.getAll(forKey: userKey)
        let persistedAttributes = persistentStorage.getAll(forKey: userKey) ?? [:]

        attributesStorage.set(["att1": "senew", "att4": 10], forKey: userKey)

        let updatedAttributes = attributesStorage.getAll(forKey: userKey)
        let updatedPersistedAttributes = persistentStorage.getAll(forKey: userKey) ?? [:]

        attributesStorage.set(value: "selast", name: "att1", forKey: userKey)
        attributesStorage.set(value: 100, name: "att5", forKey: userKey)

        let singleUpdateAttributes = attributesStorage.getAll(forKey: userKey)
        let singlePersistedAttributes = persistentStorage.getAll(forKey: userKey) ?? [:]

        XCTAssertEqual(3, attributes.count)
        XCTAssertEqual("se1", attributes["att1"] as? String ?? "")
        XCTAssertEqual(true, attributes["att2"]as? Bool ?? false)
        XCTAssertEqual(1, attributes["att3"]as? Int ?? -1)

        XCTAssertEqual(3, newAttributes.count)
        XCTAssertEqual("n1", newAttributes["att1"] as? String ?? "")
        XCTAssertEqual(1, newAttributes["att2"]as? Int ?? -1)

        XCTAssertEqual(3, persistedAttributes.count)
        XCTAssertEqual("n1", persistedAttributes["att1"] as? String ?? "")
        XCTAssertEqual(1, persistedAttributes["att2"]as? Int ?? -1)

        XCTAssertEqual(4, updatedAttributes.count)
        XCTAssertEqual("senew", updatedAttributes["att1"] as? String ?? "")
        XCTAssertEqual(1, updatedAttributes["att2"]as? Int ?? -1)
        XCTAssertEqual(10, updatedAttributes["att4"]as? Int ?? -1)
        XCTAssertEqual(4, updatedPersistedAttributes.count)

        XCTAssertEqual(5, singleUpdateAttributes.count)
        XCTAssertEqual("selast", singleUpdateAttributes["att1"] as? String ?? "")
        XCTAssertEqual(1, singleUpdateAttributes["att2"]as? Int ?? -1)
        XCTAssertEqual(10, singleUpdateAttributes["att4"]as? Int ?? -1)
        XCTAssertEqual(100, singleUpdateAttributes["att5"]as? Int ?? -1)
        XCTAssertEqual(5, singlePersistedAttributes.count)
    }

    func testUpdateEmptyAttributes() {
        persistentStorage.attributes = [userKey: testAttributes]
        attributesStorage.loadLocal(forKey: userKey)
        let attributes = attributesStorage.getAll(forKey: userKey)
        attributesStorage.set([:], forKey: userKey)
        let newAttributes = attributesStorage.getAll(forKey: userKey)
        let persistedAttributes = persistentStorage.getAll(forKey: userKey) ?? [:]

        XCTAssertEqual(3, attributes.count)
        XCTAssertEqual("se1", attributes["att1"] as? String ?? "")
        XCTAssertEqual(true, attributes["att2"]as? Bool ?? false)
        XCTAssertEqual(1, attributes["att3"]as? Int ?? -1)

        XCTAssertEqual(3, newAttributes.count)
        XCTAssertEqual(3, persistedAttributes.count)
    }

    func testRemove() {
        persistentStorage.attributes = [userKey: testAttributes]
        attributesStorage.loadLocal(forKey: userKey)
        attributesStorage.remove(name: "att1", forKey: userKey)
        let attributes = attributesStorage.getAll(forKey: userKey)
        let persistedAttributes = persistentStorage.getAll(forKey: userKey)

        XCTAssertEqual(2, attributes.count)
        XCTAssertNil(attributes["att1"])
        XCTAssertEqual(true, attributes["att2"]as? Bool ?? false)
        XCTAssertEqual(1, attributes["att3"]as? Int ?? -1)

        XCTAssertEqual(2, persistedAttributes?.count)
        XCTAssertNil(persistedAttributes?["att1"])
        XCTAssertEqual(true, persistedAttributes?["att2"]as? Bool ?? false)
        XCTAssertEqual(1, persistedAttributes?["att3"]as? Int ?? -1)
    }

    func testClear() {
        persistentStorage.attributes = [userKey: testAttributes]
        attributesStorage.loadLocal(forKey: userKey)
        let attributes = attributesStorage.getAll(forKey: userKey)
        attributesStorage.clear(forKey: userKey)
        let newAttributes = attributesStorage.getAll(forKey: userKey)
        let persistedAttributes = persistentStorage.getAll(forKey: userKey)

        XCTAssertEqual(3, attributes.count)
        XCTAssertEqual("se1", attributes["att1"] as? String ?? "")
        XCTAssertEqual(true, attributes["att2"]as? Bool ?? false)
        XCTAssertEqual(1, attributes["att3"]as? Int ?? -1)

        XCTAssertEqual(0, newAttributes.count)
        XCTAssertNil(persistedAttributes)
    }

    func testLoadLocalLogsTimingOnlyForActualPersistentRead() {
        let savedPrinter = Logger.shared.printer
        let savedLevel = Logger.shared.level
        let printer = LogPrinterStub()
        Logger.shared.printer = printer
        Logger.shared.level = .verbose
        defer {
            Logger.shared.printer = savedPrinter
            Logger.shared.level = savedLevel
        }
        let persistentStorage = ControlledPersistentAttributesStorage(storedAttributes: [userKey: ["a": "b"]])
        let storage = DefaultAttributesStorage(persistentAttributesStorage: persistentStorage,
                                               timeChecker: TimeChecker.forTesting())

        storage.loadLocal(forKey: userKey)
        XCTAssertEqual(persistentStorage.readCount(forKey: userKey), 1)
        XCTAssertEqual(loadTimingLogCount(in: printer), 1)

        storage.loadLocal(forKey: userKey)
        XCTAssertEqual(persistentStorage.readCount(forKey: userKey), 1)
        XCTAssertEqual(loadTimingLogCount(in: printer), 1)
    }

    func testLoadLocalWithoutPersistentStorageDoesNotLogLoadTiming() {
        let savedPrinter = Logger.shared.printer
        let savedLevel = Logger.shared.level
        let printer = LogPrinterStub()
        Logger.shared.printer = printer
        Logger.shared.level = .verbose
        defer {
            Logger.shared.printer = savedPrinter
            Logger.shared.level = savedLevel
        }
        let probe = ControlledPersistentAttributesStorage(storedAttributes: [userKey: ["a": "b"]])
        let storage = DefaultAttributesStorage(persistentAttributesStorage: nil,
                                               timeChecker: TimeChecker.forTesting())

        storage.loadLocal(forKey: userKey)

        XCTAssertEqual(probe.readCount(forKey: userKey), 0)
        XCTAssertEqual(loadTimingLogCount(in: printer), 0)
    }

    private func loadTimingLogCount(in printer: LogPrinterStub) -> Int {
        printer.logsSnapshot().filter { $0.contains("Time to load attributes from cache") }.count
    }

    func testLoadLocalMergesUpdatesMadeWhilePersistentReadIsPending() {
        let userKey = self.userKey
        let persistentStorage = ControlledPersistentAttributesStorage(
            storedAttributes: [userKey: ["storedOnly": "stored", "shared": "stored"]],
            controlledKey: userKey)
        let storage = DefaultAttributesStorage(persistentAttributesStorage: persistentStorage,
                                               timeChecker: TimeChecker.forTesting())
        let loadGroup = DispatchGroup()
        defer {
            persistentStorage.releaseControlledRead()
            _ = loadGroup.wait(timeout: .now() + 15)
        }

        DispatchQueue.global().async(group: loadGroup) {
            storage.loadLocal(forKey: userKey)
        }
        let readStartedResult = persistentStorage.readStarted.wait(timeout: .now() + 10)
        XCTAssertEqual(readStartedResult, .success, "The persistent read must start")
        guard readStartedResult == .success else {
            return
        }

        storage.set(["applicationOnly": "application", "shared": "batch"], forKey: userKey)
        storage.set(value: "single", name: "singleOnly", forKey: userKey)
        persistentStorage.releaseControlledRead()
        XCTAssertEqual(loadGroup.wait(timeout: .now() + 15), .success,
                       "The pending load must finish after its read is released")
        XCTAssertEqual(persistentStorage.readCount(forKey: userKey), 1)

        let attributes = storage.getAll(forKey: userKey)
        XCTAssertEqual(attributes.count, 4)
        XCTAssertEqual(attributes["storedOnly"] as? String, "stored")
        XCTAssertEqual(attributes["applicationOnly"] as? String, "application")
        XCTAssertEqual(attributes["singleOnly"] as? String, "single")
        XCTAssertEqual(attributes["shared"] as? String, "batch")
    }

    func testLoadLocalPreservesTwentyConcurrentUpdatesMadeWhilePersistentReadIsPending() {
        let userKey = self.userKey
        let applicationAttributes: [String: String] = [
            "shared": "application-00",
            "attribute-01": "application-01",
            "attribute-02": "application-02",
            "attribute-03": "application-03",
            "attribute-04": "application-04",
            "attribute-05": "application-05",
            "attribute-06": "application-06",
            "attribute-07": "application-07",
            "attribute-08": "application-08",
            "attribute-09": "application-09",
            "attribute-10": "application-10",
            "attribute-11": "application-11",
            "attribute-12": "application-12",
            "attribute-13": "application-13",
            "attribute-14": "application-14",
            "attribute-15": "application-15",
            "attribute-16": "application-16",
            "attribute-17": "application-17",
            "attribute-18": "application-18",
            "attribute-19": "application-19"
        ]
        XCTAssertEqual(applicationAttributes.count, 20)

        let persistentStorage = ControlledPersistentAttributesStorage(
            storedAttributes: [userKey: ["storedOnly": "stored", "shared": "stored"]],
            controlledKey: userKey)
        let storage = DefaultAttributesStorage(persistentAttributesStorage: persistentStorage,
                                               timeChecker: TimeChecker.forTesting())
        let loadGroup = DispatchGroup()
        let updateGroup = DispatchGroup()
        defer {
            persistentStorage.releaseControlledRead()
            _ = updateGroup.wait(timeout: .now() + 15)
            _ = loadGroup.wait(timeout: .now() + 15)
        }

        DispatchQueue.global().async(group: loadGroup) {
            storage.loadLocal(forKey: userKey)
        }
        let readStartedResult = persistentStorage.readStarted.wait(timeout: .now() + 10)
        XCTAssertEqual(readStartedResult, .success, "The persistent read must start")
        guard readStartedResult == .success else {
            return
        }

        for (name, value) in applicationAttributes {
            DispatchQueue.global().async(group: updateGroup) {
                storage.set(value: value, name: name, forKey: userKey)
            }
        }
        XCTAssertEqual(updateGroup.wait(timeout: .now() + 15), .success,
                       "All 20 application updates must finish before the persistent read is released")
        persistentStorage.releaseControlledRead()
        XCTAssertEqual(loadGroup.wait(timeout: .now() + 15), .success,
                       "The pending load must finish after its read is released")
        XCTAssertEqual(persistentStorage.readCount(forKey: userKey), 1)

        let attributes = storage.getAll(forKey: userKey)
        XCTAssertEqual(attributes.count, 21)
        XCTAssertEqual(attributes["storedOnly"] as? String, "stored")
        XCTAssertEqual(attributes["shared"] as? String, "application-00")
        for (name, value) in applicationAttributes {
            XCTAssertEqual(attributes[name] as? String, value, "Unexpected value for \(name)")
        }
    }

    func testLoadLocalSerializesCurrentValueCaptureAndMergeWithUpdates() {
        let userKey = self.userKey
        let persistentStorage = ControlledPersistentAttributesStorage(
            storedAttributes: [userKey: ["storedOnly": "stored"]])
        let inMemoryAttributes = CurrentValueCaptureSynchronizedDictionary()
        let storage = DefaultAttributesStorage(persistentAttributesStorage: persistentStorage,
                                               timeChecker: TimeChecker.forTesting(),
                                               inMemoryAttributes: inMemoryAttributes)
        let loadGroup = DispatchGroup()
        let updateGroup = DispatchGroup()
        let updateStarted = DispatchSemaphore(value: 0)
        defer {
            inMemoryAttributes.releaseCurrentValueCapture()
            _ = updateGroup.wait(timeout: .now() + 15)
            _ = loadGroup.wait(timeout: .now() + 15)
        }

        DispatchQueue.global().async(group: loadGroup) {
            storage.loadLocal(forKey: userKey)
        }
        let captureResult = inMemoryAttributes.currentValueCaptured.wait(timeout: .now() + 10)
        XCTAssertEqual(captureResult, .success, "Load completion must capture current values")
        guard captureResult == .success else {
            return
        }

        DispatchQueue.global().async(group: updateGroup) {
            updateStarted.signal()
            storage.set(value: "application", name: "applicationOnly", forKey: userKey)
        }
        XCTAssertEqual(updateStarted.wait(timeout: .now() + 10), .success,
                       "The application update must start while current-value capture is paused")
        XCTAssertEqual(updateGroup.wait(timeout: .now() + 0.5), .timedOut,
                       "The application update must wait for load completion to leave its critical section")

        inMemoryAttributes.releaseCurrentValueCapture()
        XCTAssertEqual(loadGroup.wait(timeout: .now() + 15), .success,
                       "Load completion must finish after current-value capture is released")
        XCTAssertEqual(updateGroup.wait(timeout: .now() + 15), .success,
                       "The application update must finish after load completion")

        let attributes = storage.getAll(forKey: userKey)
        XCTAssertEqual(attributes.count, 2)
        XCTAssertEqual(attributes["storedOnly"] as? String, "stored")
        XCTAssertEqual(attributes["applicationOnly"] as? String, "application")
    }

    func testLaterLoadLocalDoesNotReplaceNewerInMemoryAttributes() {
        let persistentStorage = ControlledPersistentAttributesStorage(storedAttributes: [
            userKey: [
                "storedOnly": "stored",
                "shared": "stored",
                "batch": "stale-batch",
                "single": "stale-single"
            ]
        ])
        let storage = DefaultAttributesStorage(persistentAttributesStorage: persistentStorage,
                                               timeChecker: TimeChecker.forTesting())
        storage.set(["shared": "application", "batch": "new-batch"], forKey: userKey)
        storage.set(value: "new-single", name: "single", forKey: userKey)

        storage.loadLocal(forKey: userKey)

        let attributes = storage.getAll(forKey: userKey)
        XCTAssertEqual(persistentStorage.readCount(forKey: userKey), 1)
        XCTAssertEqual(attributes.count, 4)
        XCTAssertEqual(attributes["storedOnly"] as? String, "stored")
        XCTAssertEqual(attributes["shared"] as? String, "application")
        XCTAssertEqual(attributes["batch"] as? String, "new-batch")
        XCTAssertEqual(attributes["single"] as? String, "new-single")
    }

    func testPendingReadRemoveIsNotRestoredAndPersists() {
        let userKey = self.userKey
        let store = ControlledAttributesStore(storedAttributes: [
            userKey: ["storedOnly": "stored", "shared": "stored"]
        ], controlledKey: userKey)
        let storage = DefaultAttributesStorage(persistentAttributesStorage: store,
                                               timeChecker: TimeChecker.forTesting())
        let loadGroup = DispatchGroup()
        defer {
            store.releaseControlledRead()
            _ = loadGroup.wait(timeout: .now() + 15)
        }

        DispatchQueue.global().async(group: loadGroup) {
            storage.loadLocal(forKey: userKey)
        }
        XCTAssertEqual(store.readStarted.wait(timeout: .now() + 10), .success)
        storage.remove(name: "shared", forKey: userKey)
        store.releaseControlledRead()
        XCTAssertEqual(loadGroup.wait(timeout: .now() + 15), .success)

        assertState(memory: ["storedOnly": "stored"],
                    persisted: ["storedOnly": "stored"],
                    storage: storage, store: store, key: userKey)
    }

    func testPendingReadClearIsNotRestored() {
        assertPendingReadClear(settingFreshValue: false)
        assertPendingReadClear(settingFreshValue: true)
    }

    func testPendingReadUpdatePersistsMergedAndSurvivesRecreation() {
        let userKey = self.userKey
        let store = ControlledAttributesStore(storedAttributes: [
            userKey: ["storedOnly": "stored", "shared": "stored"]
        ], controlledKey: userKey)
        let storage = DefaultAttributesStorage(persistentAttributesStorage: store,
                                               timeChecker: TimeChecker.forTesting())
        let loadGroup = DispatchGroup()
        defer {
            store.releaseControlledRead()
            _ = loadGroup.wait(timeout: .now() + 15)
        }

        DispatchQueue.global().async(group: loadGroup) {
            storage.loadLocal(forKey: userKey)
        }
        XCTAssertEqual(store.readStarted.wait(timeout: .now() + 10), .success)
        storage.set(["app": "a", "shared": "app"], forKey: userKey)
        storage.set(value: "v", name: "single", forKey: userKey)
        store.releaseControlledRead()
        XCTAssertEqual(loadGroup.wait(timeout: .now() + 15), .success)

        assertState(memory: ["storedOnly": "stored", "app": "a", "single": "v", "shared": "app"],
                    persisted: ["storedOnly": "stored", "app": "a", "single": "v", "shared": "app"],
                    storage: storage, store: store, key: userKey)

        storage.set(value: "later", name: "shared", forKey: userKey)
        assertState(memory: ["storedOnly": "stored", "app": "a", "single": "v", "shared": "later"],
                    persisted: ["storedOnly": "stored", "app": "a", "single": "v", "shared": "later"],
                    storage: storage, store: store, key: userKey)
    }

    func testUpdateBeforeReadDoesNotOverwriteStoredOnlyKeys() {
        let userKey = self.userKey
        let store = ControlledAttributesStore(storedAttributes: [
            userKey: ["storedOnly": "stored"]
        ])
        let storage = DefaultAttributesStorage(persistentAttributesStorage: store,
                                               timeChecker: TimeChecker.forTesting())

        storage.set(value: "a", name: "app", forKey: userKey)
        storage.loadLocal(forKey: userKey)

        assertState(memory: ["storedOnly": "stored", "app": "a"],
                    persisted: ["storedOnly": "stored", "app": "a"],
                    storage: storage, store: store, key: userKey)
    }

    func testDestroyDuringPendingReadDoesNotInstallAndKeepsWrites() {
        let userKey = self.userKey
        let store = ControlledAttributesStore(storedAttributes: [
            userKey: ["storedOnly": "stored"]
        ], controlledKey: userKey)
        let storage = DefaultAttributesStorage(persistentAttributesStorage: store,
                                               timeChecker: TimeChecker.forTesting())
        let loadGroup = DispatchGroup()
        defer {
            store.releaseControlledRead()
            _ = loadGroup.wait(timeout: .now() + 15)
        }

        DispatchQueue.global().async(group: loadGroup) {
            storage.loadLocal(forKey: userKey)
        }
        XCTAssertEqual(store.readStarted.wait(timeout: .now() + 10), .success)
        storage.set(value: "a", name: "app", forKey: userKey)
        storage.destroy(forKey: userKey)
        store.releaseControlledRead()
        XCTAssertEqual(loadGroup.wait(timeout: .now() + 15), .success)

        assertState(memory: [:], persisted: ["storedOnly": "stored", "app": "a"],
                    storage: storage, store: store, key: userKey)
    }

    func testDestroyBeforeFirstReadAfterSetValuePreservesStoredAttributes() {
        assertDestroyBeforeFirstReadPreservesStored { storage, key in
            storage.set(value: "a", name: "app", forKey: key)
            storage.set(value: "app", name: "shared", forKey: key)
        }
    }

    func testDestroyBeforeFirstReadAfterBatchSetPreservesStoredAttributes() {
        assertDestroyBeforeFirstReadPreservesStored { storage, key in
            storage.set(["app": "a", "shared": "app"], forKey: key)
        }
    }

    private func assertDestroyBeforeFirstReadPreservesStored(
        file: StaticString = #filePath, line: UInt = #line,
        writes: (DefaultAttributesStorage, String) -> Void) {
        let userKey = self.userKey
        let store = ControlledAttributesStore(storedAttributes: [
            userKey: ["storedOnly": "stored", "shared": "stored"]
        ], controlledKey: userKey)
        let storage = DefaultAttributesStorage(persistentAttributesStorage: store,
                                               timeChecker: TimeChecker.forTesting())
        let destroyGroup = DispatchGroup()
        defer {
            store.releaseControlledRead()
            _ = destroyGroup.wait(timeout: .now() + 15)
        }

        writes(storage, userKey)
        DispatchQueue.global().async(group: destroyGroup) {
            storage.destroy(forKey: userKey)
        }

        XCTAssertEqual(store.readStarted.wait(timeout: .now() + 10), .success, file: file, line: line)
        XCTAssertEqual(destroyGroup.wait(timeout: .now() + 0.5), .success, file: file, line: line)
        XCTAssertEqual(storage.getAll(forKey: userKey).count, 0, file: file, line: line)
        store.releaseControlledRead()

        let expected = ["storedOnly": "stored", "app": "a", "shared": "app"]
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline && (store.snapshot(forKey: userKey) as? [String: String]) != expected {
            Thread.sleep(forTimeInterval: 0.01)
        }
        assertState(memory: [:], persisted: expected,
                    storage: storage, store: store, key: userKey, file: file, line: line)
    }

    func testDestroyedLoadDoesNotOverwriteRecreatedKeyAttributes() {
        let userKey = self.userKey
        let store = SequencedAttributesStore(storedAttributes: [
            userKey: ["storedOnly": "stored", "shared": "stored"]
        ])
        let storage = DefaultAttributesStorage(persistentAttributesStorage: store,
                                               timeChecker: TimeChecker.forTesting())
        let firstLoad = DispatchGroup()
        let secondLoad = DispatchGroup()
        defer {
            store.releaseSecondRead()
            store.releaseFirstRead()
            _ = secondLoad.wait(timeout: .now() + 15)
            _ = firstLoad.wait(timeout: .now() + 15)
        }

        storage.set(["shared": "old", "oldOnly": "old", "removedByNew": "old"], forKey: userKey)
        DispatchQueue.global().async(group: firstLoad) {
            storage.loadLocal(forKey: userKey)
        }
        XCTAssertEqual(store.firstReadStarted.wait(timeout: .now() + 10), .success)
        storage.destroy(forKey: userKey)

        storage.set(["shared": "new", "newOnly": "new"], forKey: userKey)
        storage.remove(name: "removedByNew", forKey: userKey)
        DispatchQueue.global().async(group: secondLoad) {
            storage.loadLocal(forKey: userKey)
        }
        XCTAssertEqual(store.secondReadStarted.wait(timeout: .now() + 10), .success)
        store.releaseSecondRead()
        XCTAssertEqual(secondLoad.wait(timeout: .now() + 15), .success)
        store.releaseFirstRead()
        XCTAssertEqual(firstLoad.wait(timeout: .now() + 15), .success)

        let expected = ["storedOnly": "stored", "shared": "new",
                        "oldOnly": "old", "newOnly": "new"]
        XCTAssertEqual(storage.getAll(forKey: userKey) as? [String: String], expected)
        XCTAssertEqual(store.snapshot(forKey: userKey) as? [String: String], expected)

        let recreated = DefaultAttributesStorage(persistentAttributesStorage: store,
                                                 timeChecker: TimeChecker.forTesting())
        recreated.loadLocal(forKey: userKey)
        XCTAssertEqual(recreated.getAll(forKey: userKey) as? [String: String], expected)
    }

    private func assertPendingReadClear(settingFreshValue: Bool) {
        let userKey = self.userKey
        let store = ControlledAttributesStore(storedAttributes: [
            userKey: ["storedOnly": "stored"]
        ], controlledKey: userKey)
        let storage = DefaultAttributesStorage(persistentAttributesStorage: store,
                                               timeChecker: TimeChecker.forTesting())
        let loadGroup = DispatchGroup()
        defer {
            store.releaseControlledRead()
            _ = loadGroup.wait(timeout: .now() + 15)
        }

        DispatchQueue.global().async(group: loadGroup) {
            storage.loadLocal(forKey: userKey)
        }
        XCTAssertEqual(store.readStarted.wait(timeout: .now() + 10), .success)
        storage.clear(forKey: userKey)
        if settingFreshValue {
            storage.set(value: "fresh", name: "fresh", forKey: userKey)
        }
        store.releaseControlledRead()
        XCTAssertEqual(loadGroup.wait(timeout: .now() + 15), .success)

        let expected = settingFreshValue ? ["fresh": "fresh"] : [:]
        assertState(memory: expected, persisted: expected,
                    storage: storage, store: store, key: userKey)
    }

    private func assertState(memory expectedMemory: [String: String],
                             persisted expectedPersisted: [String: String],
                             storage: DefaultAttributesStorage,
                             store: ControlledAttributesStore,
                             key: String,
                             file: StaticString = #filePath,
                             line: UInt = #line) {
        XCTAssertEqual(storage.getAll(forKey: key) as? [String: String], expectedMemory,
                       file: file, line: line)
        XCTAssertEqual((store.snapshot(forKey: key) ?? [:]) as? [String: String], expectedPersisted,
                       file: file, line: line)

        let recreated = DefaultAttributesStorage(persistentAttributesStorage: store,
                                                 timeChecker: TimeChecker.forTesting())
        recreated.loadLocal(forKey: key)
        XCTAssertEqual(recreated.getAll(forKey: key) as? [String: String], expectedPersisted,
                       file: file, line: line)
    }

    override func tearDown() {

    }
}

private final class SequencedAttributesStore: PersistentAttributesStorage, @unchecked Sendable {
    let firstReadStarted = DispatchSemaphore(value: 0)
    let secondReadStarted = DispatchSemaphore(value: 0)
    private let firstReadRelease = DispatchSemaphore(value: 0)
    private let secondReadRelease = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var storedAttributes: [String: [String: Any]]
    private var readCount = 0

    init(storedAttributes: [String: [String: Any]]) {
        self.storedAttributes = storedAttributes
    }

    func releaseFirstRead() {
        firstReadRelease.signal()
    }

    func releaseSecondRead() {
        secondReadRelease.signal()
    }

    func snapshot(forKey key: String) -> [String: Any]? {
        lock.lock()
        defer { lock.unlock() }
        return storedAttributes[key]
    }

    func set(_ attributes: [String: Any], forKey key: String) {
        lock.lock()
        storedAttributes[key] = attributes
        lock.unlock()
    }

    func getAll(forKey key: String) -> [String: Any]? {
        lock.lock()
        readCount += 1
        let currentRead = readCount
        let snapshot = storedAttributes[key]
        lock.unlock()

        if currentRead == 1 {
            firstReadStarted.signal()
            _ = firstReadRelease.wait(timeout: .now() + 20)
        } else if currentRead == 2 {
            secondReadStarted.signal()
            _ = secondReadRelease.wait(timeout: .now() + 20)
        }
        return snapshot
    }

    func clear(forKey key: String) {
        lock.lock()
        storedAttributes.removeValue(forKey: key)
        lock.unlock()
    }
}

private final class ControlledAttributesStore: PersistentAttributesStorage, @unchecked Sendable {
    let readStarted = DispatchSemaphore(value: 0)
    private let readRelease = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var storedAttributes: [String: [String: Any]]
    private let controlledKey: String?
    private var blockedReadStarted = false
    private var readReleased = false

    init(storedAttributes: [String: [String: Any]], controlledKey: String? = nil) {
        self.storedAttributes = storedAttributes
        self.controlledKey = controlledKey
    }

    func releaseControlledRead() {
        lock.lock()
        if readReleased {
            lock.unlock()
            return
        }
        readReleased = true
        lock.unlock()
        readRelease.signal()
    }

    func snapshot(forKey key: String) -> [String: Any]? {
        lock.lock()
        defer { lock.unlock() }
        return storedAttributes[key]
    }

    func set(_ attributes: [String: Any], forKey key: String) {
        lock.lock()
        storedAttributes[key] = attributes
        lock.unlock()
    }

    func getAll(forKey key: String) -> [String: Any]? {
        lock.lock()
        let snapshot = storedAttributes[key]
        let shouldBlock = key == controlledKey && !blockedReadStarted
        if shouldBlock {
            blockedReadStarted = true
        }
        lock.unlock()

        if shouldBlock {
            readStarted.signal()
            _ = readRelease.wait(timeout: .now() + 20)
        }
        return snapshot
    }

    func clear(forKey key: String) {
        lock.lock()
        storedAttributes.removeValue(forKey: key)
        lock.unlock()
    }
}

private final class CurrentValueCaptureSynchronizedDictionary: SynchronizedDictionaryComposed<String, String>, @unchecked Sendable {
    let currentValueCaptured = DispatchSemaphore(value: 0)
    private let currentValueCaptureRelease = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var shouldPauseAtCapture = true
    private var captureReleased = false

    override func values(forKey key: String) -> [String: Any]? {
        let currentValues = super.values(forKey: key)
        lock.lock()
        let shouldPause = shouldPauseAtCapture
        shouldPauseAtCapture = false
        lock.unlock()

        if shouldPause {
            currentValueCaptured.signal()
            _ = currentValueCaptureRelease.wait(timeout: .now() + 20)
        }
        return currentValues
    }

    func releaseCurrentValueCapture() {
        lock.lock()
        if captureReleased {
            lock.unlock()
            return
        }
        captureReleased = true
        lock.unlock()
        currentValueCaptureRelease.signal()
    }
}

private final class ControlledPersistentAttributesStorage: PersistentAttributesStorage, @unchecked Sendable {
    let readStarted = DispatchSemaphore(value: 0)
    private let readRelease = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private let storedAttributes: [String: [String: Any]]
    private let controlledKey: String?
    private var readReleased = false
    private var readCounts = [String: Int]()
    private var writtenAttributes = [String: [String: Any]]()

    init(storedAttributes: [String: [String: Any]], controlledKey: String? = nil) {
        self.storedAttributes = storedAttributes
        self.controlledKey = controlledKey
    }

    func readCount(forKey key: String) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return readCounts[key] ?? 0
    }

    func releaseControlledRead() {
        lock.lock()
        if readReleased {
            lock.unlock()
            return
        }
        readReleased = true
        lock.unlock()
        readRelease.signal()
    }

    func set(_ attributes: [String: Any], forKey key: String) {
        lock.lock()
        writtenAttributes[key] = attributes
        lock.unlock()
    }

    func getAll(forKey key: String) -> [String: Any]? {
        lock.lock()
        let snapshot = storedAttributes[key]
        let shouldControlRead = key == controlledKey
        readCounts[key, default: 0] += 1
        lock.unlock()

        if shouldControlRead {
            readStarted.signal()
            _ = readRelease.wait(timeout: .now() + 20)
        }
        return snapshot
    }

    func clear(forKey key: String) {
        lock.lock()
        writtenAttributes.removeValue(forKey: key)
        lock.unlock()
    }
}
