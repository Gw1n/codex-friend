import AppKit

/// Иконка в менюбаре: общий статус + список сессий.
final class StatusBarController: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let store: SessionStore
    private let mascot: MascotController
    private let music: MusicWatcher

    init(store: SessionStore, mascot: MascotController, music: MusicWatcher) {
        self.store = store
        self.mascot = mascot
        self.music = music
        super.init()
        refresh()
    }

    func refresh() {
        let sessions = store.sorted
        let waiting = sessions.filter { $0.state == .waiting }.count
        let working = sessions.filter { $0.state == .working }.count

        let title: String
        if waiting > 0 { title = "🟡 \(waiting)" }
        else if working > 0 { title = "🟢 \(working)" }
        else if sessions.contains(where: { $0.state == .done }) { title = "✅" }
        else { title = "" }

        item.button?.title = title
        item.button?.image = NSImage(systemSymbolName: "terminal", accessibilityDescription: "Codex Friend")
        item.button?.imagePosition = title.isEmpty ? .imageOnly : .imageLeading
        item.button?.toolTip = "Codex Friend"
        item.menu = buildMenu(sessions)
    }

    private func buildMenu(_ sessions: [Session]) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false

        if sessions.isEmpty {
            let empty = NSMenuItem(title: "Нет активных сессий", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        }
        for s in sessions {
            let mi = NSMenuItem(title: s.project, action: #selector(openSession(_:)), keyEquivalent: "")
            mi.target = self
            mi.representedObject = s.id
            mi.attributedTitle = Self.title(for: s)
            mi.toolTip = s.cwd
            menu.addItem(mi)
        }

        menu.addItem(.separator())

        let desktop = NSMenuItem(title: "Открывать чаты в приложении Codex",
                                 action: #selector(toggleDesktop), keyEquivalent: "")
        desktop.target = self
        desktop.state = Editor.opensCodexApp ? .on : .off
        menu.addItem(desktop)

        let clear = NSMenuItem(title: "Убрать завершённые", action: #selector(clearDone), keyEquivalent: "")
        clear.target = self
        menu.addItem(clear)

        let pet = NSMenuItem(title: "Показывать маскота", action: #selector(toggleMascot), keyEquivalent: "")
        pet.target = self
        pet.state = MascotController.visible ? .on : .off
        menu.addItem(pet)

        let dock = NSMenuItem(title: mascot.isDocked ? "Достать из чёлки" : "Спрятать в чёлку",
                              action: #selector(toggleDock), keyEquivalent: "")
        dock.target = self
        dock.isEnabled = mascot.canDock && MascotController.visible
        menu.addItem(dock)

        let dance = NSMenuItem(title: "Танцевать под Spotify", action: #selector(toggleDance), keyEquivalent: "")
        dance.target = self
        dance.state = MusicWatcher.enabled ? .on : .off
        menu.addItem(dance)

        let perms = NSMenuItem(title: "Разрешения прямо в маскоте", action: #selector(togglePermissions), keyEquivalent: "")
        perms.target = self
        perms.state = PermissionCenter.enabled ? .on : .off
        menu.addItem(perms)

        let notify = NSMenuItem(title: "Звук и уведомления", action: #selector(toggleNotifications), keyEquivalent: "")
        notify.target = self
        notify.state = Notifier.enabled ? .on : .off
        menu.addItem(notify)

        let quiet = NSMenuItem(title: "Без звука ночью (\(QuietHours.from):00–\(QuietHours.to):00)",
                               action: #selector(toggleQuiet), keyEquivalent: "")
        quiet.target = self
        quiet.state = QuietHours.enabled ? .on : .off
        menu.addItem(quiet)

        let login = NSMenuItem(title: "Запускать при входе", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = LoginItem.isEnabled ? .on : .off
        menu.addItem(login)

        menu.addItem(.separator())

        let quit = NSMenuItem(title: "Выйти", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        menu.addItem(quit)
        return menu
    }

    private static func title(for s: Session) -> NSAttributedString {
        let result = NSMutableAttributedString(
            string: "\(s.state.emoji) \(s.project)",
            attributes: [.font: NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)]
        )
        var details: [String] = []
        if !s.statusLine.isEmpty { details.append(s.statusLine) }
        if let p = s.lastPrompt, s.state != .idle { details.append("«\(p)»") }
        if !details.isEmpty {
            result.append(NSAttributedString(
                string: "\n" + details.joined(separator: "\n"),
                attributes: [
                    .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
                    .foregroundColor: NSColor.secondaryLabelColor,
                ]
            ))
        }
        return result
    }

    // MARK: - Actions

    @objc private func openSession(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String, let session = store.sessions[id] else { return }
        Editor.open(cwd: session.cwd, sessionID: id)
    }

    @objc private func toggleDesktop() {
        Editor.opensCodexApp.toggle()
        refresh()
    }

    @objc private func clearDone() {
        store.clearDone()
    }

    @objc private func toggleMascot() {
        mascot.setVisible(!MascotController.visible)
        refresh()
    }

    @objc private func toggleDock() {
        mascot.toggleDock()
        refresh()
    }

    @objc private func toggleDance() {
        music.setEnabled(!MusicWatcher.enabled)
        refresh()
    }

    @objc private func togglePermissions() {
        PermissionCenter.enabled.toggle()
        refresh()
    }

    @objc private func toggleQuiet() {
        QuietHours.enabled.toggle()
        refresh()
    }

    @objc private func toggleLogin() {
        LoginItem.toggle()
        refresh()
    }

    @objc private func toggleNotifications() {
        Notifier.enabled.toggle()
        refresh()
    }
}
