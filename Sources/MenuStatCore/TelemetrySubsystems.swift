/// The parts of a `SystemSnapshot` that can be read on their own.
public struct TelemetrySubsystems: OptionSet, Sendable {
    public let rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    public static let cpu = TelemetrySubsystems(rawValue: 1 << 0)
    public static let memory = TelemetrySubsystems(rawValue: 1 << 1)
    public static let pressure = TelemetrySubsystems(rawValue: 1 << 2)
    public static let gpu = TelemetrySubsystems(rawValue: 1 << 3)
    public static let fans = TelemetrySubsystems(rawValue: 1 << 4)
    public static let apps = TelemetrySubsystems(rawValue: 1 << 5)
    public static let uptime = TelemetrySubsystems(rawValue: 1 << 6)

    public static let all: TelemetrySubsystems = [.cpu, .memory, .pressure, .gpu, .fans, .apps, .uptime]
    /// These need two reads, so they need a baseline before the first value.
    public static let deltaBased: TelemetrySubsystems = [.cpu, .apps]
}
