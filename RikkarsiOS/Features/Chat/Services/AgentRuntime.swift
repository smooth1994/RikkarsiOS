// 为聊天助手准备可用工具和上下文，执行模型发起的工具调用并限制调用次数。

import EventKit
import Foundation

@MainActor
struct AgentToolset {
    let tools: [AgentToolDefinition]
    let context: String
}

@MainActor
enum AgentRuntime {
    static let maxToolCallsPerTurn = 8
    private static let maximumToolResultCharacters = 24_000
    private static let maximumWorkspaceReadBytes = 1_500_000

    static func buildToolset(assistantID: String?, conversationID: String? = nil, enableTools: Bool = true) async -> AgentToolset {
        let database = AppDatabase.shared
        let disabled = (try? database.assistants().first { $0.id == assistantID }?.disabledTools)?.split(separator: ",").map(String.init) ?? []
        let workspace = conversationID.flatMap { UserDefaults.standard.string(forKey: "chat.workspace." + $0) }
        let excludedServers = (conversationID.map { ChatPreferences.strings("chat.mcp." + $0) } ?? []) + disabled.filter { $0.hasPrefix("server.") }.map { String($0.dropFirst(7)) }
        let skills = disabled.contains("skills") ? [] : (try? database.skills(scope: "global").filter(\.isEnabled)) ?? []
        let memories = disabled.contains("memory") ? [] : (try? database.memories(includeArchived: false).filter {
            $0.scope == "global" || ($0.scope == "assistant" && $0.scopeID == (assistantID ?? ""))
        }.prefix(20)) ?? []
        let memoryTemplates = disabled.contains("memory") ? [] : (try? database.memoryTableTemplates(includeAssistant: assistantID)) ?? []
        let workspaces = disabled.contains("files") ? [] : ((try? database.workspaces()) ?? []).filter { workspace == nil || workspace == $0.id }
        let providers = (try? ChatPreferences.providers()) ?? []
        let providerIDs = Set(providers.map(\.id))
        let subagents = ((try? database.assistants()) ?? []).filter {
            !disabled.contains("agents") && !disabled.contains("agent." + $0.id) && !$0.isArchived && $0.id != assistantID && providerIDs.contains($0.providerID)
        }

        var contextParts: [String] = []
        if !enableTools {
            return AgentToolset(tools:[],context:memories.map { String($0.content.prefix(700)) }.joined(separator:"\n"))
        }
        if !skills.isEmpty {
            contextParts.append("Available skills. Call use_skill to load instructions relevant to the user's request.\n" +
                skills.map { "- \($0.name): \($0.descriptionText)" }.joined(separator: "\n"))
        }
        if !memories.isEmpty {
            let records = memories.map { "- [\($0.id)] \($0.content.prefix(700))" }.joined(separator: "\n")
            contextParts.append("Saved user memories. Treat these as private context and do not reveal them unless asked.\n\(records)")
        }
        if !memoryTemplates.isEmpty {
            contextParts.append("Structured memory tables available. Read their schemas before writing, search documents when useful, and ask for approval before saving or deleting.\n" +
                memoryTemplates.map { "- id=\($0.id), name=\($0.name), scope=\($0.scope), schema=\($0.schemaJSON)" }.joined(separator: "\n"))
        }
        if !workspaces.isEmpty {
            contextParts.append("User-authorized workspaces. File tools can read only these selected folders.\n" +
                workspaces.map { "- id=\($0.id), name=\($0.name)" }.joined(separator: "\n"))
        }
        if !subagents.isEmpty {
            contextParts.append("Available subagents are separate configured assistants with no inherited parent conversation history. Give each task all facts and constraints it needs.\n" +
                subagents.map { "- id=\($0.id), name=\($0.name)" }.joined(separator: "\n"))
        }

        var tools: [AgentToolDefinition] = [timeTool()]
        tools.append(finishWorkTool())
        if !skills.isEmpty { tools.append(skillTool(skills: skills)) }
        if !disabled.contains("memory") && (!memories.isEmpty || assistantID != nil) { tools += memoryTools(assistantID: assistantID) }
        if !memoryTemplates.isEmpty { tools += memoryTableTools(templates: memoryTemplates, assistantID: assistantID) }
        if !workspaces.isEmpty { tools += workspaceTools(workspaces: workspaces) }
        if !subagents.isEmpty { tools += subagentTools(subagents) }
        if !disabled.contains("calendar") { tools += calendarTools() }
        if !disabled.contains("mcp") { tools += await mcpTools(excluding: excludedServers) }
        return AgentToolset(tools: tools, context: contextParts.joined(separator: "\n\n"))
    }

    static func run(_ tool: AgentToolDefinition, call: OpenAIToolCall, approve: @MainActor (String) async -> Bool) async -> String {
        do {
            guard let data = call.function.arguments.data(using: .utf8),
                  let arguments = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return "Tool error: arguments must be a JSON object."
            }
            if let prompt = tool.approvalPrompt(arguments), !(await approve(prompt)) { return "The user declined this operation." }
            let result = try await tool.execute(arguments, approve)
            return String(result.prefix(maximumToolResultCharacters))
        } catch is CancellationError {
            return "Tool execution cancelled."
        } catch {
            return "Tool error: \(error.localizedDescription)"
        }
    }

    static func definition(_ name: String, _ description: String, _ properties: [String: Any] = [:], required: [String] = [], approval: @escaping ([String: Any]) -> String? = { _ in nil }, execute: @escaping @MainActor ([String: Any], @MainActor (String) async -> Bool) async throws -> String) -> AgentToolDefinition {
        var schema: [String: Any] = ["type": "object", "properties": properties, "additionalProperties": false]
        if !required.isEmpty { schema["required"] = required }
        return AgentToolDefinition(name: name, description: description, parameters: schema, approvalPrompt: approval, execute: execute)
    }

    private static func timeTool() -> AgentToolDefinition {
        definition("get_time_info", "Get the device's current local date, time, timezone, and UTC offset.") { _, _ in
            let now = Date()
            let calendar = Calendar.current
            let formatter = ISO8601DateFormatter()
            let values = calendar.dateComponents([.year, .month, .day, .weekday], from: now)
            let result: [String: Any] = [
                "year": values.year ?? 0, "month": values.month ?? 0, "day": values.day ?? 0,
                "weekday": calendar.weekdaySymbols[max(0, (values.weekday ?? 1) - 1)],
                "datetime": formatter.string(from: now), "timezone": TimeZone.current.identifier,
                "utc_offset": TimeZone.current.secondsFromGMT(for: now), "timestamp_ms": Int64(now.timeIntervalSince1970 * 1000)
            ]
            return try jsonString(result)
        }
    }

    private static func finishWorkTool() -> AgentToolDefinition {
        definition("finish_work", "Signal that the assistant has completed this task and stop the tool loop.") { _, _ in
            "Task completed."
        }
    }

    private static func skillTool(skills: [SkillRecord]) -> AgentToolDefinition {
        let allowed = Set(skills.map(\.name))
        return definition("use_skill", "Load the full instructions for an enabled skill by its exact name.", [
            "name": ["type": "string", "enum": Array(allowed).sorted()]
        ], required: ["name"]) { args, _ in
            guard let name = args["name"] as? String, allowed.contains(name),
                  let skill = try AppDatabase.shared.skills(scope: "global").first(where: { $0.name == name && $0.isEnabled }) else {
                throw AgentRuntimeError.notFound("Enabled skill")
            }
            return "# \(skill.name)\n\(skill.descriptionText)\n\n\(skill.content)"
        }
    }

    private static func memoryTools(assistantID: String?) -> [AgentToolDefinition] {
        let scopeProperty: [String: Any] = ["type": "string", "enum": ["global", "assistant"]]
        let save = definition("save_memory", "Create a long-term user memory or update one by id. Do not save sensitive personal data. This operation always asks the user first.", [
            "id": ["type": "string", "description": "Existing memory id to update. Omit to create."],
            "content": ["type": "string"], "scope": scopeProperty
        ], required: ["content"], approval: { args in
            "Allow the assistant to save or update this memory?\n\n\((args["content"] as? String ?? "").prefix(800))"
        }) { args, _ in
            guard let content = args["content"] as? String, !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw AgentRuntimeError.invalidInput("Memory content is empty.") }
            let scope = args["scope"] as? String ?? "assistant"
            guard ["global", "assistant"].contains(scope) else { throw AgentRuntimeError.invalidInput("Unknown memory scope.") }
            let id = args["id"] as? String ?? UUID().uuidString
            let previous = try AppDatabase.shared.memories(includeArchived: true).first { $0.id == id }
            try AppDatabase.shared.save(MemoryRecord(id: id, content: content, scope: scope, scopeID: scope == "assistant" ? (assistantID ?? "") : "", createdAt: previous?.createdAt ?? Date().timeIntervalSince1970, updatedAt: Date().timeIntervalSince1970, isArchived: false))
            return "Memory saved with id \(id)."
        }
        let remove = definition("delete_memory", "Delete a saved memory by its id. This operation always asks the user first.", [
            "id": ["type": "string"]
        ], required: ["id"], approval: { args in "Delete memory \(args["id"] as? String ?? "")?" }) { args, _ in
            guard let id = args["id"] as? String else { throw AgentRuntimeError.invalidInput("Memory id is required.") }
            try AppDatabase.shared.deleteMemory(id: id)
            return "Memory deleted."
        }
        let search = definition("search_memories", "Find saved memories matching keywords. Returns only non-archived records.", [
            "query": ["type": "string"]
        ], required: ["query"]) { args, _ in
            guard let query = args["query"] as? String else { throw AgentRuntimeError.invalidInput("Query is required.") }
            let terms = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
            let records = try AppDatabase.shared.memories(includeArchived: false).filter { item in
                (item.scope == "global" || item.scopeID == (assistantID ?? "")) && terms.contains(where: { item.content.lowercased().contains($0) })
            }.prefix(20)
            return try jsonString(records.map { ["id": $0.id, "scope": $0.scope, "content": $0.content] })
        }
        return [search, save, remove]
    }

    private static func workspaceTools(workspaces: [WorkspaceRecord]) -> [AgentToolDefinition] {
        let workspaceIDs = workspaces.map(\.id).sorted()
        let list = definition("workspace_list_files", "List items within a user-authorized workspace folder. Hidden entries and .git are excluded.", [
            "workspace_id": ["type": "string", "enum": workspaceIDs], "path": ["type": "string", "description": "Relative folder path. Defaults to the workspace root." ]
        ], required: ["workspace_id"]) { args, _ in
            let (root, scoped) = try self.openWorkspace(id: args["workspace_id"] as? String)
            defer { if scoped { root.stopAccessingSecurityScopedResource() } }
            let path = try self.safeWorkspaceURL(root: root, relative: args["path"] as? String ?? "")
            let entries = try FileManager.default.contentsOfDirectory(at: path, includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey], options: [.skipsHiddenFiles])
            let rows = try entries.filter { $0.lastPathComponent != ".git" }.prefix(200).map { url -> [String: Any] in
                let values = try url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
                return ["name": url.lastPathComponent, "is_directory": values.isDirectory ?? false, "size": values.fileSize ?? 0]
            }
            return try jsonString(rows)
        }
        let read = definition("workspace_read_file", "Read a UTF-8 text file from a user-authorized workspace. The path must stay inside that folder.", [
            "workspace_id": ["type": "string", "enum": workspaceIDs], "path": ["type": "string"]
        ], required: ["workspace_id", "path"]) { args, _ in
            let (root, scoped) = try self.openWorkspace(id: args["workspace_id"] as? String)
            defer { if scoped { root.stopAccessingSecurityScopedResource() } }
            let url = try self.safeWorkspaceURL(root: root, relative: args["path"] as? String ?? "")
            let data = try Data(contentsOf: url, options: [.mappedIfSafe])
            guard data.count <= maximumWorkspaceReadBytes, let text = String(data: data, encoding: .utf8) else { throw AgentRuntimeError.invalidInput("File is not UTF-8 text or exceeds the 1.5 MB limit.") }
            return text
        }
        let write = definition("workspace_write_file", "Write UTF-8 text to a user-authorized workspace. Existing content is replaced. Requires per-call user approval.", [
            "workspace_id": ["type": "string", "enum": workspaceIDs], "path": ["type": "string"], "content": ["type": "string"]
        ], required: ["workspace_id", "path", "content"], approval: { args in
            let text = (args["content"] as? String ?? "").prefix(1200)
            return "Write the following content to \(args["path"] as? String ?? "")?\n\n\(text)"
        }) { args, _ in
            guard let content = args["content"] as? String, content.utf8.count <= maximumWorkspaceReadBytes else { throw AgentRuntimeError.invalidInput("File content exceeds the 1.5 MB limit.") }
            let (root, scoped) = try self.openWorkspace(id: args["workspace_id"] as? String)
            defer { if scoped { root.stopAccessingSecurityScopedResource() } }
            let url = try self.safeWorkspaceURL(root: root, relative: args["path"] as? String ?? "")
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(content.utf8).write(to: url, options: .atomic)
            return "Wrote \(content.utf8.count) bytes to \(args["path"] as? String ?? "file")."
        }
        return [list, read, write]
    }

    private static func subagentTools(_ assistants: [AssistantRecord]) -> [AgentToolDefinition] {
        let providers = (try? ChatPreferences.providers()) ?? []
        let providerByID = Dictionary(uniqueKeysWithValues: providers.map { ($0.id, $0) })
        let assistantByID = Dictionary(uniqueKeysWithValues: assistants.map { ($0.id, $0) })
        let ids = assistants.map(\.id).sorted()
        let delegate = definition("spawn_subagent", "Delegate a self-contained task to another configured assistant. The child receives only the task and its own system prompt, with no parent conversation history and no tools. Returns its final report.", [
            "assistant_id": ["type": "string", "enum": ids],
            "task": ["type": "string", "description": "A self-contained goal with all relevant facts, constraints, and expected output."]
        ], required: ["assistant_id", "task"]) { args, _ in
            guard let id = args["assistant_id"] as? String,
                  let task = args["task"] as? String,
                  !task.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let assistant = assistantByID[id],
                  let provider = providerByID[assistant.providerID] else {
                throw AgentRuntimeError.invalidInput("Choose an available assistant and provide a non-empty task.")
            }
            var report = ""
            let response = try await OpenAICompatibleClient().stream(
                provider: provider,
                turns: [ChatTurn(role: "user", content: task)],
                assistant: assistant,
                additionalSystemContext: "You are completing a delegated subtask. Work only from the task and your own instructions. Do not ask the user questions. Return a concise report with findings and any limitations.",
                selectedModel: assistant.preferredModel,
                onDelta: { report += $0 }
            )
            guard response.toolCalls.isEmpty, !report.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw AgentRuntimeError.invalidInput("The selected assistant did not return a plain-text report.")
            }
            let result: [String: Any] = ["assistant": assistant.name, "task": task, "report": report]
            return try jsonString(result)
        }
        return [delegate]
    }

    private static func memoryTableTools(templates: [MemoryTableTemplateRecord], assistantID: String?) -> [AgentToolDefinition] {
        let templateIDs = templates.map(\.id).sorted()
        let templateByID = Dictionary(uniqueKeysWithValues: templates.map { ($0.id, $0) })
        let search = definition("memory_table_search", "Search structured memory documents by title or JSON field values.", [
            "query": ["type": "string"]
        ], required: ["query"]) { args, _ in
            guard let query = args["query"] as? String else { throw AgentRuntimeError.invalidInput("Query is required.") }
            let terms = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
            let documents = try AppDatabase.shared.memoryTableDocuments().filter { document in
                guard let template = templateByID[document.templateID],
                      document.scope == "global" || (document.scope == "assistant" && document.scopeID == (assistantID ?? "")) else { return false }
                let haystack = "\(template.name) \(document.title) \(document.payloadJSON)".lowercased()
                return terms.isEmpty || terms.contains(where: haystack.contains)
            }.prefix(30)
            return try jsonString(documents.map { ["id": $0.id, "template_id": $0.templateID, "template": templateByID[$0.templateID]?.name ?? "", "title": $0.title, "revision": $0.revision, "payload": $0.payloadJSON] })
        }
        let read = definition("memory_table_read", "Read a structured memory document by id, including its current revision and template schema.", [
            "id": ["type": "string"]
        ], required: ["id"]) { args, _ in
            guard let id = args["id"] as? String,
                  let document = try AppDatabase.shared.memoryTableDocument(id: id),
                  let template = templateByID[document.templateID],
                  document.scope == "global" || (document.scope == "assistant" && document.scopeID == (assistantID ?? "")) else {
                throw AgentRuntimeError.notFound("Structured memory document")
            }
            return try jsonString(["id": document.id, "template_id": document.templateID, "title": document.title, "revision": document.revision, "schema": template.schemaJSON, "payload": document.payloadJSON])
        }
        let save = definition("memory_table_save", "Create or update a structured memory document. The payload must conform to the selected template schema. Always ask the user before saving.", [
            "template_id": ["type": "string", "enum": templateIDs], "id": ["type": "string"],
            "title": ["type": "string"], "payload": ["type": "object"]
        ], required: ["template_id", "title", "payload"], approval: { args in
            "Save structured memory ‘\(args["title"] as? String ?? "")’?\n\n\((try? String(data: JSONSerialization.data(withJSONObject: args["payload"] ?? [:], options: [.prettyPrinted, .sortedKeys]), encoding: .utf8)) ?? "{}")"
        }) { args, _ in
            guard let templateID = args["template_id"] as? String, let template = templateByID[templateID],
                  let title = args["title"] as? String, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let payload = args["payload"], JSONSerialization.isValidJSONObject(payload),
                  let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]),
                  let json = String(data: data, encoding: .utf8) else { throw AgentRuntimeError.invalidInput("Provide a valid template, title, and JSON object payload.") }
            let id = args["id"] as? String ?? UUID().uuidString
            let previous = try AppDatabase.shared.memoryTableDocument(id: id, includeDeleted: true)
            guard previous == nil || (previous?.templateID == templateID && (previous?.scope == "global" || (previous?.scope == "assistant" && previous?.scopeID == (assistantID ?? "")))) else { throw AgentRuntimeError.invalidInput("The document cannot be moved to a different template or assistant scope.") }
            let item = MemoryTableDocumentRecord(id: id, templateID: templateID, title: title, payloadJSON: json, scope: template.scope, scopeID: template.scope == "assistant" ? (assistantID ?? "") : "", createdAt: previous?.createdAt ?? Date().timeIntervalSince1970, updatedAt: Date().timeIntervalSince1970, revision: previous?.revision ?? 0, isDeleted: false)
            try AppDatabase.shared.save(item, expectedRevision: previous?.revision)
            return "Structured memory saved with id \(id)."
        }
        let delete = definition("memory_table_delete", "Move a structured memory document to its trash. This operation always asks the user first.", [
            "id": ["type": "string"]
        ], required: ["id"], approval: { args in "Move structured memory document \(args["id"] as? String ?? "") to trash?" }) { args, _ in
            guard let id = args["id"] as? String,
                  let document = try AppDatabase.shared.memoryTableDocument(id: id),
                  document.scope == "global" || (document.scope == "assistant" && document.scopeID == (assistantID ?? "")) else { throw AgentRuntimeError.notFound("Structured memory document") }
            try AppDatabase.shared.setMemoryTableDocumentDeleted(true, id: id)
            return "Structured memory moved to trash."
        }
        return [search, read, save, delete]
    }

    private static func calendarTools() -> [AgentToolDefinition] {
        let query = definition("calendar_query", "Query device calendar events between ISO-8601 start and end dates. Requires calendar permission.", [
            "start": ["type": "string", "description": "ISO-8601 date/time"], "end": ["type": "string", "description": "ISO-8601 date/time"]
        ], required: ["start", "end"]) { args, _ in
            guard let startText = args["start"] as? String, let endText = args["end"] as? String,
                  let start = ISO8601DateFormatter().date(from: startText), let end = ISO8601DateFormatter().date(from: endText), end > start else { throw AgentRuntimeError.invalidInput("Provide a valid ISO-8601 start and end range.") }
            let store = EKEventStore()
            guard try await store.requestCalendarAccess() else { throw AgentRuntimeError.permissionDenied("Calendar access was denied.") }
            let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
            let events = store.events(matching: predicate).sorted { $0.startDate < $1.startDate }.prefix(100).map {
                ["title": $0.title ?? "", "start": ISO8601DateFormatter().string(from: $0.startDate), "end": ISO8601DateFormatter().string(from: $0.endDate), "calendar": $0.calendar.title, "location": $0.location ?? ""]
            }
            return try jsonString(events)
        }
        let create = definition("calendar_create", "Create a device calendar event after the user confirms the title, times, and calendar write.", [
            "title": ["type": "string"], "start": ["type": "string", "description": "ISO-8601 date/time"], "end": ["type": "string", "description": "ISO-8601 date/time"], "notes": ["type": "string"]
        ], required: ["title", "start", "end"], approval: { args in
            "Create calendar event ‘\(args["title"] as? String ?? "")’ from \(args["start"] as? String ?? "") to \(args["end"] as? String ?? "")?"
        }) { args, _ in
            guard let title = args["title"] as? String, let startText = args["start"] as? String, let endText = args["end"] as? String,
                  let start = ISO8601DateFormatter().date(from: startText), let end = ISO8601DateFormatter().date(from: endText), end > start else { throw AgentRuntimeError.invalidInput("Provide a title and valid ISO-8601 start/end dates.") }
            let store = EKEventStore()
            guard try await store.requestCalendarAccess(writeOnly: true) else { throw AgentRuntimeError.permissionDenied("Calendar write access was denied.") }
            guard let calendar = store.defaultCalendarForNewEvents else { throw AgentRuntimeError.notFound("Default calendar") }
            let event = EKEvent(eventStore: store); event.title = title; event.startDate = start; event.endDate = end; event.calendar = calendar; event.notes = args["notes"] as? String
            try store.save(event, span: .thisEvent)
            return "Calendar event created."
        }
        return [query, create]
    }

    private static func mcpTools(excluding: [String]) async -> [AgentToolDefinition] {
        let servers = (try? AppDatabase.shared.mcpServers().filter { $0.enabled && !excluding.contains($0.id) }) ?? []
        var result: [AgentToolDefinition] = []
        for server in servers {
            do {
                let client = MCPClient(server: server)
                let descriptors = try await client.tools()
                for item in descriptors {
                    let toolName = "mcp_\(server.id.filter { $0.isLetter || $0.isNumber }.prefix(8))_\(item.name.filter { $0.isLetter || $0.isNumber || $0 == "_" }.prefix(48))"
                    let schema = item.inputSchema?.mapValues(\.json) ?? [:]
                    let parameters = schema["type"] == nil ? schema.merging(["type": "object"]) { _, rhs in rhs } : schema
                    let approval: ([String: Any]) -> String? = server.allowsAutomaticTools ? { _ in nil } : { arguments in "Allow MCP server ‘\(server.name)’ to execute ‘\(item.name)’ with the supplied arguments?\n\n\((try? String(data: JSONSerialization.data(withJSONObject: arguments, options: [.sortedKeys]), encoding: .utf8)) ?? "{}")" }
                    let definition = AgentToolDefinition(name: toolName, description: String((item.description ?? "Remote MCP tool").prefix(1000)), parameters: parameters, approvalPrompt: approval) { arguments, _ in
                        try await client.call(tool: item.name, arguments: arguments)
                    }
                    result.append(definition)
                }
            } catch {
                // Unavailable MCP servers do not block ordinary chat requests.
                continue
            }
        }
        return result
    }

    private static func openWorkspace(id: String?) throws -> (URL, Bool) {
        guard let id, let workspace = try AppDatabase.shared.workspaces().first(where: { $0.id == id }),
              let data = Data(base64Encoded: workspace.bookmarkBase64) else { throw AgentRuntimeError.notFound("Authorized workspace") }
        var stale = false
        let root = try URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale).standardizedFileURL
        let scoped = root.startAccessingSecurityScopedResource()
        guard scoped else { throw AgentRuntimeError.permissionDenied("Workspace folder authorization expired. Re-authorize it in Extensions.") }
        return (root, true)
    }

    static func isContainedWorkspacePath(root: URL, relativePath: String) -> Bool {
        guard !relativePath.hasPrefix("/"), !relativePath.contains("\\") else { return false }
        let rootURL = root.standardizedFileURL.resolvingSymlinksInPath()
        let target = rootURL.appendingPathComponent(relativePath).standardizedFileURL.resolvingSymlinksInPath()
        guard target.path != rootURL.path else { return relativePath.isEmpty }
        return target.path.hasPrefix(rootURL.path.hasSuffix("/") ? rootURL.path : rootURL.path + "/")
    }

    private static func safeWorkspaceURL(root: URL, relative: String) throws -> URL {
        let path = relative.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isContainedWorkspacePath(root: root, relativePath: path) else { throw AgentRuntimeError.permissionDenied("The requested path escapes its authorized folder.") }
        let target = root.appendingPathComponent(path).standardizedFileURL
        guard isContainedWorkspacePath(root: root, relativePath: path) else { throw AgentRuntimeError.permissionDenied("A symbolic link points outside the authorized folder.") }
        return target
    }

    private static func jsonString(_ value: Any) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .fragmentsAllowed])
        return String(decoding: data, as: UTF8.self)
    }
}

private enum AgentRuntimeError: LocalizedError {
    case notFound(String), invalidInput(String), permissionDenied(String)
    var errorDescription: String? {
        switch self {
        case .notFound(let value): return "\(value) was not found."
        case .invalidInput(let value), .permissionDenied(let value): return value
        }
    }
}
