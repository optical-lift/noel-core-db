import Foundation
import Security
import LocalAuthentication
import Darwin

// Minimal Keychain Services bridge. Secrets travel only on stdin/stdout and never
// appear in arguments, environment variables, plist values, or diagnostic logs.
func fail(_ status: OSStatus) -> Never {
    FileHandle.standardError.write(Data("keychain operation failed: \(status)\n".utf8))
    exit(2)
}

guard CommandLine.arguments.count == 3 else { exit(64) }
let operation = CommandLine.arguments[1]
let service = "com.titus-radio.moonwell"
let account = CommandLine.arguments[2]
let producerSession = account.range(
    of: "^producer-session:[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$",
    options: .regularExpression
) != nil
let runtimeCredential = account == "worker-runtime-credential" || account == "callback-runtime-credential"
guard producerSession || runtimeCredential else { exit(64) }
guard operation == "get" || (producerSession && (operation == "set" || operation == "delete")) else { exit(64) }

let authenticationContext = LAContext()
authenticationContext.interactionNotAllowed = true
let query: [String: Any] = [
    kSecClass as String: kSecClassGenericPassword,
    kSecAttrService as String: service,
    kSecAttrAccount as String: account,
    kSecUseAuthenticationContext as String: authenticationContext
]

switch operation {
case "get":
    var item: CFTypeRef?
    var lookup = query
    lookup[kSecReturnData as String] = true
    lookup[kSecMatchLimit as String] = kSecMatchLimitOne
    let status = SecItemCopyMatching(lookup as CFDictionary, &item)
    guard status == errSecSuccess, let data = item as? Data else { fail(status) }
    FileHandle.standardOutput.write(data)
case "set":
    let data = FileHandle.standardInput.readDataToEndOfFile()
    guard !data.isEmpty else { exit(64) }
    let attributes: [String: Any] = [
        kSecValueData as String: data,
        kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        kSecAttrSynchronizable as String: false
    ]
    let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
    if status == errSecItemNotFound {
        var item = query
        attributes.forEach { item[$0.key] = $0.value }
        let added = SecItemAdd(item as CFDictionary, nil)
        guard added == errSecSuccess else { fail(added) }
    } else if status != errSecSuccess {
        fail(status)
    }
case "delete":
    let status = SecItemDelete(query as CFDictionary)
    guard status == errSecSuccess || status == errSecItemNotFound else { fail(status) }
default:
    exit(64)
}
