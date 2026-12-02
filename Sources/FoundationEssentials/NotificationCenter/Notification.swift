//===----------------------------------------------------------------------===//
//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2014 - 2026 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for the list of Swift project authors
//
//===----------------------------------------------------------------------===//

#if FOUNDATION_FRAMEWORK
@_exported import Foundation // Clang module
#endif

// `Notification` relies on `AnyHashable` which is not available in embedded
#if !hasFeature(Embedded)

/// A container for information broadcast through a notification center to all registered observers.
@available(macOS 10.10, iOS 8.0, watchOS 2.0, tvOS 9.0, *)
public struct Notification {
    /// A tag identifying the notification.
    public var name: Name
    
    /// An object that the poster wishes to send to observers.
    ///
    /// Typically this is the object that posted the notification.
    public var object: Any?
    
    /// Storage for values or objects related to this notification.
    public var userInfo: [AnyHashable : Any]?
    
    /// Initializes a new notification.
    ///
    /// The default value for `userInfo` is nil.
    public init(name: Name, object: Any? = nil, userInfo: [AnyHashable : Any]? = nil) {
        self.name = name
        self.object = object
        self.userInfo = userInfo
    }
    
#if FOUNDATION_FRAMEWORK
    /// An alias for a type used to represent the name of a notification.
    public typealias Name = NSNotification.Name
#else
    /// A type used to represent the name of a notification.
    public struct Name : RawRepresentable, Equatable, Hashable, Sendable {
        public private(set) var rawValue: String

        public init(_ rawValue: String) {
            self.rawValue = rawValue
        }

        public init(rawValue: String) {
            self.rawValue = rawValue
        }
    }
#endif
}

@available(macOS 10.10, iOS 8.0, watchOS 2.0, tvOS 9.0, *)
extension Notification : Equatable, Hashable {
    public func hash(into hasher: inout Hasher) {
        hasher.combine(name)

        // FIXME: We should feed `object` to the hasher, too. However, this
        // cannot be safely done if its value happens not to be Hashable.

        // FIXME: == compares `userInfo` contents, so its
        // contents should be fully hashed here.  However, to prevent stability
        // issues with userInfo dictionaries that include non-Hashable values,
        // we only feed the keys to the hasher here.
        //
        // FIXME: This makes for weak hashes. We really should hash everything
        // that's compared in ==.
        //
        // The algorithm below is the same as the one used by Dictionary.
        var commutativeKeyHash = 0
        if let userInfo = userInfo {
            for (k, _) in userInfo {
                var nestedHasher = hasher
                nestedHasher.combine(k)
                commutativeKeyHash ^= nestedHasher.finalize()
            }
        }
        hasher.combine(commutativeKeyHash)
    }

    /// Compare two notifications for equality.
    public static func ==(lhs: Notification, rhs: Notification) -> Bool {
        if lhs.name.rawValue != rhs.name.rawValue {
            return false
        }
        if let lhsObj = lhs.object {
            if let rhsObj = rhs.object {
                // FIXME: Converting an arbitrary value to AnyObject won't use a
                // stable address when the value needs to be boxed.  Therefore,
                // this comparison makes == non-reflexive, violating Equatable
                // requirements. (rdar://problem/49797185)
                if lhsObj as AnyObject !== rhsObj as AnyObject {
                    return false
                }
            } else {
                return false
            }
        } else if rhs.object != nil {
            return false
        }
        if lhs.userInfo != nil {
            if rhs.userInfo != nil {
#if FOUNDATION_FRAMEWORK
                // user info must be compared in the object form since the userInfo in swift is not comparable

                // FIXME: This violates reflexivity when userInfo contains any
                // non-Hashable values, for the same reason as described above.
                return lhs._bridgeToObjectiveC() == rhs._bridgeToObjectiveC()
#else
                let lhsUserInfo = lhs.userInfo!, rhsUserInfo = rhs.userInfo!
                
                guard lhsUserInfo.count == rhsUserInfo.count else { return false }
                
                for (key, lhsValue) in lhsUserInfo {
                    guard let rhsValue = rhsUserInfo[key] else { return false }
                    
                    if let lhsHashable = lhsValue as? AnyHashable, let rhsHashable = rhsValue as? AnyHashable {
                        if lhsHashable != rhsHashable { return false }
                    } else if lhsValue as AnyObject !== rhsValue as AnyObject {
                        return false
                    }
                }
                
                return true
#endif
            } else {
                return false
            }
        } else if rhs.userInfo != nil {
            return false
        }
        return true
    }
}

@available(macOS 10.10, iOS 8.0, watchOS 2.0, tvOS 9.0, *)
extension Notification : CustomStringConvertible, CustomDebugStringConvertible {
    public var description: String {
        return "name = \(name.rawValue), object = \(String(describing: object)), userInfo = \(String(describing: userInfo))"
    }
    
    public var debugDescription: String {
        return description
    }
}

@available(macOS 10.10, iOS 8.0, watchOS 2.0, tvOS 9.0, *)
extension Notification : CustomReflectable {
    public var customMirror: Mirror {
        var children: [(label: String?, value: Any)] = [(label: "name", value: self.name.rawValue)]

        if let object = self.object {
            children.append((label: "object", value: object))
        }

        if let info = self.userInfo {
            children.append((label: "userInfo", value: info))
        }

        return Mirror(self, children: children, displayStyle: .class)
    }
}

@available(macOS, unavailable, introduced: 10.10)
@available(iOS, unavailable, introduced: 8.0)
@available(tvOS, unavailable, introduced: 9.0)
@available(watchOS, unavailable, introduced: 2.0)
@available(*, unavailable)
extension Notification : Sendable {}

#endif

#if FOUNDATION_FRAMEWORK

@available(macOS 10.10, iOS 8.0, watchOS 2.0, tvOS 9.0, *)
extension Notification : ReferenceConvertible {
    public typealias ReferenceType = NSNotification
}

@available(macOS 10.10, iOS 8.0, watchOS 2.0, tvOS 9.0, *)
extension Notification : _ObjectiveCBridgeable {
    public static func _getObjectiveCType() -> Any.Type {
        return NSNotification.self
    }
    
    @_semantics("convertToObjectiveC")
    public func _bridgeToObjectiveC() -> NSNotification {
        return NSNotification(name: name, object: object, userInfo: userInfo)
    }
    
    public static func _forceBridgeFromObjectiveC(_ x: NSNotification, result: inout Notification?) {
        if !_conditionallyBridgeFromObjectiveC(x, result: &result) {
            fatalError("Unable to bridge type")
        }
    }
    
    public static func _conditionallyBridgeFromObjectiveC(_ x: NSNotification, result: inout Notification?) -> Bool {
        result = Notification(name: x.name, object: x.object, userInfo: x.userInfo)
        return true
    }

    @_effects(readonly)
    public static func _unconditionallyBridgeFromObjectiveC(_ source: NSNotification?) -> Notification {
        guard let src = source else { return Notification(name: Notification.Name("")) }
        return Notification(name: src.name, object: src.object, userInfo: src.userInfo)
    }
}

@available(macOS 10.10, iOS 8.0, watchOS 2.0, tvOS 9.0, *)
extension NSNotification : _HasCustomAnyHashableRepresentation {
    // Must be @nonobjc to avoid infinite recursion during bridging.
    @nonobjc
    public func _toCustomAnyHashable() -> AnyHashable? {
        return AnyHashable(self as Notification)
    }
}

#endif
