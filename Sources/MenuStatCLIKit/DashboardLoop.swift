import Darwin
import MenuStatCore

struct DashboardLoop {
    static let warmupNanoseconds: UInt64 = 250_000_000

    let console: any DashboardConsole
    let intervalNanoseconds: UInt64
    let prime: () -> Void
    let sample: () -> SystemSnapshot
    let render: (SystemSnapshot, Int) -> String

    func run() -> Int32? {
        console.begin()
        prime()
        var deadline = console.now() + Self.warmupNanoseconds
        var lastSnapshot: SystemSnapshot?

        while true {
            switch console.nextEvent(deadline: deadline) {
            case .key(UInt8(ascii: "q")), .key(UInt8(ascii: "Q")):
                return nil
            case let .signal(signal) where SignalPipe.isTerminating(signal):
                return signal
            case .signal(SIGWINCH):
                if let lastSnapshot {
                    console.draw(render(lastSnapshot, console.width))
                }
            case .signal(SIGTSTP):
                console.suspend()
                prime()
                deadline = console.now() + Self.warmupNanoseconds
            case .deadline:
                let snapshot = sample()
                lastSnapshot = snapshot
                console.draw(render(snapshot, console.width))
                let elapsed = max(deadline, console.now()) - deadline
                deadline += (elapsed / intervalNanoseconds + 1) * intervalNanoseconds
            default:
                break
            }
        }
    }
}
