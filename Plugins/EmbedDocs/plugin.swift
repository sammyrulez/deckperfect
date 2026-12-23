import Foundation
import PackagePlugin

/// Embeds the documentation (README.md, AUTHORING.md and the pages of the user
/// guide, `docs/guide/NN-*.md`) in the `DeckPerfect` target as a generated
/// Swift file.
///
/// A build-tool plugin rather than a committed generated file: the documents
/// change on every feature branch, and a copy in the sources would conflict at
/// every merge or silently go stale. Rather than SwiftPM resources: the
/// Homebrew formula installs the executable alone, and a resource bundle next
/// to it would be lost.
@main
struct EmbedDocs: BuildToolPlugin {
    func createBuildCommands(context: PluginContext, target: Target) throws -> [Command] {
        let root = context.package.directory
        let guide = root.appending(["docs", "guide"])
        // The numbered pages only: the guide's README.md is its table of
        // contents, and would clash with the package README.
        let pages = ((try? FileManager.default.contentsOfDirectory(atPath: guide.string)) ?? [])
            .filter { $0.hasSuffix(".md") && $0.first?.isNumber == true }
            .sorted()
            .map { guide.appending($0) }
        let inputs = ["README.md", "AUTHORING.md"].map { root.appending($0) } + pages
        let output = context.pluginWorkDirectory.appending("EmbeddedDocumentation.swift")
        return [
            .buildCommand(displayName: "Embedding README.md, AUTHORING.md and the user guide",
                          executable: try context.tool(named: "DocsEmbedder").path,
                          arguments: [output.string] + inputs.map(\.string),
                          inputFiles: inputs,
                          outputFiles: [output]),
        ]
    }
}
