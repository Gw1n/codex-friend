import AppKit

enum NotchGeometry {
    /// Экран с чёлкой (встроенный дисплей MacBook), если он подключён
    static var screen: NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 }
    }

    /// Прямоугольник чёлки в глобальных координатах экрана
    static func notchRect() -> NSRect? {
        guard let s = screen,
              let left = s.auxiliaryTopLeftArea,
              let right = s.auxiliaryTopRightArea else { return nil }
        let height = s.safeAreaInsets.top
        // Чёлка — это то, что осталось между незакрытыми областями слева и справа
        let width = s.frame.width - left.width - right.width
        guard width > 0 else { return nil }
        return NSRect(x: s.frame.midX - width / 2, y: s.frame.maxY - height, width: width, height: height)
    }
}

/// Размеры «острова» вокруг чёлки
enum Island {
    static let wing: CGFloat = 36          // насколько остров выступает из-под чёлки с каждой стороны
    static let expandedWidth: CGFloat = 340
    static let maxRows = 5
    static let bounceRoom: CGFloat = 6     // запас снизу, чтобы остров мог «вздрагивать»
}
