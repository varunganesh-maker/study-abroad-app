/// What the For you search box shows when you tap into it or leave it. It normally shows the city
/// the picks are for; tapping it clears that so you can type a new city straight away.
enum SearchFieldText {
    static func focused(text: String, showing title: String?) -> String {
        text == title ? "" : text
    }

    static func unfocused(text: String, showing title: String?) -> String {
        text.trimmingCharacters(in: .whitespaces).isEmpty ? (title ?? "") : text
    }
}
