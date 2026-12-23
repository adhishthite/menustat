import XCTest
@testable import MenuStatCore

final class AppIdentityTests: XCTestCase {
    private func identity(_ path: String?, name: String? = nil) -> AppIdentity.Identity {
        AppIdentity.identity(pid: 42, path: path, processName: name)
    }

    private func assertApp(_ path: String, bundle: String, name: String, line: UInt = #line) {
        XCTAssertEqual(identity(path), AppIdentity.Identity(id: "app:\(bundle)", name: name, path: bundle), line: line)
    }

    func testNestedHelpersRollUpToTheOutermostApp() {
        assertApp(
            "/Applications/Dia.app/Contents/Frameworks/Dia Helper (Renderer).app/Contents/MacOS/Dia Helper (Renderer)",
            bundle: "/Applications/Dia.app",
            name: "Dia"
        )
        assertApp(
            "/Applications/T3 Code.app/Contents/Frameworks/T3 Code Helper.app/Contents/MacOS/T3 Code Helper",
            bundle: "/Applications/T3 Code.app",
            name: "T3 Code"
        )
        assertApp(
            "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Versions/1/Helpers/"
                + "Google Chrome Helper.app/Contents/MacOS/Google Chrome Helper",
            bundle: "/Applications/Google Chrome.app",
            name: "Google Chrome"
        )
    }

    func testExecutableDirectlyInsideABundle() {
        assertApp("/tmp/Foo.app/MyExe", bundle: "/tmp/Foo.app", name: "Foo")
        assertApp("/Applications/./Foo.app/Contents/MacOS/Foo", bundle: "/Applications/Foo.app", name: "Foo")
    }

    func testSameExecutableNameAtTwoPathsStaysSeparate() {
        let homebrew = identity("/opt/homebrew/bin/node")
        let local = identity("/usr/local/bin/node")

        XCTAssertEqual(homebrew.id, "exec:/opt/homebrew/bin/node")
        XCTAssertEqual(local.id, "exec:/usr/local/bin/node")
        XCTAssertEqual(homebrew.name, "node")
        XCTAssertEqual(local.name, "node")
        XCTAssertEqual(local.path, "/usr/local/bin/node")
    }

    func testFolderNamedLikeABundleIsNotAnApp() {
        XCTAssertEqual(identity("/Users/dev/my.app/src/tool").id, "exec:/Users/dev/my.app/src/tool")
        XCTAssertEqual(identity("/Users/dev/.app/tool").id, "exec:/Users/dev/.app/tool")
    }

    func testMissingPathUsesTheProcessName() {
        let expected = AppIdentity.Identity(id: "name:launchd", name: "launchd", path: nil)

        XCTAssertEqual(identity(nil, name: "launchd"), expected)
        XCTAssertEqual(identity("", name: "launchd"), expected)
    }

    func testMissingNameUsesThePID() {
        let expected = AppIdentity.Identity(id: "pid:42", name: "Process 42", path: nil)

        XCTAssertEqual(identity(nil), expected)
        XCTAssertEqual(identity("/", name: ""), expected)
    }
}
