import XCTest
@testable import HeadroomCore

final class ProcessGuardTests: XCTestCase {
    func testSystemProcessesAreProtected() {
        XCTAssertTrue(ProcessGuard.isProtectedProcess(pid: 1, name: "launchd", bundleIdentifier: nil, uid: 0, currentUID: 501, selfPID: 999))
        XCTAssertTrue(ProcessGuard.isProtectedProcess(pid: 88, name: "custom", bundleIdentifier: nil, uid: 501, currentUID: 501, selfPID: 999))
        XCTAssertTrue(ProcessGuard.isProtectedProcess(pid: 999, name: "Headroom", bundleIdentifier: "com.infinition.Headroom", uid: 501, currentUID: 501, selfPID: 999))
        XCTAssertTrue(ProcessGuard.isProtectedProcess(pid: 220, name: "WindowServer", bundleIdentifier: nil, uid: 88, currentUID: 501, selfPID: 999))
        XCTAssertTrue(ProcessGuard.isProtectedProcess(pid: 410, name: "Finder", bundleIdentifier: "com.apple.finder", uid: 501, currentUID: 501, selfPID: 999))
        XCTAssertTrue(ProcessGuard.isProtectedProcess(pid: 512, name: "rootdaemon", bundleIdentifier: nil, uid: 0, currentUID: 501, selfPID: 999))
    }

    func testUserProcessesAreNotProtected() {
        XCTAssertFalse(ProcessGuard.isProtectedProcess(pid: 4120, name: "ollama", bundleIdentifier: nil, uid: 501, currentUID: 501, selfPID: 999))
        XCTAssertFalse(ProcessGuard.isProtectedProcess(pid: 3102, name: "Safari", bundleIdentifier: "com.apple.Safari", uid: 501, currentUID: 501, selfPID: 999))
    }

    func testLLMProcessDetection() {
        XCTAssertTrue(ProcessGuard.isLLMProcess(name: "ollama", bundleIdentifier: nil))
        XCTAssertTrue(ProcessGuard.isLLMProcess(name: "llama-server", bundleIdentifier: nil))
        XCTAssertTrue(ProcessGuard.isLLMProcess(name: "python3", bundleIdentifier: nil))
        XCTAssertTrue(ProcessGuard.isLLMProcess(name: "LM Studio", bundleIdentifier: "ai.elementlabs.lmstudio"))
        XCTAssertFalse(ProcessGuard.isLLMProcess(name: "Safari", bundleIdentifier: "com.apple.Safari"))
        XCTAssertFalse(ProcessGuard.isLLMProcess(name: "janitor", bundleIdentifier: nil))
    }
}
