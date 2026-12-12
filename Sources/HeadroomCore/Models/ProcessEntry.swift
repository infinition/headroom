import Foundation

public struct ProcessEntry: Identifiable, Sendable, Equatable {
    public let pid: Int32
    public let name: String
    public let bundleIdentifier: String?
    public let memoryBytes: UInt64
    public let isLLMRelated: Bool
    public let isProtected: Bool
    public let isGUIApp: Bool
    public let uid: UInt32

    public var id: Int32 { pid }

    public init(
        pid: Int32,
        name: String,
        bundleIdentifier: String?,
        memoryBytes: UInt64,
        isLLMRelated: Bool,
        isProtected: Bool,
        isGUIApp: Bool,
        uid: UInt32
    ) {
        self.pid = pid
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.memoryBytes = memoryBytes
        self.isLLMRelated = isLLMRelated
        self.isProtected = isProtected
        self.isGUIApp = isGUIApp
        self.uid = uid
    }
}
