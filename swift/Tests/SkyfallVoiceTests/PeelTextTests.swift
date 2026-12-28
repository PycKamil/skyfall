import XCTest
@testable import SkyfallVoice

/// The expected texts are what peel_listen.py writes.
final class PeelTextTests: XCTestCase {
    func testMarksBecomeCapitalsAndPunctuation() {
        XCTAssertEqual(PeelText.tidy("hey <cap> peel <cap> <,> open usb <upp> <.>"), "Hey Peel, open USB.")
        XCTAssertEqual(PeelText.tidy("stop<cap><.>"), "Stop.")
        XCTAssertEqual(PeelText.tidy("<cap> <unk> <.>"), "")
    }

    func testNumbers() {
        for (said, written) in [
            ("Set a timer for twenty five minutes.", "Set a timer for 25 minutes."),
            ("Remind me at seven thirty pm.", "Remind me at 7:30 pm."),
            ("Set the volume to forty percent.", "Set the volume to 40%."),
            ("Type four five nine two.", "Type 4592."),
            ("Open the third result.", "Open the third result."),
            ("Add two and two.", "Add two and two."),
            ("Five or fifteen minutes.", "5 or 15 minutes."),
            ("The twenty first of May.", "The 21st of May."),
            ("Three fifty.", "Three fifty."),
            ("One hundred and five, two.", "105, two."),
            ("Twelve thousand three hundred.", "12,300."),
            ("", ""),
        ] {
            XCTAssertEqual(PeelText.digits(said), written)
        }
    }
}
