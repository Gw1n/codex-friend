import AppKit

enum Notifier {
    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "notificationsEnabled") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "notificationsEnabled") }
    }

    /// Системное уведомление + звук. Молчим, если ты и так смотришь на этот проект.
    static func notify(title: String, body: String, sound: String, project: String) {
        guard !Focus.isLookingAt(project: project) else { return }
        alert(title: title, body: body, sound: sound)
    }

    /// То же, но без проверки «смотришь ли ты на проект»
    static func alert(title: String, body: String, sound: String) {
        guard enabled else { return }
        let script = "display notification \(quote(body)) with title \(quote(title))"
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", script]
        try? p.run()

        if !QuietHours.isNow() {
            NSSound(named: NSSound.Name(sound))?.play()
        }
    }

    private static func quote(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}

/// «Ты и так туда смотришь»: на переднем плане редактор, и его активное окно — этот проект
enum Focus {
    static func isLookingAt(project: String) -> Bool {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.bundleIdentifier == Config.editorBundleID else { return false }

        // Окна идут сверху вниз, первое окно редактора — активное
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        let front = windows.first {
            ($0[kCGWindowOwnerPID as String] as? pid_t) == app.processIdentifier
                && ($0[kCGWindowLayer as String] as? Int) == 0
        }
        // Заголовки окон macOS отдаёт только с разрешением на запись экрана.
        // Без него не знаем, какой проект открыт, — считаем, что смотришь, и не шумим.
        guard let title = front?[kCGWindowName as String] as? String, !title.isEmpty else { return true }
        return title.contains(project)
    }
}

/// Тихие часы: уведомления приходят, но без звука
enum QuietHours {
    static let from = 23
    static let to = 8

    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "quietHours") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "quietHours") }
    }

    static func isNow(_ date: Date = Date()) -> Bool {
        guard enabled else { return false }
        let hour = Calendar.current.component(.hour, from: date)
        return hour >= from || hour < to
    }
}
