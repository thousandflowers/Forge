// Asks what an installed Forge asks before it takes an update: is this file
// signed by the key whose public half the app carries?
//
//   swift Scripts/verify_update.swift <file> <signature> <public key>
//
// The signature and the key are in base64, as Sparkle writes them. Exits 0
// when the key vouches for the file and 1 when it does not.
// Scripts/make_appcast.sh runs this on the feed it is about to write.
import CryptoKit
import Foundation

let arguments = CommandLine.arguments
guard arguments.count == 4,
      let file = FileManager.default.contents(atPath: arguments[1]),
      let signature = Data(base64Encoded: arguments[2]),
      let key = Data(base64Encoded: arguments[3]).flatMap({ try? Curve25519.Signing.PublicKey(rawRepresentation: $0) })
else {
  FileHandle.standardError.write(Data("verify_update: a file that can be read, a signature and a public key in base64 are needed.\n".utf8))
  exit(2)
}
exit(key.isValidSignature(signature, for: file) ? 0 : 1)
