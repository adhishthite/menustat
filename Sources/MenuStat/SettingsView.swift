import SwiftUI

/// The content of the settings popover.
struct SettingsView: View {
    static let width: CGFloat = 320

    @Bindable var preferences: DisplayPreferences
    let launchAtLogin: LaunchAtLoginController

    private var hasOneVisibleSection: Bool {
        preferences.visibleSections.count == 1
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            pickers

            Divider()

            visibleSections

            Divider()

            launchAtLoginControls

            Divider()

            Button("Quit MenuStat") { NSApp.terminate(nil) }
                .keyboardShortcut("q", modifiers: .command)
        }
        .font(.system(size: 13))
        .foregroundStyle(Theme.textPrimary)
        .padding(16)
        .frame(width: Self.width, alignment: .leading)
        .background(Theme.canvas)
        .onAppear { launchAtLogin.refresh() }
    }

    /// A grid, so the labels and the popups each share one leading edge.
    private var pickers: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
            pickerRow(
                "Menu-bar metric",
                selection: Binding(get: { preferences.primaryMetric }, set: { preferences.setPrimaryMetric($0) })
            ) {
                ForEach(MetricKind.allCases) { metric in
                    Text(metric.title).tag(metric)
                }
            }
            pickerRow("Refresh interval", selection: $preferences.refreshInterval) {
                ForEach(RefreshInterval.allCases) { interval in
                    Text(interval.title).tag(interval)
                }
            }
            pickerRow("Top-app rows", selection: $preferences.topAppRows) {
                ForEach(TopAppRowCount.allCases) { rows in
                    Text(rows.title).tag(rows)
                }
            }
        }
    }

    /// The visible label is hidden from VoiceOver, because the picker carries the same label.
    private func pickerRow(
        _ title: String, selection: Binding<some Hashable>, @ViewBuilder options: () -> some View
    ) -> some View {
        GridRow {
            Text(title)
                .accessibilityHidden(true)
            Picker(title, selection: selection, content: options)
                .labelsHidden()
                .accessibilityLabel(title)
        }
    }

    private var visibleSections: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Visible sections")
                .font(.system(size: 12, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], spacing: 6) {
                ForEach(MetricKind.allCases) { metric in
                    Toggle(metric.title, isOn: Binding(
                        get: { preferences.isVisible(metric) },
                        set: { preferences.setVisible($0, for: metric) }
                    ))
                    .toggleStyle(.checkbox)
                    .disabled(hasOneVisibleSection && preferences.isVisible(metric))
                }
            }
            if hasOneVisibleSection {
                Text("At least one section stays visible.")
                    .captionStyle()
            }
        }
    }

    private var launchAtLoginControls: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Launch at Login", isOn: Binding(
                get: { launchAtLogin.isRegistered },
                set: { launchAtLogin.setRegistered($0) }
            ))
            .toggleStyle(.checkbox)
            if let error = launchAtLogin.errorMessage {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.critical)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if launchAtLogin.needsApproval {
                Text("Approve MenuStat in Login Items to finish.")
                    .captionStyle()
                Button("Open Login Items") { launchAtLogin.openLoginItems() }
            }
        }
    }
}
