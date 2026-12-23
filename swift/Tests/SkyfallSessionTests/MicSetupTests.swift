import Testing
@testable import SkyfallSession

@Suite struct MicSetupTests {
    @Test("Echo cancellation never listens to another microphone than the chosen one")
    func echoAndDevice() {
        func setup(_ wanted: UInt32?, echo: Bool) -> MicSource.Setup {
            MicSource.Setup(wanted: wanted, systemDefault: 1, cancelsEcho: echo)
        }
        // Following the system.
        #expect(setup(nil, echo: true).cancelsEcho)
        #expect(setup(nil, echo: true).device == nil)
        // The chosen one is the system's.
        #expect(setup(1, echo: true).cancelsEcho)
        #expect(setup(1, echo: true).device == nil)
        #expect(setup(1, echo: false).device == 1)
        // Another one.
        #expect(!setup(2, echo: true).cancelsEcho)
        #expect(setup(2, echo: true).device == 2)
    }

    @Test("Echo cancellation that failed is tried again with another system input")
    func echoFailed() {
        func setup(_ wanted: UInt32?, systemDefault: UInt32?, failedOn: UInt32) -> MicSource.Setup {
            MicSource.Setup(
                wanted: wanted, systemDefault: systemDefault, cancelsEcho: true, echoFailedOn: failedOn
            )
        }
        #expect(!setup(nil, systemDefault: 1, failedOn: 1).cancelsEcho)
        #expect(setup(1, systemDefault: 1, failedOn: 1).device == 1)
        #expect(setup(nil, systemDefault: 2, failedOn: 1).cancelsEcho)
        // It failed while the system had no input.
        #expect(!setup(nil, systemDefault: nil, failedOn: 0).cancelsEcho)
        #expect(setup(nil, systemDefault: 1, failedOn: 0).cancelsEcho)
    }

    @Test("A change made while the microphone starts is not lost")
    func changedWhileStarting() {
        let opened = MicChoice(deviceUID: nil, cancelsEcho: true)
        #expect(opened.outcome(enabled: true, wanted: opened) == .listen)
        #expect(opened.outcome(enabled: true, wanted: MicChoice(deviceUID: nil, cancelsEcho: false)) == .reopen)
        #expect(opened.outcome(enabled: true, wanted: MicChoice(deviceUID: "usb", cancelsEcho: true)) == .reopen)
        // Off wins, whatever else changed.
        #expect(opened.outcome(enabled: false, wanted: opened) == .discard)
        #expect(opened.outcome(enabled: false, wanted: MicChoice(deviceUID: nil, cancelsEcho: false)) == .discard)
    }
}
