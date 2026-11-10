//===----------------------------------------------------------------------===//
//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2014 - 2022 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for the list of Swift project authors
//
//===----------------------------------------------------------------------===//

#if FOUNDATION_FRAMEWORK
internal import _ForSwiftFoundation
import CoreFoundation
#endif

internal import Synchronization

#if FOUNDATION_FRAMEWORK || hasFeature(Embedded)
internal func _calendarICUClass() -> _CalendarProtocol.Type? {
#if ICU
    _CalendarICU.self
#else
    nil
#endif
}
#else
dynamic package func _calendarICUClass() -> _CalendarProtocol.Type? {
    nil
}
#endif

#if FOUNDATION_FRAMEWORK
// For feature flag
internal import _ForSwiftFoundation

internal func foundation_swift_calendar_feature_enabled() -> Bool {
    _foundation_swift_calendar_feature_enabled()
}

internal func foundation_swift_additional_calendars_feature_enabled() -> Bool {
    // TODO: Return the runtime feature flag value, _foundation_swift_additional_calendars_feature_enabled(), once Apple adds the underscored binding.
    return false
}

internal func foundation_swift_islamic_calendars_feature_enabled() -> Bool {
    // TODO: Return the runtime feature flag value, _foundation_swift_islamic_calendars_feature_enabled(), once Apple adds the underscored binding.
    return false
}
#else
internal func foundation_swift_calendar_feature_enabled() -> Bool { return true }
internal func foundation_swift_additional_calendars_feature_enabled() -> Bool { return true }
internal func foundation_swift_islamic_calendars_feature_enabled() -> Bool { return true }
#endif

func _calendarClass(identifier: Calendar.Identifier) -> _CalendarProtocol.Type? {
    if identifier == .gregorian || identifier == .iso8601 {
        return _CalendarGregorian.self
    }
#if !hasFeature(Embedded)
    if foundation_swift_calendar_feature_enabled() {
        switch identifier {
        case .hebrew:
            return _CalendarHebrew.self
        case .chinese:
            return _CalendarChinese.self
        case .buddhist, .japanese, .republicOfChina:
            return _CalendarGregorian.self
        default:
            // `_CalendarFixedMonth` reads the rules of its calendars from the identifier, and `_CalendarChinese` reads the differences of Dangi and Vietnamese.
            if foundation_swift_additional_calendars_feature_enabled() {
                switch identifier {
                case .coptic, .ethiopicAmeteMihret, .persian, .indian:
                    return _CalendarFixedMonth.self
                case .dangi:
                    return _CalendarChinese.self
#if FOUNDATION_FRAMEWORK
                // Only the framework routes these two. The package ICU has no Vietnamese calendar and formats Amete Alem as Gregorian, so the formatted text would not match the fields.
                case .ethiopicAmeteAlem:
                    return _CalendarFixedMonth.self
                case .vietnamese:
                    return _CalendarChinese.self
#endif
                default:
                    break
                }
            }
            if foundation_swift_islamic_calendars_feature_enabled() {
                switch identifier {
                case .islamicCivil, .islamicTabular, .islamicUmmAlQura, .islamic:
                    return _CalendarFixedMonth.self
                default:
                    break
                }
            }
            return _calendarICUClass()
        }
    }
#endif
    return _calendarICUClass()
}

/// Singleton which listens for notifications about preference changes for Calendar and holds cached singletons for the current locale, calendar, and time zone.
struct CalendarCache : Sendable, ~Copyable {
    // MARK: - State
    
    static let cache = CalendarCache()
    
    // The values stored in these two locks do not depend upon each other, so it is safe to access them with separate locks. This helps avoids contention on a single lock.
    
    private let _current = Mutex<(any _CalendarProtocol)?>(nil)
    private let _fixed = Mutex<[Calendar.Identifier: any _CalendarProtocol]>([:])

    fileprivate init() {
    }
    
    var current: any _CalendarProtocol {
        if let result = _current.withLock({ $0 }) {
            return result
        }
                        
        let id = Locale.current._calendarIdentifier
        // If we cannot create the right kind of class, we fail immediately here
        let calendarClass = _calendarClass(identifier: id)!
        let calendar = calendarClass.init(identifier: id, timeZone: nil, locale: Locale.current, firstWeekday: nil, minimumDaysInFirstWeek: nil, gregorianStartDate: nil)
        
        return _current.withLock {
            if let current = $0 {
                // Someone beat us to setting it - use the existing one
                return current
            } else {
                $0 = calendar
                return calendar
            }
        }
    }
    
    func reset() {
        // rdar://102017659
        // Don't create `currentCalendar` here to avoid deadlocking when retrieving a fixed
        // calendar. Creating the current calendar gets the current locale, decodes a plist
        // from CFPreferences, and may call +[NSDate initialize] on a separate thread. This
        // leads to a deadlock if we are also initializing a class on the current thread
        _current.withLock { $0 = nil }
        _fixed.withLock { $0 = [:] }
    }
    
    // MARK: Singletons
    
    static let autoupdatingCurrent = _CalendarAutoupdating()
    
    // MARK: -
    
    func fixed(_ id: Calendar.Identifier) -> any _CalendarProtocol {
        if let existing = _fixed.withLock({ $0[id] }) {
            return existing
        }
        
        // If we cannot create the right kind of class, we fail immediately here
        let calendarClass = _calendarClass(identifier: id)!
        let new = calendarClass.init(identifier: id, timeZone: nil, locale: nil, firstWeekday: nil, minimumDaysInFirstWeek: nil, gregorianStartDate: nil)
        
        return _fixed.withLock {
            if let existing = $0[id] {
                return existing
            } else {
                $0[id] = new
                return new
            }
        }
    }
    
    func fixed(identifier: Calendar.Identifier, locale: Locale?, timeZone: TimeZone?, firstWeekday: Int?, minimumDaysInFirstWeek: Int?, gregorianStartDate: Date?) -> any _CalendarProtocol {
        // Note: Only the ObjC NSCalendar initWithCoder supports gregorian start date values. For Swift it is always nil.
        // If we cannot create the right kind of class, we fail immediately here
        let calendarClass = _calendarClass(identifier: identifier)!
        return calendarClass.init(identifier: identifier, timeZone: timeZone, locale: locale, firstWeekday: firstWeekday, minimumDaysInFirstWeek: minimumDaysInFirstWeek, gregorianStartDate: gregorianStartDate)
    }

}
