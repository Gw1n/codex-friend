import AppKit

enum Editor {
    /// Выводит наверх окно редактора с этим проектом (если папка уже открыта — просто фокусирует окно)
    static var opensCodexApp: Bool {
        get { UserDefaults.standard.bool(forKey: "opensCodexApp") }
        set { UserDefaults.standard.set(newValue, forKey: "opensCodexApp") }
    }

    static func open(cwd: String, sessionID: String) {
        if opensCodexApp, UUID(uuidString: sessionID) != nil,
           let url = URL(string: "codex://threads/\(sessionID)"),
           NSWorkspace.shared.open(url) { return }
        guard !cwd.isEmpty else { return }
        let url = URL(fileURLWithPath: cwd)
        if let editor = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Config.editorBundleID) {
            NSWorkspace.shared.open([url], withApplicationAt: editor,
                                    configuration: NSWorkspace.OpenConfiguration(),
                                    completionHandler: nil)
        } else {
            NSWorkspace.shared.open(url)
        }
    }
}
