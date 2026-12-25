#!/usr/bin/env swift
// Checks the list of language models that installed copies of Skyfall update to,
// before it is uploaded (docs/RELEASING.md): the app ignores a list it can't read.
//
//   scripts/model_feed.swift models.json
//
// models.json: [{"version": "1.1", "file": "gemma-4-E2B-skyfall_coreai_4k.litertlm",
//   "url": "https://huggingface.co/…/resolve/<commit>/…", "sha256": "…", "bytes": 3193123456,
//   "notes": {"en": "…", "pl": "…", "zh-Hans": "…"}, "secondOpinionThreshold": -9}]
import Foundation

struct Release: Codable {
    var version: String, file: String, url: String, sha256: String, bytes: Int64
    var notes: [String: String]
    var secondOpinionThreshold: Double?
}

func fail(_ text: String) -> Never {
    FileHandle.standardError.write(Data((text + "\n").utf8))
    exit(1)
}

func matches(_ text: String, _ pattern: String) -> Bool { text.range(of: pattern, options: .regularExpression) != nil }

guard CommandLine.arguments.count == 2 else { fail("usage: scripts/model_feed.swift models.json") }
guard let data = FileManager.default.contents(atPath: CommandLine.arguments[1]) else { fail("Cannot read the file.") }
let models: [Release]
do { models = try JSONDecoder().decode([Release].self, from: data) } catch { fail("Not a list of models: \(error)") }
for model in models {
    func need(_ holds: Bool, _ what: String) { if !holds { fail("Version \(model.version) needs \(what).") } }
    need(matches(model.version, #"^\d+\.\d+(\.\d+)?$"#), "a version such as 1.1")
    need(matches(model.url, "^https://.+/resolve/[0-9a-f]{40}/"), "an https URL with the commit hash")
    need(matches(model.sha256, "^[0-9a-f]{64}$"), "a sha256")
    need(model.bytes > 0, "its size in bytes")
    need(model.notes["en"] != nil, "an English note")
}
guard Set(models.map { "\($0.file) \($0.version)" }).count == models.count else { fail("A version is there twice.") }
let newest = models.map(\.version).max { $0.compare($1, options: .numeric) == .orderedAscending }
print("OK: \(models.count) model(s), newest version \(newest ?? "none")")
