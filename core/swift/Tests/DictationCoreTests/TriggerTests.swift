import Testing
@testable import DictationCore

/// "Mic drop" anywhere in what is said: `shared/examples/orders.json`, the same on every app.
@Suite struct TriggerTests {
    @Test func afterMicDropAloneTheNextWordsAreTheOrder() {
        #expect(Trigger.command(in: Trigger.Call(after: "make this formal").sentence) == "make this formal")
    }
}
