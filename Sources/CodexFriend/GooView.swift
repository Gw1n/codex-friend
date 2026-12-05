import SwiftUI

/// Где чёлка относительно окна маскота и насколько он к ней близко (0…1)
struct GooState: Equatable {
    var notch: CGRect          // в координатах окна, начало сверху слева
    var proximity: CGFloat
}

/// Жидкий слой: чёлка и тёмное тело маскота рисуются как капли (metaballs).
/// Трюк: размываем фигуры и обрезаем по порогу прозрачности — близкие капли сливаются перемычкой, как ртуть.
struct GooView: View {
    @ObservedObject var model: MascotModel

    static let absorbDuration: Double = 0.35

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: model.goo == nil)) { ctx in
            Canvas { c, size in
                guard let goo = model.goo else { return }

                let absorb = model.absorbStart.map { min(1, ctx.date.timeIntervalSince($0) / Self.absorbDuration) } ?? 0
                let a = absorb * absorb * (3 - 2 * absorb)          // плавный старт и финиш
                let p = max(goo.proximity, CGFloat(a))

                c.addFilter(.alphaThreshold(min: 0.5, color: .black))
                c.addFilter(.blur(radius: 7))
                c.drawLayer { l in
                    // чёлка — с запасом вверх, чтобы верхний край не размывался
                    var notch = goo.notch
                    notch.origin.y -= 20
                    notch.size.height += 20
                    l.fill(Path(roundedRect: notch, cornerRadius: 10), with: .color(.black))

                    let body = CGPoint(x: size.width / 2, y: size.height - MascotController.faceCenter)
                    let anchor = CGPoint(x: min(max(body.x, notch.minX + 14), notch.maxX - 14), y: goo.notch.maxY)

                    // чёлка «тянется» навстречу маскоту
                    let toward = CGPoint(x: anchor.x + (body.x - anchor.x) * 0.15 * p,
                                         y: anchor.y + 4 + 10 * p)
                    l.fill(circle(toward, 6 + 11 * p), with: .color(.black))

                    // пока маскот светлый — тело не рисуем, иначе будет чёрный ореол
                    guard model.nearNotch || absorb > 0 else { return }

                    // при втягивании тело едет к чёлке и тает
                    let center = CGPoint(x: body.x + (anchor.x - body.x) * CGFloat(a),
                                         y: body.y + (anchor.y - 6 - body.y) * CGFloat(a))
                    let radius = 23 * (1 - 0.85 * CGFloat(a))
                    l.fill(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius * 0.85,
                                                   width: radius * 2, height: radius * 1.7)),
                           with: .color(.black))

                    // перемычка из капель между телом и чёлкой
                    let top = CGPoint(x: center.x, y: center.y - radius * 0.8)
                    let steps = 9
                    for i in 0...steps {
                        let k = CGFloat(i) / CGFloat(steps)
                        let point = CGPoint(x: top.x + (anchor.x - top.x) * k, y: top.y + (anchor.y - top.y) * k)
                        let thinWaist = 1 - 0.45 * sin(k * .pi)           // посередине тоньше
                        l.fill(circle(point, (4 + 8 * p) * thinWaist), with: .color(.black))
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func circle(_ c: CGPoint, _ r: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
    }
}
