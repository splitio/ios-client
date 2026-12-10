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

    private let inMemoryAttributes: SynchronizedDictionaryComposed<String, String>
    private let persistentStorage: PersistentAttributesStorage?
    private let timeChecker: TimeChecker
    private let inMemoryUpdateQueue = DispatchQueue(label: "split-attributes-storage-update")

    init(persistentAttributesStorage: PersistentAttributesStorage? = nil,
         timeChecker: TimeChecker,
         inMemoryAttributes: SynchronizedDictionaryComposed<String, String> = SynchronizedDictionaryComposed()) {
        persistentStorage = persistentAttributesStorage
        self.inMemoryAttributes = inMemoryAttributes
        self.timeChecker = timeChecker
    }

    func loadLocal(forKey key: String) {
        let start = Date.nowMillis()
        if let attributes = persistentStorage?.getAll(forKey: key) {
            inMemoryUpdateQueue.sync {
                let currentAttributes = inMemoryAttributes.values(forKey: key) ?? [:]
                let mergedAttributes = attributes.merging(currentAttributes) { _, current in current }
                inMemoryAttributes.set(mergedAttributes, forKey: key)
            }
        }
        timeChecker.logInterval("Time to load attributes from cache", since: start)
    }

    func set(_ attributes: [String: Any], forKey key: String) {
        let updatedAttributes = inMemoryUpdateQueue.sync { () -> [String: Any] in
            inMemoryAttributes.putValues(attributes, forKey: key)
            return inMemoryAttributes.values(forKey: key) ?? [:]
        }
        persistentStorage?.set(updatedAttributes, forKey: key)
    }

    func getAll(forKey key: String) -> [String: Any] {
        return inMemoryAttributes.values(forKey: key) ?? [:]
    }

    func get(name: String, forKey key: String) -> Any? {
        return inMemoryAttributes.value(name, forKey: key)
    }

    func remove(name: String, forKey key: String) {
        let updatedAttributes = inMemoryUpdateQueue.sync { () -> [String: Any] in
            inMemoryAttributes.removeValue(name, forKey: key)
            return inMemoryAttributes.values(forKey: key) ?? [:]
        }
        persistentStorage?.set(updatedAttributes, forKey: key)
    }

    func set(value: Any, name: String, forKey key: String) {
        let updatedAttributes = inMemoryUpdateQueue.sync { () -> [String: Any] in
            inMemoryAttributes.set(value, forInnerKey: name, forKey: key)
            return inMemoryAttributes.values(forKey: key) ?? [:]
        }
        persistentStorage?.set(updatedAttributes, forKey: key)
    }

    func clear(forKey key: String) {
        inMemoryUpdateQueue.sync {
            inMemoryAttributes.removeValues(forKey: key)
        }
        persistentStorage?.clear(forKey: key)
    }

    func destroy(forKey key: String) {
        inMemoryUpdateQueue.sync {
            inMemoryAttributes.removeValues(forKey: key)
        }
    }
}
