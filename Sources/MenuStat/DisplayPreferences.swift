import Foundation
import Observation

enum MetricKind: String, CaseIterable, Identifiable {
    case cpu
    case memory
    case gpu
    case pressure
    case fans

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .cpu: "CPU"
        case .memory: "Memory"
        case .gpu: "GPU"
        case .pressure: "Pressure"
        case .fans: "Fans"
        }
    }
}

enum RefreshInterval: Double, CaseIterable, Identifiable {
    case live = 1
    case balanced = 5
    case quiet = 30

    var id: Double {
        rawValue
    }

    var shortTitle: String {
        "\(Int(rawValue))s"
    }

    var modeName: String {
        switch self {
        case .live: "Live"
        case .balanced: "Balanced"
        case .quiet: "Quiet"
        }
    }

    var title: String {
        "\(modeName) · \(shortTitle)"
    }
}

enum TopAppRowCount: Int, CaseIterable, Identifiable {
    case compact = 5
    case standard = 8
    case deep = 12

    var id: Int {
        rawValue
    }

    var shortTitle: String {
        "\(rawValue)"
    }

    var title: String {
        "\(rawValue) Rows"
    }
}

@MainActor
@Observable
final class DisplayPreferences {
    static let shared = DisplayPreferences()

    private static let primaryMetricKey = "display.primaryMetric"
    private static let visibleSectionsKey = "display.visibleSections"
    private static let refreshIntervalKey = "display.refreshInterval"
    private static let topAppRowsKey = "display.topAppRows"
    private static let defaultPrimaryMetric: MetricKind = .cpu
    private static let defaultVisibleSections: Set<MetricKind> = [.cpu, .memory, .gpu, .pressure, .fans]
    private static let defaultRefreshInterval: RefreshInterval = .balanced
    private static let defaultTopAppRows: TopAppRowCount = .standard

    /// The menu bar metric. It is always a visible section.
    private(set) var primaryMetric: MetricKind {
        didSet {
            defaults.set(primaryMetric.rawValue, forKey: Self.primaryMetricKey)
        }
    }

    private(set) var visibleSections: Set<MetricKind> {
        didSet {
            let rawValues = visibleSections.map(\.rawValue)
            defaults.set(rawValues, forKey: Self.visibleSectionsKey)
        }
    }

    var refreshInterval: RefreshInterval {
        didSet {
            defaults.set(refreshInterval.rawValue, forKey: Self.refreshIntervalKey)
        }
    }

    var topAppRows: TopAppRowCount {
        didSet {
            defaults.set(topAppRows.rawValue, forKey: Self.topAppRowsKey)
        }
    }

    /// The open detail section. Not persisted. It lives here because the panel view is rebuilt on every open.
    /// It starts on the menu bar metric, which is always visible.
    var selectedSection: MetricKind

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        let savedPrimary = defaults.string(forKey: Self.primaryMetricKey).flatMap(MetricKind.init(rawValue:))
        let primary = savedPrimary ?? Self.defaultPrimaryMetric
        primaryMetric = primary
        selectedSection = primary

        if let rawSections = defaults.array(forKey: Self.visibleSectionsKey) as? [String] {
            let sections = Set(rawSections.compactMap(MetricKind.init(rawValue:)))
            visibleSections = sections.isEmpty ? Self.defaultVisibleSections : sections
        } else {
            visibleSections = Self.defaultVisibleSections
        }

        let savedInterval = defaults.double(forKey: Self.refreshIntervalKey)
        refreshInterval = RefreshInterval(rawValue: savedInterval) ?? Self.defaultRefreshInterval

        let savedRows = defaults.integer(forKey: Self.topAppRowsKey)
        topAppRows = TopAppRowCount(rawValue: savedRows) ?? Self.defaultTopAppRows

        // Earlier versions could save a hidden menu bar metric. Property observers do not run here.
        if !visibleSections.contains(primaryMetric) {
            visibleSections.insert(primaryMetric)
            defaults.set(visibleSections.map(\.rawValue), forKey: Self.visibleSectionsKey)
        }
    }

    /// Also shows the metric's section, if it is hidden.
    func setPrimaryMetric(_ metric: MetricKind) {
        visibleSections.insert(metric)
        primaryMetric = metric
    }

    func isVisible(_ section: MetricKind) -> Bool {
        visibleSections.contains(section)
    }

    func setVisible(_ visible: Bool, for section: MetricKind) {
        if visible {
            visibleSections.insert(section)
            return
        }

        guard visibleSections.count > 1 else { return }
        visibleSections.remove(section)
        if primaryMetric == section {
            primaryMetric = visibleSections.sortedByDisplayOrder.first ?? .cpu
        }
        // The next open of the panel must not flash the hidden section.
        if selectedSection == section {
            selectedSection = primaryMetric
        }
    }

    func visibleSectionsInDisplayOrder() -> [MetricKind] {
        visibleSections.sortedByDisplayOrder
    }
}

extension Set<MetricKind> {
    var sortedByDisplayOrder: [MetricKind] {
        MetricKind.allCases.filter { contains($0) }
    }
}
