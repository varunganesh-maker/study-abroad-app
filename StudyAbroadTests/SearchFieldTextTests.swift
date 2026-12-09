import Testing
@testable import StudyAbroad

/// Seen in the simulator: the For you search box keeps "Sydney, Australia" in it, so tapping it and
/// typing "Melbourne" searched for "Sydney, AustraliaMelbourne" and stayed on Sydney.
struct SearchFieldTextTests {
    @Test func tappingTheBoxClearsTheCityItIsShowing() {
        #expect(SearchFieldText.focused(text: "Sydney, Australia", showing: "Sydney, Australia") == "")
    }

    @Test func tappingTheBoxKeepsSomethingYouTyped() {
        #expect(SearchFieldText.focused(text: "Melb", showing: "Sydney, Australia") == "Melb")
    }

    @Test func leavingTheBoxEmptyPutsTheCityBack() {
        #expect(SearchFieldText.unfocused(text: "  ", showing: "Sydney, Australia") == "Sydney, Australia")
        #expect(SearchFieldText.unfocused(text: "", showing: nil) == "")
    }

    @Test func leavingTheBoxKeepsWhatYouTyped() {
        #expect(SearchFieldText.unfocused(text: "Melbourne", showing: "Sydney, Australia") == "Melbourne")
    }
}
