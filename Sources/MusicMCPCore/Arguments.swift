import Foundation

public final class Arguments {
    private let values: [String: Value]
    private let calendar: Calendar

    public private(set) var notices: [String] = []

    public init(_ values: [String: Value]?, calendar: Calendar) {
        self.values = values ?? [:]
        self.calendar = calendar
    }

    private func given(_ name: String) -> Value? {
        guard let raw = values[name], !raw.isNull else { return nil }
        return raw
    }

    public func has(_ name: String) -> Bool {
        given(name) != nil
    }

    public func check(against allowed: [String], tool: String) throws {
        for name in values.keys.sorted() where !allowed.contains(name) {
            throw ToolError.unknownArgument(name: name, tool: tool, allowed: allowed.sorted())
        }
    }

    private func wholeNumber(_ name: String) throws -> Int? {
        guard let raw = given(name) else { return nil }
        guard let number = raw.intValue else {
            throw ToolError.badArgument(name: name, reason: "a whole number was expected")
        }
        return number
    }

    public func optionalString(_ name: String) throws -> String? {
        guard let raw = given(name) else { return nil }
        guard let text = raw.stringValue else {
            throw ToolError.badArgument(name: name, reason: "text was expected")
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ToolError.badArgument(name: name, reason: "it is empty") }
        return trimmed
    }

    public func optionalText(_ name: String) throws -> String? {
        guard let raw = given(name) else { return nil }
        guard let text = raw.stringValue else {
            throw ToolError.badArgument(name: name, reason: "text was expected")
        }
        guard text.count <= ToolCatalog.longestText else {
            throw ToolError.badArgument(
                name: name,
                reason: "at most \(ToolCatalog.longestText) characters were expected, and it has \(text.count)")
        }
        return text
    }

    public func requiredString(_ name: String) throws -> String {
        guard given(name) != nil else { throw ToolError.missingArgument(name) }
        guard let text = try optionalString(name) else {
            throw ToolError.badArgument(name: name, reason: "it is empty")
        }
        return text
    }

    public func stringArray(_ name: String) throws -> [String] {
        guard let raw = given(name) else { return [] }
        let expected = "a list of ids, each one text, was expected"
        guard let entries = raw.arrayValue else {
            throw ToolError.badArgument(name: name, reason: expected)
        }
        return try entries.map { entry -> String in
            guard let text = entry.stringValue else {
                throw ToolError.badArgument(name: name, reason: expected)
            }
            let id = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty else {
                throw ToolError.badArgument(name: name, reason: "an id in the list is empty")
            }
            return id
        }
    }

    public func int(_ name: String, default fallback: Int, in range: ClosedRange<Int>) throws
        -> Int
    {
        try optionalInt(name, in: range) ?? fallback
    }

    public func optionalInt(_ name: String, in range: ClosedRange<Int>) throws -> Int? {
        guard let number = try wholeNumber(name) else { return nil }
        return ToolStandard.clamp(number, to: range, argument: name, notices: &notices)
    }

    public func page(defaultLimit: Int, limits: ClosedRange<Int>) throws -> (limit: Int, offset: Int) {
        (
            try int("limit", default: defaultLimit, in: limits),
            try int("offset", default: 0, in: ToolCatalog.offsetRange)
        )
    }

    public func window() throws -> (characterOffset: Int, maxCharacters: Int) {
        (
            try int("character_offset", default: 0, in: ToolCatalog.offsetRange),
            try int(
                "max_characters", default: ToolCatalog.defaultMaxCharacters,
                in: ToolCatalog.maxCharactersRange)
        )
    }

    public func identifier(_ name: String, default fallback: Int? = nil, in range: ClosedRange<Int>)
        throws -> Int?
    {
        guard let number = try wholeNumber(name) else { return fallback }
        guard range.contains(number) else {
            throw ToolError.badArgument(
                name: name,
                reason: "\(number) is outside \(range.lowerBound)–\(range.upperBound); an index is not moved to another one")
        }
        return number
    }

    public func optionalDouble(_ name: String, in range: ClosedRange<Double>) throws -> Double? {
        guard let raw = given(name) else { return nil }
        guard let number = raw.doubleValue, number.isFinite else {
            throw ToolError.badArgument(name: name, reason: "a number was expected")
        }
        let used = Swift.min(Swift.max(number, range.lowerBound), range.upperBound)
        if used != number {
            notices.append(
                Notice.adjusted(argument: name, asked: number, range: range, used: used))
        }
        return used
    }

    public func choice(_ name: String, from names: [String]) throws -> String? {
        guard let raw = try optionalString(name) else { return nil }
        guard let found = names.first(where: { $0.lowercased() == raw.lowercased() }) else {
            throw ToolError.badArgument(
                name: name, reason: "expected one of: " + names.joined(separator: ", "))
        }
        return found
    }

    public func requireConfirmation(tool: String, what: String) throws {
        guard try optionalBool("confirm") == true else {
            throw ToolError.confirmationRequired(tool: tool, what: what)
        }
    }

    public func bool(_ name: String, default fallback: Bool) throws -> Bool {
        try optionalBool(name) ?? fallback
    }

    public func optionalBool(_ name: String) throws -> Bool? {
        guard let raw = given(name) else { return nil }
        guard let flag = raw.boolValue else {
            throw ToolError.badArgument(name: name, reason: "true or false was expected")
        }
        return flag
    }

    public func optionalDate(_ name: String) throws -> (date: Date, isDateOnly: Bool, unit: Calendar.Component)? {
        guard let raw = try optionalString(name) else { return nil }
        guard let parsed = Self.date(raw, calendar: calendar) else {
            throw ToolError.badDate(argument: name, value: raw)
        }
        return parsed
    }

    static func date(_ raw: String, calendar: Calendar) -> (date: Date, isDateOnly: Bool, unit: Calendar.Component)? {
        let parts = raw.split(separator: "T", omittingEmptySubsequences: false)
        guard parts.count == 1 || parts.count == 2 else { return nil }

        let day = parts[0].split(separator: "-", omittingEmptySubsequences: false)
        guard day.count == 3, let year = number(day[0], digits: 4...4), let month = number(day[1], digits: 1...2),
            let dayOfMonth = number(day[2], digits: 1...2)
        else { return nil }
        var components = DateComponents(year: year, month: month, day: dayOfMonth, hour: 0, minute: 0, second: 0)

        var offsetSeconds: Int?
        var unit: Calendar.Component = .day
        if parts.count == 2 {
            var time = parts[1]
            if let zoneStart = time.lastIndex(where: { "Zz+-".contains($0) }) {
                guard let offset = offset(time[zoneStart...]) else { return nil }
                offsetSeconds = offset
                time = time[..<zoneStart]
            }
            let clock = time.split(separator: ":", omittingEmptySubsequences: false)
            guard clock.count == 2 || clock.count == 3, let hour = number(clock[0], digits: 1...2),
                let minute = number(clock[1], digits: 2...2)
            else { return nil }
            components.hour = hour
            components.minute = minute
            unit = .minute
            if clock.count == 3 {
                guard let second = number(clock[2], digits: 2...2) else { return nil }
                components.second = second
                unit = .second
            }
        }

        var resolving = calendar
        if offsetSeconds != nil {
            resolving = Calendar(identifier: .gregorian)
            resolving.timeZone = .gmt
        }
        guard let date = resolving.date(from: components),
            resolving.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date) == components
        else { return nil }
        return (date.addingTimeInterval(-Double(offsetSeconds ?? 0)), parts.count == 1, unit)
    }

    private static func number(_ text: Substring, digits: ClosedRange<Int>) -> Int? {
        guard digits.contains(text.count), text.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return Int(text)
    }

    private static func offset(_ zone: Substring) -> Int? {
        if zone == "Z" || zone == "z" { return 0 }
        let fields = zone.dropFirst().split(separator: ":", omittingEmptySubsequences: false)
        guard fields.count == 2, let hours = number(fields[0], digits: 2...2),
            let minutes = number(fields[1], digits: 2...2),
            hours <= 23, minutes <= 59
        else { return nil }
        return (zone.first == "-" ? -1 : 1) * (hours * 3600 + minutes * 60)
    }

    public func command() throws -> PlaybackCommand {
        let raw = try requiredString("command").lowercased()
        guard let command = PlaybackCommand(rawValue: raw) else {
            throw ToolError.unknownCommand(raw)
        }
        return command
    }
}
