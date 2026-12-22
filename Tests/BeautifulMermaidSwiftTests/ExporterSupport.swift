import Foundation

/// Where the exporters read and write. Without environment variables they use the sample diagrams in
/// this repository and a temporary folder, so a plain `swift test` checks that every sample renders and
/// leaves no files in the repository.
enum ExporterPaths {
    static let repository = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let samplesDirectory = repository.appendingPathComponent("Examples/MermaidPlayground/Resources").path

    static func temporaryDirectory(_ name: String) -> String {
        FileManager.default.temporaryDirectory.appendingPathComponent("beautiful-mermaid/\(name)").path
    }
}
