import Darwin

enum TerminalEvent: Equatable {
    case deadline
    case key(UInt8)
    case signal(Int32)
}

protocol DashboardConsole: AnyObject {
    var width: Int { get }
    func now() -> UInt64
    func begin()
    func draw(_ frame: String)
    func restore()
    func suspend()
    func nextEvent(deadline: UInt64) -> TerminalEvent
}

/// Owns the terminal state on the dashboard thread.
final class TerminalControl: DashboardConsole {
    private static let pollErrorEvents = Int16(POLLHUP | POLLERR | POLLNVAL)

    private let input: Int32
    private let output: Int32
    private let signalPipe: SignalPipe
    private let frameOutput: ((String) -> Void)?
    private let outputIsTTY: Bool
    private var stdinOpen: Bool
    private var signalPipeOpen: Bool
    private var savedTermios: termios?
    private var isActive = false
    private var hasDrawnFrame = false
    private var pendingSignals: [Int32] = []

    init(
        signalPipe: SignalPipe,
        input: Int32 = STDIN_FILENO,
        output: Int32 = STDOUT_FILENO,
        frameOutput: ((String) -> Void)? = nil
    ) {
        self.input = input
        self.output = output
        self.signalPipe = signalPipe
        self.frameOutput = frameOutput
        outputIsTTY = isatty(output) == 1
        stdinOpen = isatty(input) == 1
        signalPipeOpen = signalPipe.readFD >= 0
    }

    var width: Int {
        var size = winsize()
        guard ioctl(output, TIOCGWINSZ, &size) == 0, size.ws_col > 0 else { return 80 }
        return Int(size.ws_col)
    }

    func now() -> UInt64 {
        clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
    }

    func begin() {
        guard !isActive else { return }
        if stdinOpen {
            var attributes = termios()
            if tcgetattr(input, &attributes) == 0 {
                savedTermios = attributes
                attributes.c_lflag &= ~tcflag_t(ICANON | ECHO)
                withUnsafeMutableBytes(of: &attributes.c_cc) { controlCharacters in
                    controlCharacters[Int(VMIN)] = 0
                    controlCharacters[Int(VTIME)] = 0
                }
                setTermios(attributes)
            }
        }
        if outputIsTTY {
            write("\u{1B}[?25l\u{1B}[?7l")
        }
        isActive = true
    }

    func draw(_ frame: String) {
        if let frameOutput {
            frameOutput(frame)
        } else if outputIsTTY {
            let lines = frame.split(separator: "\n", omittingEmptySubsequences: false)
            let body = lines.map { $0 + "\u{1B}[K" }.joined(separator: "\n")
            write("\u{1B}[H" + body + "\u{1B}[J")
            hasDrawnFrame = true
        } else {
            write(frame + "\n")
        }
    }

    func restore() {
        guard isActive else { return }
        if let savedTermios {
            setTermios(savedTermios)
            self.savedTermios = nil
        }
        if outputIsTTY {
            if hasDrawnFrame { write("\n") }
            write("\u{1B}[?7h\u{1B}[?25h\u{1B}[0m")
        }
        hasDrawnFrame = false
        isActive = false
    }

    func suspend() {
        restore()
        signalPipe.suspend()
        begin()
    }

    func nextEvent(deadline: UInt64) -> TerminalEvent {
        while true {
            var descriptors = [
                pollfd(fd: signalPipeOpen ? signalPipe.readFD : -1, events: Int16(POLLIN), revents: 0),
                pollfd(fd: stdinOpen ? input : -1, events: Int16(POLLIN), revents: 0)
            ]
            let timeout = pendingSignals.isEmpty ? pollTimeout(deadline: deadline) : 0
            let ready = poll(&descriptors, nfds_t(descriptors.count), timeout)
            let interrupted = ready == -1 && errno == EINTR
            let signalEvents = descriptors[0].revents
            let signalReadable = signalEvents & Int16(POLLIN) != 0
            if signalPipeOpen, signalReadable || interrupted {
                pendingSignals.append(contentsOf: signalPipe.drainPendingSignals())
            }
            // Darwin reports `POLLIN | POLLHUP` together. The pipe was drained above, so it can be dropped now.
            if signalEvents & Self.pollErrorEvents != 0 {
                signalPipeOpen = false
            }
            if let index = pendingSignals.firstIndex(where: SignalPipe.isTerminating) ?? pendingSignals.indices.first {
                return .signal(pendingSignals.remove(at: index))
            }

            if ready > 0, let key = readKey(events: descriptors[1].revents) {
                return .key(key)
            }
            if now() >= deadline || (ready < 0 && !interrupted) {
                return .deadline
            }
        }
    }

    private func pollTimeout(deadline: UInt64) -> Int32 {
        let current = now()
        guard current < deadline else { return 0 }
        let remaining = deadline - current
        let (milliseconds, fraction) = remaining.quotientAndRemainder(dividingBy: 1_000_000)
        return Int32(clamping: milliseconds + (fraction == 0 ? 0 : 1))
    }

    private func readKey(events: Int16) -> UInt8? {
        let inputFailed = events & Self.pollErrorEvents != 0
        guard events & Int16(POLLIN) != 0 else {
            if inputFailed { stdinOpen = false }
            return nil
        }
        var byte: UInt8 = 0
        let count = Darwin.read(input, &byte, 1)
        if count == 1 { return byte }
        if count < 0, errno == EINTR || errno == EAGAIN { return nil }
        if count < 0 || inputFailed { stdinOpen = false }
        return nil
    }

    private func setTermios(_ attributes: termios) {
        var attributes = attributes
        while tcsetattr(input, TCSANOW, &attributes) == -1, errno == EINTR {}
    }

    private func write(_ text: String) {
        var text = text
        text.withUTF8 { writeAll(UnsafeRawBufferPointer($0)) }
    }

    private func writeAll(_ bytes: UnsafeRawBufferPointer) {
        guard var pointer = bytes.baseAddress else { return }
        var remaining = bytes.count

        while remaining > 0 {
            let written = Darwin.write(output, pointer, remaining)
            if written > 0 {
                pointer += written
                remaining -= written
            } else if written == 0 || errno != EINTR {
                return
            }
        }
    }
}
