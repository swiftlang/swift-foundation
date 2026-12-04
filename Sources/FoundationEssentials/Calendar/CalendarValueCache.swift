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

internal import Synchronization

// A small cache of computed calendar values, shared by all threads. A key holds every input that changes its value. The value is computed outside the lock, so other threads do not wait for it. When the cache is full, it empties itself.
internal final class CalendarValueCache<Key: Hashable & Sendable, Value: Sendable>: Sendable {
    private let entries = Mutex<[Key: Value]>([:])
    private let limit: Int

    init(limit: Int) {
        self.limit = limit
    }

    func value(for key: Key, compute: () -> Value) -> Value {
        if let value = entries.withLock({ $0[key] }) {
            return value
        }
        let value = compute()
        entries.withLock { entries in
            if entries.count >= limit {
                entries.removeAll(keepingCapacity: true)
            }
            entries[key] = value
        }
        return value
    }
}
