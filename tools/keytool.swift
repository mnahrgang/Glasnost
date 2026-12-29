// init | license "Name" "E-Mail" | sign <Datei>
import Foundation
import CryptoKit
let args = Array(CommandLine.arguments.dropFirst())
let keyURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".glasnost_private_key")
func privateKey() throws -> Curve25519.Signing.PrivateKey {
    try Curve25519.Signing.PrivateKey(rawRepresentation: Data(contentsOf: keyURL))
}
switch args.first {
case "init":
    if !FileManager.default.fileExists(atPath: keyURL.path) {
        FileManager.default.createFile(atPath: keyURL.path, contents: Curve25519.Signing.PrivateKey().rawRepresentation, attributes: [.posixPermissions: 0o600])
    }
    let pub = try privateKey().publicKey.rawRepresentation.base64EncodedString()
    let conf = try String(contentsOfFile: "glasnost.conf", encoding: .utf8).split(separator: "\n", omittingEmptySubsequences: false)
        .map { $0.hasPrefix("PUBLIC_KEY=") ? "PUBLIC_KEY=\"\(pub)\"" : String($0) }.joined(separator: "\n")
    try conf.write(toFile: "glasnost.conf", atomically: true, encoding: .utf8)
    print("Privater Schlüssel: \(keyURL.path) - sichern und niemals hochladen!")
case "license" where args.count == 3:
    let payload = Data("LIC:\(args[1])|\(args[2])".utf8)
    print(payload.base64EncodedString() + "." + (try privateKey().signature(for: payload)).base64EncodedString())
case "sign" where args.count == 2:
    let data = try Data(contentsOf: URL(fileURLWithPath: args[1]))
    try privateKey().signature(for: data).write(to: URL(fileURLWithPath: args[1] + ".sig"))
    print("Signiert: \(args[1]).sig")
default: print("init | license \"Name\" \"E-Mail\" | sign <Datei>")
}
