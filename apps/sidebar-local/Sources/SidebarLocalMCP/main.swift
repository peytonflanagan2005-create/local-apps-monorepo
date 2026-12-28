import Foundation
import SidebarCore

@main
struct SidebarLocalMCPMain {
    static func main() {
        let args = CommandLine.arguments
        if args.contains("--version") {
            print("sidebar-local-mcp 1.0.0")
            return
        }
        if args.contains("--help") || args.contains("-h") {
            print("""
            Usage:
              SidebarLocalMCP                  Serve MCP over stdio (JSON-RPC 2.0)
              SidebarLocalMCP --http [options] Serve MCP over Streamable HTTP on 127.0.0.1

            Options:
              --port <number>   HTTP port (default 8765)
              --token <secret>  Secret path token (/mcp/<secret>)
              --version         Print version
            """)
            return
        }

        let store = MainActor.assumeIsolated { SidebarStore() }
        let server = MainActor.assumeIsolated { MCPServer(store: store) }

        if args.contains("--http") {
            var port: UInt16 = 8765
            var token: String?
            if let idx = args.firstIndex(of: "--port"), idx + 1 < args.count, let p = UInt16(args[idx + 1]) {
                port = p
            }
            if let idx = args.firstIndex(of: "--token"), idx + 1 < args.count {
                token = args[idx + 1]
            }
            do {
                let actualToken = try MainActor.assumeIsolated { () -> String in
                    try server.startHTTP(port: port, token: token)
                    return server.secretToken
                }
                FileHandle.standardError.write(Data("SidebarLocalMCP serving at http://127.0.0.1:\(port)/mcp/\(actualToken)\n".utf8))
                RunLoop.main.run()
            } catch {
                FileHandle.standardError.write(Data("Failed to start HTTP MCP server: \(error.localizedDescription)\n".utf8))
                exit(1)
            }
            return
        }

        // Stdio JSON-RPC loop
        while let line = readLine(strippingNewline: true) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            guard let data = trimmed.data(using: .utf8) else { continue }
            let response = MainActor.assumeIsolated { server.handleJSONRPCData(data) }
            if let text = String(data: response, encoding: .utf8) {
                print(text)
                fflush(stdout)
            }
        }
    }
}
