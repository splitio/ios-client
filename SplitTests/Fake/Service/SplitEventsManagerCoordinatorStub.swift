//
//  SplitEventsManagerCoordinatorStub.swift
//  SplitTests
//
//  Created by Javier Avrudsky on 21-Apr-2022.
//  Copyright © 2022 Split. All rights reserved.
//

import Foundation

@testable import Split

class SplitEventsManagerCoordinatorStub: SplitEventsManagerCoordinator, @unchecked Sendable {

    var managers = [Key: SplitEventsManager]()

    func add(_ manager: SplitEventsManager, forKey key: Key) {
        managers[key] = manager
    }

    func remove(forKey key: Key) {
        managers[key] = nil
    }

    func register(event: SplitEvent, task: SplitEventTask) {

    }

    func notifyInternalEvent(_ event: SplitInternalEvent) {
        notifyInternalEvent(SplitInternalEventWithMetadata(event, metadata: nil))
    }
    
    var notifiedEvents: [SplitInternalEventWithMetadata] = []
    func notifyInternalEvent(_ event: SplitInternalEventWithMetadata) {
        notifiedEvents.append(event)
    }

    var startCalled = false
    func start() {
        startCalled = true
    }

    var stopCalled = false
    func stop() {
        stopCalled = true
    }

    func eventAlreadyTriggered(event: SplitEvent) -> Bool {
        return false
    }

    func eventAlreadyTriggeredForSync(event: SplitEvent) -> Bool {
        return eventAlreadyTriggered(event: event)
    }
}

