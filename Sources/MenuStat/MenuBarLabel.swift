import AppKit
import MenuStatCore

/// The status item icon and compact reading. Uses monospaced digits so values of the same digit count do not jitter.
enum MenuBarLabel {
    static var font: NSFont {
        NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium)
    }

    static func symbolName(for metric: MetricKind) -> String {
        switch metric {
        case .cpu: "cpu"
        case .memory: "memorychip"
        case .gpu: "square.stack.3d.up"
        case .pressure: "gauge.with.needle"
        case .fans: "fanblades"
        }
    }

    static func symbolImage(for metric: MetricKind) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
        let image = NSImage(systemSymbolName: symbolName(for: metric), accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        image?.isTemplate = true
        return image
    }

    static func title(for metric: MetricKind, snapshot: SystemSnapshot) -> String {
        reading(for: metric, snapshot: snapshot) ?? "--"
    }

    /// For the tooltip and VoiceOver, in full words.
    static func spoken(for metric: MetricKind, snapshot: SystemSnapshot) -> String {
        let text = switch metric {
        case .cpu: snapshot.cpu.value.map { "CPU \($0.total.percentString)" }
        case .memory: snapshot.memory.value.map { "Memory \($0.usedPercent.percentString)" }
        case .gpu: snapshot.gpu.value?.utilization.map { "GPU \($0.percentString)" }
        case .pressure: snapshot.pressure.value.map { "Memory pressure \($0.title)" }
        case .fans: snapshot.fans.value.map { "Fastest fan \($0.fastestRPM.formatted()) RPM" }
        }
        if let text { return "MenuStat: \(text)" }

        let name = metric == .pressure ? "Memory pressure" : metric.title
        return "MenuStat: \(name) \(metric.isWarming(snapshot) ? "warming up" : "unavailable")"
    }

    static func fanSpeed(_ rpm: Int) -> String {
        rpm < 1000 ? "\(rpm)" : String(format: "%.1fk", Double(rpm) / 1000)
    }

    private static func reading(for metric: MetricKind, snapshot: SystemSnapshot) -> String? {
        switch metric {
        case .cpu: snapshot.cpu.value?.total.percentString
        case .memory: snapshot.memory.value?.usedPercent.percentString
        case .gpu: snapshot.gpu.value?.utilization?.percentString
        case .pressure: snapshot.pressure.value?.compactTitle
        case .fans: snapshot.fans.value.map { fanSpeed($0.fastestRPM) }
        }
    }
}
