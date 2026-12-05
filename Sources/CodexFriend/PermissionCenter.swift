import Foundation

enum PermissionAction {
    case allow, deny, handOff
}

/// Один висящий запрос разрешения. `reply` отвечает хуку — и Codex продолжает.
struct PermissionAsk {
    let id = UUID()
    let sessionID: String
    let toolUseID: String?
    let cwd: String
    let project: String
    let title: String          // «Команда», «Правка файла»…
    let detail: String         // полная команда / путь — показываем целиком
    let note: String?          // описание, которое я сам дал команде
    let reply: (Data) -> Void
}

/// Разрешения из чёлки. Если ничего не нажал за `timeout` — запрос уходит в обычный диалог в редакторе.
final class PermissionCenter {
    private(set) var pending: [PermissionAsk] = []
    var onChange: (() -> Void)?
    var onDecision: ((_ sessionID: String) -> Void)?
    var canShow: () -> Bool = { true }

    static let timeout: TimeInterval = 45

    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "permissionsInNotch") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "permissionsInNotch") }
    }

    func receive(_ e: [String: Any], reply: @escaping (Data) -> Void) {
        let cwd = e["cwd"] as? String ?? ""
        let project = cwd.isEmpty ? "без папки" : (cwd as NSString).lastPathComponent

        // Выключено, маскот скрыт или ты и так смотришь на этот проект — пусть спросит как обычно
        guard Self.enabled, canShow(), !Focus.isLookingAt(project: project) else {
            reply(Data())
            return
        }

        let tool = e["tool_name"] as? String ?? "?"
        let input = e["tool_input"] as? [String: Any] ?? [:]
        let (title, detail, note) = Self.describe(tool: tool, input: input, cwd: cwd)

        let ask = PermissionAsk(sessionID: e["session_id"] as? String ?? "",
                                toolUseID: e["tool_use_id"] as? String,
                                cwd: cwd, project: project,
                                title: title, detail: detail, note: note, reply: reply)
        pending.append(ask)
        Notifier.alert(title: "🟡 \(project)", body: "Нужно разрешение: \(title)", sound: "Funk")
        onChange?()

        let id = ask.id
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.timeout) { [weak self] in
            self?.resolve(id, body: Data())   // не успел — отдаём редактору
        }
    }

    func act(_ id: UUID, _ action: PermissionAction) {
        guard let ask = pending.first(where: { $0.id == id }) else { return }
        switch action {
        case .allow:
            resolve(id, body: Self.decision(["behavior": "allow"]))
            onDecision?(ask.sessionID)
        case .deny:
            resolve(id, body: Self.decision([
                "behavior": "deny",
                "message": "Пользователь отклонил это действие в Codex Friend.",
            ]))
            onDecision?(ask.sessionID)
        case .handOff:
            resolve(id, body: Data())   // пустой ответ = Codex покажет обычный диалог
            Editor.open(cwd: ask.cwd, sessionID: ask.sessionID)
        }
    }

    /// Если на запрос уже ответили другим путём (в редакторе, Esc, новый промпт) — убираем карточку
    func observe(_ e: [String: Any]) {
        guard !pending.isEmpty, let event = e["hook_event_name"] as? String,
              let sid = e["session_id"] as? String else { return }
        let toolUseID = e["tool_use_id"] as? String
        let stale = pending.filter { ask in
            guard ask.sessionID == sid else { return false }
            switch event {
            case "Stop", "Interrupt", "UserPromptSubmit", "SessionEnd":
                return true
            case "PostToolUse":
                return toolUseID != nil && ask.toolUseID == toolUseID
            default:
                return false
            }
        }
        for ask in stale { resolve(ask.id, body: Data()) }
    }

    private func resolve(_ id: UUID, body: Data) {
        guard let i = pending.firstIndex(where: { $0.id == id }) else { return }
        let ask = pending.remove(at: i)
        ask.reply(body)
        onChange?()
    }

    private static func decision(_ d: [String: Any]) -> Data {
        let obj: [String: Any] = ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": d]]
        return (try? JSONSerialization.data(withJSONObject: obj)) ?? Data()
    }

    private static func describe(tool: String, input: [String: Any], cwd: String) -> (String, String, String?) {
        func path(_ key: String) -> String {
            guard let p = input[key] as? String else { return "" }
            return !cwd.isEmpty && p.hasPrefix(cwd + "/") ? String(p.dropFirst(cwd.count + 1)) : p
        }
        switch tool {
        case "Bash":
            return ("Команда", input["command"] as? String ?? "", input["description"] as? String)
        case "Edit", "MultiEdit":
            return ("Правка файла", path("file_path"), nil)
        case "Write":
            return ("Запись файла", path("file_path"), nil)
        case "NotebookEdit":
            return ("Правка ноутбука", path("notebook_path"), nil)
        case "WebFetch":
            return ("Открыть страницу", input["url"] as? String ?? "", nil)
        default:
            let json = (try? JSONSerialization.data(withJSONObject: input, options: [.prettyPrinted, .sortedKeys]))
                .map { String(decoding: $0, as: UTF8.self) } ?? ""
            return (tool, json, nil)
        }
    }
}
