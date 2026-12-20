// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ContourLabKit",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [
        .library(name: "ContourLabKit", targets: ["ContourLabKit"]),
        .executable(name: "contourlab-mcp", targets: ["contourlab-mcp"])
    ],
    dependencies: [
        .package(url: "https://github.com/modelcontextprotocol/swift-sdk.git", from: "1.0.0"),
        .package(url: "https://github.com/jpsim/Yams.git", from: "6.0.0")
    ],
    targets: [
        .target(name: "ContourLabKit"),
        // The MCP server: tool definitions come from docs/specs/contourlab-mcp.md (symlinked into Resources).
        .target(
            name: "ContourLabMCP",
            dependencies: [
                "ContourLabKit",
                .product(name: "MCP", package: "swift-sdk"),
                .product(name: "Yams", package: "Yams")
            ],
            resources: [.copy("Resources/contourlab-mcp.md")]
        ),
        .executableTarget(name: "contourlab-mcp", dependencies: ["ContourLabMCP"]),
        .testTarget(
            name: "ContourLabKitTests",
            dependencies: [
                "ContourLabKit",
                "ContourLabMCP",
                "contourlab-mcp",
                .product(name: "MCP", package: "swift-sdk")
            ],
            resources: [.copy("Resources")]
        )
    ]
)
