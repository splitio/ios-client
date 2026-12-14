//
//  CertificatePinningIntegrationTest.swift
//  SplitTests
//

import XCTest
@testable import Split

class CertificatePinningIntegrationTest: XCTestCase, @unchecked Sendable {
    
    var factory: SplitFactory? {
        didSet {
            if let factory {
                factoriesToDestroy.append(factory)
            }
        }
    }
    private var factoriesToDestroy = [SplitFactory]()
    
    override func tearDown() {
        let destroyGroup = DispatchGroup()
        for factory in factoriesToDestroy {
            destroyGroup.enter()
            factory.client.destroy {
                destroyGroup.leave()
            }
        }
        _ = destroyGroup.wait(timeout: .now() + 15)
        factoriesToDestroy.removeAll()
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

        guard let builder = IntegrationHelper().simplestFactoryWithDummyKeys() as? DefaultSplitFactoryBuilder else {
            XCTFail("The integration helper must provide a concrete factory builder")
            return
        }
        _ = builder.setNotificationHelper(NotificationHelperStub())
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
        
        guard let builder = IntegrationHelper().simplestFactoryWithDummyKeys() as? DefaultSplitFactoryBuilder else {
            XCTFail("The integration helper must provide a concrete factory builder")
            return
        }
        _ = builder.setNotificationHelper(NotificationHelperStub())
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

    func testPinCheckerRejectsCredentialsBeforePersistenceCompletes() {
        let storage = PendingCertificatePinStorage()
        GlobalSecureStorage.testStorage = storage
        defer {
            storage.releasePinWrite()
            GlobalSecureStorage.testStorage = nil
            factory = nil
        }

        let pinningConfigBuilder = CertificatePinningConfig.builder()
        pinningConfigBuilder.addPin(host: "developer.apple.com",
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

        let checker = HttpSessionConfig.default.pinChecker
        let configuredChallenge = SecurityHelper().createAuthChallenge(host: "developer.apple.com",
                                                                       certName: "rsa_4096_cert.pem")
        let unconfiguredChallenge = SecurityHelper().createAuthChallenge(host: "www.unconfigured.com",
                                                                         certName: "rsa_4096_cert.pem")
        XCTAssertNotNil(checker)
        XCTAssertNotNil(configuredChallenge)
        XCTAssertNotNil(unconfiguredChallenge)
        if let configuredChallenge, let unconfiguredChallenge {
            let activeChecker = checker ?? DefaultTlsPinChecker(pins: [])
            XCTAssertEqual(activeChecker.check(credential: configuredChallenge), .invalidChain)
            XCTAssertEqual(activeChecker.check(credential: unconfiguredChallenge), .noPinsForDomain)
        }

        storage.releasePinWrite()
        let buildCleanupResult = buildGroup.wait(timeout: .now() + 15)
        let storageCleanupResult = storage.pinWriteCompleted.wait(timeout: .now() + 15)

        XCTAssertEqual(writeEntryResult, .success, "The certificate pin write must start")
        XCTAssertEqual(earlyBuildResult, .success, "build() must return before persistence completes")
        XCTAssertTrue(writePendingAtObservation,
                      "The certificate pin write must be pending during credential validation")
        XCTAssertEqual(storage.pinWriteCount, 1)
        XCTAssertEqual(buildCleanupResult, .success, "build() must finish after releasing the pin write")
        XCTAssertEqual(storageCleanupResult, .success, "The pin write must finish after being released")
        XCTAssertNotNil(factory)
    }

    func testConcurrentFactoriesReturnBeforePersistenceAndSerializeWrites() {
        let storage = PendingCertificatePinStorage()
        GlobalSecureStorage.testStorage = storage
        defer {
            storage.releasePinWrite()
            GlobalSecureStorage.testStorage = nil
        }

        let pinningConfigBuilder = CertificatePinningConfig.builder()
        pinningConfigBuilder.addPin(host: "www.google.com",
                                    keyHash: "sha256/AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=")
        guard let pinningConfig = try? pinningConfigBuilder.build() else {
            XCTFail("Failed to build pinning config")
            return
        }

        let builders = (0..<4).compactMap { index -> DefaultSplitFactoryBuilder? in
            guard let builder = IntegrationHelper().simplestFactoryWithDummyKeys() as? DefaultSplitFactoryBuilder else {
                XCTFail("The integration helper must provide a concrete factory builder")
                return nil
            }
            let databaseName = "CertificatePinningConcurrency-\(index)-\(UUID().uuidString)"
            _ = builder.setTestDatabase(TestingHelper.createTestDatabase(name: databaseName))
            let splitConfig = SplitClientConfig()
            splitConfig.certificatePinningConfig = pinningConfig
            _ = builder.setConfig(splitConfig)
            return builder
        }

        let results = ConcurrentFactoryBuildResults()
        let buildGroup = DispatchGroup()
        for builder in builders {
            DispatchQueue.global().async(group: buildGroup) {
                results.append(builder.build())
            }
        }

        let writeEntryResult = storage.pinWriteStarted.wait(timeout: .now() + 5)
        let earlyBuildResult = buildGroup.wait(timeout: .now() + 2)
        let returnedBeforeRelease = results.buildReturnCount
        let factoriesBeforeRelease = results.factoryCount
        let writePendingAtObservation = storage.isPinWritePending

        storage.releasePinWrite()
        let buildCleanupResult = buildGroup.wait(timeout: .now() + 15)
        let storageCleanupResults = (0..<4).map { _ in
            storage.pinWriteCompleted.wait(timeout: .now() + 15)
        }
        let destroyResult = results.destroyClients()
        let storedPins = storage.get(item: .pinsConfig(IntegrationHelper.dummyApiKey),
                                     type: [CredentialPin].self)
        let expectedHash = Data(base64Encoded: "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=")

        XCTAssertEqual(builders.count, 4, "All four independent test databases must be configured")
        XCTAssertEqual(writeEntryResult, .success, "The first certificate pin write must start")
        XCTAssertEqual(earlyBuildResult, .success,
                       "All builds must return while the first certificate pin write is pending")
        XCTAssertEqual(returnedBeforeRelease, 4, "All four builders must return before releasing persistence")
        XCTAssertEqual(factoriesBeforeRelease, 4, "All four factories must be created")
        XCTAssertTrue(writePendingAtObservation,
                      "The first certificate pin write must remain pending until every builder returns")
        XCTAssertEqual(buildCleanupResult, .success, "All builds must finish after releasing the pin write")
        XCTAssertTrue(storageCleanupResults.allSatisfy { $0 == .success },
                      "All four certificate pin writes must drain after the first write is released")
        XCTAssertEqual(destroyResult, .success, "All factory clients must be destroyed after the test")
        XCTAssertEqual(storage.pinWriteCount, 4)
        XCTAssertEqual(storage.maximumConcurrentPinWrites, 1)
        XCTAssertNotNil(storedPins)
        XCTAssertEqual(storedPins?.count, 1)
        XCTAssertEqual(storedPins?.first?.host, "www.google.com")
        XCTAssertEqual(storedPins?.first?.hash, expectedHash)
        XCTAssertEqual(storedPins?.first?.algo, .sha256)
    }
}

private final class ConcurrentFactoryBuildResults: @unchecked Sendable {
    private let lock = NSLock()
    private var factories = [SplitFactory?]()

    var buildReturnCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return factories.count
    }

    var factoryCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return factories.compactMap { $0 }.count
    }

    func append(_ factory: SplitFactory?) {
        lock.lock()
        factories.append(factory)
        lock.unlock()
    }

    func destroyClients() -> DispatchTimeoutResult {
        lock.lock()
        let clients = factories.compactMap { $0?.client }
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

private final class PendingCertificatePinStorage: KeyValueStorage, @unchecked Sendable {
    let pinWriteStarted = DispatchSemaphore(value: 0)
    let pinWriteCompleted = DispatchSemaphore(value: 0)
    private let pinWriteRelease = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var values = [String: Any]()
    private var pinWrites = 0
    private var activePinWrites = 0
    private var maximumPinWrites = 0

    var pinWriteCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return pinWrites
    }

    var maximumConcurrentPinWrites: Int {
        lock.lock()
        defer { lock.unlock() }
        return maximumPinWrites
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
        pinWrites += 1
        let writeNumber = pinWrites
        activePinWrites += 1
        maximumPinWrites = max(maximumPinWrites, activePinWrites)
        lock.unlock()
        if writeNumber == 1 {
            pinWriteStarted.signal()
            _ = pinWriteRelease.wait(timeout: .now() + 15)
        }

        let encodedItem = try? Json.encodeToJson(item)
        lock.lock()
        values[key.toString()] = encodedItem
        activePinWrites -= 1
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
        let value = values[item.toString()]
        if let typedValue = value as? T {
            return typedValue
        }
        guard let json = value as? String else {
            return nil
        }
        return try? Json.decodeFrom(json: json, to: type)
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
