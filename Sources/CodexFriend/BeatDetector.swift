import Foundation

/// Детектор долей: низкие частоты (бочка, бас), всплеск энергии относительно среднего за последние ~полсекунды.
/// Работает на аудиопотоке, поэтому без аллокаций в горячем цикле.
final class BeatDetector {
    var onBeat: ((_ period: Double) -> Void)?
    var onSound: (() -> Void)?

    private let lpAlpha: Float
    private var lowPass: Float = 0
    private var average: Float = 0
    private var lastBeat: Double = 0
    private var lastSoundReport: Double = 0
    private var intervals: [Double] = []

    /// Во сколько раз всплеск должен превышать фон, чтобы считаться долей
    static let sensitivity: Float = 1.6
    /// Минимум между долями (~214 BPM), чтобы не ловить хай-хэты
    static let minGap: Double = 0.28

    init(sampleRate: Double) {
        // однополюсный фильтр нижних частот ~150 Гц
        lpAlpha = Float(1 - exp(-2 * Double.pi * 150 / max(sampleRate, 8000)))
        intervals.reserveCapacity(9)
    }

    func process(_ samples: UnsafeBufferPointer<Float>, channels: Int, time: Double) {
        let ch = max(1, channels)
        var low: Float = 0
        var total: Float = 0
        var i = 0
        while i + ch <= samples.count {
            var mono: Float = 0
            for c in 0..<ch { mono += samples[i + c] }
            mono /= Float(ch)
            lowPass += lpAlpha * (mono - lowPass)
            low += lowPass * lowPass
            total += mono * mono
            i += ch
        }
        let frames = Float(max(1, samples.count / ch))
        low /= frames
        total /= frames

        // «звук вообще есть» — сообщаем не чаще двух раз в секунду
        if total > 1e-6 && time - lastSoundReport > 0.5 {
            lastSoundReport = time
            onSound?()
        }

        let isBeat = low > average * Self.sensitivity && low > 1e-5 && time - lastBeat > Self.minGap
        average = average * 0.985 + low * 0.015

        guard isBeat else { return }
        let dt = time - lastBeat
        lastBeat = time
        if dt < 1.2 {
            intervals.append(dt)
            if intervals.count > 8 { intervals.removeFirst() }
        }
        // темп — медиана последних интервалов, чтобы пропущенная доля его не ломала
        let period = intervals.isEmpty ? 0.5 : intervals.sorted()[intervals.count / 2]
        onBeat?(period)
    }
}
