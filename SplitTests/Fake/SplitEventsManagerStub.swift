//
// SplitEventsManagerStub.swift
// Split
//
// Created by Javier L. Avrudsky on 05/05/2020.
// Copyright (c) 2020  All rights reserved.
//

import Foundation
@testable import Split
import XCTest
class SplitEventsManagerStub: SplitEventsManager, @unchecked Sendable {

    var splitsLoadedEventFiredCount = 0
    var splitsKilledEventFiredCount = 0
    var splitsUpdatedEventFiredCount = 0
    var mySegmentsLoadedEventFiredCount = 0
    var mySegmentsLoadedEventExp: XCTestExpectation?
    var startCalled = false
    var stopCalled = false
    var notifyInternalEventCallback: ((SplitInternalEvent) -> Void)?

    func notifyInternalEvent(_ event: SplitInternalEvent) {
        notifyInternalEvent(SplitInternalEventWithMetadata(event, metadata: nil))
        notifyInternalEventCallback?(event)
    }
         
    func notifyInternalEvent(_ event: SplitInternalEventWithMetadata) {
        switch event.type {
            case .mySegmentsLoadedFromCache:
                mySegmentsLoadedEventFiredCount+=1
                if let exp = mySegmentsLoadedEventExp {
                    exp.fulfill()
                }
            case .splitsLoadedFromCache:
                splitsLoadedEventFiredCount+=1

            case .splitKilledNotification:
                splitsKilledEventFiredCount+=1

            case .splitsUpdated:
                splitsUpdatedEventFiredCount+=1
            default:
                print("internal event fired: \(event)")
        }
    }

    var registeredEvents = [SplitEvent: SplitEventTask]()
    func register(event: SplitEvent, task: SplitEventTask) {
        registeredEvents[event] = task
    }

    func start() {
        startCalled = true
    }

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
