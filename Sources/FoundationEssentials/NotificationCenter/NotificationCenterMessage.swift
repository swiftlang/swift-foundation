//===----------------------------------------------------------------------===//
//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2014 - 2024 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for the list of Swift project authors
//
//===----------------------------------------------------------------------===//

#if !hasFeature(Embedded)

#if FOUNDATION_FRAMEWORK
internal import Foundation_Private.NSNotification
internal import _ForSwiftFoundation
#endif
#if canImport(os) && !hasFeature(Embedded)
internal import os.log
#endif

internal import Synchronization

@available(FoundationPreview 6.2, *)
extension NotificationCenter {
    /// An optional identifier to associate a given message with a given type.
    ///
    /// Implement a `MessageIdentifier` to provide a typed, ergonomic experience at the call point, as described in [SE-0299](https://github.com/swiftlang/swift-evolution/blob/main/proposals/0299-extend-generic-static-member-lookup.md).
    ///
    /// For example, given `ExampleMessage` with a `Subject` called `ExampleSubject`:
    ///
    /// ```swift
    /// extension NotificationCenter.MessageIdentifier where Self == NotificationCenter.BaseMessageIdentifier<ExampleMessage> {
    ///     static var eventDidOccur: Self { .init() }
    /// }
    /// ```
    ///
    /// This simplifies the call point for clients, as seen here:
    ///
    /// ```swift
    /// let token = center.addObserver(of: exampleSubject, for: .eventDidOccur) { ... }
    /// ```
    public protocol MessageIdentifier {
        associatedtype MessageType
    }
    
    /// A type for use when defining optional Message identifiers.
    ///
    /// See ``MessageIdentifier`` for an example of how to use this type when defining your own message identifiers.
    public struct BaseMessageIdentifier<MessageType>: MessageIdentifier, Sendable {
        public init() where MessageType: MainActorMessage {}
        public init() where MessageType: AsyncMessage {}
    }
}

extension NotificationCenter {
#if !FOUNDATION_FRAMEWORK
    internal typealias _NSNotificationObserverToken = UInt64
#endif
    
    /// A unique token representing a single observer registration in a notification center.
    ///
    /// You receive the `ObservationToken` type as a return value from `addObserver(of:for:using:)` and related methods.
    ///
    /// Retain the `ObservationToken` for as long as you need to continue observation, since observation ends when the token goes out of scope.
    /// You can also explicitly stop observing by passing the token to ``removeObserver(_:)-(ObservationToken)``.
    @available(FoundationPreview 6.2, *)
    public struct ObservationToken: Hashable, Sendable {
        private let tokenWrapper: _NSNotificationObserverTokenWrapper
        internal var center: NotificationCenter? { self.tokenWrapper.center }

        internal init(center: NotificationCenter, token: _NSNotificationObserverToken) {
            self.tokenWrapper = _NSNotificationObserverTokenWrapper(center: center, token: token)
        }
        
#if FOUNDATION_FRAMEWORK
        internal init(center: NotificationCenter, observer: AnyObject) {
            self.tokenWrapper = _NSNotificationObserverTokenWrapper(center: center, observer: observer)
        }
        
#endif
        internal func remove() {
            self.tokenWrapper.remove()
        }

        fileprivate final class _NSNotificationObserverTokenWrapper: Hashable, @unchecked Sendable {
            private let token: Mutex<_NSNotificationObserverToken?>
            fileprivate weak var center: NotificationCenter?

            init(center: NotificationCenter, token: _NSNotificationObserverToken) {
                self.token = Mutex(token)
                self.center = center
            }
#if FOUNDATION_FRAMEWORK
            // Return value of a subclass's addObserver(), to be later handed to its removeObserver()
            internal var observer: AnyObject?

            init(center: NotificationCenter, observer: AnyObject) {
                self.token = Mutex(nil)
                self.observer = observer
                self.center = center
            }

#endif
            func remove() {
#if FOUNDATION_FRAMEWORK
                if let observer {
                    self.center?.removeObserver(observer)
                    self.observer = nil
                    return
                }
#endif
                // Take the token out atomically so that only the first of
                // several concurrent calls unregisters it.
                let value = token.withLock { value in
                    defer { value = nil }
                    return value
                }
                if let value {
                    self.center?._removeObserver(value)
                }
            }

            deinit {
                self.remove()
            }

            static func == (lhs: ObservationToken._NSNotificationObserverTokenWrapper, rhs: ObservationToken._NSNotificationObserverTokenWrapper) -> Bool {
#if FOUNDATION_FRAMEWORK
                guard lhs.observer === rhs.observer else { return false }
#endif
                return lhs.token.withLock { $0 } == rhs.token.withLock { $0 }
            }

            func hash(into hasher: inout Hasher) {
                hasher.combine(token.withLock { $0 })
#if FOUNDATION_FRAMEWORK
                hasher.combine(observer.map { ObjectIdentifier($0) })
#endif
            }
        }
    }
    
    /// Stops the observation represented by the given observation token.
    ///
    /// - Parameter token: a unique token representing a specific observer in a specific notification center. You receive this type from prior calls to `addObserver(of:for:using:)`.
    @available(FoundationPreview 6.2, *)
    public func removeObserver(_ token: ObservationToken) {
        guard token.center == nil || token.center == self else {
#if FOUNDATION_FRAMEWORK && !hasFeature(Embedded)
            NotificationCenter.logger.fault("Unable to remove observer. The provided token does not belong to this notification center. Expected: <\(_typeName(Self.self)) 0x\(String(UInt(bitPattern: ObjectIdentifier(token.center!)), radix: 16))>, got <\(_typeName(Self.self)) 0x\(String(UInt(bitPattern: ObjectIdentifier(self)), radix: 16))>.")
#endif
            return
        }

        token.remove()
    }
}

extension NotificationCenter {
#if FOUNDATION_FRAMEWORK
    internal final class NotificationMessageKey: NSObject, NSCopying, Sendable {
        func copy(with zone: NSZone? = nil) -> Any { return self }

        static let key = NotificationMessageKey()
    }
#else
    internal final class NotificationMessageKey: Sendable {
        static var key: ObjectIdentifier { ObjectIdentifier(NotificationCenter.NotificationMessageKey.self) }
    }
#endif
}

extension NotificationCenter {
    internal var asyncObserverQueue: _NotificationCenterActorQueueManager {
#if FOUNDATION_FRAMEWORK
        self._getActorQueueManager() as! _NotificationCenterActorQueueManager
#else
        // No need to cast on this platform, the type comes from the Swift API
        self._getActorQueueManager()
#endif
    }
}

extension NotificationCenter {
#if FOUNDATION_FRAMEWORK
    internal func _addMessageObserver(_ name: Notification.Name, object: AnyObject?, using block: @escaping @Sendable (Notification) -> Void) -> ObservationToken {
        // Subclasses go through the public addObserver and removeObserver as they aren't expected to override the faster, internal _addObserver
        if Self.self != NotificationCenter.self {
            return ObservationToken(center: self, observer: addObserver(forName: name, object: object, queue: nil, using: block))
        }
        return ObservationToken(center: self, token: _addObserver(name, object: object, using: block))
    }
#else
    internal func _addMessageObserver(_ name: String, object: AnyObject?, using block: @escaping @Sendable (Notification) -> Void) -> ObservationToken {
        ObservationToken(center: self, token: _addObserver(name, object: object, using: block))
    }
#endif
}

#endif // !hasFeature(Embedded)
