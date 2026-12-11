import Foundation
import Security

extension KeychainKeyStore.Calls {
    /// Real Keychain. Excluded from unit coverage (system I/O); see coverage-exclusions.txt.
    static let system = Self(
        add: { SecItemAdd($0 as CFDictionary, nil) },
        copy: { query in
            var result: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &result)
            return (status, result as? Data)
        },
        delete: { SecItemDelete($0 as CFDictionary) }
    )
}
