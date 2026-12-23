import MenuStatCore
import SwiftUI

/// Created once for each panel open. It reads the store, so new samples update the same view tree.
struct MenuStatPanelRoot: View {
    let store: MenuStatStore
    let launchAtLogin: LaunchAtLoginController

    var body: some View {
        MenuStatPanelView(
            snapshot: store.snapshot,
            histories: MetricHistories(
                cpu: store.cpuHistory.elements,
                memory: store.memoryHistory.elements,
                gpu: store.gpuHistory.elements
            ),
            preferences: store.preferences,
            launchAtLogin: launchAtLogin
        )
    }
}

/// Fills the frame that `PanelLayout` gives the window.
struct MenuStatPanelView: View {
    let snapshot: SystemSnapshot
    var histories = MetricHistories()
    @Bindable var preferences: DisplayPreferences
    let launchAtLogin: LaunchAtLoginController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 10) {
            HeaderRow(snapshot: snapshot, preferences: preferences, launchAtLogin: launchAtLogin)
            MetricStrip(snapshot: snapshot, preferences: preferences)
            ZStack {
                ScrollView {
                    DetailView(
                        section: preferences.selectedSection,
                        snapshot: snapshot,
                        histories: histories,
                        topAppRows: preferences.topAppRows.rawValue
                    )
                }
                .scrollIndicators(.automatic)
                // A new section starts at the top.
                .id(preferences.selectedSection)
                .transition(.opacity)
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.15), value: preferences.selectedSection)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.canvas)
        .clipShape(.rect(cornerRadius: Theme.panelRadius))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.panelRadius)
                .strokeBorder(Theme.line, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .onChange(of: preferences.visibleSections, initial: true) {
            if !preferences.isVisible(preferences.selectedSection) {
                preferences.selectedSection = preferences.visibleSectionsInDisplayOrder().first ?? .cpu
            }
        }
    }
}

extension SystemSnapshot {
    /// The time of the newest metric that holds a value. A failed read is not a sample, and `updatedAt`
    /// of the snapshot also moves when every reading is old.
    var newestReadingDate: Date? {
        func date(_ metric: Metric<some Sendable>) -> Date? {
            metric.value == nil ? nil : metric.updatedAt
        }
        let dates = [date(cpu), date(memory), date(pressure), date(gpu), date(fans), date(apps), date(uptime)]
        return dates.compactMap(\.self).max()
    }
}

// MARK: - Header

private struct HeaderRow: View {
    let snapshot: SystemSnapshot
    let preferences: DisplayPreferences
    let launchAtLogin: LaunchAtLoginController
    @State private var showsSettings = false

    private var subtitle: String {
        let interval = preferences.refreshInterval
        let uptime = snapshot.uptime.value?.sinceBoot.uptimeShortString ?? "--"
        return "Every \(interval.shortTitle) · \(interval.modeName) · Up \(uptime)"
    }

    private var lastSample: String {
        guard let newest = snapshot.newestReadingDate else { return "No sample yet" }
        return "Sampled \(newest.formatted(date: .omitted, time: .standard))"
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(snapshot.chip.name ?? "Apple Silicon")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text(subtitle)
                    .captionStyle()
                    .monospacedDigit()
            }
            .lineLimit(1)
            Spacer()
            Text(lastSample)
                .captionStyle()
                .monospacedDigit()
            Button {
                showsSettings.toggle()
            } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.bordered)
            .keyboardShortcut(",", modifiers: .command)
            .help("Settings (⌘,)")
            .accessibilityLabel("Settings")
            .popover(isPresented: $showsSettings, arrowEdge: .bottom) {
                SettingsView(preferences: preferences, launchAtLogin: launchAtLogin)
                    .presentationBackground(Theme.canvas)
            }
        }
    }
}

// MARK: - Metric strip

private struct MetricStrip: View {
    let snapshot: SystemSnapshot
    let preferences: DisplayPreferences

    var body: some View {
        HStack(spacing: 8) {
            ForEach(preferences.visibleSectionsInDisplayOrder()) { section in
                MetricTile(section: section, snapshot: snapshot, isSelected: preferences.selectedSection == section) {
                    preferences.selectedSection = section
                }
            }
        }
    }
}

private struct MetricTile: View {
    let section: MetricKind
    let snapshot: SystemSnapshot
    let isSelected: Bool
    let select: () -> Void

    /// ⌘1 to ⌘5 follow the fixed metric order, so a key keeps its meaning when sections are hidden.
    private var shortcutNumber: Int {
        (MetricKind.allCases.firstIndex(of: section) ?? 0) + 1
    }

    var body: some View {
        let tint = section.tint(snapshot)
        let value = section.tileValue(snapshot)
        let caption = section.tileCaption(snapshot)
        Button(action: select) {
            VStack(alignment: .leading, spacing: 5) {
                Text(section.title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(isSelected ? tint : Theme.textSecondary)
                Text(value)
                    .font(.system(size: 20, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textPrimary)
                ValueBar(value: section.progress(snapshot), tint: tint)
                Text(caption)
                    .captionStyle()
                    .monospacedDigit()
            }
            .lineLimit(1)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isSelected ? Theme.selected : Theme.card, in: .rect(cornerRadius: Theme.cardRadius))
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: Theme.cardRadius)
                        .strokeBorder(tint, lineWidth: 1.5)
                }
            }
            .contentShape(.rect(cornerRadius: Theme.cardRadius))
        }
        .buttonStyle(.plain)
        .keyboardShortcut(KeyEquivalent(Character("\(shortcutNumber)")), modifiers: .command)
        .help("\(section.help) (⌘\(shortcutNumber))")
        .accessibilityLabel(section.title)
        .accessibilityValue("\(value), \(caption)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
