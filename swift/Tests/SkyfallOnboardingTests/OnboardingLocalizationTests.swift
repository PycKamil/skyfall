import Foundation
import SkyfallL10n
@testable import SkyfallOnboarding
import XCTest

final class OnboardingLocalizationTests: XCTestCase {
    // Read the source too. A compiled .strings dictionary can hide duplicate keys.
    private func table(_ l10n: L10n) throws -> [String: String] {
        let language = l10n.language.rawValue
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/SkyfallL10n/Resources/\(language).lproj/Onboarding.strings")
        let source = try String(contentsOf: url, encoding: .utf8)
        let plist = try PropertyListSerialization.propertyList(from: Data(source.utf8), format: nil)
        let entries = try XCTUnwrap(plist as? [String: String])
        let assignments = source.matches(of: #/"(?:\\.|[^"\\])*"\s*=\s*"(?:\\.|[^"\\])*"\s*;/#)
        XCTAssertFalse(entries.isEmpty, language)
        XCTAssertEqual(assignments.count, entries.count, "Duplicate or malformed entry in \(language)")
        for (key, value) in entries {
            XCTAssertFalse(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(language) \(key)")
            XCTAssertEqual(l10n.string(key, table: .onboarding), value, "\(language) \(key)")
        }
        return entries
    }

    func testTablesHaveMatchingKeysAndFormatSpecifiers() throws {
        let english = try table(.english)
        let chinese = try table(.chinese)
        XCTAssertEqual(Set(english.keys), Set(chinese.keys))

        func specifiers(_ value: String) -> [String] {
            let pattern = #/%(?:%|(?:\d+\$)?[-+ #0]*\d*(?:\.\d+)?(?:hh|ll|[hljztLq])?[@diuoxXfFeEgGaAcCsSp])/#
            return value.matches(of: pattern).map { String($0.0) }
        }
        for (key, value) in english {
            let translated = try XCTUnwrap(chinese[key], key)
            XCTAssertEqual(specifiers(value), specifiers(translated), key)
        }
    }

    func testDownloadFooterUsesTheRequestedLanguage() {
        func footer(_ l10n: L10n, accepted: Bool = true, verified: Bool = false) -> DownloadFooter {
            .make(
                busy: false, checking: false, verified: verified, paused: false,
                termsAccepted: accepted, failure: nil, remainingBytes: 3_193_123_456, l10n: l10n
            )
        }
        XCTAssertEqual(footer(.english).hint, "3.2 GB to download")
        XCTAssertEqual(footer(.chinese).hint, "还需下载 3.2 GB")
        XCTAssertEqual(footer(.english, accepted: false).hint, "Accept the model license to download")
        XCTAssertEqual(footer(.chinese, accepted: false).hint, "接受模型许可协议后即可下载")
        XCTAssertEqual(footer(.english, verified: true).hint, "Downloaded and verified")
        XCTAssertEqual(footer(.chinese, verified: true).hint, "已下载并通过校验")

        let actions: [DownloadFooter.Action] = [.download, .pause, .resume, .retry, .next]
        XCTAssertEqual(actions.map { $0.title(l10n: .chinese) }, ["下载", "暂停", "继续下载", "重试", "继续"])
        XCTAssertEqual(actions.map(\.title), ["Download", "Pause", "Resume", "Try Again", "Continue"])
    }

    func testAccessibilityInstructionsMatchTheLanguageAndPane() {
        let split = Permissions.accessibilitySteps(isSplit: true, l10n: .english)
        let standard = Permissions.accessibilitySteps(isSplit: false, l10n: .english)
        XCTAssertTrue(split.contains("System & App Protection Override"))
        XCTAssertTrue(split.contains("choose Override System Protections"))
        XCTAssertTrue(standard.contains("Device Control and Data Access"))
        XCTAssertTrue(standard.contains("remove it with − and add it again"))

        let chineseSplit = Permissions.accessibilitySteps(isSplit: true, l10n: .chinese)
        let chineseStandard = Permissions.accessibilitySteps(isSplit: false, l10n: .chinese)
        XCTAssertTrue(chineseSplit.contains("“覆盖系统和 App 保护”中点按“+”并选择 Skyfall"))
        XCTAssertTrue(chineseSplit.contains("请选择“覆盖系统保护”"))
        XCTAssertTrue(chineseStandard.contains("“设备控制和数据访问”中打开 Skyfall 开关"))
        XCTAssertTrue(chineseStandard.contains("点按“−”移除 Skyfall，再重新添加"))
        XCTAssertEqual(Permissions.accessibilitySteps(isSplit: true), split)
        XCTAssertEqual(Permissions.accessibilitySteps(isSplit: false), standard)
    }

    func testStepAndDownloadErrorDefaultsStayEnglish() {
        let error = DownloadManager.ManagerError.unexpectedStatus(503)
        XCTAssertEqual(OnboardingController.describe(error, l10n: .chinese), "服务器返回了状态码 503。")
        XCTAssertEqual(OnboardingController.describe(error), "The server responded with status 503.")
        let offline = URLError(.notConnectedToInternet)
        XCTAssertEqual(OnboardingController.describe(offline, l10n: .chinese), "网络连接已断开。请检查网络连接，然后重试。")
        XCTAssertEqual(
            OnboardingController.describe(offline),
            "The connection was lost. Check your internet connection, then try again."
        )
        XCTAssertEqual(OnboardingStep.tryIt.title(l10n: .chinese), "试一试")
        XCTAssertEqual(OnboardingStep.tryIt.title, "Try it")
        XCTAssertEqual(OnboardingStep.tryIt.caption(l10n: .chinese), "看看效果")
        XCTAssertEqual(OnboardingStep.tryIt.caption, "See it work")
    }

    @MainActor
    func testChinesePracticePreviewStillSubmitsTheEnglishCommand() throws {
        let suite = NSTemporaryDirectory() + "skyfall.onboarding.language.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let state = OnboardingState(defaults: defaults)
        let controller = try OnboardingController(state: state, lock: ModelsLock(artifacts: []), l10n: .chinese)
        let view = OnboardingRootView(
            state: state, controller: controller, startingStep: .tryIt,
            initialPermissions: PermissionSnapshot(accessibility: true, screenRecording: true, microphone: false),
            l10n: controller.l10n
        )
        XCTAssertEqual(view.l10n, .chinese)
        let instructions = view.l10n.string("tryIt.detail", table: .onboarding)
        XCTAssertTrue(instructions.contains("苹果菜单"))
        XCTAssertTrue(instructions.contains("不会实际点按"))
        var submitted: String?
        controller.practiceSubmit = { submitted = $0 }
        controller.beginPractice()
        XCTAssertEqual(submitted, "show me the Apple menu")
    }
}
