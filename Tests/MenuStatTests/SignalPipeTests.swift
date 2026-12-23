import Darwin
import XCTest
@testable import MenuStatCLIKit

final class SignalPipeTests: XCTestCase {
    private let signals = [SIGINT, SIGTERM, SIGQUIT, SIGHUP, SIGTSTP, SIGWINCH]

    func testDeliversRealSignalsInPriorityOrderAndRestoresActionsOnClose() throws {
        let previous = installPriorActions(handler: SIG_DFL)
        defer { restorePriorActions(previous) }

        let signalPipe = try SignalPipe()
        defer { signalPipe.close() }
        let descriptor = signalPipe.readFD
        let duplicate = dup(descriptor)
        XCTAssertGreaterThanOrEqual(duplicate, 0)
        defer { close(duplicate) }
        XCTAssertNotEqual(fcntl(descriptor, F_GETFL) & O_NONBLOCK, 0)
        XCTAssertNotEqual(fcntl(descriptor, F_GETFD) & FD_CLOEXEC, 0)
        for signal in signals.reversed() {
            XCTAssertEqual(raise(signal), 0)
        }

        var pollDescriptor = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
        XCTAssertEqual(poll(&pollDescriptor, 1, 100), 1)
        XCTAssertNotEqual(pollDescriptor.revents & Int16(POLLIN), 0)
        XCTAssertEqual(signalPipe.drainPendingSignals(), [SIGTERM, SIGINT, SIGQUIT, SIGHUP, SIGTSTP, SIGWINCH])
        XCTAssertTrue(signalPipe.drainPendingSignals().isEmpty)
        XCTAssertEqual(poll(&pollDescriptor, 1, 0), 0)

        signalPipe.close()
        XCTAssertEqual(fcntl(descriptor, F_GETFD), -1)
        XCTAssertEqual(errno, EBADF)
        var duplicateDescriptor = pollfd(fd: duplicate, events: Int16(POLLIN), revents: 0)
        XCTAssertEqual(poll(&duplicateDescriptor, 1, 100), 1)
        XCTAssertNotEqual(duplicateDescriptor.revents & Int16(POLLHUP), 0)
        assertCurrentActions(handler: SIG_DFL)
    }

    func testPreservesIgnoredSignals() throws {
        let previous = installPriorActions(handler: SIG_IGN)
        defer { restorePriorActions(previous) }

        let signalPipe = try SignalPipe()
        defer { signalPipe.close() }
        assertCurrentActions(handler: SIG_IGN)
        for signal in signals {
            XCTAssertEqual(raise(signal), 0)
        }
        XCTAssertTrue(signalPipe.drainPendingSignals().isEmpty)

        signalPipe.close()
        assertCurrentActions(handler: SIG_IGN)
        let replacement = try SignalPipe()
        defer { replacement.close() }
        assertCurrentActions(handler: SIG_IGN)
    }

    func testRejectsSecondActivePipeWithEBUSY() throws {
        let signalPipe = try SignalPipe()
        defer { signalPipe.close() }

        XCTAssertThrowsError(try SignalPipe()) { error in
            XCTAssertEqual((error as? POSIXError)?.code, .EBUSY)
        }
        XCTAssertNotEqual(fcntl(signalPipe.readFD, F_GETFD), -1)
    }

    func testDoubleCloseDoesNotCloseReplacementPipe() throws {
        let signalPipe = try SignalPipe()
        defer { signalPipe.close() }
        signalPipe.close()
        XCTAssertEqual(fcntl(signalPipe.readFD, F_GETFD), -1)

        let replacement = try SignalPipe()
        defer { replacement.close() }
        signalPipe.close()

        XCTAssertNotEqual(fcntl(replacement.readFD, F_GETFD), -1)
        XCTAssertThrowsError(try SignalPipe()) { error in
            XCTAssertEqual((error as? POSIXError)?.code, .EBUSY)
        }
    }

    private func installPriorActions(handler: sig_t?) -> [(Int32, sigaction)] {
        var action = sigaction()
        action.__sigaction_u.__sa_handler = handler
        action.sa_flags = SA_RESTART
        sigemptyset(&action.sa_mask)
        sigaddset(&action.sa_mask, SIGUSR1)
        return signals.map { signal in
            var previous = sigaction()
            XCTAssertEqual(sigaction(signal, &action, &previous), 0)
            return (signal, previous)
        }
    }

    private func restorePriorActions(_ previous: [(Int32, sigaction)]) {
        for (signal, action) in previous.reversed() {
            var action = action
            XCTAssertEqual(sigaction(signal, &action, nil), 0)
        }
    }

    private func assertCurrentActions(handler: sig_t?) {
        for signal in signals {
            var action = sigaction()
            XCTAssertEqual(sigaction(signal, nil, &action), 0)
            let restoredHandler = unsafeBitCast(action.__sigaction_u.__sa_handler, to: UInt.self)
            XCTAssertEqual(restoredHandler, unsafeBitCast(handler, to: UInt.self))
            XCTAssertEqual(action.sa_flags & SA_RESTART, SA_RESTART)
            XCTAssertEqual(sigismember(&action.sa_mask, SIGUSR1), 1)
        }
    }
}
