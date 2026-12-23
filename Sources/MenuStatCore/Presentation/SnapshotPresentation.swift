import Foundation

public extension Metric {
    func displayValue(_ format: (Value) -> String?) -> String {
        switch state {
        case .warming: "Warming up"
        case let .available(value): format(value) ?? "--"
        case .unavailable: "--"
        }
    }
}

public extension AppUsage {
    var cpuDisplay: String {
        cpuPercent.map { ($0 / 100).percentString } ?? "--"
    }

    var impactDisplay: String {
        impactScore?.formatted(.number.precision(.fractionLength(0...1))) ?? "--"
    }
}

public extension ProcessVisibility {
    var disclosure: String {
        switch scope {
        case .allProcesses: "All processes: \(totalProcessCount)"
        case .currentUser: "Current user only: \(accessibleProcessCount) of \(totalProcessCount) processes"
        }
    }
}

public extension MemoryPressure {
    /// User-facing ordinal. The kernel uses bit flags instead.
    var level: Int {
        switch self {
        case .normal: 1
        case .warning: 2
        case .critical: 3
        }
    }

    var title: String {
        switch self {
        case .normal: "Normal"
        case .warning: "Warning"
        case .critical: "Critical"
        }
    }
}

public extension FanActivity {
    var title: String {
        switch self {
        case .stopped: "Off"
        case .atMinimum: "Minimum"
        case .spinning: "Spinning"
        }
    }
}

public extension FanSnapshot {
    var statusTitle: String {
        if fans.contains(where: { $0.activity == .spinning }) { return "Cooling" }
        return isMoving ? FanActivity.atMinimum.title : FanActivity.stopped.title
    }

    var rpmText: String {
        guard !fans.isEmpty else { return "--" }
        return fans.map { String($0.rpm) }.joined(separator: " / ") + " RPM"
    }

    var rangeText: String {
        let known = fans.filter { $0.rangePercent != nil }
        guard let minimum = known.compactMap(\.minimumRPM).min(),
              let maximum = known.compactMap(\.maximumRPM).max() else { return "--" }
        return "\(minimum)-\(maximum) RPM"
    }
}
