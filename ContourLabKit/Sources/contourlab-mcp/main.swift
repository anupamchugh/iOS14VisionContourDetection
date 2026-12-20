import ContourLabMCP
import Foundation

do {
    try await ContourLabServer.bundled().run()
} catch {
    FileHandle.standardError.write(Data("contourlab-mcp: \(error)\n".utf8))
    exit(1)
}
