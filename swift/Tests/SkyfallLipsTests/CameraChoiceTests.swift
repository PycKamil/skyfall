import Testing
@testable import SkyfallLips

@Suite struct CameraChoiceTests {
    private let virtual = LipRecorder.CameraFacts(name: "Insta360 Virtual Camera", builtIn: false, suspended: false)
    private let usb = LipRecorder.CameraFacts(name: "Insta360 Link 2", builtIn: false, suspended: false)

    @Test func theMacsOwnCameraIsUsedNotTheVirtualOne() {
        let own = LipRecorder.CameraFacts(name: "FaceTime HD Camera", builtIn: true, suspended: false)
        #expect(LipRecorder.preferred([virtual, own]) == 1)
    }

    @Test func withTheLidClosedThePluggedInOneIsUsed() {
        let own = LipRecorder.CameraFacts(name: "FaceTime HD Camera", builtIn: true, suspended: true)
        #expect(LipRecorder.preferred([virtual, usb, own]) == 1)
    }

    @Test func onlyAVirtualCameraIsNoChoice() {
        #expect(LipRecorder.preferred([virtual]) == nil)
    }
}
