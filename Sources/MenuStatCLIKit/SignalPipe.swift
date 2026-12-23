import Darwin
import Foundation
import Synchronization

private let signalWriteFD = Atomic<Int32>(-1)
private let pendingSignalMask = Atomic<Int32>(0)

/// One process-wide signal pipe, owned by the dashboard thread.
final class SignalPipe {
    static let terminatingSignals: [Int32] = [SIGTERM, SIGINT, SIGQUIT, SIGHUP]
    private static let signals = terminatingSignals + [SIGTSTP, SIGWINCH]
    private static let handler: sig_t = { signal in
        guard let error = __error() else { return }
        let savedErrno = error.pointee
        pendingSignalMask.bitwiseOr(1 &<< signal, ordering: .relaxed)
        let descriptor = signalWriteFD.load(ordering: .relaxed)
        if descriptor >= 0 {
            var byte: UInt8 = 0
            _ = Darwin.write(descriptor, &byte, 1)
        }
        error.pointee = savedErrno
    }

    static func isTerminating(_ signal: Int32) -> Bool {
        terminatingSignals.contains(signal)
    }

    let readFD: Int32
    private let writeFD: Int32
    private var isOpen = false
    private var previousActions: [(signal: Int32, action: sigaction)] = []

    init() throws {
        var descriptors: [Int32] = [-1, -1]
        guard pipe(&descriptors) == 0 else { throw Self.posixError() }

        readFD = descriptors[0]
        writeFD = descriptors[1]
        defer {
            if !isOpen {
                Darwin.close(writeFD)
                Darwin.close(readFD)
            }
        }

        for descriptor in descriptors {
            guard fcntl(descriptor, F_SETFL, O_NONBLOCK) != -1,
                  fcntl(descriptor, F_SETFD, FD_CLOEXEC) != -1
            else { throw Self.posixError() }
        }

        // Initialize both atomics before the first signal can enter the handler.
        guard signalWriteFD.compareExchange(expected: -1, desired: writeFD, ordering: .relaxed).exchanged else {
            throw POSIXError(.EBUSY)
        }
        defer {
            if !isOpen {
                restoreActions()
                signalWriteFD.store(-1, ordering: .relaxed)
            }
        }
        pendingSignalMask.store(0, ordering: .relaxed)

        var action = Self.makeAction(Self.handler)
        let ignoredHandler = unsafeBitCast(SIG_IGN as sig_t?, to: UInt.self)
        for signal in Self.signals {
            var previous = sigaction()
            guard sigaction(signal, nil, &previous) == 0 else { throw Self.posixError() }
            guard unsafeBitCast(previous.__sigaction_u.__sa_handler, to: UInt.self) != ignoredHandler else { continue }
            guard sigaction(signal, &action, nil) == 0 else { throw Self.posixError() }
            previousActions.append((signal, previous))
        }
        isOpen = true
    }

    deinit {
        close()
    }

    func close() {
        guard isOpen else { return }
        isOpen = false
        restoreActions()
        signalWriteFD.store(-1, ordering: .relaxed)
        Darwin.close(writeFD)
        Darwin.close(readFD)
    }

    func drainPendingSignals() -> [Int32] {
        guard isOpen else { return [] }
        var buffer = [UInt8](repeating: 0, count: 256)
        while true {
            let count = Darwin.read(readFD, &buffer, buffer.count)
            if count <= 0, count == 0 || errno != EINTR { break }
        }
        let pending = pendingSignalMask.exchange(0, ordering: .relaxed)
        return Self.signals.filter { pending & (1 << $0) != 0 }
    }

    func suspend() {
        guard previousActions.contains(where: { $0.signal == SIGTSTP }) else { return }
        var action = Self.makeAction(SIG_DFL)
        guard sigaction(SIGTSTP, &action, nil) == 0 else { return }
        raise(SIGTSTP)
        action = Self.makeAction(Self.handler)
        sigaction(SIGTSTP, &action, nil)
    }

    private func restoreActions() {
        for (signal, previous) in previousActions.reversed() {
            var previous = previous
            sigaction(signal, &previous, nil)
        }
        previousActions.removeAll()
    }

    private static func makeAction(_ handler: sig_t?) -> sigaction {
        var action = sigaction()
        action.__sigaction_u.__sa_handler = handler
        sigemptyset(&action.sa_mask)
        return action
    }

    private static func posixError() -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
}
