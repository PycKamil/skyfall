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

    /// Chunks of 0.1 s until there is a verdict, or `seconds` are over.
    private func feed(_ watch: inout EchoWatch, seconds: Double, rms: Double) -> EchoWatch.Verdict? {
        for _ in 0..<Int(seconds * 10) {
            if let verdict = watch.add(samples: 1600, rms: rms) { return verdict }
        }
        return nil
    }

    @Test("Echo cancellation comes back after the microphone was silent")
    func silentMicrophone() {
        // The lid is closed while Skyfall listens, for a short or a long time.
        for closed in [0.5, 60] {
            var watch = EchoWatch.cancelling()
            #expect(feed(&watch, seconds: 5, rms: 0.01) == nil)
            #expect(feed(&watch, seconds: 3, rms: 0) == .leaveOut)
            watch = watch.withoutCancellation()
            #expect(feed(&watch, seconds: closed, rms: 0) == nil)
            #expect(feed(&watch, seconds: 1, rms: 0.01) == .tryAgain)
        }
        // It was closed from the start; opening it restarts the engine.
        var watch = EchoWatch.cancelling()
        #expect(feed(&watch, seconds: 3, rms: 0) == .leaveOut)
        watch = watch.withoutCancellation()
        #expect(feed(&watch, seconds: 60, rms: 0) == nil)
        watch.restarted()
        #expect(feed(&watch, seconds: 1, rms: 0.01) == .tryAgain)
    }

    @Test("Echo cancellation that only delivers silence is given up")
    func silentEchoCancellation() {
        var watch = EchoWatch.cancelling()
        #expect(feed(&watch, seconds: 3, rms: 0) == .leaveOut)
        watch = watch.withoutCancellation()
        // A microphone may need a moment.
        #expect(feed(&watch, seconds: 0.5, rms: 0) == nil)
        #expect(feed(&watch, seconds: 1, rms: 0.01) == .notWorking)
        // For good: no restart each time the microphone is muted.
        #expect(feed(&watch, seconds: 10, rms: 0) == nil)
        #expect(feed(&watch, seconds: 1, rms: 0.01) == nil)
    }

    @Test("A short silence changes nothing")
    func shortSilence() {
        var watch = EchoWatch.cancelling()
        for _ in 0..<5 {
            #expect(feed(&watch, seconds: 1.5, rms: 0) == nil)
            #expect(feed(&watch, seconds: 0.1, rms: 0.01) == nil)
        }
    }
}
