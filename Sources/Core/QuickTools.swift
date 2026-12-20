import Foundation

/// Bounded local tools. No interpreter, dynamic command evaluation, network or model.
enum QuickTools {
    static func answer(_ input: String, now: Date = Date()) -> Answer? {
        guard input.utf8.count <= Command.maximumBytes else { return nil }
        var text = input.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if text.last == "?" || text.last == "." { text.removeLast() }
        text = text.replacingOccurrences(of: "’", with: "'")
        for prefix in ["please ", "can you ", "what is ", "what's ", "calculate ", "convert ", "how much is ", "="]
        where text.hasPrefix(prefix) {
            text = String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
        }
        if ["time", "what time is it", "the time", "current time", "time is it"].contains(text) {
            return Answer(title: "Local time", body: now.formatted(date: .omitted, time: .shortened))
        }
        if ["date", "the date", "today's date", "what day is it", "what day is it today"].contains(text) {
            return Answer(title: "Today", body: now.formatted(date: .complete, time: .omitted))
        }
        if let result = cityClock(text, now: now) { return result }
        text = SpokenText.digits(text)
        if let result = conversion(text) { return result }
        if let result = shortcut(text) { return result }
        if text.hasPrefix("tip "), let parts = pair(String(text.dropFirst(4)), on: "% on "),
           let percent = Double(parts.0), let bill = Double(parts.1.replacingOccurrences(of: "$", with: "")),
           (0...1000).contains(percent), (0...1e12).contains(bill) {
            let tip = bill * percent / 100
            return Answer(title: "Tip calculator",
                          body: "Tip  \(money(tip))\nTotal  \(money(bill + tip))",
                          note: "Rounded to two decimal places.")
        }
        let replacements = [(" divided by ", "/"), (" multiplied by ", "*"), (" times ", "*"),
                            (" plus ", "+"), (" minus ", "-"), (" x ", "*"), ("×", "*"), ("÷", "/"),
                            (" percent of ", "% of "), ("% of ", "%*"), ("−", "-")]
        for (source, target) in replacements { text = text.replacingOccurrences(of: source, with: target) }
        guard text.utf8.count <= 220, text.utf8.allSatisfy({ "0123456789+-*/().% ".utf8.contains($0) }),
              text.contains(where: \.isNumber), text.contains(where: { "+-*/%".contains($0) }) else { return nil }
        var math = Arithmetic(text)
        do {
            let number = try math.result()
            return Answer(title: "Calculation", body: pretty(number),
                          note: text.replacingOccurrences(of: "%*", with: "% of "))
        } catch {
            return Answer(title: "Check the expression",
                          body: "Use numbers, +, −, ×, ÷, parentheses, or a percentage such as 15% of 240.",
                          note: "Zero divisors and numbers outside the supported range are rejected.")
        }
    }

    static func pretty(_ value: Double) -> String {
        let locale = Locale(identifier: "en_US_POSIX")
        guard value != 0 else { return "0" }
        if abs(value) < 0.0000001 || abs(value) >= 1e13 {
            return String(format: "%.9g", locale: locale, value)
        }
        var number = String(format: "%.8f", locale: locale, value)
        if number.contains(".") {
            while number.last == "0" { number.removeLast() }
            if number.last == "." { number.removeLast() }
        }
        return number
    }

    private static func money(_ value: Double) -> String {
        String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), value)
    }

    private static func pair(_ text: String, on delimiter: String) -> (String, String)? {
        let parts = text.components(separatedBy: delimiter)
        guard parts.count == 2 else { return nil }
        return (parts[0], parts[1])
    }

    private struct Measure: Sendable {
        let category: String
        let symbol: String
        let factor: Double
        let offset: Double
    }

    private static let units: [String: Measure] = {
        var table: [String: Measure] = [:]
        func add(_ category: String, _ names: String, _ factor: Double, _ offset: Double = 0) {
            let keys = names.components(separatedBy: "|")
            let unit = Measure(category: category, symbol: keys[0], factor: factor, offset: offset)
            for key in keys { table[key.lowercased()] = unit }
        }
        add("distance", "mm|millimeters|millimeter", 0.001)
        add("distance", "cm|centimeters|centimeter", 0.01)
        add("distance", "m|meters|meter|metres|metre", 1)
        add("distance", "km|kilometer|kilometers|kilometres", 1000)
        add("distance", "mi|mile|miles", 1609.344)
        add("distance", "ft|foot|feet", 0.3048)
        add("distance", "in|inch|inches", 0.0254)
        add("distance", "yd|yards|yard", 0.9144)
        add("mass", "g|gram|grams", 1)
        add("mass", "kg|kilo|kilos|kilograms|kilogram", 1000)
        add("mass", "lb|lbs|pounds|pound", 453.59237)
        add("mass", "oz|ounces|ounce", 28.349523125)
        add("volume", "mL|milliliter|milliliters", 0.001)
        add("volume", "L|liter|liters|litres", 1)
        add("volume", "US gal|gallons|gallon|gal", 3.785411784)
        add("volume", "US cups|cups|cup", 0.2365882365)
        add("time", "ms|milliseconds|millisecond", 0.001)
        add("time", "s|sec|seconds|second", 1)
        add("time", "min|minutes|minute|mins", 60)
        add("time", "h|hr|hours|hour|hrs", 3600)
        add("time", "days|day", 86400)
        add("speed", "mph", 0.44704)
        add("speed", "km/h|kph|kmh", 1 / 3.6)
        add("speed", "m/s", 1)
        add("data", "KB", 1e3)
        add("data", "MB", 1e6)
        add("data", "GB", 1e9)
        add("data", "TB", 1e12)
        add("data", "KiB", 1024)
        add("data", "MiB", 1048576)
        add("data", "GiB", 1073741824)
        add("temperature", "°C|c|celsius", 1)
        add("temperature", "°F|f|fahrenheit", 5.0/9, -160.0/9)
        add("temperature", "K|kelvin", 1, -273.15)
        return table
    }()

    private static func conversion(_ text: String) -> Answer? {
        guard let (left, right) = pair(text, on: " to ") ?? pair(text, on: " in ") else { return nil }
        let number = left.prefix { $0.isNumber || ".+-".contains($0) }
        let name = left.dropFirst(number.count).trimmingCharacters(in: .whitespaces)
        guard let value = Double(number), value.isFinite,
              let a = units[name], let b = units[right] else { return nil }
        guard a.category == b.category else {
            return Answer(title: "Different kinds of units", body: "Choose two units of \(a.category).")
        }
        let base = value * a.factor + a.offset
        let result = (base - b.offset) / b.factor
        guard result.isFinite, a.category != "temperature" || base >= -273.1500001 else {
            return Answer(title: "Out of range", body: "Check the number and try again.")
        }
        return Answer(title: "Unit conversion", body: "\(pretty(value)) \(a.symbol) = \(pretty(result)) \(b.symbol)",
                      note: a.category == "data" ? "Decimal and binary byte units are calculated separately." : "")
    }

    private static let cities = [
        "san francisco": "America/Los_Angeles", "seattle": "America/Los_Angeles", "los angeles": "America/Los_Angeles",
        "la": "America/Los_Angeles", "new york": "America/New_York", "new york city": "America/New_York",
        "nyc": "America/New_York", "boston": "America/New_York", "chicago": "America/Chicago",
        "dallas": "America/Chicago", "denver": "America/Denver", "phoenix": "America/Phoenix",
        "toronto": "America/Toronto", "vancouver": "America/Vancouver", "london": "Europe/London",
        "berlin": "Europe/Berlin", "paris": "Europe/Paris", "amsterdam": "Europe/Amsterdam", "rome": "Europe/Rome",
        "india": "Asia/Kolkata", "mumbai": "Asia/Kolkata", "delhi": "Asia/Kolkata", "new delhi": "Asia/Kolkata",
        "hyderabad": "Asia/Kolkata", "bangalore": "Asia/Kolkata", "bengaluru": "Asia/Kolkata", "chennai": "Asia/Kolkata",
        "dubai": "Asia/Dubai", "singapore": "Asia/Singapore", "tokyo": "Asia/Tokyo", "shanghai": "Asia/Shanghai",
        "hong kong": "Asia/Hong_Kong", "seoul": "Asia/Seoul", "sydney": "Australia/Sydney", "utc": "UTC"
    ]

    private static func cityClock(_ text: String, now: Date) -> Answer? {
        for start in ["time in ", "what time is it in ", "current time in ", "the time in "] where text.hasPrefix(start) {
            let city = String(text.dropFirst(start.count))
            guard let identifier = cities[city], let zone = TimeZone(identifier: identifier) else {
                return Answer(title: "City unavailable", body: "Try New York, London, Hyderabad, Tokyo or UTC.")
            }
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = zone
            formatter.dateFormat = "h:mm a  ·  EEE, MMM d"
            return Answer(title: city.count <= 3 ? city.uppercased() : city.capitalized,
                          body: formatter.string(from: now), note: identifier)
        }
        return nil
    }

    private static func shortcut(_ text: String) -> Answer? {
        let shortcuts: [(String, String, String)] = [
            ("screenshot", "⇧⌘4", "Drag to capture a region. Press Space to select a window."),
            ("screen recording", "⇧⌘5", "Open the macOS screenshot and recording toolbar."),
            ("spotlight", "⌘Space", "Search your Mac."),
            ("new tab", "⌘T", "Open a tab in the current app if it supports tabs."),
            ("reopen tab", "⇧⌘T", "Reopen the previous tab in supported browsers."),
            ("find", "⌘F", "Search within the current document or web page."),
            ("switch apps", "⌘Tab", "Hold Command and press Tab to choose an app."),
            ("emoji", "⌃⌘Space", "Show the character viewer."),
            ("paste plain text", "⌥⇧⌘V", "Paste and match style in supported Mac apps."),
            ("lock screen", "⌃⌘Q", "Lock this Mac.")
        ]
        for entry in shortcuts {
            if ["shortcut for ", "shortcut ", "keyboard shortcut for ", "how do i take a "].contains(where: { text == $0 + entry.0 }) {
                return Answer(title: entry.0.capitalized, body: entry.1, note: entry.2)
            }
        }
        return nil
    }
}

/// Small recursive-descent parser with explicit limits and no identifiers.
private struct Arithmetic {
    enum Failure: Error { case invalid }
    let chars: [Character]
    var i = 0
    init(_ text: String) { chars = Array(text) }

    mutating func result() throws -> Double {
        let answer = try expression(depth: 0)
        spaces()
        guard i == chars.count, answer.isFinite else { throw Failure.invalid }
        return answer
    }
    mutating func spaces() { while i < chars.count && chars[i] == " " { i += 1 } }
    mutating func consume(_ token: Character) -> Bool {
        spaces()
        guard i < chars.count, chars[i] == token else { return false }
        i += 1
        return true
    }
    mutating func expression(depth: Int) throws -> Double {
        var value = try term(depth: depth)
        while true {
            if consume("+") { value += try term(depth: depth) }
            else if consume("-") { value -= try term(depth: depth) }
            else { return value }
        }
    }
    mutating func term(depth: Int) throws -> Double {
        var value = try factor(depth: depth)
        while true {
            if consume("*") { value *= try factor(depth: depth) }
            else if consume("/") {
                let divisor = try factor(depth: depth)
                guard divisor != 0 else { throw Failure.invalid }
                value /= divisor
            } else { return value }
        }
    }
    mutating func factor(depth: Int) throws -> Double {
        guard depth < 14 else { throw Failure.invalid }
        let sign = consume("-") ? -1.0 : 1.0
        var value: Double
        if consume("(") {
            value = try expression(depth: depth + 1)
            guard consume(")") else { throw Failure.invalid }
        } else {
            spaces()
            let start = i
            while i < chars.count && (chars[i].isNumber || chars[i] == ".") { i += 1 }
            guard i - start <= 15, let number = Double(String(chars[start..<i])) else { throw Failure.invalid }
            value = number
        }
        return sign * value / (consume("%") ? 100 : 1)
    }
}
