import Foundation
import ServiceManagement
import Synchronization
@testable import MenuStatApp

/// Stands in for `SMAppService`, so no test changes the real login items.
@MainActor
final class FakeLoginItem: LoginItemService {
    var status: SMAppService.Status = .notRegistered
    /// The status after a successful `register`.
    var statusAfterRegister: SMAppService.Status = .enabled
    var error: (any Error)?
    private(set) var registerCount = 0
    private(set) var unregisterCount = 0

    func register() throws {
        registerCount += 1
        if let error { throw error }
        status = statusAfterRegister
    }

    func unregister() throws {
        unregisterCount += 1
        if let error { throw error }
        status = .notRegistered
    }
}

/// A wall clock that only the test moves. It starts at the date of the fixture readings.
final class TestClock: Sendable {
    private let date = Mutex(TestSnapshots.updatedAt)

    var now: Date {
        date.withLock { $0 }
    }

    func advance(seconds: TimeInterval) {
        date.withLock { $0 += seconds }
    }
}
