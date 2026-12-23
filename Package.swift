// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "deckperfect",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "deckperfect", targets: ["DeckPerfectCLI"]),
        .executable(name: "deckperfect-tests", targets: ["DeckPerfectTests"]),
        .library(name: "DeckPerfect", targets: ["DeckPerfect"]),
    ],
    targets: [
        // README.md, AUTHORING.md and the user guide become Swift string constants at build
        // time, for the documentation tools of `deckperfect --mcp`: the binary
        // carries them, nothing has to be installed next to it.
        .executableTarget(name: "DocsEmbedder", path: "Sources/DocsEmbedder"),
        .plugin(name: "EmbedDocs", capability: .buildTool(), dependencies: ["DocsEmbedder"]),
        .target(name: "DeckPerfect", plugins: ["EmbedDocs"]),
        .executableTarget(name: "DeckPerfectCLI", dependencies: ["DeckPerfect"]),
        .executableTarget(name: "DeckPerfectTests", dependencies: ["DeckPerfect"]),
    ]
)
