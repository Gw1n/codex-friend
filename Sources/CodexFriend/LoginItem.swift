import Foundation
import ServiceManagement

/// Автозапуск при входе в систему
enum LoginItem {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    static func toggle() {
        do {
            if isEnabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSLog("CodexFriend: автозапуск не переключился: \(error)")
        }
        // macOS может попросить подтвердить в Настройках → Объекты входа
        if SMAppService.mainApp.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
        }
    }
}
