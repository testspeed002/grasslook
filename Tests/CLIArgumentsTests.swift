import XCTest
@testable import Grasslook

final class CLIArgumentsTests: XCTestCase {
    func testParsesEqualsSyntax() {
        let args = ["Grasslook", "--config-path=/tmp/custom-config.json"]
        XCTAssertEqual(
            CLIArguments.value(for: "--config-path", in: args),
            "/tmp/custom-config.json"
        )
        XCTAssertEqual(
            CLIArguments.value(for: "config-path", in: args),
            "/tmp/custom-config.json"
        )
    }

    func testParsesSeparateValueSyntax() {
        let args = ["Grasslook", "--config-path", "/tmp/custom-config.json", "--open-settings"]
        XCTAssertEqual(
            CLIArguments.value(for: "--config-path", in: args),
            "/tmp/custom-config.json"
        )
    }

    func testDoesNotConsumeFollowingLongFlagAsValue() {
        let args = ["Grasslook", "--config-path", "--open-settings"]
        XCTAssertNil(CLIArguments.value(for: "--config-path", in: args))
    }

    func testReturnsNilWhenFlagIsMissingOrEmpty() {
        XCTAssertNil(CLIArguments.value(for: "--config-path", in: ["Grasslook"]))
        XCTAssertNil(CLIArguments.value(for: "--config-path", in: ["Grasslook", "--config-path"]))
        XCTAssertNil(CLIArguments.value(for: "--config-path", in: ["Grasslook", "--config-path=   "]))
    }
}
