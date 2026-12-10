//
//  GlobalSecureStorage.swift
//  Split
//
//  Created by Javier L. Avrudsky on 03/29/2021.
//  Copyright © 2021 Split. All rights reserved.
//
import Foundation

class CertificatePinningKeychain {
    func copyMatching(_ query: [String: Any]) -> (status: OSStatus, item: CFTypeRef?) {
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        return (status, item)
    }

    @discardableResult
    func add(_ query: [String: Any]) -> OSStatus {
        return SecItemAdd(query as CFDictionary, nil)
    }

    @discardableResult
    func update(_ query: [String: Any], attributes: [String: Any]) -> OSStatus {
        return SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
    }

    @discardableResult
    func delete(_ query: [String: Any]) -> OSStatus {
        return SecItemDelete(query as CFDictionary)
    }
}

class GlobalSecureStorage: KeyValueStorage, @unchecked Sendable {

    private let pinningKeychain: CertificatePinningKeychain

    init(pinningKeychain: CertificatePinningKeychain = CertificatePinningKeychain()) {
        self.pinningKeychain = pinningKeychain
    }

    #if swift(>=6.0)
        nonisolated(unsafe) private static let prodStorage: KeyValueStorage = GlobalSecureStorage()
    #else
        private static let prodStorage: KeyValueStorage = GlobalSecureStorage()
    #endif

    // Only for testing
    #if swift(>=6.0)
        nonisolated(unsafe) static var testStorage: KeyValueStorage?
    #else
        static var testStorage: KeyValueStorage?
    #endif

    static var shared: KeyValueStorage {
        #if DEBUG
        return testStorage ?? prodStorage
        #else
        return prodStorage
        #endif
    }

    func set<T: Encodable>(item: T, for key: SecureItem) {
        do {
            let json = try Json.encodeToJson(item)
            set(item: json, for: key)
        } catch {
            Logger.e("Error parsing item \(key.toString())")
        }
    }

    func getString(item: SecureItem) -> String? {

        let itemName = item.toString()
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: itemName
        ]
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        query[kSecReturnAttributes as String] = kCFBooleanTrue
        query[kSecReturnData as String] = kCFBooleanTrue

        var item: CFTypeRef?
        var status: OSStatus = noErr

        status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == noErr,
           let dic = item as? [String: Any],
           let data = dic[kSecValueData as String] as? Data,
           let token = String(data: data, encoding: .utf8) {
            return token
        }
        return nil
    }

    func get<T: Decodable>(item: SecureItem, type: T.Type) -> T? {
        guard let data = getString(item: item) else {
            return nil
        }
        do {
            return try Json.decodeFrom(json: data, to: type)
        } catch {
            Logger.d("Couldn't get \(item.toString()) item")
        }
        return nil
    }

    func getInt(item: SecureItem) -> Int? {
        guard let data = getString(item: item) else {
            return nil
        }
        return Int(data)
    }

    func remove(item: SecureItem) {
        let itemName = item.toString()
        let queryDelete: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: itemName
        ]

        let resultCode = SecItemDelete(queryDelete as CFDictionary)
        Logger.d((resultCode == noErr ?
                    "Removed '\(item)'" :
                    "Error deleting from Keychain: \(resultCode)"))
    }

    func set(item: Int, for key: SecureItem) {
        set(item: "\(item)", for: key)
    }

    func setPinsNow(_ pins: [CredentialPin], for key: SecureItem) {
        do {
            let json = try Json.encodeToJson(pins)
            let itemName = key.toString()
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrAccount as String: itemName
            ]
            var readQuery = query
            readQuery[kSecMatchLimit as String] = kSecMatchLimitOne
            readQuery[kSecReturnAttributes as String] = kCFBooleanTrue
            readQuery[kSecReturnData as String] = kCFBooleanTrue

            let result = pinningKeychain.copyMatching(readQuery)
            var existingJson: String?
            var existingPins: [CredentialPin]?
            if result.status == noErr,
               let dic = result.item as? [String: Any],
               let data = dic[kSecValueData as String] as? Data {
                existingJson = String(data: data, encoding: .utf8)
            }
            if let existingJson {
                existingPins = try? Json.decodeFrom(json: existingJson, to: [CredentialPin].self)
            }

            guard let itemData = json.data(using: String.Encoding.utf8) else {
                Logger.e("Error saving text to Keychain")
                return
            }

            let queryAdd: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrAccount as String: itemName,
                kSecValueData as String: itemData,
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
            ]
            let attributes: [String: Any] = [
                kSecValueData as String: itemData
            ]

            if let existingPins,
               existingPins.elementsEqual(pins, by: pinsEqual) { return }

            if result.status == noErr {
                let resultCode = pinningKeychain.update(query, attributes: attributes)
                Logger.d((resultCode == noErr ?
                            "Updated \(key)" :
                            "Could not update '\(key)': \(resultCode)"))
            } else {
                let resultCode = pinningKeychain.add(queryAdd)
                Logger.d((resultCode == noErr ?
                            "Updated \(key)" :
                            "Could not update '\(key)': \(resultCode)"))
            }
        } catch {
            Logger.e("Error parsing item \(key.toString())")
        }
    }

    private func pinsEqual(_ existing: CredentialPin, _ new: CredentialPin) -> Bool {
        existing.host == new.host && existing.hash == new.hash && existing.algo == new.algo
    }

    func set(item: String, for key: SecureItem) {

        if getString(item: key) != nil {
            remove(item: key)
        }

        guard let itemData = item.data(using: String.Encoding.utf8) else {
            Logger.e("Error saving text to Keychain")
            return
        }

        let queryAdd: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key.toString(),
            kSecValueData as String: itemData,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]

        let resultCode = SecItemAdd(queryAdd as CFDictionary, nil)
        Logger.d((resultCode == noErr ?
                    "Updated \(key)" :
                    "Could not update '\(key)': \(resultCode)"))
    }

}

enum CertificatePinningPersistence {
    private static let queue = DispatchQueue(label: "io.split.certificate-pin-persistence")

    static func set(_ pins: [CredentialPin], for key: SecureItem, storage: KeyValueStorage) {
        queue.async {
            if let secureStorage = storage as? GlobalSecureStorage {
                secureStorage.setPinsNow(pins, for: key)
            } else {
                storage.set(item: pins, for: key)
            }
        }
    }

    static func get(for key: SecureItem, storage: KeyValueStorage) -> [CredentialPin]? {
        queue.sync {
            storage.get(item: key, type: [CredentialPin].self)
        }
    }
}
