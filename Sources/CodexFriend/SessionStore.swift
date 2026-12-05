import Foundation

enum SessionState: Int {
    case waiting = 0, working = 1, done = 2, idle = 3   // порядок = приоритет в списке

    var emoji: String {
        switch self {
        case .waiting: return "🟡"
        case .working: return "🟢"
        case .done:    return "✅"
        case .idle:    return "⚪️"
        }
    }
}

/// Одна сессия = одна вкладка Claude (оркестратор). Субагенты отдельно не отслеживаются.
final class Session {
    let id: String
    var cwd: String
    var state: SessionState = .idle
    var activity: String?
    var lastPrompt: String?
    var summary: String?               // первая строка моего последнего ответа
    var workStarted: Date?
    var lastDuration: TimeInterval?
    var lastUpdate = Date()
    var turnID: String?

    init(id: String, cwd: String) {
        self.id = id
        self.cwd = cwd
    }

    var project: String {
        cwd.isEmpty ? "без папки" : (cwd as NSString).lastPathComponent
    }

    /// Строка статуса для меню и острова: «6 мин · Правлю main.py» или «за 6 мин · Починил парсер»
    var statusLine: String {
        switch state {
        case .working, .waiting:
            let elapsed = workStarted.map { SessionStore.duration(Date().timeIntervalSince($0)) }
            return [elapsed, activity].compactMap { $0 }.joined(separator: " · ")
        case .done:
            let took = lastDuration.map { "за " + SessionStore.duration($0) }
            return [took, summary ?? lastPrompt].compactMap { $0 }.joined(separator: " · ")
        case .idle:
            return lastPrompt ?? ""
        }
    }
}

final class SessionStore {
    private(set) var sessions: [String: Session] = [:]
    var onChange: (() -> Void)?
    var onFinished: ((Session) -> Void)?
    var onReaction: ((Reaction) -> Void)?

    var sorted: [Session] {
        sessions.values.sorted {
            $0.state.rawValue != $1.state.rawValue
                ? $0.state.rawValue < $1.state.rawValue
                : $0.project < $1.project
        }
    }

    func handle(_ e: [String: Any]) {
        guard let event = e["hook_event_name"] as? String,
              let sid = e["session_id"] as? String else { return }

        if event == "SessionEnd" {
            sessions[sid] = nil
            onChange?()
            return
        }

        let cwd = e["cwd"] as? String ?? ""
        let s: Session
        if let existing = sessions[sid] {
            s = existing
            if s.cwd.isEmpty { s.cwd = cwd }
        } else {
            s = Session(id: sid, cwd: cwd)
            sessions[sid] = s
        }
        let turnID = e["turn_id"] as? String
        if let turnID, let current = s.turnID, turnID != current,
           event != "UserPromptSubmit" { return }
        if let turnID { s.turnID = turnID }
        s.lastUpdate = Date()

        let tool = e["tool_name"] as? String ?? ""
        let input = e["tool_input"] as? [String: Any] ?? [:]

        switch event {
        case "SessionStart":
            if s.workStarted == nil { s.state = .idle }

        case "UserPromptSubmit":
            if s.state != .working && s.state != .waiting { s.workStarted = Date() }
            s.state = .working
            s.activity = "Думаю…"
            s.lastDuration = nil
            s.summary = nil
            s.lastPrompt = (e["prompt"] as? String).map { Self.short($0, 60) }

        case "PreToolUse":
            if s.workStarted == nil { s.workStarted = Date() }
            s.state = .working
            s.activity = Self.describe(tool: tool, input: input)

        case "PermissionRequest":
            s.state = .waiting
            s.activity = "Нужно разрешение: \(tool)"

        case "PostToolUse":
            guard s.state != .done else { break }
            s.state = .working
            s.activity = "Продолжаю…"
            if tool == "Bash", let code = e["shell_exit_code"] as? Int {
                if code != 0 {
                    s.activity = "Команда завершилась с ошибкой"
                    onReaction?(.oops)
                } else if Self.isWin(input["command"] as? String ?? "") {
                    onReaction?(.yay)
                }
            }

        case "Interrupt":
            s.state = .idle
            s.workStarted = nil
            s.activity = nil

        case "Stop":
            guard s.state != .done else { break }
            s.state = .done
            s.activity = nil
            if let started = s.workStarted { s.lastDuration = Date().timeIntervalSince(started) }
            s.workStarted = nil
            s.summary = (e["last_assistant_message"] as? String)
                .flatMap(Self.firstLine).map { Self.short($0, 90) }
            let body = s.summary ?? "Ответ готов"
            Notifier.notify(title: "✅ \(s.project)", body: body, sound: "Glass", project: s.project)
            onFinished?(s)

        default:
            return
        }
        onChange?()
    }

    /// После ответа из чёлки — снова «работаю»
    func markWorking(_ sid: String) {
        guard let s = sessions[sid], s.state == .waiting else { return }
        s.state = .working
        s.activity = "Продолжаю…"
        onChange?()
    }

    func clearDone() {
        sessions = sessions.filter { $0.value.state != .done && $0.value.state != .idle }
        onChange?()
    }

    func prune() {
        let before = sessions.count
        sessions = sessions.filter { Date().timeIntervalSince($0.value.lastUpdate) < Config.staleAfter }
        if sessions.count != before { onChange?() }
    }

    /// Первая непустая строка без markdown-мусора
    static func firstLine(_ text: String) -> String? {
        for raw in text.components(separatedBy: "\n") {
            var line = raw.trimmingCharacters(in: .whitespaces)
            while line.hasPrefix("#") || line.hasPrefix(">") || line.hasPrefix("- ") || line.hasPrefix("* ") {
                line = String(line.dropFirst()).trimmingCharacters(in: .whitespaces)
            }
            line = line.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
            if !line.isEmpty { return line }
        }
        return nil
    }

    // MARK: - Человекочитаемые описания

    static func describe(tool: String, input: [String: Any]) -> String {
        switch tool {
        case "apply_patch", "Edit", "Write": return "Правлю файлы"
        case "Bash": return "$ " + short(input["command"] as? String ?? "", 45)
        case "WebSearch", "WebFetch": return "Ищу в интернете"
        case "Agent", "Task": return "Передаю подзадачу агенту"
        default:
            if tool.hasPrefix("mcp__") {
                return "Инструмент " + (tool.components(separatedBy: "__").last ?? tool)
            }
            return tool
        }
    }

    /// Успешная команда, которой стоит порадоваться: коммит или прогон тестов
    static func isWin(_ command: String) -> Bool {
        let c = command.lowercased()
        let wins = ["git commit", "pytest", "npm test", "npm run test", "yarn test", "pnpm test",
                    "jest", "vitest", "go test", "cargo test", "swift test", "xcodebuild test", "make test",
                    "python -m unittest", "python3 -m unittest"]
        return wins.contains { c.contains($0) }
    }

    static func duration(_ t: TimeInterval) -> String {
        let minutes = Int(t / 60)
        if minutes < 1 { return "<1 мин" }
        if minutes < 60 { return "\(minutes) мин" }
        return "\(minutes / 60) ч \(minutes % 60) мин"
    }

    static func short(_ s: String, _ limit: Int) -> String {
        let oneLine = s.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        return oneLine.count > limit ? String(oneLine.prefix(limit)) + "…" : oneLine
    }
}
