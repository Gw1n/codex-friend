import SwiftUI

/// Маскот в чёлке: чёрный «остров», чуть шире выреза.
/// Слева выглядывают глаза и курсор, справа — точки статуса. При наведении раскрывается вниз.
struct IslandView: View {
    @ObservedObject var model: MascotModel

    var body: some View {
        TimelineView(.animation(minimumInterval: model.mood == .sleeping ? 1.0 / 8 : 1.0 / 30)) { ctx in
            island(t: ctx.date.timeIntervalSinceReferenceDate)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func island(t: Double) -> some View {
        let notch = model.notchSize
        let collapsedW = notch.width + 2 * Island.wing
        // когда ждёт тебя — остров «вздрагивает»
        let bounce = model.mood == .waiting && !model.expanded ? 3 * abs(sin(t * 5)) : 0.0
        let beat = model.dancing ? model.beat : nil
        let pulse = Creature.pulse(beat, at: t, mood: model.mood)

        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                IslandFace(t: t, mood: model.mood, gaze: model.gaze, reaction: model.reaction,
                           pulse: pulse, vibing: beat != nil && (model.mood == .idle || model.mood == .sleeping))
                    .frame(width: Island.wing, height: notch.height)
                Spacer(minLength: 0)
                StatusDots(colors: model.dots)
                    .scaleEffect(1 + 0.35 * pulse)   // точки пульсируют на долях
                    .frame(width: Island.wing, height: notch.height)
            }
            .frame(width: collapsedW, height: notch.height)

            if model.expanded {
                ExpandedList(model: model)
                    .transition(.opacity)
            }
        }
        .padding(.bottom, bounce)
        .frame(width: model.expanded ? max(collapsedW, Island.expandedWidth) : collapsedW)
        .background(NotchShape(radius: model.expanded ? 18 : 10).fill(Color.black))
        .contentShape(Rectangle())
        .onHover { model.onHover?($0) }
        .animation(.spring(response: 0.32, dampingFraction: 0.82), value: model.expanded)
    }
}

/// Глаза + курсор на левом «крыле» острова
struct IslandFace: View {
    let t: Double
    let mood: Mood
    var gaze = CGVector.zero
    var reaction: Reaction? = nil
    var pulse = 0.0
    var vibing = false

    let paper = Creature.mint
    let amber = Color(red: 0.98, green: 0.66, blue: 0.18)

    var body: some View {
        Canvas { c, size in
            let shake = reaction == .oops ? 1.2 * sin(t * 45) : 0.0
            let hop = reaction == .yay ? -1.5 * abs(sin(t * 9)) : -2 * pulse
            let cx = size.width / 2 - 3 + shake
            let cy = size.height / 2 + hop
            let line = StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round)

            if reaction == .oops {
                for (i, dx) in [-4.5, 4.5].enumerated() {
                    let x = cx + dx
                    let dir = i == 0 ? 1.0 : -1.0
                    var p = Path()
                    p.move(to: CGPoint(x: x - 2 * dir, y: cy - 2.5))
                    p.addLine(to: CGPoint(x: x + 2 * dir, y: cy))
                    p.addLine(to: CGPoint(x: x - 2 * dir, y: cy + 2.5))
                    c.stroke(p, with: .color(paper), style: line)
                }
            } else {
                let shape: Mood = reaction == .yay || (vibing && reaction == nil) ? .happy : mood
                switch shape {
                case .sleeping, .happy:
                    for dx in [-4.5, 4.5] {
                        let x = cx + dx
                        var p = Path()
                        if shape == .sleeping {
                            p.move(to: CGPoint(x: x - 2.5, y: cy))
                            p.addQuadCurve(to: CGPoint(x: x + 2.5, y: cy), control: CGPoint(x: x, y: cy + 2.5))
                        } else {
                            p.move(to: CGPoint(x: x - 2.5, y: cy + 1))
                            p.addQuadCurve(to: CGPoint(x: x + 2.5, y: cy + 1), control: CGPoint(x: x, y: cy - 3))
                        }
                        c.stroke(p, with: .color(paper), style: line)
                    }
                default:
                    let blink = t.truncatingRemainder(dividingBy: 4.3) < 0.13
                    let following = abs(gaze.dx) + abs(gaze.dy) > 0.05
                    let lookX = following ? gaze.dx * 2 : (mood == .working ? 1.8 * sin(t * 2.5) : 0.0)
                    let lookY = following ? gaze.dy * 1.2 : 0.0
                    let h = blink ? 1.0 : (mood == .waiting ? 6.0 : 4.5)
                    for dx in [-4.5, 4.5] {
                        c.fill(Path(ellipseIn: CGRect(x: cx + dx + lookX - 1.5, y: cy + lookY - h / 2, width: 3, height: h)),
                               with: .color(paper))
                    }
                }
            }

            let caretOn: Bool = mood == .sleeping ? false : (mood == .waiting ? sin(t * 12) > 0 : sin(t * 6) > -0.2)
            let caretColor = mood == .waiting ? amber : paper
            c.fill(Path(roundedRect: CGRect(x: cx + 11, y: cy - 5, width: 2, height: 10), cornerRadius: 1),
                   with: .color(caretColor.opacity(caretOn ? 1 : 0.2)))
        }
    }
}

struct StatusDots: View {
    let colors: [Color]

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(colors.prefix(4).enumerated()), id: \.offset) { _, color in
                Circle().fill(color).frame(width: 5, height: 5)
            }
        }
    }
}

/// Содержимое раскрытого острова: что происходит + список вкладок
struct ExpandedList: View {
    @ObservedObject var model: MascotModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let ask = model.permission {
                PermissionCard(ask: ask, dark: true) { model.onPermission?(ask.id, $0) }
                    .padding(.bottom, 6)
            } else if let bubble = model.bubble {
                Text(bubble)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white)
                    .lineLimit(2)
                    .padding(.bottom, 4)
            }
            if model.rows.isEmpty {
                Text("Нет активных сессий")
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.5))
                    .frame(height: 18)
            }
            ForEach(model.rows.prefix(Island.maxRows)) { row in
                Button { model.onOpen?(row.cwd, row.id) } label: {
                    HStack(spacing: 6) {
                        Text(row.emoji)
                        Text(row.project).fontWeight(.semibold)
                        Text(row.activity)
                            .foregroundColor(.white.opacity(0.55))
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 0)
                    }
                    .font(.system(size: 11))
                    .foregroundColor(.white)
                    .frame(height: 18)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Прямоугольник с плоским верхом и скруглёнными нижними углами — как продолжение чёлки
struct NotchShape: Shape {
    var radius: CGFloat

    var animatableData: CGFloat {
        get { radius }
        set { radius = newValue }
    }

    func path(in r: CGRect) -> Path {
        let rad = min(radius, r.height / 2, r.width / 2)
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - rad))
        p.addQuadCurve(to: CGPoint(x: r.maxX - rad, y: r.maxY), control: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + rad, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - rad), control: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}
