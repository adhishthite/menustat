import Darwin
import XCTest
@testable import MenuStatCLIKit

final class TerminalControlTests: XCTestCase {
    func testDrawsTTYFrameAndRestoresDisplayModes() throws {
        let (primary, secondary) = try makePTY()
        defer {
            close(primary)
            close(secondary)
        }
        let signalPipe = try SignalPipe()
        defer { signalPipe.close() }
        let terminal = TerminalControl(signalPipe: signalPipe, input: secondary, output: secondary)

        terminal.begin()
        terminal.draw("one\ntwo")
        terminal.restore()

        let expected = "\u{1B}[?25l\u{1B}[?7l\u{1B}[Hone\u{1B}[K\r\ntwo\u{1B}[K\u{1B}[J\r\n\u{1B}[?7h\u{1B}[?25h\u{1B}[0m"
        XCTAssertEqual(readOutput(from: primary, byteCount: expected.utf8.count), expected)

        terminal.begin()
        terminal.restore()
        let modesOnly = "\u{1B}[?25l\u{1B}[?7l\u{1B}[?7h\u{1B}[?25h\u{1B}[0m"
        XCTAssertEqual(readOutput(from: primary, byteCount: modesOnly.utf8.count), modesOnly)
    }

    func testNonTTYIgnoresPipeInputAndDrawsPlainOutput() throws {
        let (reader, writer) = try makePipe()
        defer {
            close(reader)
            close(writer)
        }
        let signalPipe = try SignalPipe()
        defer { signalPipe.close() }
        let terminal = TerminalControl(signalPipe: signalPipe, input: reader, output: writer)

        terminal.begin()
        terminal.draw("one\ntwo")
        XCTAssertEqual(terminal.width, 80)
        XCTAssertEqual(terminal.nextEvent(deadline: terminal.now()), .deadline)
        terminal.restore()
        XCTAssertEqual(readOutput(from: reader, byteCount: 8), "one\ntwo\n")
    }

    func testPseudoTerminalReadsKeyAtExpiredDeadlineAndRestoresTerminalFlags() throws {
        let (primary, secondary) = try makePTY()
        defer {
            close(primary)
            close(secondary)
        }
        let signalPipe = try SignalPipe()
        defer { signalPipe.close() }
        let terminal = TerminalControl(signalPipe: signalPipe, input: secondary, output: secondary)

        let modeFlags = tcflag_t(ICANON | ECHO)
        var attributes = termios()
        XCTAssertEqual(tcgetattr(secondary, &attributes), 0)
        attributes.c_lflag |= modeFlags
        XCTAssertEqual(tcsetattr(secondary, TCSANOW, &attributes), 0)
        terminal.begin()
        defer { terminal.restore() }
        terminal.begin()

        XCTAssertEqual(tcgetattr(secondary, &attributes), 0)
        XCTAssertEqual(attributes.c_lflag & modeFlags, 0)
        withUnsafeBytes(of: &attributes.c_cc) { controlCharacters in
            XCTAssertEqual(controlCharacters[Int(VMIN)], 0)
            XCTAssertEqual(controlCharacters[Int(VTIME)], 0)
        }
        var key = UInt8(ascii: "q")
        XCTAssertEqual(Darwin.write(primary, &key, 1), 1)
        XCTAssertEqual(terminal.nextEvent(deadline: terminal.now()), .key(key))

        terminal.restore()
        XCTAssertEqual(tcgetattr(secondary, &attributes), 0)
        XCTAssertEqual(attributes.c_lflag & modeFlags, modeFlags)
    }

    func testSignalsTakePriorityOverKeysAndExpiredDeadline() throws {
        let (primary, secondary) = try makePTY()
        defer {
            close(primary)
            close(secondary)
        }
        let signalPipe = try SignalPipe()
        defer { signalPipe.close() }
        let terminal = TerminalControl(signalPipe: signalPipe, input: secondary, output: secondary)
        terminal.begin()
        defer { terminal.restore() }

        var key = UInt8(ascii: "q")
        XCTAssertEqual(Darwin.write(primary, &key, 1), 1)
        XCTAssertEqual(raise(SIGWINCH), 0)
        XCTAssertEqual(raise(SIGINT), 0)
        XCTAssertEqual(terminal.nextEvent(deadline: terminal.now()), .signal(SIGINT))
        XCTAssertEqual(raise(SIGTERM), 0)
        XCTAssertEqual(terminal.nextEvent(deadline: terminal.now()), .signal(SIGTERM))
        XCTAssertEqual(terminal.nextEvent(deadline: terminal.now()), .signal(SIGWINCH))
        XCTAssertEqual(terminal.nextEvent(deadline: terminal.now()), .key(key))
        XCTAssertEqual(terminal.nextEvent(deadline: terminal.now()), .deadline)
    }

    func testPseudoTerminalHangupStopsWatchingInput() throws {
        let (primary, secondary) = try makePTY()
        let (replacementPrimary, replacementSecondary) = try makePTY()
        defer {
            close(secondary)
            close(replacementPrimary)
            close(replacementSecondary)
        }
        let signalPipe = try SignalPipe()
        defer { signalPipe.close() }
        let terminal = TerminalControl(signalPipe: signalPipe, input: secondary, output: -1)
        terminal.begin()
        close(primary)
        let deadline = terminal.now() + 15_000_000
        XCTAssertEqual(terminal.nextEvent(deadline: deadline), .deadline)
        XCTAssertGreaterThanOrEqual(terminal.now(), deadline)
        terminal.restore()

        XCTAssertEqual(dup2(replacementSecondary, secondary), secondary)
        let input = Array("q\n".utf8)
        XCTAssertEqual(Darwin.write(replacementPrimary, input, input.count), input.count)
        XCTAssertEqual(terminal.nextEvent(deadline: terminal.now() + 15_000_000), .deadline)
    }

    func testHangupDeliversBufferedKey() throws {
        let (primary, secondary) = try makePTY()
        defer {
            close(primary)
            close(secondary)
        }
        let signalPipe = try SignalPipe()
        defer { signalPipe.close() }
        let terminal = TerminalControl(signalPipe: signalPipe, input: secondary, output: -1)

        // A pipe retains buffered input when its writer closes. A Darwin PTY discards it.
        let (reader, writer) = try makePipe()
        defer { close(reader) }
        var key = UInt8(ascii: "q")
        XCTAssertEqual(Darwin.write(writer, &key, 1), 1)
        XCTAssertEqual(close(writer), 0)
        XCTAssertEqual(dup2(reader, secondary), secondary)

        var descriptor = pollfd(fd: secondary, events: Int16(POLLIN), revents: 0)
        XCTAssertEqual(poll(&descriptor, 1, 0), 1)
        let readableHangup = Int16(POLLIN | POLLHUP)
        XCTAssertEqual(descriptor.revents & readableHangup, readableHangup)
        XCTAssertEqual(terminal.nextEvent(deadline: terminal.now()), .key(key))
        XCTAssertEqual(terminal.nextEvent(deadline: terminal.now()), .deadline)
    }

    func testClosedSignalPipeWaitsForDeadlineWithoutSpinning() throws {
        let signalPipe = try SignalPipe()
        defer { signalPipe.close() }
        let terminal = TerminalControl(signalPipe: signalPipe, input: -1, output: -1)
        signalPipe.close()

        let wait: UInt64 = 100_000_000
        let deadline = terminal.now() + wait
        let cpuStart = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        let event = terminal.nextEvent(deadline: deadline)
        let cpuElapsed = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - cpuStart

        XCTAssertEqual(event, .deadline)
        XCTAssertGreaterThanOrEqual(terminal.now(), deadline)
        XCTAssertLessThan(cpuElapsed, wait / 2)
    }

    func testHungUpSignalPipeIsDroppedWithoutSpinning() throws {
        let signalPipe = try SignalPipe()
        defer { signalPipe.close() }
        let terminal = TerminalControl(signalPipe: signalPipe, input: -1, output: -1)

        // A pipe without a writer, at the read end of the signal pipe.
        let (reader, writer) = try makePipe()
        defer { close(reader) }
        XCTAssertEqual(close(writer), 0)
        XCTAssertEqual(dup2(reader, signalPipe.readFD), signalPipe.readFD)
        var descriptor = pollfd(fd: signalPipe.readFD, events: Int16(POLLIN), revents: 0)
        XCTAssertEqual(poll(&descriptor, 1, 0), 1)
        let readableHangup = Int16(POLLIN | POLLHUP)
        XCTAssertEqual(descriptor.revents & readableHangup, readableHangup, "Darwin reports both")

        let wait: UInt64 = 100_000_000
        let deadline = terminal.now() + wait
        let cpuStart = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        let event = terminal.nextEvent(deadline: deadline)
        let cpuElapsed = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - cpuStart

        XCTAssertEqual(event, .deadline)
        XCTAssertGreaterThanOrEqual(terminal.now(), deadline)
        XCTAssertLessThan(cpuElapsed, wait / 2)
    }

    private func makePTY() throws -> (primary: Int32, secondary: Int32) {
        var primary: Int32 = -1
        var secondary: Int32 = -1
        guard openpty(&primary, &secondary, nil, nil, nil) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        return (primary, secondary)
    }

    private func makePipe() throws -> (reader: Int32, writer: Int32) {
        var descriptors: [Int32] = [-1, -1]
        guard pipe(&descriptors) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        return (descriptors[0], descriptors[1])
    }

    private func readOutput(from reader: Int32, byteCount: Int) -> String {
        var output: [UInt8] = []
        while output.count < byteCount {
            var descriptor = pollfd(fd: reader, events: Int16(POLLIN), revents: 0)
            guard poll(&descriptor, 1, 100) == 1 else { break }
            var bytes = [UInt8](repeating: 0, count: 128)
            let count = Darwin.read(reader, &bytes, bytes.count)
            guard count > 0 else { break }
            output.append(contentsOf: bytes.prefix(count))
        }
        return String(bytes: output, encoding: .utf8) ?? ""
    }
}
