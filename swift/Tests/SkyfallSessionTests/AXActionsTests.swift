import Testing
@testable import SkyfallSession

@Suite struct AXActionsInsertTests {
    @Test("No-op insert of an already-present substring does not count as landed")
    func silentDropWhenSubstringAlreadyPresent() {
        #expect(!AXActions.insertionLanded(
            text: "Runner",
            secure: false,
            before: "Batch-Runner",
            beforeSelected: "",
            after: "Batch-Runner",
            afterSelected: ""
        ))
    }

    @Test("Real insert that changes the field counts as landed")
    func genuineInsertIntoFilledAndEmptyFields() {
        #expect(AXActions.insertionLanded(
            text: " world",
            secure: false,
            before: "hello world",
            beforeSelected: "",
            after: "hello world world",
            afterSelected: ""
        ))
        #expect(AXActions.insertionLanded(
            text: "abc",
            secure: false,
            before: "",
            beforeSelected: "",
            after: "abc",
            afterSelected: ""
        ))
    }

    @Test("Replacing a selection with the same text counts as landed only when selection collapses")
    func sameTextSelectionReplacement() {
        #expect(AXActions.insertionLanded(
            text: "hello",
            secure: false,
            before: "hello",
            beforeSelected: "hello",
            after: "hello",
            afterSelected: ""
        ))
        // If AXSelectedText was a no-op, the selection stays intact.
        #expect(!AXActions.insertionLanded(
            text: "hello",
            secure: false,
            before: "hello",
            beforeSelected: "hello",
            after: "hello",
            afterSelected: "hello"
        ))
    }

    @Test("Secure field no-op fails when masked value stays unchanged, passes when changed or unreadable")
    func secureFieldReadback() {
        #expect(!AXActions.insertionLanded(text: "pw123", secure: true, before: "", after: ""))
        #expect(!AXActions.insertionLanded(text: "xyz", secure: true, before: "•••", after: "•••"))
        #expect(AXActions.insertionLanded(text: "pw123", secure: true, before: "", after: "•••••"))
        #expect(AXActions.insertionLanded(text: "pw123", secure: true, before: nil, after: nil))
    }

    @Test("AXValue fallback only runs on empty or fully selected non-secure fields")
    func axValueFallbackGuard() {
        #expect(AXActions.canOverwriteWithAXValue(secure: false, before: "", beforeSelected: nil))
        #expect(AXActions.canOverwriteWithAXValue(secure: false, before: "", beforeSelected: ""))
        #expect(AXActions.canOverwriteWithAXValue(
            secure: false, before: "Batch-Runner", beforeSelected: "Batch-Runner"
        ))
        #expect(!AXActions.canOverwriteWithAXValue(secure: false, before: "Batch-Runner", beforeSelected: "Runner"))
        #expect(!AXActions.canOverwriteWithAXValue(secure: false, before: "Batch-Runner", beforeSelected: ""))
        #expect(!AXActions.canOverwriteWithAXValue(secure: false, before: "Batch-Runner", beforeSelected: nil))
        #expect(!AXActions.canOverwriteWithAXValue(secure: false, before: nil, beforeSelected: nil))
        #expect(!AXActions.canOverwriteWithAXValue(secure: true, before: "", beforeSelected: ""))
        #expect(!AXActions.canOverwriteWithAXValue(secure: true, before: "•••", beforeSelected: "•••"))
    }
}
