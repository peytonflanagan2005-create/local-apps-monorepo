import AppKit
import Foundation
import SidebarCore

@MainActor
enum ScriptingBridgeRegistry {
    static weak var coordinator: BarCoordinator?
}

@objc(ListScreensScriptCommand)
final class ListScreensScriptCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        MainActor.assumeIsolated {
            let store = ScriptingBridgeRegistry.coordinator?.store
            guard store?.state.settings.allowScripting == true else {
                return "{\"error\":\"Scripting is disabled in SidebarLocal Settings\"}"
            }
            let payload = NSScreen.screens.map { s -> [String: Any] in
                [
                    "id": s.displayIDString,
                    "name": s.localizedName,
                    "isMain": s == NSScreen.main,
                    "frame": [
                        "x": s.frame.origin.x,
                        "y": s.frame.origin.y,
                        "width": s.frame.width,
                        "height": s.frame.height
                    ]
                ]
            }
            let data = (try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted])) ?? Data("[]".utf8)
            return String(data: data, encoding: .utf8) ?? "[]"
        }
    }
}

@objc(SearchSettingsScriptCommand)
final class SearchSettingsScriptCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        let query = directParameter as? String
        let category = evaluatedArguments?["category"] as? String
        return ScriptingJSONDispatcher.callTool(name: "settings.search", arguments: [
            "query": query as Any,
            "category": category as Any
        ])
    }
}

@objc(DescribeSettingScriptCommand)
final class DescribeSettingScriptCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        guard let key = directParameter as? String else { return "{\"error\":\"Missing setting key\"}" }
        return ScriptingJSONDispatcher.callTool(name: "settings.describe", arguments: ["key": key])
    }
}

@objc(GetSettingScriptCommand)
final class GetSettingScriptCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        guard let key = directParameter as? String else { return "{\"error\":\"Missing setting key\"}" }
        var args: [String: Any] = ["key": key]
        if let screen = evaluatedArguments?["screen"] as? String {
            args["screenID"] = screen
        }
        return ScriptingJSONDispatcher.callTool(name: "settings.get", arguments: args)
    }
}

@objc(ChangeSettingScriptCommand)
final class ChangeSettingScriptCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        guard let key = directParameter as? String,
              let rawVal = evaluatedArguments?["to"] else {
            return "{\"error\":\"Missing setting key or value\"}"
        }
        var args: [String: Any] = ["key": key, "value": rawVal]
        if let screen = evaluatedArguments?["screen"] as? String {
            args["screenID"] = screen
        }
        return ScriptingJSONDispatcher.callTool(name: "settings.set", arguments: args)
    }
}

@objc(ShowSettingScriptCommand)
final class ShowSettingScriptCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        let key = directParameter as? String
        MainActor.assumeIsolated {
            ScriptingBridgeRegistry.coordinator?.openSettings()
        }
        return ScriptingJSONDispatcher.encode(["ok": true, "opened": key ?? "settings"])
    }
}

@objc(UndoSettingScriptCommand)
final class UndoSettingScriptCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        return ScriptingJSONDispatcher.callTool(name: "settings.undoLast", arguments: [:])
    }
}

@objc(HandleMCPMessageScriptCommand)
final class HandleMCPMessageScriptCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        guard let raw = directParameter as? String,
              let data = raw.data(using: .utf8) else {
            return "{\"jsonrpc\":\"2.0\",\"error\":{\"code\":-32700,\"message\":\"Invalid UTF-8 payload\"}}"
        }
        return MainActor.assumeIsolated {
            guard let mcp = ScriptingBridgeRegistry.coordinator?.mcpServer else {
                return "{\"error\":\"SidebarLocal coordinator unavailable\"}"
            }
            let out = mcp.handleJSONRPCData(data)
            return String(data: out, encoding: .utf8) ?? "{}"
        }
    }
}

private enum ScriptingJSONDispatcher {
    static func callTool(name: String, arguments: [String: Any]) -> String {
        MainActor.assumeIsolated {
            guard let mcp = ScriptingBridgeRegistry.coordinator?.mcpServer else {
                return "{\"error\":\"SidebarLocal coordinator unavailable\"}"
            }
            let cleanArgs = arguments.filter { !($0.value is NSNull) }
            let rpc: [String: Any] = [
                "jsonrpc": "2.0",
                "id": 1,
                "method": "tools/call",
                "params": [
                    "name": name,
                    "arguments": cleanArgs
                ]
            ]
            guard let reqData = try? JSONSerialization.data(withJSONObject: rpc) else {
                return "{\"error\":\"Encoding failed\"}"
            }
            let resp = mcp.handleJSONRPCData(reqData)
            return String(data: resp, encoding: .utf8) ?? "{}"
        }
    }

    static func encode(_ obj: [String: Any]) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: obj)) ?? Data("{}".utf8)
        return String(data: data, encoding: .utf8) ?? "{}"
    }
}
