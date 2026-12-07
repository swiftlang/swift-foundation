//===----------------------------------------------------------------------===//
//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2026 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for the list of Swift project authors
//
//===----------------------------------------------------------------------===//

#if ICU

#if canImport(FoundationEssentials)
import FoundationEssentials
#endif

#if canImport(_FoundationInternationalizationData)
internal import _FoundationInternationalizationData
#endif

internal import Synchronization

/// Formats dates with a pattern such as `"MMM d, y"`, in place of `ICUDateFormatter`.
final class DatePatternFormatter : Sendable {
    let pattern: String
    let calendar: Calendar
    let locale: DateFormatLocale
    let digits: LocaleNumbers.Digits
    let minusSign: DataString<_LocaleNumberData>
    /// Whether the digits are ASCII 0-9.
    let asciiDigits: Bool
    /// Whether the day field uses Chinese day numerals, for `numbers=hanidays`.
    let usesHanidays: Bool
    let capitalizationContext: FormatStyleCapitalizationContext
    let caseLanguage: CaseLanguage
    /// The calendar components the pattern's fields read.
    let componentSet: Calendar.ComponentSet
    /// The locale's localized GMT format, for patterns with `O` or `Z` fields.
    let localizedGMT: LocalizedGMTFormat?
    /// The whole output for a calendar the data has no names for, such as `japanese_CALENDAR_IS_UNSUPPORTED`.
    let unsupportedCalendar: String?

    init(_ info: ICUDateFormatter.DateFormatInfo) {
        // FIXME: Support the other calendars before the Swift path becomes the default.
        // ISO 8601 uses the Gregorian names.
        let isSupported = info.calendarIdentifier == .gregorian || info.calendarIdentifier == .iso8601
        unsupportedCalendar = isSupported ? nil : "\(info.calendarIdentifier.cldrIdentifier)_CALENDAR_IS_UNSUPPORTED"
        pattern = info.pattern
        let identifier = DataLocaleIdentifier(info.localeIdentifier)
        let localeIndex = _LocaleIDData.localeIndex(forBaseName: identifier.baseName)
        locale = DateFormatLocale(localeIndex: localeIndex)
        let localeNumbers = LocaleNumbers(identifier, localeIndex: localeIndex)
        digits = localeNumbers.digits
        minusSign = localeNumbers.minusSign
        asciiDigits = digits.hasASCIIDigits
        usesHanidays = identifier.numbers == "hanidays"
        capitalizationContext = info.capitalizationContext
        caseLanguage = CaseLanguage(identifier)
        var calendar = Calendar(identifier: info.calendarIdentifier)
        calendar.firstWeekday = info.firstWeekday
        calendar.minimumDaysInFirstWeek = info.minimumDaysInFirstWeek
        calendar.timeZone = TimeZone(identifier: info.timeZoneIdentifier) ?? .gmt
        self.calendar = calendar
        componentSet = Self.components(for: info.pattern)
        localizedGMT = info.pattern.utf8.contains { $0 == UInt8(ascii: "O") || $0 == UInt8(ascii: "Z") } ? LocalizedGMTFormat(locale) : nil
    }

    /// The calendar components the fields in `pattern` read.
    private static func components(for pattern: String) -> Calendar.ComponentSet {
        var components: Calendar.ComponentSet = []
        var inQuote = false
        for byte in pattern.utf8 {
            if byte == UInt8(ascii: "'") {
                inQuote.toggle()
                continue
            }
            guard !inQuote else { continue }
            switch byte {
            case UInt8(ascii: "y"), UInt8(ascii: "U"): components.insert(.year)
            case UInt8(ascii: "u"), UInt8(ascii: "r"): components.formUnion([.era, .year])
            case UInt8(ascii: "Y"): components.insert(.yearForWeekOfYear)
            case UInt8(ascii: "G"): components.insert(.era)
            case UInt8(ascii: "M"), UInt8(ascii: "L"), UInt8(ascii: "Q"), UInt8(ascii: "q"): components.insert(.month)
            case UInt8(ascii: "d"): components.insert(.day)
            case UInt8(ascii: "D"): components.insert(.dayOfYear)
            case UInt8(ascii: "F"): components.insert(.weekdayOrdinal)
            case UInt8(ascii: "w"): components.insert(.weekOfYear)
            case UInt8(ascii: "W"): components.insert(.weekOfMonth)
            case UInt8(ascii: "E"), UInt8(ascii: "e"), UInt8(ascii: "c"): components.insert(.weekday)
            case UInt8(ascii: "a"), UInt8(ascii: "b"), UInt8(ascii: "H"), UInt8(ascii: "k"), UInt8(ascii: "K"), UInt8(ascii: "h"): components.insert(.hour)
            case UInt8(ascii: "m"): components.insert(.minute)
            case UInt8(ascii: "s"): components.insert(.second)
            default: break
            }
        }
        return components
    }

    /// Returns false for fields that the formatter writes as their letters followed by `_IS_UNSUPPORTED`, such as `zzzz`.
    private static func isSupported(_ letter: UInt8, count: Int) -> Bool {
        // FIXME: Support these fields before the Swift path becomes the default.
        switch letter {
        case UInt8(ascii: "z"), UInt8(ascii: "v"), UInt8(ascii: "B"): false
        // Only `VV`, the time zone's identifier.
        case UInt8(ascii: "V"): count == 2
        // `ddd` and longer are day-of-month names such as ordinals.
        case UInt8(ascii: "d"): count < 3
        default: true
        }
    }

    // TODO: Look into restructuring the code so it doesn't need this cache.
    private static let cache = Mutex<[ICUDateFormatter.DateFormatInfo: DatePatternFormatter]>([:])

    /// A formatter for `info`, reused across calls.
    static func cachedFormatter(for info: ICUDateFormatter.DateFormatInfo) -> DatePatternFormatter {
        if let existing = cache.withLock({ $0[info] }) {
            return existing
        }
        // Build the formatter outside the lock, as FormatterCache does.
        let formatter = DatePatternFormatter(info)
        return cache.withLock {
            if let existing = $0[info] {
                return existing
            }
            // Patterns vary without limit, so stay bounded as FormatterCache does.
            if $0.count > 100 {
                $0.removeAll()
            }
            $0[info] = formatter
            return formatter
        }
    }

    func format(_ date: Date) -> String? {
        if let unsupportedCalendar {
            return unsupportedCalendar
        }
        var output = Output(recordsFields: false)
        // Empty output counts as a failure, as it does for ICUDateFormatter.
        guard fill(date, into: &output), !output.bytes.isEmpty else {
            return nil
        }
        return String(_capacity: output.bytes.count) { $0._append(copying: output.bytes.span) }
    }

    func attributedFormat(_ date: Date) -> AttributedString? {
        if let unsupportedCalendar {
            return AttributedString(unsupportedCalendar)
        }
        var output = Output(recordsFields: true)
        guard fill(date, into: &output), !output.bytes.isEmpty else {
            return nil
        }
        var runs: [(count: Int, attributes: AttributeContainer)] = []
        var position = 0
        for field in output.fields {
            guard let dateField = AttributeScopes.FoundationAttributes.DateFieldAttribute.Field(patternLetter: field.letter) else {
                continue
            }
            runs.append((field.range.lowerBound - position, AttributeContainer()))
            var attributes = AttributeContainer()
            attributes.dateField = dateField
            runs.append((field.range.count, attributes))
            position = field.range.upperBound
        }
        runs.append((output.bytes.count - position, AttributeContainer()))
        return AttributedString(String(_capacity: output.bytes.count) { $0._append(copying: output.bytes.span) }, utf8Runs: runs)
    }

    // MARK: - Pattern walk

    struct Output : ~Copyable {
        // Enough for most formatted dates, so most calls allocate once.
        var bytes = Bytes(capacity: 64)
        var fields: [(letter: UInt8, range: Range<Int>)] = []
        let recordsFields: Bool

        init(recordsFields: Bool) {
            self.recordsFields = recordsFields
        }
    }

    /// Returns false where ICU would fail, such as for a letter that isn't a pattern character.
    private func fill(_ date: Date, into output: inout Output) -> Bool {
        // ICU fails for a date that isn't a number.
        guard !date.timeIntervalSinceReferenceDate.isNaN else {
            return false
        }
        let components = componentSet.isEmpty ? Components() : Components(calendar._dateComponents(componentSet, from: date))
        // A local, because a span can't borrow from a class property.
        let patternString = pattern
        let pattern = patternString.utf8Span.span
        var i = 0
        var inQuote = false
        var fieldIndex = 0
        // Whether text from the pattern comes before the first field.
        var textBeforeFirstField = false
        while i < pattern.count {
            let byte = pattern[i]
            if byte == UInt8(ascii: "'") {
                // Two quotes in a row are a literal quote, inside or outside quoted text.
                if i + 1 < pattern.count && pattern[i + 1] == UInt8(ascii: "'") {
                    output.bytes.append(byte)
                    i += 2
                } else {
                    inQuote.toggle()
                    i += 1
                }
            } else if !inQuote && byte.isPatternSyntax {
                var end = i + 1
                while end < pattern.count && pattern[end] == byte {
                    end += 1
                }
                let start = output.bytes.count
                guard let recordsField = appendField(byte, count: end - i, date, components, to: &output.bytes) else {
                    return false
                }
                // Capitalize the first field, unless text comes before it.
                if fieldIndex == 0 && !textBeforeFirstField && Self.isSupported(byte, count: end - i) && titlecases(Self.capitalizationUsage(byte, count: end - i)) {
                    titlecaseFirstLetter(&output.bytes, from: start)
                }
                if recordsField && output.recordsFields {
                    output.fields.append((byte, start..<output.bytes.count))
                }
                fieldIndex += 1
                i = end
            } else {
                output.bytes.append(byte)
                if fieldIndex == 0 {
                    textBeforeFirstField = true
                }
                i += 1
            }
        }
        // Where text comes before the first field, capitalize the text instead.
        if textBeforeFirstField && titlecases(.dateOtherBeginning) {
            let shift = titlecaseFirstLetter(&output.bytes, from: 0)
            if shift != 0 {
                // Keep the field ranges on their fields.
                output.fields = output.fields.map { ($0.letter, $0.range.lowerBound + shift ..< $0.range.upperBound + shift) }
            }
        }
        return true
    }

    // MARK: - Capitalization

    /// The capitalization usage for a field, or nil for fields that aren't capitalized.
    private static func capitalizationUsage(_ letter: UInt8, count: Int) -> DateFormatCapitalizationUsage? {
        switch letter {
        case UInt8(ascii: "G"):
            return count == 5 ? .eraNarrow : count == 4 ? .eraWide : .eraAbbreviated
        case UInt8(ascii: "M"), UInt8(ascii: "L"):
            switch count {
            case 3, 4: return letter == UInt8(ascii: "M") ? .monthFormat : .monthStandalone
            case 5: return .monthNarrow
            default: return nil
            }
        case UInt8(ascii: "E"), UInt8(ascii: "e"), UInt8(ascii: "c"):
            if count < 3 && letter != UInt8(ascii: "E") {
                return nil
            }
            return count == 5 ? .dayNarrow : letter == UInt8(ascii: "c") ? .dayStandalone : .dayFormat
        default:
            return nil
        }
    }

    /// Whether the capitalization context calls for titlecasing text with this usage.
    private func titlecases(_ usage: DateFormatCapitalizationUsage?) -> Bool {
        switch capitalizationContext.option {
        case .beginningOfSentence: return true
        case .listItem: return usage.map { locale.capitalizes($0, forListItem: true) } ?? false
        case .standalone: return usage.map { locale.capitalizes($0, forListItem: false) } ?? false
        case .unknown, .middleOfSentence: return false
        }
    }

    /// Titlecases the letter at `start` if it's lowercase, leaving the rest unchanged. Returns the change in length.
    @discardableResult
    private func titlecaseFirstLetter(_ bytes: inout Bytes, from start: Int) -> Int {
        guard let first = Self.scalar(in: bytes.span, at: start), first.properties.generalCategory == .lowercaseLetter else { return 0 }
        var title: String
        switch (caseLanguage, first) {
        case (.turkic, "i"): title = "\u{130}"
        case (.armenian, "\u{587}"): title = "\u{535}\u{57E}"
        default: title = first.properties.titlecaseMapping
        }
        var end = start + UTF8.width(first)
        if caseLanguage == .dutch, let (ij, ijEnd) = Self.dutchIJ(after: title, in: bytes.span, at: end) {
            title += ij
            end = ijEnd
        }
        bytes.replaceSubrange(start ..< end, copying: title.utf8Span.span.bytes)
        return title.utf8.count - (end - start)
    }

    /// The scalar whose UTF-8 starts at `index`, or nil at the end.
    private static func scalar(in bytes: Span<UInt8>, at index: Int) -> Unicode.Scalar? {
        guard index < bytes.count, let utf8 = try? UTF8Span(validating: bytes.extracting(index...)) else { return nil }
        var scalars = utf8.makeUnicodeScalarIterator()
        return scalars.next()
    }

    /// The rest of a Dutch "IJ" after its titlecased "I" or "Í", and where the text after it starts in `bytes`. Returns nil where the text at `start` doesn't continue an "ij".
    private static func dutchIJ(after title: String, in bytes: Span<UInt8>, at start: Int) -> (String, Int)? {
        let acute: Unicode.Scalar = "\u{301}"
        var position = start
        var text = ""
        var withAcute = title == "\u{CD}"
        if title == "I" && scalar(in: bytes, at: position) == acute {
            withAcute = true
            text.unicodeScalars.append(acute)
            position += UTF8.width(acute)
        }
        guard let j = scalar(in: bytes, at: position), j == "j" || j == "J" else { return nil }
        text += "J"
        position += 1
        // An accented i needs an accented j.
        if withAcute {
            guard scalar(in: bytes, at: position) == acute else { return nil }
            text.unicodeScalars.append(acute)
            position += UTF8.width(acute)
        }
        if let next = scalar(in: bytes, at: position), [.nonspacingMark, .spacingMark, .enclosingMark].contains(next.properties.generalCategory) {
            return nil
        }
        return (text, position)
    }

    /// The languages whose titlecasing differs from the default.
    enum CaseLanguage {
        case `default`, turkic, dutch, armenian

        init(_ identifier: DataLocaleIdentifier) {
            let baseName = identifier.baseName
            let language = baseName[..<(baseName.utf8.firstIndex(of: UInt8(ascii: "_")) ?? baseName.endIndex)]
            let utf8 = language.utf8Span.span
            if utf8.equals("tr") || utf8.equals("tur") || utf8.equals("az") || utf8.equals("aze") {
                self = .turkic
            } else if utf8.equals("nl") || utf8.equals("nld") {
                self = .dutch
            } else if utf8.equals("hy") || utf8.equals("hye") {
                self = .armenian
            } else {
                self = .default
            }
        }
    }

    // MARK: - Fields

    /// Appends one field, a run of `count` copies of `letter`.
    ///
    /// Returns whether the field gets a position, or nil where ICU would fail.
    private func appendField(_ letter: UInt8, count: Int, _ date: Date, _ components: Components, to bytes: inout Bytes) -> Bool? {
        guard Self.isSupported(letter, count: count) else {
            bytes.append(addingCount: count) { $0.append(repeating: letter, count: count, as: UInt8.self) }
            bytes.append(copying: "_IS_UNSUPPORTED".utf8Span.span.bytes)
            return true
        }
        switch letter {
        case UInt8(ascii: "y"), UInt8(ascii: "U"):
            // Gregorian has no cyclic year names, so `U` is the year.
            appendYear(components.year, count: count, to: &bytes)
        case UInt8(ascii: "Y"):
            appendYear(components.yearForWeekOfYear, count: count, to: &bytes)
        case UInt8(ascii: "u"), UInt8(ascii: "r"):
            appendNumber(components.extendedYear, minimumDigits: count, to: &bytes)
        case UInt8(ascii: "G"):
            locale.era(components.era, width: count == 5 ? .narrow : count == 4 ? .wide : .abbreviated).append(to: &bytes)
        case UInt8(ascii: "M"), UInt8(ascii: "L"):
            let context: DateFormatNameContext = letter == UInt8(ascii: "M") ? .format : .standalone
            switch count {
            case 3: locale.month(components.month, context: context, width: .abbreviated).append(to: &bytes)
            case 4: locale.month(components.month, context: context, width: .wide).append(to: &bytes)
            case 5: locale.month(components.month, context: context, width: .narrow).append(to: &bytes)
            default: appendNumber(components.month, minimumDigits: count, to: &bytes)
            }
        case UInt8(ascii: "d"):
            if usesHanidays {
                // Spell out the day, without padding.
                DateFormatLocale.hanidaysDay(components.day).append(to: &bytes)
            } else {
                appendNumber(components.day, minimumDigits: count, to: &bytes)
            }
        case UInt8(ascii: "D"):
            appendNumber(components.dayOfYear, minimumDigits: count, to: &bytes)
        case UInt8(ascii: "F"):
            appendNumber(components.weekdayOrdinal, minimumDigits: count, to: &bytes)
        case UInt8(ascii: "w"):
            appendNumber(components.weekOfYear, minimumDigits: count, to: &bytes)
        case UInt8(ascii: "W"):
            appendNumber(components.weekOfMonth, minimumDigits: count, to: &bytes)
        case UInt8(ascii: "E"), UInt8(ascii: "e"), UInt8(ascii: "c"):
            if count < 3 && letter != UInt8(ascii: "E") {
                // ICU doesn't pad `cc`.
                appendNumber(components.localWeekday(firstWeekday: calendar.firstWeekday), minimumDigits: letter == UInt8(ascii: "c") ? 1 : count, to: &bytes)
            } else {
                let width: DateFormatNameWidth = switch count {
                case 4: .wide
                case 5: .narrow
                case 6: .short
                default: .abbreviated
                }
                locale.weekday(components.weekday, context: letter == UInt8(ascii: "c") ? .standalone : .format, width: width).append(to: &bytes)
            }
        case UInt8(ascii: "Q"), UInt8(ascii: "q"):
            let quarter = (components.month - 1) / 3 + 1
            let context: DateFormatNameContext = letter == UInt8(ascii: "Q") ? .format : .standalone
            switch count {
            case 1, 2: appendNumber(quarter, minimumDigits: count, to: &bytes)
            case 3: locale.quarter(quarter, context: context, width: .abbreviated).append(to: &bytes)
            case 4: locale.quarter(quarter, context: context, width: .wide).append(to: &bytes)
            default: locale.quarter(quarter, context: context, width: .narrow).append(to: &bytes)
            }
        case UInt8(ascii: "a"):
            let width: DateFormatNameWidth = count == 4 ? .wide : count == 5 ? .narrow : .abbreviated
            locale.dayPeriod(components.hour < 12 ? 0 : 1, width: width).append(to: &bytes)
        case UInt8(ascii: "b"):
            // Noon only when it's exactly noon as displayed. ICU never prints midnight.
            // Minutes and seconds the pattern doesn't show are 0.
            if components.hour == 12 && components.minute == 0 && components.second == 0 {
                let noon = locale.dayPeriod(2, width: count == 5 ? .narrow : count == 4 || count > 5 ? .wide : .abbreviated)
                if !noon.isEmpty {
                    noon.append(to: &bytes)
                    return true
                }
            }
            return appendField(UInt8(ascii: "a"), count: count, date, components, to: &bytes)
        case UInt8(ascii: "H"):
            appendNumber(components.hour, minimumDigits: count, to: &bytes)
        case UInt8(ascii: "k"):
            let hour = components.hour
            appendNumber(hour == 0 ? 24 : hour, minimumDigits: count, to: &bytes)
        case UInt8(ascii: "K"):
            appendNumber(components.hour % 12, minimumDigits: count, to: &bytes)
        case UInt8(ascii: "h"):
            let hour = components.hour % 12
            appendNumber(hour == 0 ? 12 : hour, minimumDigits: count, to: &bytes)
        case UInt8(ascii: "m"):
            appendNumber(components.minute, minimumDigits: count, to: &bytes)
        case UInt8(ascii: "s"):
            appendNumber(components.second, minimumDigits: count, to: &bytes)
        case UInt8(ascii: "S"):
            // Fractional seconds are whole milliseconds, left-justified.
            var milliseconds = Self.millisecond(for: date)
            if count == 1 {
                milliseconds /= 100
            } else if count == 2 {
                milliseconds /= 10
            }
            appendNumber(milliseconds, minimumDigits: min(count, 3), to: &bytes)
            if count > 3 {
                appendNumber(0, minimumDigits: count - 3, to: &bytes)
            }
        case UInt8(ascii: "A"):
            appendNumber(millisecondsInDay(for: date), minimumDigits: count, to: &bytes)
        case UInt8(ascii: "g"):
            appendNumber(julianDay(for: date), minimumDigits: count, to: &bytes)
        case UInt8(ascii: "Z"):
            switch count {
            case 1...3:
                return appendISOOffset(offset(for: date), basic: true, utcIndicator: false, short: false, ignoresSeconds: false, to: &bytes)
            case 5:
                return appendISOOffset(offset(for: date), basic: false, utcIndicator: true, short: false, ignoresSeconds: false, to: &bytes)
            default:
                return appendLocalizedGMT(offset(for: date), short: false, to: &bytes)
            }
        case UInt8(ascii: "O"):
            switch count {
            case 1: return appendLocalizedGMT(offset(for: date), short: true, to: &bytes)
            case 4: return appendLocalizedGMT(offset(for: date), short: false, to: &bytes)
            default:
                // ICU writes nothing, but still reports the field.
                return true
            }
        case UInt8(ascii: "X"), UInt8(ascii: "x"):
            let utcIndicator = letter == UInt8(ascii: "X")
            switch count {
            case 1:
                return appendISOOffset(offset(for: date), basic: true, utcIndicator: utcIndicator, short: true, ignoresSeconds: true, to: &bytes)
            case 2:
                return appendISOOffset(offset(for: date), basic: true, utcIndicator: utcIndicator, short: false, ignoresSeconds: true, to: &bytes)
            case 3:
                return appendISOOffset(offset(for: date), basic: false, utcIndicator: utcIndicator, short: false, ignoresSeconds: true, to: &bytes)
            case 4:
                return appendISOOffset(offset(for: date), basic: true, utcIndicator: utcIndicator, short: false, ignoresSeconds: false, to: &bytes)
            case 5:
                return appendISOOffset(offset(for: date), basic: false, utcIndicator: utcIndicator, short: false, ignoresSeconds: false, to: &bytes)
            default:
                // ICU writes nothing, but still reports the field.
                return true
            }
        case UInt8(ascii: "V"):
            // `VV`, the time zone's identifier.
            appendZoneID(to: &bytes)
        case UInt8(ascii: "l"):
            // ICU ignores `l`, and reports no field for it.
            return false
        default:
            return nil
        }
        return true
    }

    /// Appends the time zone's identifier, writing an offset zone such as "GMT+0530" as ICU does, "GMT+05:30".
    private func appendZoneID(to bytes: inout Bytes) {
        let identifierString = calendar.timeZone.identifier
        let identifier = identifierString.utf8
        let isOffset = identifier.count == 8 && identifier.starts(with: "GMT".utf8)
            && (identifier.dropFirst(3).first == UInt8(ascii: "+") || identifier.dropFirst(3).first == UInt8(ascii: "-"))
            && identifier.dropFirst(4).allSatisfy { $0 >= UInt8(ascii: "0") && $0 <= UInt8(ascii: "9") }
        let utf8 = identifierString.utf8Span.span
        if isOffset {
            bytes.append(copying: utf8.extracting(..<6).bytes)
            bytes.append(UInt8(ascii: ":"))
            bytes.append(copying: utf8.extracting(6...).bytes)
        } else {
            bytes.append(copying: utf8.bytes)
        }
    }

    private func appendYear(_ year: Int, count: Int, to bytes: inout Bytes) {
        if count == 2 {
            appendNumber(year, minimumDigits: 2, maximumDigits: 2, to: &bytes)
        } else {
            appendNumber(year, minimumDigits: count, to: &bytes)
        }
    }

    /// Appends `value` in the locale's digits, zero-padded to `minimumDigits`, keeping at most the low `maximumDigits` digits.
    private func appendNumber(_ value: Int, minimumDigits: Int, maximumDigits: Int = 10, to bytes: inout Bytes) {
        if value < 0 {
            minusSign.append(to: &bytes)
        }
        // Keep the low `maximumDigits` digits, writing the most significant first.
        let magnitude = value.magnitude
        var count = 1
        var divisor: UInt = 1
        while count < maximumDigits && magnitude / divisor >= 10 {
            divisor *= 10
            count += 1
        }
        for _ in 0 ..< max(min(minimumDigits, maximumDigits) - count, 0) {
            appendDigit(0, to: &bytes)
        }
        while divisor > 0 {
            appendDigit(Int(magnitude / divisor % 10), to: &bytes)
            divisor /= 10
        }
    }

    private func appendDigit(_ digit: Int, to bytes: inout Bytes) {
        if asciiDigits {
            bytes.append(UInt8(ascii: "0") + UInt8(digit))
        } else {
            bytes.append(addingCount: digits.utf8Count(ofDigit: digit)) { digits.appendDigit(digit, to: &$0) }
        }
    }

    // TODO: Share the sign and digit writing with `DateComponents.ISO8601FormatStyle` once both write to the same buffer type.
    /// Appends an ISO 8601 offset. Returns nil for offsets of a day or more.
    private func appendISOOffset(_ offset: Int, basic: Bool, utcIndicator: Bool, short: Bool, ignoresSeconds: Bool, to bytes: inout Bytes) -> Bool? {
        let magnitude = offset.magnitude
        if utcIndicator && (magnitude == 0 || (ignoresSeconds && magnitude < 60)) {
            bytes.append(UInt8(ascii: "Z"))
            return true
        }
        guard magnitude < 86_400 else {
            return nil
        }
        let fields = [Int(magnitude / 3600), Int(magnitude % 3600 / 60), Int(magnitude % 60)]
        var last = ignoresSeconds ? 1 : 2
        let first = short ? 0 : 1
        while last > first && fields[last] == 0 {
            last -= 1
        }
        // A negative offset that rounds to all zeros gets a plus sign.
        let isNegative = offset < 0 && fields[0...last].contains { $0 != 0 }
        bytes.append(isNegative ? UInt8(ascii: "-") : UInt8(ascii: "+"))
        for index in 0 ... last {
            if !basic && index != 0 {
                bytes.append(UInt8(ascii: ":"))
            }
            bytes.append(UInt8(ascii: "0") + UInt8(fields[index] / 10))
            bytes.append(UInt8(ascii: "0") + UInt8(fields[index] % 10))
        }
        return true
    }

    /// Appends a localized GMT offset such as "GMT-07:00". Returns nil for offsets of a day or more.
    ///
    /// The short form drops zero minutes and pads hours to one digit, not two.
    private func appendLocalizedGMT(_ offset: Int, short: Bool, to bytes: inout Bytes) -> Bool? {
        // A zero offset is written like any other, as ICU 78 does (ICU-23157). ICU 76 writes the locale's zero format, such as "GMT".
        let magnitude = offset.magnitude
        guard magnitude < 86_400, let localizedGMT, let patterns = offset < 0 ? localizedGMT.negative : localizedGMT.positive else {
            return nil
        }
        let hours = Int(magnitude / 3600), minutes = Int(magnitude % 3600 / 60), seconds = Int(magnitude % 60)
        let patternString: String? = if seconds != 0 {
            patterns.hoursMinutesSeconds
        } else if minutes == 0 && short {
            patterns.hours
        } else {
            patterns.hoursMinutes
        }
        guard let patternString else {
            return nil
        }
        let pattern = patternString.utf8Span.span

        bytes.append(copying: localizedGMT.prefix.utf8Span.span.bytes)
        var inQuote = false
        var i = 0
        while i < pattern.count {
            let byte = pattern[i]
            if byte == UInt8(ascii: "'") {
                if i + 1 < pattern.count && pattern[i + 1] == UInt8(ascii: "'") {
                    bytes.append(byte)
                    i += 2
                } else {
                    inQuote.toggle()
                    i += 1
                }
                continue
            }
            if !inQuote && (byte == UInt8(ascii: "H") || byte == UInt8(ascii: "m") || byte == UInt8(ascii: "s")) {
                // ICU ignores the letter count: hours get one or two digits, minutes and seconds two.
                switch byte {
                case UInt8(ascii: "H"): appendNumber(hours, minimumDigits: short ? 1 : 2, to: &bytes)
                case UInt8(ascii: "m"): appendNumber(minutes, minimumDigits: 2, to: &bytes)
                default: appendNumber(seconds, minimumDigits: 2, to: &bytes)
                }
                while i < pattern.count && pattern[i] == byte {
                    i += 1
                }
                continue
            }
            bytes.append(byte)
            i += 1
        }
        bytes.append(copying: localizedGMT.suffix.utf8Span.span.bytes)
        return true
    }

    /// A locale's localized GMT format and offset patterns.
    struct LocalizedGMTFormat : Sendable {
        /// The offset patterns for one sign.
        struct Patterns : Sendable {
            let hoursMinutes: String
            /// Nil where ICU can't make an hours-only pattern.
            let hours: String?
            let hoursMinutesSeconds: String
        }

        /// The text around the offset, unquoted.
        let prefix: String, suffix: String
        /// Nil where the pattern for that sign has no minutes field, which ICU rejects.
        let positive: Patterns?, negative: Patterns?

        init?(_ locale: DateFormatLocale) {
            let gmtFormat = locale.gmtFormat.string.utf8
            let hourFormat = locale.hourFormat.string.utf8
            // The hour format is the positive pattern, a semicolon, and the negative pattern.
            guard let argument = Self.firstRange(of: "{0}", in: gmtFormat[...]), let semicolon = hourFormat.firstIndex(of: UInt8(ascii: ";")) else {
                return nil
            }
            prefix = DatePatternFormatter.unquoted(gmtFormat[..<argument.lowerBound])
            suffix = DatePatternFormatter.unquoted(gmtFormat[argument.upperBound...])
            positive = Self.patterns(hourFormat[..<semicolon])
            negative = Self.patterns(hourFormat[hourFormat.index(after: semicolon)...])
        }

        /// Returns the range of the first `text` in `utf8`, or nil.
        private static func firstRange(of text: String, in utf8: Substring.UTF8View) -> Range<String.Index>? {
            var index = utf8.startIndex
            while index != utf8.endIndex {
                if utf8[index...].starts(with: text.utf8) {
                    return index ..< utf8.index(index, offsetBy: text.utf8.count)
                }
                utf8.formIndex(after: &index)
            }
            return nil
        }

        /// Makes the hours-only and hours-minutes-seconds patterns from the hours-minutes one, as ICU does.
        private static func patterns(_ pattern: Substring.UTF8View) -> Patterns? {
            guard let minuteField = firstRange(of: "mm", in: pattern) else {
                return nil
            }
            let beforeMinutes = pattern[..<minuteField.lowerBound]
            let lastHourEnd = beforeMinutes.lastIndex(of: UInt8(ascii: "H")).map { pattern.index(after: $0) }
            var withSeconds = String(decoding: pattern[..<minuteField.upperBound], as: UTF8.self)
            withSeconds += String(decoding: pattern[(lastHourEnd ?? minuteField.lowerBound) ..< minuteField.lowerBound], as: UTF8.self)
            withSeconds += "ss"
            withSeconds += String(decoding: pattern[minuteField.upperBound...], as: UTF8.self)
            // Prefer the end of the last "HH" to the end of the last "H".
            var hourEnd = lastHourEnd
            var previousWasHour = false
            for index in beforeMinutes.indices {
                let isHour = beforeMinutes[index] == UInt8(ascii: "H")
                if isHour && previousWasHour {
                    hourEnd = pattern.index(after: index)
                }
                previousWasHour = isHour
            }
            return Patterns(hoursMinutes: String(decoding: pattern, as: UTF8.self), hours: hourEnd.map { String(decoding: pattern[..<$0], as: UTF8.self) }, hoursMinutesSeconds: withSeconds)
        }
    }

    /// Returns text with ICU pattern quoting removed.
    private static func unquoted(_ text: Substring.UTF8View) -> String {
        String(_capacity: text.count) { output in
            var previousWasQuote = false
            for byte in text {
                if byte == UInt8(ascii: "'") {
                    if previousWasQuote {
                        output.append(byte)
                    }
                    previousWasQuote.toggle()
                } else {
                    previousWasQuote = false
                    output.append(byte)
                }
            }
        }
    }
}

extension DataString {
    /// Appends the string's UTF-8 to `bytes`.
    fileprivate func append(to bytes: inout Bytes) {
        bytes.append(addingCount: utf8Count) { append(to: &$0) }
    }
}

// MARK: - Field values

extension DatePatternFormatter {
    /// Calendar components as plain integers.
    /// Components the pattern doesn't read are 0.
    struct Components {
        var era = 0, year = 0, month = 0, day = 0, hour = 0, minute = 0, second = 0, weekday = 0
        var weekdayOrdinal = 0, dayOfYear = 0, weekOfYear = 0, weekOfMonth = 0, yearForWeekOfYear = 0

        init() {}

        init(_ values: DateComponents) {
            era = values.era ?? 0
            year = values.year ?? 0
            month = values.month ?? 0
            day = values.day ?? 0
            hour = values.hour ?? 0
            minute = values.minute ?? 0
            second = values.second ?? 0
            weekday = values.weekday ?? 0
            weekdayOrdinal = values.weekdayOrdinal ?? 0
            dayOfYear = values.dayOfYear ?? 0
            weekOfYear = values.weekOfYear ?? 0
            weekOfMonth = values.weekOfMonth ?? 0
            yearForWeekOfYear = values.yearForWeekOfYear ?? 0
        }

        /// The year counted without eras: 1 BC is 0, 2 BC is -1.
        var extendedYear: Int {
            era == 0 ? 1 - year : year
        }

        /// The weekday counted from the calendar's first weekday, starting at 1.
        func localWeekday(firstWeekday: Int) -> Int {
            (weekday - firstWeekday + 7) % 7 + 1
        }
    }

    /// The Julian day of 1970-01-01.
    private static let epochStartAsJulianDay: Int64 = 2_440_588

    // TODO: Consolidate with `Date.udate`.
    /// Milliseconds since 1970, rounded down and clamped to the Julian days the calendar supports.
    private static func udateMilliseconds(for date: Date) -> Int64 {
        let maxMilliseconds = Double((Int64(Date.maxJulianDay) - epochStartAsJulianDay) * 86_400_000)
        let minMilliseconds = Double((Int64(Date.minJulianDay) - epochStartAsJulianDay) * 86_400_000)
        return Int64(min(max((date.timeIntervalSince1970 * 1000).rounded(.down), minMilliseconds), maxMilliseconds))
    }

    private static func millisecond(for date: Date) -> Int {
        let remainder = Int(udateMilliseconds(for: date) % 1000)
        return remainder < 0 ? remainder + 1000 : remainder
    }

    /// The offset from GMT in seconds.
    private func offset(for date: Date) -> Int {
        calendar.timeZone.secondsFromGMT(for: date)
    }

    private func localMilliseconds(for date: Date) -> Int64 {
        Self.udateMilliseconds(for: date) + Int64(offset(for: date)) * 1000
    }

    private func millisecondsInDay(for date: Date) -> Int {
        let remainder = Int(localMilliseconds(for: date) % 86_400_000)
        return remainder < 0 ? remainder + 86_400_000 : remainder
    }

    private func julianDay(for date: Date) -> Int {
        let milliseconds = localMilliseconds(for: date)
        let days = milliseconds >= 0 ? milliseconds / 86_400_000 : (milliseconds + 1) / 86_400_000 - 1
        return Int(days + Self.epochStartAsJulianDay)
    }
}

extension UInt8 {
    /// Whether ICU treats this byte as a pattern letter rather than literal text.
    fileprivate var isPatternSyntax: Bool {
        (self >= UInt8(ascii: "A") && self <= UInt8(ascii: "Z")) || (self >= UInt8(ascii: "a") && self <= UInt8(ascii: "z"))
    }
}

extension AttributeScopes.FoundationAttributes.DateFieldAttribute.Field {
    /// The attribute for a pattern letter.
    init?(patternLetter: UInt8) {
        switch patternLetter {
        case UInt8(ascii: "G"): self = .era
        case UInt8(ascii: "y"), UInt8(ascii: "Y"), UInt8(ascii: "u"), UInt8(ascii: "U"): self = .year
        case UInt8(ascii: "M"), UInt8(ascii: "L"): self = .month
        case UInt8(ascii: "d"), UInt8(ascii: "g"): self = .day
        case UInt8(ascii: "D"): self = .dayOfYear
        case UInt8(ascii: "F"): self = .weekdayOrdinal
        case UInt8(ascii: "w"): self = .weekOfYear
        case UInt8(ascii: "W"): self = .weekOfMonth
        case UInt8(ascii: "E"), UInt8(ascii: "e"), UInt8(ascii: "c"): self = .weekday
        case UInt8(ascii: "Q"), UInt8(ascii: "q"): self = .quarter
        case UInt8(ascii: "a"), UInt8(ascii: "b"), UInt8(ascii: "B"): self = .amPM
        case UInt8(ascii: "h"), UInt8(ascii: "H"), UInt8(ascii: "k"), UInt8(ascii: "K"): self = .hour
        case UInt8(ascii: "m"): self = .minute
        case UInt8(ascii: "s"), UInt8(ascii: "A"): self = .second
        case UInt8(ascii: "S"): self = .secondFraction
        case UInt8(ascii: "z"), UInt8(ascii: "Z"), UInt8(ascii: "v"), UInt8(ascii: "V"), UInt8(ascii: "O"), UInt8(ascii: "X"), UInt8(ascii: "x"): self = .timeZone
        default:
            // `r` (related year) has no attribute.
            return nil
        }
    }
}

#endif // ICU
