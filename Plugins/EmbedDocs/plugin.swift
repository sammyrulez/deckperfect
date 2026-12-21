import PackagePlugin

/// Embeds the documentation of the package root (README.md, AUTHORING.md) in
/// the `DeckPerfect` target as a generated Swift file.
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
        let inputs = ["README.md", "AUTHORING.md"].map { root.appending($0) }
        let output = context.pluginWorkDirectory.appending("EmbeddedDocumentation.swift")
        return [
            .buildCommand(displayName: "Embedding README.md and AUTHORING.md",
                          executable: try context.tool(named: "DocsEmbedder").path,
                          arguments: [output.string] + inputs.map(\.string),
                          inputFiles: inputs,
                          outputFiles: [output]),
        ]
    }
}
