//
//  GlobalSecureStorageTests.swift
//  SplitTests
//

import Security
import XCTest
@testable import Split

final class GlobalSecureStorageTests: XCTestCase, @unchecked Sendable {

    func testUnchangedPinsDoNotMutateKeychain() {
        let pins = [CredentialPin(host: "unchanged.example.com",
                                  hash: Data([0x01, 0x02, 0x03]),
                                  algo: .sha256)]
        let (storage, keychain) = makeStorage()
        let key = SecureItem.pinsConfig("unchanged")

        writeAndDrain(pins, for: key, storage: storage)
        XCTAssertEqual(keychain.count(.add), 1)
        XCTAssertEqual(keychain.count(.update), 0)
        XCTAssertEqual(keychain.count(.delete), 0)
        keychain.clearLog()

        writeAndDrain(pins, for: key, storage: storage)

        XCTAssertEqual(keychain.count(.copy), 1)
        XCTAssertEqual(keychain.count(.add), 0)
        XCTAssertEqual(keychain.count(.update), 0)
        XCTAssertEqual(keychain.count(.delete), 0)
        assertStoredPins(keychain.storedPins(for: key), equal: pins)
    }

    func testChangedPinsUseUpdateWithoutDeleteOrAdd() {
        let oldPins = [CredentialPin(host: "old.example.com",
                                     hash: Data([0x10, 0x11]),
                                     algo: .sha1)]
        let newPins = [CredentialPin(host: "new.example.com",
                                     hash: Data([0x20, 0x21, 0x22]),
                                     algo: .sha256)]
        let (storage, keychain) = makeStorage()
        let key = SecureItem.pinsConfig("changed")

        writeAndDrain(oldPins, for: key, storage: storage)
        keychain.clearLog()
        writeAndDrain(newPins, for: key, storage: storage)

        XCTAssertEqual(keychain.count(.copy), 1)
        XCTAssertEqual(keychain.count(.add), 0)
        XCTAssertEqual(keychain.count(.update), 1)
        XCTAssertEqual(keychain.count(.delete), 0)
        assertStoredPins(keychain.storedPins(for: key), equal: newPins)
    }

    func testAbsentPinsAreAdded() {
        let pins = [CredentialPin(host: "absent.example.com",
                                  hash: Data([0x30, 0x31, 0x32, 0x33]),
                                  algo: .sha256)]
        let (storage, keychain) = makeStorage()
        let key = SecureItem.pinsConfig("absent")

        writeAndDrain(pins, for: key, storage: storage)

        XCTAssertEqual(keychain.count(.copy), 1)
        XCTAssertEqual(keychain.count(.add), 1)
        XCTAssertEqual(keychain.count(.update), 0)
        XCTAssertEqual(keychain.count(.delete), 0)
        assertStoredPins(keychain.storedPins(for: key), equal: pins)
    }

    func testConcurrentIdenticalPinWritesAddOnlyOnce() {
        let pins = [CredentialPin(host: "concurrent.example.com",
                                  hash: Data([0x40, 0x41, 0x42]),
                                  algo: .sha256)]
        let (storage, keychain) = makeStorage()
        let key = SecureItem.pinsConfig("concurrent")

        for _ in 0..<8 {
            CertificatePinningPersistence.set(pins, for: key, storage: storage)
        }
        XCTAssertTrue(keychain.waitForQuiescence(requiredCopies: 8))

        XCTAssertEqual(keychain.count(.copy), 8)
        XCTAssertEqual(keychain.count(.add), 1)
        XCTAssertEqual(keychain.count(.update), 0)
        XCTAssertEqual(keychain.count(.delete), 0)
        XCTAssertFalse(keychain.errors.contains(errSecDuplicateItem))
        XCTAssertEqual(keychain.maximumSimultaneousMutations, 1)
        assertStoredPins(keychain.storedPins(for: key), equal: pins)
    }

    func testUnchangedLegacyJsonDoesNotMutateOrRewriteKeychain() {
        let pins = [CredentialPin(host: "legacy.example.com",
                                  hash: Data([0x01, 0x02, 0x03]),
                                  algo: .sha256)]
        let legacyJson = "[{ \"algo\" : \"sha256\", \"hash\" : \"AQID\", \"host\" : \"legacy.example.com\" }]"
        let legacyData = Data(legacyJson.utf8)
        let (storage, keychain) = makeStorage()
        let key = SecureItem.pinsConfig("legacy")
        keychain.seedRawData(legacyData, for: key)

        writeAndDrain(pins, for: key, storage: storage)

        XCTAssertEqual(keychain.count(.copy), 1)
        XCTAssertEqual(keychain.count(.add), 0)
        XCTAssertEqual(keychain.count(.update), 0)
        XCTAssertEqual(keychain.count(.delete), 0)
        assertStoredPins(keychain.storedPins(for: key), equal: pins)
        XCTAssertEqual(keychain.rawData(for: key), legacyData)
    }

    func testUndecodableExistingPinsUseUpdate() {
        let pins = [CredentialPin(host: "undecodable.example.com",
                                  hash: Data([0x50, 0x51]),
                                  algo: .sha256)]
        let (storage, keychain) = makeStorage()
        let key = SecureItem.pinsConfig("undecodable")
        keychain.seedRawData(Data("not valid pin JSON".utf8), for: key)
        keychain.clearLog()

        writeAndDrain(pins, for: key, storage: storage)

        XCTAssertEqual(keychain.count(.copy), 1)
        XCTAssertEqual(keychain.count(.add), 0)
        XCTAssertEqual(keychain.count(.update), 1)
        XCTAssertEqual(keychain.count(.delete), 0)
        assertStoredPins(keychain.storedPins(for: key), equal: pins)
    }

    func testUndecodableNonUTF8ExistingPinsUseUpdate() {
        let pins = [CredentialPin(host: "undecodable-non-utf8.example.com",
                                  hash: Data([0x58, 0x59, 0x5A]),
                                  algo: .sha256)]
        let (storage, keychain) = makeStorage()
        let key = SecureItem.pinsConfig("undecodable-non-utf8")
        keychain.seedRawData(Data([0xFF, 0xFE, 0xFD]), for: key)
        keychain.clearLog()

        writeAndDrain(pins, for: key, storage: storage)

        XCTAssertEqual(keychain.count(.copy), 1)
        XCTAssertEqual(keychain.count(.add), 0)
        XCTAssertEqual(keychain.count(.update), 1)
        XCTAssertEqual(keychain.count(.delete), 0)
        XCTAssertFalse(keychain.errors.contains(errSecDuplicateItem))
        assertStoredPins(keychain.storedPins(for: key), equal: pins)
    }

    func testHostOnlyPinChangeUsesUpdate() {
        let oldPins = [CredentialPin(host: "old-host.example.com",
                                     hash: Data([0x60, 0x61]),
                                     algo: .sha256)]
        let newPins = [CredentialPin(host: "new-host.example.com",
                                     hash: Data([0x60, 0x61]),
                                     algo: .sha256)]
        assertSingleFieldChangeUpdates(oldPins: oldPins, newPins: newPins, keyName: "host-only")
    }

    func testHashOnlyPinChangeUsesUpdate() {
        let oldPins = [CredentialPin(host: "hash-only.example.com",
                                     hash: Data([0x70, 0x71]),
                                     algo: .sha256)]
        let newPins = [CredentialPin(host: "hash-only.example.com",
                                     hash: Data([0x70, 0x72]),
                                     algo: .sha256)]
        assertSingleFieldChangeUpdates(oldPins: oldPins, newPins: newPins, keyName: "hash-only")
    }

    func testAlgoOnlyPinChangeUsesUpdate() {
        let oldPins = [CredentialPin(host: "algo-only.example.com",
                                     hash: Data([0x80, 0x81]),
                                     algo: .sha1)]
        let newPins = [CredentialPin(host: "algo-only.example.com",
                                     hash: Data([0x80, 0x81]),
                                     algo: .sha256)]
        assertSingleFieldChangeUpdates(oldPins: oldPins, newPins: newPins, keyName: "algo-only")
    }

    func testReorderedPinsUseUpdateAndPreserveNewOrder() {
        let first = CredentialPin(host: "first.example.com",
                                  hash: Data([0x90, 0x91]),
                                  algo: .sha256)
        let second = CredentialPin(host: "second.example.com",
                                   hash: Data([0xA0, 0xA1]),
                                   algo: .sha1)
        let (storage, keychain) = makeStorage()
        let key = SecureItem.pinsConfig("reordered")

        writeAndDrain([first, second], for: key, storage: storage)
        keychain.clearLog()
        writeAndDrain([second, first], for: key, storage: storage)

        XCTAssertEqual(keychain.count(.copy), 1)
        XCTAssertEqual(keychain.count(.add), 0)
        XCTAssertEqual(keychain.count(.update), 1)
        XCTAssertEqual(keychain.count(.delete), 0)
        assertStoredPins(keychain.storedPins(for: key), equal: [second, first])
    }

    private func assertSingleFieldChangeUpdates(oldPins: [CredentialPin], newPins: [CredentialPin],
                                                keyName: String, file: StaticString = #filePath,
                                                line: UInt = #line) {
        let (storage, keychain) = makeStorage()
        let key = SecureItem.pinsConfig(keyName)
        writeAndDrain(oldPins, for: key, storage: storage)
        keychain.clearLog()

        writeAndDrain(newPins, for: key, storage: storage)

        XCTAssertEqual(keychain.count(.copy), 1, file: file, line: line)
        XCTAssertEqual(keychain.count(.add), 0, file: file, line: line)
        XCTAssertEqual(keychain.count(.update), 1, file: file, line: line)
        XCTAssertEqual(keychain.count(.delete), 0, file: file, line: line)
        assertStoredPins(keychain.storedPins(for: key), equal: newPins, file: file, line: line)
    }

    private func makeStorage() -> (GlobalSecureStorage, OperationLogKeychain) {
        let keychain = OperationLogKeychain()
        return (GlobalSecureStorage(pinningKeychain: keychain), keychain)
    }

    private func writeAndDrain(_ pins: [CredentialPin], for key: SecureItem,
                               storage: GlobalSecureStorage) {
        CertificatePinningPersistence.set(pins, for: key, storage: storage)
        drain(key, storage: storage)
    }

    private func drain(_ key: SecureItem, storage: GlobalSecureStorage) {
        let group = DispatchGroup()
        DispatchQueue.global().async(group: group) {
            _ = CertificatePinningPersistence.get(for: key, storage: storage)
        }
        XCTAssertEqual(group.wait(timeout: .now() + 5), .success)
    }

    private func assertStoredPins(_ actual: [CredentialPin]?, equal expected: [CredentialPin],
                                  file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertNotNil(actual, file: file, line: line)
        XCTAssertEqual(actual?.count, expected.count, file: file, line: line)
        XCTAssertEqual(actual?.map(PinValue.init), expected.map(PinValue.init), file: file, line: line)
    }
}

private struct PinValue: Equatable {
    let host: String
    let hash: Data
    let algo: KeyHashAlgo

    init(_ pin: CredentialPin) {
        host = pin.host
        hash = pin.hash
        algo = pin.algo
    }
}

private enum KeychainOperation {
    case copy
    case add
    case update
    case delete
}

private final class OperationLogKeychain: CertificatePinningKeychain, @unchecked Sendable {
    private struct Snapshot: Equatable {
        let copyCount: Int
        let operationCount: Int
        let activeMutations: Int
        let generation: Int
    }

    private let lock = NSLock()
    private var values = [String: Data]()
    private var operations = [KeychainOperation]()
    private var operationErrors = [OSStatus]()
    private var activeMutations = 0
    private var maximumMutations = 0
    private var operationGeneration = 0

    var errors: [OSStatus] {
        lock.lock()
        defer { lock.unlock() }
        return operationErrors
    }

    var maximumSimultaneousMutations: Int {
        lock.lock()
        defer { lock.unlock() }
        return maximumMutations
    }

    func count(_ operation: KeychainOperation) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return operations.filter { $0 == operation }.count
    }

    func waitForQuiescence(requiredCopies: Int, timeout: TimeInterval = 5,
                           quietInterval: TimeInterval = 0.05) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        var previous: Snapshot?
        var quietSince = Date()
        while Date() < deadline {
            let current = snapshot()
            let now = Date()
            if current != previous {
                previous = current
                quietSince = now
            }
            if current.copyCount >= requiredCopies,
               current.activeMutations == 0,
               now.timeIntervalSince(quietSince) >= quietInterval {
                return true
            }
            Thread.sleep(forTimeInterval: 0.005)
        }
        return false
    }

    func clearLog() {
        lock.lock()
        operations.removeAll()
        operationErrors.removeAll()
        maximumMutations = activeMutations
        lock.unlock()
    }

    func seedRawData(_ data: Data, for key: SecureItem) {
        lock.lock()
        values[key.toString()] = data
        lock.unlock()
    }

    func rawData(for key: SecureItem) -> Data? {
        lock.lock()
        defer { lock.unlock() }
        return values[key.toString()]
    }

    func storedPins(for key: SecureItem) -> [CredentialPin]? {
        lock.lock()
        let data = values[key.toString()]
        lock.unlock()
        guard let data else {
            return nil
        }
        return try? JSONDecoder().decode([CredentialPin].self, from: data)
    }

    override func copyMatching(_ query: [String: Any]) -> (status: OSStatus, item: CFTypeRef?) {
        let account = self.account(query)
        lock.lock()
        operations.append(.copy)
        operationGeneration += 1
        let data = values[account]
        lock.unlock()
        guard let data else {
            return (errSecItemNotFound, nil)
        }
        return (noErr, [kSecValueData as String: data] as CFDictionary)
    }

    @discardableResult
    override func add(_ query: [String: Any]) -> OSStatus {
        let account = self.account(query)
        beginMutation(.add)
        lock.lock()
        let status: OSStatus
        if values[account] != nil {
            status = errSecDuplicateItem
            operationErrors.append(status)
        } else if let data = query[kSecValueData as String] as? Data {
            values[account] = data
            status = noErr
        } else {
            status = errSecParam
            operationErrors.append(status)
        }
        lock.unlock()
        Thread.sleep(forTimeInterval: 0.05)
        endMutation()
        return status
    }

    @discardableResult
    override func update(_ query: [String: Any], attributes: [String: Any]) -> OSStatus {
        let account = self.account(query)
        beginMutation(.update)
        lock.lock()
        let status: OSStatus
        if values[account] == nil {
            status = errSecItemNotFound
            operationErrors.append(status)
        } else if let data = attributes[kSecValueData as String] as? Data {
            values[account] = data
            status = noErr
        } else {
            status = errSecParam
            operationErrors.append(status)
        }
        lock.unlock()
        endMutation()
        return status
    }

    @discardableResult
    override func delete(_ query: [String: Any]) -> OSStatus {
        let account = self.account(query)
        beginMutation(.delete)
        lock.lock()
        let status: OSStatus
        if values.removeValue(forKey: account) == nil {
            status = errSecItemNotFound
            operationErrors.append(status)
        } else {
            status = noErr
        }
        lock.unlock()
        endMutation()
        return status
    }

    private func account(_ query: [String: Any]) -> String {
        return query[kSecAttrAccount as String] as? String ?? ""
    }

    private func snapshot() -> Snapshot {
        lock.lock()
        defer { lock.unlock() }
        return Snapshot(copyCount: operations.filter { $0 == .copy }.count,
                        operationCount: operations.count,
                        activeMutations: activeMutations,
                        generation: operationGeneration)
    }

    private func beginMutation(_ operation: KeychainOperation) {
        lock.lock()
        operations.append(operation)
        operationGeneration += 1
        activeMutations += 1
        maximumMutations = max(maximumMutations, activeMutations)
        lock.unlock()
    }

    private func endMutation() {
        lock.lock()
        activeMutations -= 1
        operationGeneration += 1
        lock.unlock()
    }
}
