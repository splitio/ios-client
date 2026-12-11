//
//  MySegmentSynchronizerGroup.swift
//  Split
//
//  Created by Javier Avrudsky on 13-Mar-2022.
//  Copyright © 2022 Split. All rights reserved.
//

import Foundation

protocol ByKeyRegistry {
    var matchingKeys: Set<String> { get }
    func append(_ group: ByKeyComponentGroup, forKey: Key)
    func removeAndCount(forKey: Key) -> Int?
    func group(forKey: Key) -> ByKeyComponentGroup?
    func isEmpty() -> Bool
}

protocol ByKeySynchronizer {
    func loadMySegmentsFromCache(forKey: String)
    func loadAttributesFromCache(forKey: String)
    func notifyMySegmentsUpdated(forKey: String)
    func notifyMyLargeSegmentsUpdated(forKey: String)
    func startSync(forKey key: Key)
    func startPeriodicSync()
    func stopPeriodicSync()
    func syncMySegments(forKey: String)
    func syncAll()
    func forceMySegmentsSync(forKey key: String, changeNumbers: SegmentsChangeNumber, delay: Int64)
    func pause()
    func resume()
    func stop()
    func stopSync()
}

protocol ByKeyFacade: ByKeyRegistry, ByKeySynchronizer {}

struct ByKeyComponentGroup {
    let splitClient: SplitClient
    let eventsManager: SplitEventsManager
    let mySegmentsSynchronizer: MySegmentsSynchronizer
    let attributesStorage: ByKeyAttributesStorage
}

class DefaultByKeyFacade: ByKeyFacade, @unchecked Sendable {

    private let byKeyComponents = SplitKeyDictionary<ByKeyComponentGroup>()
    private var isPollingEnabled = Atomic(false)
    private let timeChecker: TimeChecker

    init(timeChecker: TimeChecker) {
        self.timeChecker = timeChecker
    }

    var matchingKeys: Set<String> {
        return Set(byKeyComponents.all.keys.map { $0.matchingKey })
    }

    func group(forKey key: Key) -> ByKeyComponentGroup? {
        return byKeyComponents.value(forKey: key)
    }

    func append(_ group: ByKeyComponentGroup, forKey key: Key) {
        byKeyComponents.setValue(group, forKey: key)
    }

    // Removes a value and returns current count
    func removeAndCount(forKey key: Key) -> Int? {
        guard let group = byKeyComponents.value(forKey: key) else { return nil }
        group.mySegmentsSynchronizer.destroy()
        group.attributesStorage.destroy()
        group.eventsManager.stop()
        return byKeyComponents.removeAndCount(forKey: key)
    }

    func loadMySegmentsFromCache(forKey key: String) {
        byKeyComponents.values(forMatchingKey: key).forEach { group in
            group.mySegmentsSynchronizer.loadMySegmentsFromCache()
        }
    }

    func loadAttributesFromCache(forKey key: String) {
        let groups = byKeyComponents.values(forMatchingKey: key)
        let timeChecker = self.timeChecker
        DispatchQueue.general.async { [weak self] in
            guard self != nil else { return }
            var didLoadAttributes = false
            for group in groups {
                guard self?.isRegistered(group, forMatchingKey: key) == true else { continue }
                didLoadAttributes = true
                group.attributesStorage.loadLocal()
                guard self?.isRegistered(group, forMatchingKey: key) == true else { continue }
                group.eventsManager.notifyInternalEvent(.attributesLoadedFromCache)
            }
            guard didLoadAttributes else { return }
            timeChecker.logInterval("Time until attributes loaded from cache")
        }
    }

    func startPeriodicSync() {
        isPollingEnabled.set(true)
        doInAll { group in
            group.mySegmentsSynchronizer.startPeriodicFetching()
        }
    }

    func startSync(forKey key: Key) {
        loadMySegmentsFromCache(forKey: key.matchingKey)
        loadAttributesFromCache(forKey: key.matchingKey)
        syncMySegments(forKey: key)
        if isPollingEnabled.value {
            byKeyComponents.value(forKey: key)?.mySegmentsSynchronizer.startPeriodicFetching()
        }
    }

    func syncMySegments(forKey key: String) {
        doInAll(forMatchingKey: key) { group in
            group.mySegmentsSynchronizer.synchronizeMySegments()
        }
    }

    func syncAll() {
        doInAll { group in
            group.mySegmentsSynchronizer.synchronizeMySegments()
        }
    }

    func forceMySegmentsSync(forKey key: String, changeNumbers: SegmentsChangeNumber, delay: Int64) {
        doInAll(forMatchingKey: key) { group in
            group.mySegmentsSynchronizer.forceMySegmentsSync(changeNumbers: changeNumbers, delay: delay)
        }
    }

    func syncMySegments(forKey key: Key) {
        byKeyComponents.value(forKey: key)?.mySegmentsSynchronizer.synchronizeMySegments()
    }

    func notifyMySegmentsUpdated(forKey key: String) {
        doInAll(forMatchingKey: key) { group in
            let event = SplitInternalEventWithMetadata(.mySegmentsUpdated, metadata: SdkUpdateMetadata(type: .segmentsUpdate, names: []))
            group.eventsManager.notifyInternalEvent(event)
        }
    }

    func notifyMyLargeSegmentsUpdated(forKey key: String) {
        doInAll(forMatchingKey: key) { group in
            let event = SplitInternalEventWithMetadata(.mySegmentsUpdated, metadata: SdkUpdateMetadata(type: .segmentsUpdate, names: []))
            group.eventsManager.notifyInternalEvent(event)
        }
    }

    func pause() {
        doInAll { group in
            group.mySegmentsSynchronizer.pause()
        }
    }

    func resume() {
        doInAll { group in
            group.mySegmentsSynchronizer.resume()
        }
    }

    func stopPeriodicSync() {
        isPollingEnabled.set(false)
        doInAll { group in
            group.mySegmentsSynchronizer.stopPeriodicFetching()
        }
    }

    func stop() {
        doInAll { group in
            group.attributesStorage.destroy()
            group.mySegmentsSynchronizer.stopPeriodicFetching()
            group.mySegmentsSynchronizer.destroy()
            group.eventsManager.stop()
        }
        byKeyComponents.removeAll()
    }

    func stopSync() {
        doInAll {
            $0.mySegmentsSynchronizer.destroy()
        }
    }

    func isEmpty() -> Bool {
        return byKeyComponents.count == 0
    }

    private func isRegistered(_ group: ByKeyComponentGroup, forMatchingKey key: String) -> Bool {
        byKeyComponents.values(forMatchingKey: key).contains {
            $0.eventsManager === group.eventsManager
        }
    }

    private func doInAll(_ action: (ByKeyComponentGroup) -> Void) {
        let all = byKeyComponents.all
        for (_, sync) in all {
            action(sync)
        }
    }

    private func doInAll(forMatchingKey key: String,
                         action: (ByKeyComponentGroup) -> Void) {

        byKeyComponents.values(forMatchingKey: key).forEach {  group in
            action(group)
        }
    }
}
