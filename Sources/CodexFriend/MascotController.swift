import AppKit
import SwiftUI

/// Окно маскота. Два режима: свободный (живёт где угодно на экране) и в чёлке.
final class MascotController {
    private let store: SessionStore
    private let permissions: PermissionCenter
    private let model = MascotModel()
    private var panel: MascotPanel?
    private var celebrateUntil = Date.distantPast
    private var dragStart: (mouse: NSPoint, origin: NSPoint)?
    private var timer: Timer?
    private var hovering = false
    private var peekUntil = Date.distantPast
    private var lastWaitingCount = 0
    private var gazeTimer: Timer?
    private var gaze = CGVector.zero
    private var pokedAt = Date.distantPast
    private var reactionToken = 0

    var onDockChanged: (() -> Void)?

    static let size = NSSize(width: 260, height: 250)
    static let faceCenter: CGFloat = 32
    private static let dockedLevel = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)

    static var visible: Bool {
        get { UserDefaults.standard.object(forKey: "mascotVisible") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "mascotVisible") }
    }

    private static var dockedSaved: Bool {
        get { UserDefaults.standard.bool(forKey: "mascotDocked") }
        set { UserDefaults.standard.set(newValue, forKey: "mascotDocked") }
    }

    var canDock: Bool { NotchGeometry.notchRect() != nil }
    var isDocked: Bool { model.docked }

    init(store: SessionStore, permissions: PermissionCenter) {
        self.store = store
        self.permissions = permissions
        model.onPermission = { [weak permissions] id, action in permissions?.act(id, action) }
        model.onTap = { [weak self] in self?.openRelevantSession() }
        model.onDragChanged = { [weak self] in self?.dragChanged() }
        model.onDragEnded = { [weak self] in self?.dragEnded() }
        model.onHover = { [weak self] in self?.hoverChanged($0) }
        model.onOpen = { Editor.open(cwd: $0, sessionID: $1) }
        model.docked = Self.dockedSaved && canDock

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.screensChanged() }

        // раз в полминуты пересчитываем — чтобы вовремя уснуть
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.update() }
        // 15 раз в секунду смотрим, где мышка — дёшево и без лишних разрешений
        gazeTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 15, repeats: true) { [weak self] _ in self?.updateGaze() }
        update()
        if Self.visible { show() }
    }

    func setVisible(_ visible: Bool) {
        Self.visible = visible
        if visible { show() } else { panel?.orderOut(nil) }
    }

    func toggleDock() {
        if model.docked { undock() } else if canDock { dock() }
    }

    // MARK: - Состояние

    func update() {
        let sessions = store.sorted
        model.dots = sessions.prefix(5).map { Self.color(for: $0.state) }
        model.rows = sessions.map {
            MascotRow(id: $0.id, emoji: $0.state.emoji, project: $0.project,
                      activity: $0.statusLine, cwd: $0.cwd)
        }

        if let ask = permissions.pending.first {
            model.permission = PermissionCardData(id: ask.id, project: ask.project, title: ask.title,
                                                  detail: ask.detail, note: ask.note,
                                                  more: permissions.pending.count - 1)
        } else {
            model.permission = nil
        }

        let waiting = sessions.filter { $0.state == .waiting }
        let working = sessions.filter { $0.state == .working }.sorted { $0.lastUpdate > $1.lastUpdate }

        defer {
            // в чёлке: когда кто-то начал ждать тебя — ненадолго раскрываемся
            if waiting.count > lastWaitingCount { peek(seconds: 4) }
            lastWaitingCount = waiting.count
            // пока висит запрос разрешения, остров держим раскрытым
            if model.permission != nil { setExpanded(true) } else if !hovering && Date() >= peekUntil { setExpanded(false) }
            if model.docked && model.expanded { layoutDocked() }
        }

        if Date() < celebrateUntil { return }

        if let w = waiting.first {
            model.mood = .waiting
            model.bubble = "\(w.project): \(w.activity ?? "жду тебя")" + Self.more(waiting.count)
        } else if let w = working.first {
            model.mood = .working
            let activity = w.activity ?? "Думаю…"
            model.bubble = sessions.count > 1 ? "\(w.project): \(activity)" + Self.more(working.count) : activity
        } else if sessions.contains(where: { Date().timeIntervalSince($0.lastUpdate) < 10 * 60 })
                    || Date().timeIntervalSince(pokedAt) < 20
                    || model.dancing {   // под музыку не спится
            model.mood = .idle
            model.bubble = nil
        } else {
            model.mood = .sleeping
            model.bubble = nil
        }
    }

    func celebrate(_ session: Session) {
        celebrateUntil = Date().addingTimeInterval(3)
        model.mood = .happy
        model.bubble = session.summary.map { "\(session.project): \($0)" } ?? "Готово: \(session.project)"
        peek(seconds: 3)
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.05) { [weak self] in self?.update() }
    }

    /// Короткая реакция: зажмуриться, если команда упала, или подпрыгнуть от радости
    func react(_ reaction: Reaction) {
        reactionToken += 1
        let token = reactionToken
        model.reaction = reaction
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { [weak self] in
            guard let self, self.reactionToken == token else { return }
            self.model.reaction = nil
        }
    }

    // MARK: - Музыка

    func musicChanged(_ playing: Bool) {
        model.dancing = playing
        if !playing { model.beat = nil }
        update()
    }

    func musicBeat(_ beat: BeatInfo) {
        model.beat = beat
    }

    // MARK: - Взгляд

    private func updateGaze() {
        guard let panel, panel.isVisible else { return }
        let mouse = NSEvent.mouseLocation

        // где у маскота глаза, в координатах экрана
        let center: NSPoint
        if model.docked, let notch = NotchGeometry.notchRect() {
            center = NSPoint(x: notch.minX - Island.wing / 2, y: notch.midY)
        } else {
            center = NSPoint(x: panel.frame.midX, y: panel.frame.minY + Self.faceCenter)
        }
        let dx = mouse.x - center.x
        let dy = mouse.y - center.y
        let dist = hypot(dx, dy)

        // спит — но если подвести мышку вплотную, просыпается
        if model.mood == .sleeping {
            if dist < 70 && dragStart == nil {
                pokedAt = Date()
                update()
            }
            return
        }

        var target = CGVector.zero
        if dist > 1 && dist < 320 && dragStart == nil {
            let k = min(1, dist / 60)
            target = CGVector(dx: dx / dist * k, dy: -dy / dist * k)   // в SwiftUI ось y смотрит вниз
        }
        // сглаживаем, чтобы глаза двигались плавно, а не прыгали
        gaze = CGVector(dx: gaze.dx + (target.dx - gaze.dx) * 0.35,
                        dy: gaze.dy + (target.dy - gaze.dy) * 0.35)
        if abs(gaze.dx - model.gaze.dx) > 0.02 || abs(gaze.dy - model.gaze.dy) > 0.02 {
            model.gaze = gaze
        }
    }

    private static func more(_ count: Int) -> String {
        count > 1 ? "  (+\(count - 1))" : ""
    }

    private static func color(for state: SessionState) -> Color {
        switch state {
        case .waiting: return Color(red: 0.98, green: 0.70, blue: 0.20)
        case .working: return Color(red: 0.30, green: 0.78, blue: 0.45)
        case .done, .idle: return Color.gray.opacity(0.55)
        }
    }

    // MARK: - Клик и перетаскивание

    /// Клик по маскоту: открыть сессию, которая ждёт, иначе самую свежую
    private func openRelevantSession() {
        let sessions = store.sorted
        let target = sessions.first { $0.state == .waiting }
            ?? sessions.max { $0.lastUpdate < $1.lastUpdate }
        if let target { Editor.open(cwd: target.cwd, sessionID: target.id) }
    }

    private func dragChanged() {
        guard let panel else { return }
        let mouse = NSEvent.mouseLocation

        if model.docked {
            // тянем остров вниз — маскот вылезает из чёлки и дальше едет за мышкой
            if let notch = NotchGeometry.notchRect(), mouse.y < notch.minY - 50 {
                undock(at: mouse)
            }
            return
        }
        guard model.absorbStart == nil else { return }   // уже втягивается

        if dragStart == nil { dragStart = (mouse, panel.frame.origin) }
        guard let start = dragStart else { return }
        let origin = NSPoint(x: start.origin.x + mouse.x - start.mouse.x,
                             y: start.origin.y + mouse.y - start.mouse.y)
        let frame = freeFrame(origin: origin)
        panel.setFrame(frame, display: true)
        applyGoo(frame)
    }

    private func dragEnded() {
        dragStart = nil
        guard !model.docked, model.absorbStart == nil, let panel else { return }
        if isNearNotch(panel.frame) {
            dock()
        } else {
            saveOrigin()
            // отпустили не дотянув — капля втягивается обратно в чёлку
            if model.goo != nil {
                model.goo = nil
                model.nearNotch = false
                panel.setFrame(NSRect(origin: panel.frame.origin, size: Self.size), display: true)
            }
        }
    }

    /// Центр маскота достаточно близко, чтобы при отпускании уйти в чёлку
    private func isNearNotch(_ frame: NSRect) -> Bool {
        guard let notch = NotchGeometry.notchRect() else { return false }
        let creature = NSPoint(x: frame.midX, y: frame.minY + Self.faceCenter)
        return abs(creature.x - notch.midX) < notch.width / 2 + 50
            && notch.minY - creature.y < 45
    }

    // MARK: - Жидкость у чёлки

    /// Насколько маскот близко к чёлке и где она в координатах окна
    private func gooState(for frame: NSRect) -> GooState? {
        guard let notch = NotchGeometry.notchRect() else { return nil }
        let creature = NSPoint(x: frame.midX, y: frame.minY + Self.faceCenter)
        let dxOut = max(0, abs(creature.x - notch.midX) - notch.width / 2)
        let dy = max(0, notch.minY - creature.y)
        let proximity = max(0, 1 - hypot(dxOut, dy) / 150)
        guard proximity > 0 else { return nil }
        let local = CGRect(x: notch.minX - frame.minX, y: frame.maxY - notch.maxY,
                           width: notch.width, height: notch.height)
        return GooState(notch: local, proximity: proximity)
    }

    /// Рядом с чёлкой окно вытягивается вверх до края экрана, чтобы капля и чёлка были на одном холсте
    private func freeFrame(origin: NSPoint) -> NSRect {
        var frame = NSRect(origin: origin, size: Self.size)
        if let notch = NotchGeometry.notchRect(), gooState(for: frame) != nil {
            frame.size.height = max(Self.size.height, notch.maxY - origin.y)
        }
        return frame
    }

    private func applyGoo(_ frame: NSRect) {
        let goo = gooState(for: frame)
        if model.goo != goo { model.goo = goo }
        let dark = (goo?.proximity ?? 0) > 0.5          // ближе ~75 pt — темнеет и тянется
        if model.nearNotch != dark { model.nearNotch = dark }
    }

    // MARK: - Чёлка

    private func dock() {
        guard let panel, let notch = NotchGeometry.notchRect() else { return }
        if model.nearNotch {
            startAbsorb()
            return
        }
        // из меню: сначала подлетаем к чёлке, потом втягиваемся
        let origin = NSPoint(x: notch.midX - Self.size.width / 2, y: notch.minY - Self.faceCenter - 25)
        let frame = freeFrame(origin: origin)
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.25
            panel.animator().setFrame(frame, display: true)
        }, completionHandler: { [weak self] in
            self?.applyGoo(frame)
            self?.startAbsorb()
        })
    }

    private func startAbsorb() {
        model.absorbing = true
        model.nearNotch = true
        model.absorbStart = Date()
        DispatchQueue.main.asyncAfter(deadline: .now() + GooView.absorbDuration) { [weak self] in
            self?.finishDock()
        }
    }

    private func finishDock() {
        model.absorbStart = nil
        model.goo = nil
        model.absorbing = false
        model.nearNotch = false
        model.expanded = false
        model.docked = true
        Self.dockedSaved = true
        layoutDocked()
        onDockChanged?()
    }

    private func undock(at mouse: NSPoint? = nil) {
        guard let panel else { return }
        model.expanded = false
        model.docked = false
        Self.dockedSaved = false
        panel.level = .floating

        let origin: NSPoint
        if let mouse {
            origin = NSPoint(x: mouse.x - Self.size.width / 2, y: mouse.y - Self.faceCenter)
            dragStart = (mouse, origin)          // продолжаем тащить без отпускания кнопки
        } else if let notch = NotchGeometry.notchRect() {
            origin = NSPoint(x: notch.midX - Self.size.width / 2, y: notch.minY - Self.size.height - 20)
        } else {
            origin = Self.savedOrigin()
        }
        let frame = freeFrame(origin: origin)
        panel.setFrame(frame, display: true)
        applyGoo(frame)

        // выныривает из капли: был крошечным — вырастает
        model.absorbing = true
        DispatchQueue.main.async { [weak self] in self?.model.absorbing = false }

        saveOrigin()
        onDockChanged?()
    }

    private func layoutDocked() {
        guard let panel, let notch = NotchGeometry.notchRect() else { return }
        if model.notchSize != notch.size { model.notchSize = notch.size }
        panel.level = Self.dockedLevel

        let collapsedW = notch.width + 2 * Island.wing
        let w = model.expanded ? max(collapsedW, Island.expandedWidth) : collapsedW
        let h = model.expanded ? notch.height + expandedContentHeight() : notch.height + Island.bounceRoom
        panel.setFrame(NSRect(x: notch.midX - w / 2, y: notch.maxY - h, width: w, height: h), display: true)
    }

    private func expandedContentHeight() -> CGFloat {
        let rows = CGFloat(max(1, min(model.rows.count, Island.maxRows)))
        let top: CGFloat = model.permission != nil ? 150 : (model.bubble == nil ? 0 : 36)
        return 8 + top + rows * 22 + 16
    }

    private func hoverChanged(_ isHovering: Bool) {
        hovering = isHovering
        if isHovering { setExpanded(true) } else if Date() >= peekUntil && model.permission == nil { setExpanded(false) }
    }

    private func peek(seconds: Double) {
        guard model.docked else { return }
        peekUntil = Date().addingTimeInterval(seconds)
        setExpanded(true)
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds + 0.05) { [weak self] in
            guard let self, !self.hovering, Date() >= self.peekUntil, self.model.permission == nil else { return }
            self.setExpanded(false)
        }
    }

    private func setExpanded(_ expanded: Bool) {
        guard model.docked, model.expanded != expanded else { return }
        model.expanded = expanded
        if expanded {
            layoutDocked()   // сначала увеличиваем окно, потом SwiftUI анимирует остров
        } else {
            // наоборот: даём острову свернуться и только потом уменьшаем окно
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                guard let self, !self.model.expanded, self.model.docked else { return }
                self.layoutDocked()
            }
        }
    }

    private func screensChanged() {
        guard model.docked else { return }
        if canDock { layoutDocked() } else { undock() }   // например, закрыл крышку и работаешь на внешнем мониторе
    }

    // MARK: - Окно

    private func show() {
        if panel == nil { panel = makePanel() }
        if model.docked { layoutDocked() }
        panel?.orderFrontRegardless()
    }

    private func makePanel() -> MascotPanel {
        let p = MascotPanel(contentRect: NSRect(origin: Self.savedOrigin(), size: Self.size),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = .floating
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

        let host = FirstMouseHostingView(rootView: MascotView(model: model))
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: Self.size)
        host.autoresizingMask = [.width, .height]
        p.contentView = host
        return p
    }

    private func saveOrigin() {
        guard let origin = panel?.frame.origin, !model.docked else { return }
        UserDefaults.standard.set(Double(origin.x), forKey: "mascotX")
        UserDefaults.standard.set(Double(origin.y), forKey: "mascotY")
    }

    private static func savedOrigin() -> NSPoint {
        let d = UserDefaults.standard
        if let x = d.object(forKey: "mascotX") as? Double, let y = d.object(forKey: "mascotY") as? Double {
            return NSPoint(x: x, y: y)
        }
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return NSPoint(x: screen.maxX - size.width - 16, y: screen.minY + 8)
    }
}

final class MascotPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    // разрешаем окну стоять прямо у верхнего края, поверх менюбара
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Чтобы клик срабатывал сразу, даже когда окно не активно
private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
