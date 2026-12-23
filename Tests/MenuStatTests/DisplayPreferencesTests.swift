import XCTest
@testable import MenuStatApp

@MainActor
final class DisplayPreferencesTests: XCTestCase {
    func testDefaultsShowAllSectionsAndCPUInMenuBar() throws {
        let preferences = try DisplayPreferences(defaults: makeIsolatedDefaults())

        XCTAssertEqual(preferences.primaryMetric, .cpu)
        XCTAssertEqual(preferences.visibleSectionsInDisplayOrder(), MetricKind.allCases)
        XCTAssertEqual(preferences.refreshInterval, .balanced)
        XCTAssertEqual(preferences.topAppRows, .standard)
    }

    func testHidesSectionButKeepsAtLeastOneVisible() throws {
        let preferences = try DisplayPreferences(defaults: makeIsolatedDefaults())

        preferences.setVisible(false, for: .gpu)
        XCTAssertFalse(preferences.isVisible(.gpu))

        for section in MetricKind.allCases where section != .cpu {
            preferences.setVisible(false, for: section)
        }
        preferences.setVisible(false, for: .cpu)

        XCTAssertEqual(preferences.visibleSectionsInDisplayOrder(), [.cpu])
    }

    func testPersistsRefreshIntervalAndTopAppRows() throws {
        let defaults = try makeIsolatedDefaults()
        var preferences = DisplayPreferences(defaults: defaults)

        preferences.refreshInterval = .live
        preferences.topAppRows = .deep

        preferences = DisplayPreferences(defaults: defaults)
        XCTAssertEqual(preferences.refreshInterval, .live)
        XCTAssertEqual(preferences.topAppRows, .deep)
    }

    func testInvalidPersistedValuesFallBackToDefaults() throws {
        let defaults = try makeIsolatedDefaults()
        defaults.set("not-a-metric", forKey: "display.primaryMetric")
        defaults.set(["missing", "also-missing"], forKey: "display.visibleSections")
        defaults.set(2.5, forKey: "display.refreshInterval")
        defaults.set(99, forKey: "display.topAppRows")

        let preferences = DisplayPreferences(defaults: defaults)

        XCTAssertEqual(preferences.primaryMetric, .cpu)
        XCTAssertEqual(preferences.visibleSectionsInDisplayOrder(), MetricKind.allCases)
        XCTAssertEqual(preferences.refreshInterval, .balanced)
        XCTAssertEqual(preferences.topAppRows, .standard)
    }

    func testHidingPrimaryMetricMovesMenuBarMetricToFirstVisibleSection() throws {
        let preferences = try DisplayPreferences(defaults: makeIsolatedDefaults())
        preferences.setPrimaryMetric(.gpu)

        preferences.setVisible(false, for: .gpu)

        XCTAssertFalse(preferences.isVisible(.gpu))
        XCTAssertEqual(preferences.primaryMetric, .cpu)
    }

    func testHidingTheSelectedSectionSelectsTheMenuBarMetric() throws {
        let preferences = try DisplayPreferences(defaults: makeIsolatedDefaults())
        preferences.selectedSection = .gpu

        preferences.setVisible(false, for: .fans)
        XCTAssertEqual(preferences.selectedSection, .gpu)

        preferences.setVisible(false, for: .gpu)
        XCTAssertEqual(preferences.selectedSection, .cpu)

        // Hiding the menu bar metric moves both to the same visible section.
        preferences.setVisible(false, for: .cpu)
        XCTAssertEqual(preferences.selectedSection, .memory)
        XCTAssertTrue(preferences.isVisible(preferences.selectedSection))
    }

    func testChangesAreObservable() async throws {
        let preferences = try DisplayPreferences(defaults: makeIsolatedDefaults())
        let changed = expectation(description: "primary metric change")
        withObservationTracking {
            _ = preferences.primaryMetric
        } onChange: {
            changed.fulfill()
        }

        preferences.setPrimaryMetric(.gpu)

        await fulfillment(of: [changed], timeout: 1)
    }

    func testSelectingAHiddenMetricShowsItsSection() throws {
        let defaults = try makeIsolatedDefaults()
        let preferences = DisplayPreferences(defaults: defaults)
        preferences.setVisible(false, for: .fans)

        preferences.setPrimaryMetric(.fans)

        XCTAssertEqual(preferences.primaryMetric, .fans)
        XCTAssertTrue(preferences.isVisible(.fans))
        XCTAssertTrue(DisplayPreferences(defaults: defaults).isVisible(.fans))
    }

    func testRepairsASavedHiddenMenuBarMetric() throws {
        let defaults = try makeIsolatedDefaults()
        defaults.set("gpu", forKey: "display.primaryMetric")
        defaults.set(["cpu", "memory"], forKey: "display.visibleSections")

        let preferences = DisplayPreferences(defaults: defaults)

        XCTAssertEqual(preferences.primaryMetric, .gpu)
        XCTAssertEqual(preferences.visibleSectionsInDisplayOrder(), [.cpu, .memory, .gpu])
        XCTAssertEqual(Set(defaults.stringArray(forKey: "display.visibleSections") ?? []), ["cpu", "memory", "gpu"])
    }

    func testSelectedSectionIsNotPersisted() throws {
        let defaults = try makeIsolatedDefaults()
        DisplayPreferences(defaults: defaults).selectedSection = .fans

        XCTAssertEqual(DisplayPreferences(defaults: defaults).selectedSection, .cpu)
    }

    func testSelectedSectionStartsOnTheMenuBarMetricWhenCPUIsHidden() throws {
        let defaults = try makeIsolatedDefaults()
        defaults.set("gpu", forKey: "display.primaryMetric")
        defaults.set(["memory", "gpu"], forKey: "display.visibleSections")

        let preferences = DisplayPreferences(defaults: defaults)

        XCTAssertFalse(preferences.isVisible(.cpu))
        XCTAssertEqual(preferences.selectedSection, .gpu)
    }

    /// The default menu bar metric is CPU, so a saved state without it has to be repaired first.
    func testSelectedSectionIsVisibleWhenNoMenuBarMetricWasSaved() throws {
        let defaults = try makeIsolatedDefaults()
        defaults.set(["memory"], forKey: "display.visibleSections")

        let preferences = DisplayPreferences(defaults: defaults)

        XCTAssertEqual(preferences.selectedSection, preferences.primaryMetric)
        XCTAssertTrue(preferences.isVisible(preferences.selectedSection))
    }

    func testVisibleSectionsStayInDisplayOrderAfterPersistence() throws {
        let defaults = try makeIsolatedDefaults()
        defaults.set(["fans", "cpu", "memory"], forKey: "display.visibleSections")

        let preferences = DisplayPreferences(defaults: defaults)

        XCTAssertEqual(preferences.visibleSectionsInDisplayOrder(), [.cpu, .memory, .fans])
    }
}
