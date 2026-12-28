import AppKit
import Foundation
import Network

/// JSON-RPC 2.0 MCP tool engine and optional localhost Streamable HTTP server (`127.0.0.1:<port>/mcp/<token>`).
@MainActor
public final class MCPServer {
    public let store: SidebarStore
    private var listener: NWListener?
    public private(set) var activePort: UInt16 = 8765
    public private(set) var secretToken: String = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()

    public init(store: SidebarStore) {
        self.store = store
    }

    // MARK: - Localhost HTTP Transport

    public func startHTTP(port: UInt16 = 8765, token: String? = nil) throws {
        if let token, !token.isEmpty {
            secretToken = token
        }
        activePort = port
        let params = NWParameters.tcp
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { return }
        let nwListener = try NWListener(using: params, on: nwPort)
        nwListener.newConnectionHandler = { [weak self] connection in
            connection.start(queue: .global(qos: .userInitiated))
            self?.handleHTTPConnection(connection)
        }
        nwListener.start(queue: .global(qos: .userInitiated))
        listener = nwListener
    }

    public func stopHTTP() {
        listener?.cancel()
        listener = nil
    }

    private nonisolated func handleHTTPConnection(_ connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 262_144) { [weak self] data, _, _, _ in
            guard let self, let data, let raw = String(data: data, encoding: .utf8) else {
                connection.cancel()
                return
            }
            let parts = raw.components(separatedBy: "\r\n\r\n")
            let headerLines = parts.first?.components(separatedBy: "\r\n") ?? []
            let requestLine = headerLines.first ?? ""
            let bodyStr = parts.dropFirst().joined(separator: "\r\n\r\n")

            let lineTokens = requestLine.split(separator: " ")
            let method = lineTokens.first.map(String.init) ?? ""
            let path = lineTokens.dropFirst().first.map(String.init) ?? ""

            Task { @MainActor in
                guard method == "POST" else {
                    self.sendHTTP(connection: connection, status: "405 Method Not Allowed", body: "{\"error\":\"Method Not Allowed\"}")
                    return
                }
                guard path == "/mcp/\(self.secretToken)" || path == "/mcp" else {
                    self.sendHTTP(connection: connection, status: "404 Not Found", body: "{\"error\":\"Not Found\"}")
                    return
                }
                guard let bodyData = bodyStr.data(using: .utf8) else {
                    self.sendHTTP(connection: connection, status: "400 Bad Request", body: "{\"error\":\"Invalid Body\"}")
                    return
                }
                let responseData = self.handleJSONRPCData(bodyData)
                let responseText = String(data: responseData, encoding: .utf8) ?? "{}"
                self.sendHTTP(connection: connection, status: "200 OK", body: responseText)
            }
        }
    }

    private nonisolated func sendHTTP(connection: NWConnection, status: String, body: String) {
        let bodyData = Data(body.utf8)
        let headers = [
            "HTTP/1.1 \(status)",
            "Content-Type: application/json",
            "Content-Length: \(bodyData.count)",
            "Connection: close",
            "Cache-Control: no-store",
            "",
            ""
        ].joined(separator: "\r\n")
        var payload = Data(headers.utf8)
        payload.append(bodyData)
        connection.send(content: payload, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    // MARK: - JSON-RPC 2.0 Dispatch

    public func handleJSONRPCData(_ data: Data) -> Data {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let method = obj["method"] as? String else {
            return encodeJSON(["jsonrpc": "2.0", "id": NSNull(), "error": ["code": -32700, "message": "Parse error"]])
        }

        let id = obj["id"] ?? NSNull()
        let params = (obj["params"] as? [String: Any]) ?? [:]

        switch method {
        case "initialize":
            return encodeJSON([
                "jsonrpc": "2.0",
                "id": id,
                "result": [
                    "protocolVersion": "2024-11-05",
                    "serverInfo": ["name": "sidebar-local-mcp", "version": "1.0.0"],
                    "capabilities": ["tools": [:]]
                ]
            ])
        case "notifications/initialized":
            return encodeJSON(["jsonrpc": "2.0", "id": id, "result": [:]])
        case "tools/list":
            return encodeJSON([
                "jsonrpc": "2.0",
                "id": id,
                "result": ["tools": Self.toolDefinitions]
            ])
        case "tools/call":
            let toolName = params["name"] as? String ?? ""
            let args = (params["arguments"] as? [String: Any]) ?? [:]
            let result = executeTool(name: toolName, arguments: args)
            return encodeJSON(["jsonrpc": "2.0", "id": id, "result": result])
        default:
            return encodeJSON([
                "jsonrpc": "2.0",
                "id": id,
                "error": ["code": -32601, "message": "Method not found: \(method)"]
            ])
        }
    }

    public func executeTool(name: String, arguments: [String: Any]) -> [String: Any] {
        guard store.state.settings.allowScripting else {
            return toolError("Settings access for AI assistants and scripts is turned off. Enable it in Settings → Expert.")
        }

        let mutatingTools: Set<String> = [
            "set_settings", "add_item", "move_item", "set_item_area", "pin_item",
            "remove_item", "hide_item", "set_item_options", "create_stack",
            "add_to_stack", "remove_from_stack", "delete_stack", "set_widget_placement",
            "collapse_bar", "import_dock_apps", "manage_workspace", "apply_theme",
            "copy_style", "reset_style", "set_shortcut", "undo_last_change", "undo_change"
        ]
        if mutatingTools.contains(name) && !store.state.settings.allowScriptingChanges {
            return toolError("Scripted changes are disabled. Enable 'Allow scripted changes' in Settings → Expert.")
        }

        switch name {
        case "list_screens":
            let screens = NSScreen.screens.map { s -> [String: Any] in
                [
                    "id": s.displayIDString,
                    "name": s.localizedName,
                    "position": s.relativePositionLabel,
                    "shown": !store.state.disabledScreenIDs.contains(s.displayIDString),
                    "hasOwnStyle": store.state.settings.individualStylingPerScreen && store.state.screenStyles[s.displayIDString] != nil
                ]
            }
            return toolJSON(["individualStyling": store.state.settings.individualStylingPerScreen, "screens": screens])

        case "list_categories":
            let cats = SettingsRegistry.shared.listCategories().map {
                ["id": $0.id, "title": $0.title, "summary": $0.summary, "settingCount": $0.settingCount]
            }
            return toolJSON(["categories": cats])

        case "search_settings":
            let q = arguments["query"] as? String ?? ""
            let cat = arguments["category"] as? String
            let limit = arguments["limit"] as? Int ?? 15
            let matches = SettingsRegistry.shared.searchSettings(query: q, category: cat, limit: limit).map {
                ["id": $0.id, "title": $0.title, "summary": $0.summary, "whereInSettings": $0.whereInSettings]
            }
            return toolJSON(["settings": matches])

        case "describe_settings":
            let ids = arguments["ids"] as? [String] ?? []
            let includeValues = (arguments["includeValues"] as? Bool) ?? true
            var out: [[String: Any]] = []
            for id in ids {
                guard let desc = SettingsRegistry.shared.descriptor(for: id) else { continue }
                var entry: [String: Any] = [
                    "id": desc.id,
                    "title": desc.title,
                    "summary": desc.summary,
                    "scope": desc.scope.rawValue,
                    "valueType": desc.valueType.rawValue,
                    "whereInSettings": desc.whereInSettings,
                    "changesMacOSSettings": desc.changesMacOSSettings
                ]
                if let allowed = desc.allowedValues { entry["allowedValues"] = allowed }
                if let minV = desc.minValue { entry["minValue"] = minV }
                if let maxV = desc.maxValue { entry["maxValue"] = maxV }
                if includeValues {
                    if let val = try? SettingsRegistry.shared.getValue(id: id, in: store.state) {
                        entry["currentValue"] = val.descriptionString
                    }
                }
                out.append(entry)
            }
            return toolJSON(["settings": out])

        case "get_settings":
            let ids = arguments["ids"] as? [String] ?? []
            let screen = arguments["screen"] as? String
            var values: [String: String] = [:]
            for id in ids {
                if let val = try? SettingsRegistry.shared.getValue(id: id, in: store.state, screenID: screen) {
                    values[id] = val.descriptionString
                }
            }
            return toolJSON(["values": values])

        case "set_settings":
            let changes = arguments["changes"] as? [[String: Any]] ?? []
            let dryRun = (arguments["dryRun"] as? Bool) ?? false
            let previous = store.state
            var working = store.state
            var applied: [[String: Any]] = []
            var unchanged: [String] = []
            do {
                for ch in changes {
                    guard let id = ch["id"] as? String,
                          let rawVal = ch["value"] else { continue }
                    let screen = ch["screen"] as? String
                    let parsed = try parseAnyJSONValue(rawVal)
                    let res = try SettingsRegistry.shared.setValue(id: id, value: parsed, in: &working, screenID: screen)
                    if res.changed {
                        applied.append(["id": id, "from": res.previous.descriptionString, "to": res.updated.descriptionString])
                    } else {
                        unchanged.append(id)
                    }
                }
                if !dryRun && !applied.isEmpty {
                    store.state = working
                    store.recordScriptChange(summary: "Updated \(applied.count) setting(s)", category: "setting", previousState: previous)
                    store.persistState()
                }
                return toolJSON(["dryRun": dryRun, "changed": applied, "unchanged": unchanged])
            } catch {
                return toolError(error.localizedDescription)
            }

        case "get_overview", "list_items":
            let items = store.state.activeWorkspace.elements.map { el -> [String: Any] in
                [
                    "id": el.id.uuidString,
                    "name": el.appOptions.customName ?? el.title,
                    "kind": el.kind.rawValue,
                    "area": el.area.rawValue,
                    "pinnedScreens": el.pinnedScreens,
                    "hidden": el.appOptions.hidden,
                    "bundleIdentifier": el.bundleIdentifier ?? "",
                    "stackChildren": el.stackChildIDs.map(\.uuidString)
                ]
            }
            return toolJSON([
                "workspace": store.state.activeWorkspace.name,
                "sorting": store.state.settings.sortingMode.rawValue,
                "items": items
            ])

        case "find_applications":
            let query = arguments["query"] as? String ?? ""
            let apps = ApplicationService.shared.findApplications(query: query).prefix(25).map { app -> [String: Any] in
                let inBar = store.state.activeWorkspace.elements.contains { $0.bundleIdentifier == app.bundleIdentifier }
                return [
                    "name": app.name,
                    "bundleIdentifier": app.bundleIdentifier ?? "",
                    "path": app.path,
                    "inSidebar": inBar
                ]
            }
            return toolJSON(["applications": apps])

        case "add_item":
            let target = arguments["item"] as? String ?? ""
            let prev = store.state
            if target.lowercased() == "spacer" || target.lowercased() == "line" {
                let st: SpacerType = target.lowercased() == "line" ? .line : .empty
                let el = SidebarElement(kind: .spacer, title: st == .line ? "Line Spacer" : "Spacer", spacerOptions: SpacerItemOptions(spacerType: st))
                store.addElement(el)
                store.recordScriptChange(summary: "Added \(el.title)", category: "item", previousState: prev)
                return toolJSON(["added": el.title, "id": el.id.uuidString])
            }
            if let app = ApplicationService.shared.resolveApplication(query: target) {
                store.pinApplication(name: app.name, bundleID: app.bundleIdentifier, path: app.path)
                store.recordScriptChange(summary: "Pinned \(app.name)", category: "item", previousState: prev)
                return toolJSON(["added": app.name, "bundleIdentifier": app.bundleIdentifier ?? ""])
            }
            let expanded = (target as NSString).expandingTildeInPath
            if FileManager.default.fileExists(atPath: expanded) {
                let el = SidebarElement(kind: .link, title: URL(fileURLWithPath: expanded).lastPathComponent, path: expanded)
                store.addElement(el)
                store.recordScriptChange(summary: "Added link \(el.title)", category: "item", previousState: prev)
                return toolJSON(["added": el.title, "id": el.id.uuidString])
            }
            return toolError("Could not resolve application or path '\(target)'")

        case "move_item":
            guard let itemQuery = arguments["item"] as? String,
                  let el = resolveElement(query: itemQuery) else {
                return toolError("Item not found")
            }
            let prev = store.state
            if let to = arguments["to"] as? String {
                store.moveElement(id: el.id, toEdge: to)
                store.recordScriptChange(summary: "Moved \(el.title) to \(to)", category: "item", previousState: prev)
                return toolJSON(["moved": el.title, "to": to])
            }
            if let by = arguments["by"] as? Int {
                store.moveElement(id: el.id, by: by)
                store.recordScriptChange(summary: "Moved \(el.title) by \(by)", category: "item", previousState: prev)
                return toolJSON(["moved": el.title, "by": by])
            }
            return toolError("Provide 'by' or 'to'")

        case "set_item_area":
            guard let itemQuery = arguments["item"] as? String,
                  let areaRaw = arguments["area"] as? String,
                  let area = BarArea(rawValue: areaRaw),
                  let el = resolveElement(query: itemQuery) else {
                return toolError("Invalid item or area")
            }
            let prev = store.state
            store.setElementArea(id: el.id, area: area, screenID: arguments["screen"] as? String)
            store.recordScriptChange(summary: "Moved \(el.title) to \(area.rawValue) area", category: "item", previousState: prev)
            return toolJSON(["item": el.title, "area": area.rawValue])

        case "remove_item":
            guard let itemQuery = arguments["item"] as? String,
                  let el = resolveElement(query: itemQuery) else {
                return toolError("Item not found")
            }
            let prev = store.state
            store.removeElement(id: el.id)
            store.recordScriptChange(summary: "Removed \(el.title)", category: "item", previousState: prev)
            return toolJSON(["removed": el.title])

        case "hide_item":
            guard let itemQuery = arguments["item"] as? String,
                  let el = resolveElement(query: itemQuery) else {
                return toolError("Item not found")
            }
            let hidden = (arguments["hidden"] as? Bool) ?? true
            let prev = store.state
            store.setElementHidden(id: el.id, hidden: hidden)
            store.recordScriptChange(summary: "\(hidden ? "Hid" : "Showed") \(el.title)", category: "item", previousState: prev)
            return toolJSON(["item": el.title, "hidden": hidden])

        case "collapse_bar":
            let collapsed = (arguments["collapsed"] as? Bool) ?? true
            let prev = store.state
            store.setCollapsed(collapsed, screenID: arguments["screen"] as? String)
            store.recordScriptChange(summary: collapsed ? "Collapsed Sidebar" : "Expanded Sidebar", category: "style", previousState: prev)
            return toolJSON(["collapsed": collapsed])

        case "import_dock_apps":
            let dryRun = (arguments["dryRun"] as? Bool) ?? false
            let prev = store.state
            let res = store.importDockApps(dryRun: dryRun)
            if !dryRun && !res.added.isEmpty {
                store.recordScriptChange(summary: "Imported \(res.added.count) Dock apps", category: "item", previousState: prev)
            }
            return toolJSON(["dryRun": dryRun, "added": res.added, "alreadyPinned": res.alreadyPinned])

        case "list_workspaces":
            let list = store.state.workspaces.map {
                ["id": $0.id.uuidString, "name": $0.name, "active": $0.id == store.state.activeWorkspaceID, "itemCount": $0.elements.count]
            }
            return toolJSON(["workspaces": list])

        case "manage_workspace":
            let action = arguments["action"] as? String ?? ""
            let wsQuery = arguments["workspace"] as? String ?? ""
            let prev = store.state
            switch action {
            case "create":
                let ws = store.createWorkspace(name: wsQuery.isEmpty ? "New Workspace" : wsQuery)
                store.recordScriptChange(summary: "Created workspace \(ws.name)", category: "workspace", previousState: prev)
                return toolJSON(["created": ws.name, "id": ws.id.uuidString])
            case "activate":
                guard let ws = store.state.workspaces.first(where: { $0.id.uuidString == wsQuery || $0.name.caseInsensitiveCompare(wsQuery) == .orderedSame }) else {
                    return toolError("Workspace not found")
                }
                store.activateWorkspace(id: ws.id)
                store.recordScriptChange(summary: "Activated workspace \(ws.name)", category: "workspace", previousState: prev)
                return toolJSON(["activated": ws.name])
            case "rename":
                guard let ws = store.state.workspaces.first(where: { $0.id.uuidString == wsQuery || $0.name.caseInsensitiveCompare(wsQuery) == .orderedSame }),
                      let newName = arguments["newName"] as? String else {
                    return toolError("Workspace or newName missing")
                }
                store.renameWorkspace(id: ws.id, newName: newName)
                store.recordScriptChange(summary: "Renamed workspace to \(newName)", category: "workspace", previousState: prev)
                return toolJSON(["renamed": newName])
            case "delete":
                guard let ws = store.state.workspaces.first(where: { $0.id.uuidString == wsQuery || $0.name.caseInsensitiveCompare(wsQuery) == .orderedSame }) else {
                    return toolError("Workspace not found")
                }
                store.deleteWorkspace(id: ws.id)
                store.recordScriptChange(summary: "Deleted workspace \(ws.name)", category: "workspace", previousState: prev)
                return toolJSON(["deleted": ws.name])
            default:
                return toolError("Unsupported workspace action '\(action)'")
            }

        case "apply_theme":
            let themeRaw = arguments["theme"] as? String ?? ""
            guard let theme = ThemePreset(rawValue: themeRaw) else {
                return toolError("Unknown theme '\(themeRaw)'")
            }
            let prev = store.state
            store.applyTheme(theme, screenID: arguments["screen"] as? String)
            store.recordScriptChange(summary: "Applied theme \(theme.rawValue)", category: "style", previousState: prev)
            return toolJSON(["theme": theme.rawValue])

        case "list_backups":
            let list = store.backups.map {
                ["id": $0.id.uuidString, "createdAt": ISO8601DateFormatter().string(from: $0.createdAt), "origin": $0.origin.rawValue, "note": $0.note ?? ""]
            }
            return toolJSON(["backups": list])

        case "create_backup":
            do {
                let (b, createdNew) = try store.createBackup(origin: .manual, note: arguments["note"] as? String)
                return toolJSON(["id": b.id.uuidString, "createdNew": createdNew])
            } catch {
                return toolError(error.localizedDescription)
            }

        case "list_shortcuts":
            let filter = (arguments["query"] as? String ?? "").lowercased()
            let list = store.shortcuts.filter {
                filter.isEmpty || $0.id.lowercased().contains(filter) || $0.title.lowercased().contains(filter) || $0.group.lowercased().contains(filter)
            }.map {
                ["id": $0.id, "title": $0.title, "group": $0.group, "shortcut": $0.keyCombo ?? ""]
            }
            return toolJSON(["shortcuts": list])

        case "set_shortcut":
            let id = arguments["id"] as? String ?? ""
            let combo = arguments["shortcut"] as? String
            let prev = store.state
            store.setShortcut(id: id, keyCombo: combo?.isEmpty == true ? nil : combo, targetAppBundleID: arguments["app"] as? String)
            store.recordScriptChange(summary: "Updated shortcut \(id)", category: "shortcut", previousState: prev)
            return toolJSON(["id": id, "shortcut": combo ?? ""])

        case "list_changes":
            let list = store.changeJournal.map {
                ["id": $0.id.uuidString, "timestamp": ISO8601DateFormatter().string(from: $0.timestamp), "summary": $0.summary, "category": $0.category]
            }
            return toolJSON(["changes": list])

        case "undo_last_change":
            guard let undone = store.undoLastScriptChange() else {
                return toolError("No recent scripted changes to undo")
            }
            return toolJSON(["undone": undone.summary])

        case "undo_change":
            guard let idStr = arguments["id"] as? String,
                  let uuid = UUID(uuidString: idStr),
                  let undone = store.undoScriptChange(id: uuid) else {
                return toolError("Change id not found")
            }
            return toolJSON(["undone": undone.summary])

        case "explain_sidebar":
            return toolJSON([
                "summary": "SidebarLocal is a macOS Dock replacement with multi-screen bars (start, middle, end areas), pinned & running apps, live window previews, folder peek, window snapping, workspaces, system widgets, and configuration backups."
            ])

        default:
            return toolError("Unknown tool '\(name)'")
        }
    }

    // MARK: - Helpers

    private func resolveElement(query: String) -> SidebarElement? {
        if let uuid = UUID(uuidString: query) {
            return store.state.activeWorkspace.elements.first(where: { $0.id == uuid })
        }
        return store.state.activeWorkspace.elements.first {
            $0.title.caseInsensitiveCompare(query) == .orderedSame
                || ($0.appOptions.customName?.caseInsensitiveCompare(query) == .orderedSame)
                || ($0.bundleIdentifier?.caseInsensitiveCompare(query) == .orderedSame)
        }
    }

    private func parseAnyJSONValue(_ raw: Any) throws -> AnyJSONValue {
        if let b = raw as? Bool {
            // Differentiate CFBoolean from NSNumber in JSONSerialization
            if CFGetTypeID(raw as CFTypeRef) == CFBooleanGetTypeID() {
                return .bool(b)
            }
        }
        if let n = raw as? NSNumber {
            if CFGetTypeID(n) == CFBooleanGetTypeID() {
                return .bool(n.boolValue)
            }
            return .number(n.doubleValue)
        }
        if let s = raw as? String { return .string(s) }
        if let arr = raw as? [String] { return .stringArray(arr) }
        throw SettingsRegistryError.invalidType(expected: "bool/number/string/[string]", got: String(describing: raw))
    }

    private func toolJSON(_ obj: [String: Any]) -> [String: Any] {
        let data = (try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys])) ?? Data("{}".utf8)
        let text = String(data: data, encoding: .utf8) ?? "{}"
        return ["content": [["type": "text", "text": text]], "structuredContent": obj]
    }

    private func toolError(_ message: String) -> [String: Any] {
        ["isError": true, "content": [["type": "text", "text": message]]]
    }

    private func encodeJSON(_ obj: [String: Any]) -> Data {
        (try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys])) ?? Data("{}".utf8)
    }

    public static let toolDefinitions: [[String: Any]] = [
        ["name": "list_screens", "description": "Lists connected screens with name, id, position, and style status.", "inputSchema": ["type": "object", "properties": [:]]],
        ["name": "list_categories", "description": "Lists SidebarLocal setting categories.", "inputSchema": ["type": "object", "properties": [:]]],
        ["name": "search_settings", "description": "Finds settings by plain words or category.", "inputSchema": ["type": "object", "properties": ["query": ["type": "string"], "category": ["type": "string"], "limit": ["type": "integer"]]]],
        ["name": "describe_settings", "description": "Full metadata and current values for setting IDs.", "inputSchema": ["type": "object", "properties": ["ids": ["type": "array", "items": ["type": "string"]], "includeValues": ["type": "boolean"]]]],
        ["name": "get_settings", "description": "Reads current values for setting IDs.", "inputSchema": ["type": "object", "properties": ["ids": ["type": "array", "items": ["type": "string"]], "screen": ["type": "string"]]]],
        ["name": "set_settings", "description": "Updates one or more settings atomically.", "inputSchema": ["type": "object", "properties": ["changes": ["type": "array"], "dryRun": ["type": "boolean"]]]],
        ["name": "get_overview", "description": "Returns current bar items, areas, workspace, and sorting.", "inputSchema": ["type": "object", "properties": [:]]],
        ["name": "list_items", "description": "Lists items in the active workspace.", "inputSchema": ["type": "object", "properties": [:]]],
        ["name": "find_applications", "description": "Searches installed macOS apps.", "inputSchema": ["type": "object", "properties": ["query": ["type": "string"]]]],
        ["name": "add_item", "description": "Pins an app, adds a folder/file link, or adds a spacer.", "inputSchema": ["type": "object", "properties": ["item": ["type": "string"]]]],
        ["name": "move_item", "description": "Moves an item by offset or to start/end.", "inputSchema": ["type": "object", "properties": ["item": ["type": "string"], "by": ["type": "integer"], "to": ["type": "string"]]]],
        ["name": "set_item_area", "description": "Assigns an item to start, default, or end area.", "inputSchema": ["type": "object", "properties": ["item": ["type": "string"], "area": ["type": "string"], "screen": ["type": "string"]]]],
        ["name": "remove_item", "description": "Unpins/removes an item from the bar.", "inputSchema": ["type": "object", "properties": ["item": ["type": "string"]]]],
        ["name": "hide_item", "description": "Hides or shows an item in Sidebar.", "inputSchema": ["type": "object", "properties": ["item": ["type": "string"], "hidden": ["type": "boolean"]]]],
        ["name": "collapse_bar", "description": "Collapses or expands the bar.", "inputSchema": ["type": "object", "properties": ["collapsed": ["type": "boolean"], "screen": ["type": "string"]]]],
        ["name": "import_dock_apps", "description": "Imports persistent macOS Dock apps.", "inputSchema": ["type": "object", "properties": ["dryRun": ["type": "boolean"]]]],
        ["name": "list_workspaces", "description": "Lists saved workspaces.", "inputSchema": ["type": "object", "properties": [:]]],
        ["name": "manage_workspace", "description": "Creates, activates, renames, or deletes a workspace.", "inputSchema": ["type": "object", "properties": ["action": ["type": "string"], "workspace": ["type": "string"], "newName": ["type": "string"]]]],
        ["name": "apply_theme", "description": "Applies a theme preset (macOS, macOSBright, windows, allTitles, verticalList).", "inputSchema": ["type": "object", "properties": ["theme": ["type": "string"], "screen": ["type": "string"]]]],
        ["name": "list_backups", "description": "Lists stored configuration backups.", "inputSchema": ["type": "object", "properties": [:]]],
        ["name": "create_backup", "description": "Creates a manual configuration backup.", "inputSchema": ["type": "object", "properties": ["note": ["type": "string"]]]],
        ["name": "list_shortcuts", "description": "Lists configured keyboard shortcuts.", "inputSchema": ["type": "object", "properties": ["query": ["type": "string"]]]],
        ["name": "set_shortcut", "description": "Sets or clears a keyboard shortcut.", "inputSchema": ["type": "object", "properties": ["id": ["type": "string"], "shortcut": ["type": "string"], "app": ["type": "string"]]]],
        ["name": "list_changes", "description": "Lists recent scripted changes.", "inputSchema": ["type": "object", "properties": [:]]],
        ["name": "undo_last_change", "description": "Undoes the most recent scripted change.", "inputSchema": ["type": "object", "properties": [:]]],
        ["name": "undo_change", "description": "Undoes a specific scripted change by id.", "inputSchema": ["type": "object", "properties": ["id": ["type": "string"]]]],
        ["name": "explain_sidebar", "description": "Explains SidebarLocal features and layout.", "inputSchema": ["type": "object", "properties": ["question": ["type": "string"]]]]
    ]
}
