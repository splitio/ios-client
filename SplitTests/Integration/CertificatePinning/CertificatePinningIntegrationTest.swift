//
//  CertificatePinningIntegrationTest.swift
//  SplitTests
//

import XCTest
@testable import Split

class CertificatePinningIntegrationTest: XCTestCase, @unchecked Sendable {
    
    var factory: SplitFactory?
    
    override func tearDown() {
        GlobalSecureStorage.testStorage = nil
        HttpSessionConfig.default.pinChecker = nil
        HttpSessionConfig.default.notificationHandler = nil
        factory = nil
        super.tearDown()
    }

    func testFactoryWiringOfStatusHandler() {
        let expectation = self.expectation(description: "Status handler called")
        let testHost = "www.test.com"
        let testReason = "TestReason"
        let testStatus = CertificatePinningStatus.success
        
        let pinningConfigBuilder = CertificatePinningConfig.builder()
        pinningConfigBuilder.addPin(host: "www.google.com", keyHash: "sha256/AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=")
        
        pinningConfigBuilder.statusHandler { host, status, reason in
            XCTAssertEqual(host, testHost)
            XCTAssertEqual(status, testStatus)
            XCTAssertEqual(reason, testReason)
            expectation.fulfill()
        }
        
        guard let pinningConfig = try? pinningConfigBuilder.build() else {
            XCTFail("Failed to build pinning config")
            return
        }

        let builder = IntegrationHelper().simplestFactoryWithDummyKeys()
        let splitConfig = SplitClientConfig()
        splitConfig.certificatePinningConfig = pinningConfig
        _ = builder.setConfig(splitConfig)

        factory = builder.build()
        XCTAssertNotNil(factory)
        XCTAssertNotNil(HttpSessionConfig.default.pinChecker)
        XCTAssertNotNil(HttpSessionConfig.default.notificationHandler)
        
        // Simulate a notification to prove the listener is active
        guard let notificationHandler = HttpSessionConfig.default.notificationHandler else {
            XCTFail("Notification handler is nil")
            return
        }
        let statusObj = CertificatePinningCompleteStatus(host: testHost, status: testStatus, reason: testReason)
        notificationHandler.notifyPinningStatus(statusObj)
        
        wait(for: [expectation], timeout: 1.0)
    }

    func testFactoryWiringOfBothHandlers() {
        let statusExpectation = self.expectation(description: "Status handler called")
        let failureExpectation = self.expectation(description: "Failure handler called")
        let testHost = "www.test.com"
        
        let pinningConfigBuilder = CertificatePinningConfig.builder()
        pinningConfigBuilder.addPin(host: "www.google.com", keyHash: "sha256/AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=")
        
        pinningConfigBuilder.statusHandler { _, status, _ in
            if status == .failed {
                statusExpectation.fulfill()
            }
        }
        
        pinningConfigBuilder.failureHandler { host in
            XCTAssertEqual(host, testHost)
            failureExpectation.fulfill()
        }
        
        guard let pinningConfig = try? pinningConfigBuilder.build() else {
            XCTFail("Failed to build pinning config")
            return
        }
        
        let builder = IntegrationHelper().simplestFactoryWithDummyKeys()
        let splitConfig = SplitClientConfig()
        splitConfig.certificatePinningConfig = pinningConfig
        _ = builder.setConfig(splitConfig)
        
        factory = builder.build()
        XCTAssertNotNil(factory)
        
        guard let notificationHandler = HttpSessionConfig.default.notificationHandler else {
            XCTFail("Notification handler is nil")
            return
        }
        
        // Post failure notification (triggers failureHandler)
        notificationHandler.notifyPinningFailure(host: testHost)

        // Post status notification (triggers statusHandler)
        let statusObj = CertificatePinningCompleteStatus(host: testHost, status: .failed, reason: "Error")
        notificationHandler.notifyPinningStatus(statusObj)
        wait(for: [statusExpectation, failureExpectation], timeout: 1.0)
    }

    func testBuildReturnsWhileCertificatePinPersistenceIsPending() {
        let storage = PendingCertificatePinStorage()
        GlobalSecureStorage.testStorage = storage
        defer {
            storage.releasePinWrite()
            GlobalSecureStorage.testStorage = nil
            factory = nil
        }

        let pinningConfigBuilder = CertificatePinningConfig.builder()
        pinningConfigBuilder.addPin(host: "www.google.com",
                                    keyHash: "sha256/AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=")
        guard let pinningConfig = try? pinningConfigBuilder.build() else {
            XCTFail("Failed to build pinning config")
            return
        }

        let builder = IntegrationHelper().simplestFactoryWithDummyKeys()
        let splitConfig = SplitClientConfig()
        splitConfig.certificatePinningConfig = pinningConfig
        _ = builder.setConfig(splitConfig)

        let buildGroup = DispatchGroup()
        DispatchQueue.global().async(group: buildGroup) {
            self.factory = builder.build()
        }

        let writeEntryResult = storage.pinWriteStarted.wait(timeout: .now() + 5)
        let earlyBuildResult = buildGroup.wait(timeout: .now() + 2)
        let writePendingAtObservation = storage.isPinWritePending
        storage.releasePinWrite()
        let buildCleanupResult = buildGroup.wait(timeout: .now() + 15)
        let storageCleanupResult = storage.pinWriteCompleted.wait(timeout: .now() + 15)

        XCTAssertEqual(writeEntryResult, .success, "The certificate pin write must start")
        XCTAssertEqual(earlyBuildResult, .success,
                       "build() must return while certificate pin persistence is pending")
        XCTAssertTrue(writePendingAtObservation,
                      "The certificate pin write must still be pending when build() return is observed")
        XCTAssertEqual(storage.pinWriteCount, 1)
        XCTAssertEqual(buildCleanupResult, .success, "build() must finish after releasing the pin write")
        XCTAssertEqual(storageCleanupResult, .success, "The pin write must finish after being released")
        XCTAssertNotNil(factory)
        XCTAssertNotNil(HttpSessionConfig.default.pinChecker)
    }
}

private final class PendingCertificatePinStorage: KeyValueStorage, @unchecked Sendable {
    let pinWriteStarted = DispatchSemaphore(value: 0)
    let pinWriteCompleted = DispatchSemaphore(value: 0)
    private let pinWriteRelease = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var values = [String: Any]()
    private var pinWrites = 0
    private var pinWritePending = false

    var pinWriteCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return pinWrites
    }

    var isPinWritePending: Bool {
        lock.lock()
        defer { lock.unlock() }
        return pinWritePending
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
        pinWrites += 1
        pinWritePending = true
        lock.unlock()
        pinWriteStarted.signal()

        _ = pinWriteRelease.wait(timeout: .now() + 15)

        lock.lock()
        values[key.toString()] = item
        pinWritePending = false
        lock.unlock()
        pinWriteCompleted.signal()
    }

    func getInt(item: SecureItem) -> Int? {
        lock.lock()
        defer { lock.unlock() }
        return values[item.toString()] as? Int
    }

    func get<T: Decodable>(item: SecureItem, type: T.Type) -> T? {
        lock.lock()
        defer { lock.unlock() }
        return values[item.toString()] as? T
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
