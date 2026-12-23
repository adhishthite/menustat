import Foundation

public extension Double {
    var percentString: String {
        formatted(.percent.precision(.fractionLength(0)))
    }
}

public extension TimeInterval {
    var uptimeShortString: String {
        guard let seconds = Int(exactly: rounded(.down)), seconds >= 0 else { return "--" }
        let days = seconds / 86400
        let hours = (seconds % 86400) / 3600
        let minutes = (seconds % 3600) / 60

        if days > 0 {
            return "\(days)d \(String(format: "%02dh", hours))"
        }
        if hours > 0 {
            return "\(hours)h \(String(format: "%02dm", minutes))"
        }
        return "\(max(1, minutes))m"
    }

    var uptimeDetailString: String {
        guard let seconds = Int(exactly: rounded(.down)), seconds >= 0 else { return "--" }
        let days = seconds / 86400
        let hours = (seconds % 86400) / 3600
        let minutes = (seconds % 3600) / 60

        if days > 0 {
            return "\(days)d \(hours)h \(String(format: "%02dm", minutes))"
        }
        if hours > 0 {
            return "\(hours)h \(String(format: "%02dm", minutes))"
        }
        return "\(max(1, minutes))m"
    }
}

public extension UInt64 {
    var formattedBytes: String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: self), countStyle: .memory)
    }
}
