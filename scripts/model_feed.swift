#!/usr/bin/env swift
// The signed list of language models that installed copies of Skyfall update to.
//
//   scripts/model_feed.swift key                      print the public key for config/app.env,
//                                                     making the pair on the first run
//   scripts/model_feed.swift sign LIST.json OUT.json  sign the list
//   scripts/model_feed.swift check OUT.json           print a signed list, if the signature holds
//
// The private key stays in this Mac's login keychain. Whoever has it can give
// every user a model; if it is lost, a new key needs a new version of the app.
//
// LIST.json: [{"version": "1.1", "file": "gemma-4-E2B-skyfall_coreai_4k.litertlm",
//   "url": "https://…", "sha256": "…", "bytes": 3193123456,
//   "notes": {"en": "…", "pl": "…", "zh-Hans": "…"}, "secondOpinionThreshold": -9}]
import CryptoKit
import Foundation
import Security

let service = "io.github.pyckamil.skyfall.model-feed"

struct Release: Codable {
    var version: String, file: String, url: String, sha256: String, bytes: Int64
    var notes: [String: String]
    var secondOpinionThreshold: Double?
}
struct Envelope: Codable { var models: Data, signature: Data }

func fail(_ text: String) -> Never {
    FileHandle.standardError.write(Data((text + "\n").utf8))
    exit(1)
}

func privateKey(making: Bool) -> Curve25519.Signing.PrivateKey {
    let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
        kSecAttrAccount as String: "ed25519",
    ]
    var found: CFTypeRef?
    let status = SecItemCopyMatching(query.merging([kSecReturnData as String: true]) { $1 } as CFDictionary, &found)
    if status == errSecSuccess, let raw = found as? Data, let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw) {
        return key
    }
    // Only "not there" may lead to a new key: any other error could hide the old one.
    guard status == errSecItemNotFound else { fail("The keychain said \(status).") }
    guard making else { fail("No key on this Mac. Run: scripts/model_feed.swift key") }
    let key = Curve25519.Signing.PrivateKey()
    let added = SecItemAdd(query.merging([
        kSecValueData as String: key.rawRepresentation, kSecAttrLabel as String: "Skyfall model list signing key",
    ]) { $1 } as CFDictionary, nil)
    guard added == errSecSuccess else { fail("The keychain said \(added).") }
    return key
}

func checked(_ list: Data) -> [Release] {
    guard let models = try? JSONDecoder().decode([Release].self, from: list) else { fail("Not a list of models.") }
    for model in models {
        guard model.version.range(of: #"^\d+\.\d+(\.\d+)?$"#, options: .regularExpression) != nil, model.bytes > 0, model.url.hasPrefix("https://"), model.notes["en"] != nil,
              model.sha256.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil
        else { fail("Version \(model.version): needs a version such as 1.1, bytes, an https url, a sha256 and an English note.") }
    }
    guard Set(models.map { "\($0.file) \($0.version)" }).count == models.count else { fail("A version is there twice.") }
    return models
}

let arguments = Array(CommandLine.arguments.dropFirst())
func read(_ path: String) -> Data { (try? Data(contentsOf: URL(fileURLWithPath: path))) ?? { fail("Cannot read \(path)") }() }

switch (arguments.first, arguments.count) {
case ("key", 1):
    print(privateKey(making: true).publicKey.rawRepresentation.base64EncodedString())
case ("sign", 3):
    let list = read(arguments[1])
    let models = checked(list)
    let signature = try privateKey(making: false).signature(for: list)
    try JSONEncoder().encode(Envelope(models: list, signature: signature)).write(to: URL(fileURLWithPath: arguments[2]))
    print("signed \(models.count) model(s), newest version \(models.map(\.version).max { $0.compare($1, options: .numeric) == .orderedAscending } ?? "none")")
case ("check", 2):
    guard let envelope = try? JSONDecoder().decode(Envelope.self, from: read(arguments[1])) else { fail("Not a signed list.") }
    guard privateKey(making: false).publicKey.isValidSignature(envelope.signature, for: envelope.models) else { fail("Wrong signature.") }
    _ = checked(envelope.models)
    print(String(decoding: envelope.models, as: UTF8.self))
default:
    fail("usage: scripts/model_feed.swift key | sign LIST.json OUT.json | check OUT.json")
}
