// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "ClaudeFilms",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "ClaudeFilms",
            path: "Sources/ClaudeFilms"
        )
    ]
)
