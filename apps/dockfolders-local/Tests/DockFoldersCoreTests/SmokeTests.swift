import Testing
@testable import DockFoldersCore

@Test func buildInfo() {
    #expect(DockFoldersBuildInfo.appName == "DockFoldersLocal")
    #expect(!DockFoldersBuildInfo.version.isEmpty)
}
