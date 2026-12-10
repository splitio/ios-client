//
//  SplitBgSynchronizerTests.swift
//  SplitTests
//
//  Created by Javier Avrudsky on 24/11/2023.
//  Copyright © 2023 Split. All rights reserved.
//

import XCTest
@testable import Split

private typealias SyncItem = SplitBgSynchronizer.SyncItem
private typealias BgSyncSchedule = SplitBgSynchronizer.BgSyncSchedule

class SplitBgSynchronizerTest: XCTestCase {
    let bgSync = SplitBgSynchronizer.shared
    let storage = KeyValueStorageMock()

    override func setUp() {
        bgSync.globalStorage = storage
    }

    func testRegister() {
        register()

        let data = getSyncTaskMap()

        let d1 = data["dbKey1"]
        let d2 = data["dbKey2"]

        XCTAssertEqual(d1?.apiKey, "dbKey1")
        XCTAssertNil(d1?.prefix)
        XCTAssertEqual(d1?.encryptionLevel, SplitEncryptionLevel.none.rawValue)
        XCTAssertEqual(d1?.userKeys.keys.sorted(), ["key1", "key2"])

        XCTAssertEqual(d2?.apiKey, "dbKey2")
        XCTAssertEqual(d2?.prefix, "pref")
        XCTAssertEqual(d2?.encryptionLevel, SplitEncryptionLevel.aes128Cbc.rawValue)
        XCTAssertEqual(d2?.userKeys.keys.sorted(), ["key2"])
    }

    func testRegisterRemove() {
        register()
        bgSync.unregister(dbKey: "dbKey1", userKey: "key1")
        bgSync.unregister(dbKey: "dbKey2", userKey: "key2")
        let data = getSyncTaskMap()

        let d1 = data["dbKey1"]
        let d2 = data["dbKey2"]

        XCTAssertEqual(d1?.apiKey, "dbKey1")
        XCTAssertNil(d1?.prefix)
        XCTAssertEqual(d1?.encryptionLevel, SplitEncryptionLevel.none.rawValue)
        XCTAssertEqual(d1?.userKeys.keys.sorted(), ["key2"])

        XCTAssertNil(d2)

    }

    func testRemoveAll() {
        register()
        bgSync.unregisterAll()

        let data = getSyncTaskMap()

        XCTAssertEqual(data.count, 0)

    }

    func testPinnedCredentialsWaitsForFirstLaunchPersistence() {
        let apiKey = "background-first-launch-\(UUID().uuidString)"
        let firstHash = Data(base64Encoded: "AQIDBAUGBwgJCgsMDQ4PEBESExQVFhcYGRobHB0eHyA=")!
        let secondHash = Data(base64Encoded: "ISIjJCUmJygpKissLS4vMDEyMzQ1Njc4OTo7PD0+Pw==")!
        let expectedPins = [
            CredentialPin(host: "first-background.example.com", hash: firstHash, algo: .sha256),
            CredentialPin(host: "second-background.example.com", hash: secondHash, algo: .sha1)
        ]
        let storage = ControlledCertificatePinStorage()
        let synchronizer = SplitBgSynchronizer()
        synchronizer.globalStorage = storage
        let readerResult = PinnedCredentialsResult()
        let readerGroup = DispatchGroup()
        defer {
            storage.releasePinWrite()
        }

        CertificatePinningPersistence.set(expectedPins, for: .pinsConfig(apiKey), storage: storage)
        let writeEntryResult = storage.pinWriteStarted.wait(timeout: .now() + 5)

        DispatchQueue.global().async(group: readerGroup) {
            readerResult.complete(synchronizer.pinnedCredentials(for: apiKey))
        }

        let earlyReaderResult = readerGroup.wait(timeout: .now() + 0.2)
        let returnedBeforeRelease = readerResult.hasReturned
        let returnedNilBeforeRelease = readerResult.returnedNil
        let writePendingAtObservation = storage.isPinWritePending
        storage.releasePinWrite()
        let readerCleanupResult = readerGroup.wait(timeout: .now() + 5)
        let writeCleanupResult = storage.pinWriteCompleted.wait(timeout: .now() + 5)
        let returnedPins = readerResult.pins

        XCTAssertEqual(writeEntryResult, .success, "The first certificate pin write must start")
        XCTAssertEqual(earlyReaderResult, .timedOut,
                       "The reader must wait for the first certificate pin write instead of returning early")
        XCTAssertFalse(returnedBeforeRelease, "The reader returned before the first pin write was released")
        XCTAssertFalse(returnedNilBeforeRelease, "The reader returned nil before the first pin write was released")
        XCTAssertTrue(writePendingAtObservation, "The first pin write must still be pending during the reader check")
        XCTAssertEqual(readerCleanupResult, .success, "The reader must finish within five seconds of releasing the write")
        XCTAssertEqual(writeCleanupResult, .success, "The first pin write must finish after being released")
        XCTAssertEqual(storage.pinWriteEntryCount, 1)
        XCTAssertEqual(storage.pinWriteCompletionCount, 1)
        XCTAssertEqual(storage.pinReadEntryCount, 1)
        XCTAssertEqual(storage.pinReadCompletionCount, 1)
        XCTAssertEqual(returnedPins?.count, 2)
        XCTAssertEqual(returnedPins?.first?.host, "first-background.example.com")
        XCTAssertEqual(returnedPins?.first?.hash, firstHash)
        XCTAssertEqual(returnedPins?.first?.algo, .sha256)
        XCTAssertEqual(returnedPins?.last?.host, "second-background.example.com")
        XCTAssertEqual(returnedPins?.last?.hash, secondHash)
        XCTAssertEqual(returnedPins?.last?.algo, .sha1)
    }

    private func register() {
        bgSync.register(dbKey: "dbKey1",
                        prefix: nil,
                        userKey: "key1",
                        encryptionLevel: SplitEncryptionLevel.none)

        bgSync.register(dbKey: "dbKey1",
                        prefix: nil,
                        userKey: "key2",
                        encryptionLevel: SplitEncryptionLevel.none)

        bgSync.register(dbKey: "dbKey2",
                        prefix: "pref",
                        userKey: "key2",
                        encryptionLevel: SplitEncryptionLevel.aes128Cbc)
    }
    private func getSyncTaskMap() -> [String: SplitBgSynchronizer.SyncItem] {
        return storage.get(item: .backgroundSyncSchedule, type: BgSyncSchedule.self) ?? [String: SyncItem]()
    }
}

private final class PinnedCredentialsResult: @unchecked Sendable {
    private let lock = NSLock()
    private var returned = false
    private var credentials: [CredentialPin]?

    var hasReturned: Bool {
        lock.lock()
        defer { lock.unlock() }
        return returned
    }

    var returnedNil: Bool {
        lock.lock()
        defer { lock.unlock() }
        return returned && credentials == nil
    }

    var pins: [CredentialPin]? {
        lock.lock()
        defer { lock.unlock() }
        return credentials
    }

    func complete(_ pins: [CredentialPin]?) {
        lock.lock()
        credentials = pins
        returned = true
        lock.unlock()
    }
}

private final class ControlledCertificatePinStorage: KeyValueStorage, @unchecked Sendable {
    let pinWriteStarted = DispatchSemaphore(value: 0)
    let pinWriteCompleted = DispatchSemaphore(value: 0)
    private let pinWriteRelease = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var values = [String: Any]()
    private var pinWriteEntries = 0
    private var pinWriteCompletions = 0
    private var pinReadEntries = 0
    private var pinReadCompletions = 0
    private var activePinWrites = 0

    var pinWriteEntryCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return pinWriteEntries
    }

    var pinWriteCompletionCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return pinWriteCompletions
    }

    var pinReadEntryCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return pinReadEntries
    }

    var pinReadCompletionCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return pinReadCompletions
    }

    var isPinWritePending: Bool {
        lock.lock()
        defer { lock.unlock() }
        return activePinWrites > 0
    }

    func releasePinWrite() {
        pinWriteRelease.signal()
    }

    func set<T: Encodable>(item: T, for key: SecureItem) {
        guard case .pinsConfig = key else {
            lock.lock()
            values[key.toString()] = item
            lock.unlock()
            return
        }

        lock.lock()
        pinWriteEntries += 1
        let writeNumber = pinWriteEntries
        activePinWrites += 1
        lock.unlock()
        if writeNumber == 1 {
            pinWriteStarted.signal()
            _ = pinWriteRelease.wait(timeout: .now() + 5)
        }

        let encodedItem = try? Json.encodeToJson(item)
        lock.lock()
        values[key.toString()] = encodedItem
        activePinWrites -= 1
        pinWriteCompletions += 1
        lock.unlock()
        pinWriteCompleted.signal()
    }

    func getInt(item: SecureItem) -> Int? {
        lock.lock()
        defer { lock.unlock() }
        return values[item.toString()] as? Int
    }

    func get<T: Decodable>(item: SecureItem, type: T.Type) -> T? {
        let isPinRead: Bool
        if case .pinsConfig = item {
            isPinRead = true
        } else {
            isPinRead = false
        }

        lock.lock()
        if isPinRead {
            pinReadEntries += 1
        }
        let value = values[item.toString()]
        lock.unlock()

        let decodedValue: T?
        if let typedValue = value as? T {
            decodedValue = typedValue
        } else if let json = value as? String {
            decodedValue = try? Json.decodeFrom(json: json, to: type)
        } else {
            decodedValue = nil
        }

        lock.lock()
        if isPinRead {
            pinReadCompletions += 1
        }
        lock.unlock()
        return decodedValue
    }

    func getString(item: SecureItem) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return values[item.toString()] as? String
    }

    func remove(item: SecureItem) {
        lock.lock()
        values.removeValue(forKey: item.toString())
        lock.unlock()
    }

    func set(item: String, for key: SecureItem) {
        lock.lock()
        values[key.toString()] = item
        lock.unlock()
    }

    func set(item: Int, for key: SecureItem) {
        lock.lock()
        values[key.toString()] = item
        lock.unlock()
    }
}
