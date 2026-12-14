// Checks a Sparkle EdDSA signature against a public key, independently of Sparkle's own tools.
//
// Usage: swift verify-ed-signature.swift <base64-public-key> <base64-signature> <file>
//
// sign_update signs with whatever private key it is handed and cannot tell whether that key belongs
// to the public key baked into the app. If the two ever drift apart, every installed copy rejects
// every update, silently, forever. This catches that before the release is published.
import CryptoKit
import Foundation

let arguments = CommandLine.arguments
guard arguments.count == 4,
      let publicKeyData = Data(base64Encoded: arguments[1]),
      let signature = Data(base64Encoded: arguments[2]) else {
    FileHandle.standardError.write(Data("usage: verify-ed-signature.swift <public-key> <signature> <file>\n".utf8))
    exit(2)
}
do {
    let key = try Curve25519.Signing.PublicKey(rawRepresentation: publicKeyData)
    let file = try Data(contentsOf: URL(fileURLWithPath: arguments[3]))
    if key.isValidSignature(signature, for: file) {
        print("EdDSA signature matches the public key.")
    } else {
        FileHandle.standardError.write(Data("EdDSA signature does NOT match the public key.\n".utf8))
        exit(1)
    }
} catch {
    FileHandle.standardError.write(Data("\(error)\n".utf8))
    exit(1)
}
