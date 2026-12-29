import BlackBox

struct MenuParser {
    func parse() {
        withSpan("Parse menu", userInfo: ["items": 42, "source": "cache"]) {
            BlackBox.debug("Cache miss")
            // Your code that parses the menu
        }
    }
}
