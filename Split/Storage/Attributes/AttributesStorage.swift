//
//  AttributesStorage.swift
//  Split
//
//  Created by Javier L. Avrudsky on 04-Mar-2022.
//  Copyright © 2022 Split. All rights reserved.
//

import Foundation

protocol AttributesStorage {
    func loadLocal(forKey key: String)
    func set(_ attributes: [String: Any], forKey key: String)
    func set(value: Any, name: String, forKey key: String)
    func getAll(forKey key: String) -> [String: Any]
    func get(name: String, forKey key: String) -> Any?
    func remove(name: String, forKey key: String)
    func clear(forKey key: String)
    func destroy(forKey key: String)
}

class DefaultAttributesStorage: AttributesStorage, @unchecked Sendable {

    private final class LoadJournal {
        var removed = Set<String>()
        var cleared = false
        var dirty = false
        var loadsInFlight = 0
        var finished = false
        var destroyedSnapshot: [String: Any]?
    }

    private let inMemoryAttributes: SynchronizedDictionaryComposed<String, String>
    private let persistentStorage: PersistentAttributesStorage?
    private let timeChecker: TimeChecker
    private let inMemoryUpdateQueue = DispatchQueue(label: "split-attributes-storage-update")
    private var journals = [String: LoadJournal]()
    private var loadedKeys = Set<String>()

    init(persistentAttributesStorage: PersistentAttributesStorage? = nil,
         timeChecker: TimeChecker,
         inMemoryAttributes: SynchronizedDictionaryComposed<String, String> = SynchronizedDictionaryComposed()) {
        persistentStorage = persistentAttributesStorage
        self.inMemoryAttributes = inMemoryAttributes
        self.timeChecker = timeChecker
    }

    func loadLocal(forKey key: String) {
        let start = Date.nowMillis()
        defer { timeChecker.logInterval("Time to load attributes from cache", since: start) }
        guard let persistentStorage = persistentStorage else { return }

        let loadJournal: LoadJournal? = inMemoryUpdateQueue.sync {
            guard !loadedKeys.contains(key) else { return nil }
            let journal = journals[key] ?? LoadJournal()
            journals[key] = journal
            journal.loadsInFlight += 1
            return journal
        }
        guard let journal = loadJournal else { return }

        let storedAttributes = persistentStorage.getAll(forKey: key) ?? [:]
        inMemoryUpdateQueue.sync {
            journal.loadsInFlight -= 1
            guard !journal.finished else { return }

            let baseAttributes = journal.cleared ? [:] : storedAttributes.filter {
                !journal.removed.contains($0.key)
            }

            if let destroyedSnapshot = journal.destroyedSnapshot {
                if journal.dirty {
                    let mergedAttributes = baseAttributes.merging(destroyedSnapshot) { _, current in current }
                    persist(mergedAttributes, forKey: key, clearIfEmpty: journal.cleared)
                }
                journal.finished = true
                return
            }

            guard journals[key] === journal else { return }
            let currentAttributes = inMemoryAttributes.values(forKey: key) ?? [:]
            let mergedAttributes = baseAttributes.merging(currentAttributes) { _, current in current }
            inMemoryAttributes.set(mergedAttributes, forKey: key)
            loadedKeys.insert(key)
            journals.removeValue(forKey: key)
            journal.finished = true
            if journal.dirty {
                persist(mergedAttributes, forKey: key, clearIfEmpty: journal.cleared)
            }
        }
    }

    func set(_ attributes: [String: Any], forKey key: String) {
        inMemoryUpdateQueue.sync {
            inMemoryAttributes.putValues(attributes, forKey: key)
            updatePersistentStorage(forKey: key)
        }
    }

    func getAll(forKey key: String) -> [String: Any] {
        return inMemoryAttributes.values(forKey: key) ?? [:]
    }

    func get(name: String, forKey key: String) -> Any? {
        return inMemoryAttributes.value(name, forKey: key)
    }

    func remove(name: String, forKey key: String) {
        inMemoryUpdateQueue.sync {
            inMemoryAttributes.removeValue(name, forKey: key)
            updatePersistentStorage(forKey: key, removedName: name)
        }
    }

    func set(value: Any, name: String, forKey key: String) {
        inMemoryUpdateQueue.sync {
            inMemoryAttributes.set(value, forInnerKey: name, forKey: key)
            updatePersistentStorage(forKey: key)
        }
    }

    func clear(forKey key: String) {
        inMemoryUpdateQueue.sync {
            inMemoryAttributes.removeValues(forKey: key)
            updatePersistentStorage(forKey: key, cleared: true)
        }
    }

    func destroy(forKey key: String) {
        inMemoryUpdateQueue.sync {
            let snapshot = inMemoryAttributes.values(forKey: key) ?? [:]
            inMemoryAttributes.removeValues(forKey: key)
            loadedKeys.remove(key)

            if let journal = journals.removeValue(forKey: key) {
                if journal.loadsInFlight > 0 {
                    journal.destroyedSnapshot = snapshot
                } else if journal.dirty {
                    persist(snapshot, forKey: key, clearIfEmpty: journal.cleared)
                }
            }
        }
    }

    private func updatePersistentStorage(forKey key: String,
                                         removedName: String? = nil,
                                         cleared: Bool = false) {
        guard let persistentStorage = persistentStorage else { return }
        guard loadedKeys.contains(key) else {
            let journal = journals[key] ?? LoadJournal()
            journals[key] = journal
            journal.dirty = true
            if let removedName = removedName {
                journal.removed.insert(removedName)
            }
            if cleared {
                journal.cleared = true
                journal.removed.removeAll()
            }
            return
        }

        if cleared {
            persistentStorage.clear(forKey: key)
        } else {
            persistentStorage.set(inMemoryAttributes.values(forKey: key) ?? [:], forKey: key)
        }
    }

    private func persist(_ attributes: [String: Any], forKey key: String, clearIfEmpty: Bool) {
        if clearIfEmpty && attributes.isEmpty {
            persistentStorage?.clear(forKey: key)
        } else {
            persistentStorage?.set(attributes, forKey: key)
        }
    }
}
