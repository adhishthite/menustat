import Foundation
import XCTest

@MainActor
extension XCTestCase {
    func makeIsolatedDefaults() throws -> UserDefaults {
        let fileManager = FileManager.default
        let directory = fileManager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        // An absolute suite path keeps preference files inside this test's directory.
        let suiteName = directory.appendingPathComponent("prefs").path
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))

        addTeardownBlock {
            defaults.removePersistentDomain(forName: suiteName)
            try fileManager.removeItem(at: directory)
        }
        return defaults
    }
}
