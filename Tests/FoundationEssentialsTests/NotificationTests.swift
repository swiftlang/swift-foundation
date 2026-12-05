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

import Testing

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

private final class TestObject {}

@Suite("Notification")
private struct NotificationTests {
    let name = Notification.Name("NotificationTests")

    @Test func notificationEquality() {
        let object = TestObject()

        var a = Notification(name: name), b = Notification(name: name)
        #expect(a == b)
        #expect(a.hashValue == b.hashValue)
        #expect(Notification(name: name) != Notification(name: Notification.Name("Other")))

        a = Notification(name: name, object: object); b = Notification(name: name, object: object)
        #expect(a == b)
        #expect(a.hashValue == b.hashValue)
        #expect(Notification(name: name, object: object) != Notification(name: name, object: TestObject()))
        #expect(Notification(name: name, object: object) != Notification(name: name))

        a = Notification(name: name, userInfo: ["k": 1]); b = Notification(name: name, userInfo: ["k": 1])
        #expect(a == b)
        #expect(a.hashValue == b.hashValue)

        a = Notification(name: name, userInfo: ["k": 1, "j": "two"]); b = Notification(name: name, userInfo: ["j": "two", "k": 1])
        #expect(a == b)
        #expect(a.hashValue == b.hashValue)

        #expect(Notification(name: name, userInfo: ["k": 1]) != Notification(name: name, userInfo: ["k": 2]))
        #expect(Notification(name: name, userInfo: ["k": 1]) != Notification(name: name, userInfo: ["j": 1]))
        #expect(Notification(name: name, userInfo: ["k": 1]) != Notification(name: name, userInfo: ["k": 1, "j": 2]))
        #expect(Notification(name: name, userInfo: [:]) != Notification(name: name))
    }
}
