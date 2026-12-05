import AppKit

/// Одна доля: когда случилась (timeIntervalSinceReferenceDate), текущий темп и номер — чтобы качаться то влево, то вправо
struct BeatInfo: Equatable {
    var time: Double
    var period: Double
    var index: Int
}

/// Следит за музыкой в Spotify.
/// Есть доступ к звуку → настоящие доли из аудио. Нет (старая macOS, не дали разрешение) → ровный темп, пока Spotify играет.
final class MusicWatcher {
    var onBeat: ((BeatInfo) -> Void)?
    var onActiveChanged: ((Bool) -> Void)?
    private(set) var isActive = false

    static let spotifyID = "com.spotify.client"

    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "danceToMusic") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "danceToMusic") }
    }

    private var spotifyPlaying = false       // по системному оповещению от Spotify
    private var lastSound = Date.distantPast // по реальному звуку
    private var lastAttempt = Date.distantPast
    private var tap: AnyObject?
    private var fakeTimer: Timer?
    private var checkTimer: Timer?
    private var beatIndex = 0

    init() {
        // Spotify сам рассылает оповещение при play/pause/смене трека — разрешений не нужно
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.spotify.client.PlaybackStateChanged"), object: nil, queue: .main
        ) { [weak self] note in
            self?.spotifyPlaying = (note.userInfo?["Player State"] as? String) == "Playing"
            self?.lastAttempt = .distantPast   // сразу пробуем подцепиться к звуку
            self?.tick()
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard app?.bundleIdentifier == Self.spotifyID else { return }
            self?.spotifyPlaying = false
            self?.stopTap()
            self?.tick()
        }
        checkTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
    }

    func setEnabled(_ on: Bool) {
        Self.enabled = on
        if !on { stopTap() }
        lastAttempt = .distantPast
        tick()
    }

    private func tick() {
        ensureTap()

        let soundRecently = Date().timeIntervalSince(lastSound) < 2.5
        setActive(Self.enabled && (soundRecently || spotifyPlaying))

        // Spotify говорит «играю», а звука мы не слышим — танцуем в ровном темпе
        let needFake = Self.enabled && spotifyPlaying && !soundRecently
        if needFake && fakeTimer == nil {
            fakeTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                self?.emitBeat(period: 0.5)
            }
        } else if !needFake {
            fakeTimer?.invalidate()
            fakeTimer = nil
        }
    }

    private func ensureTap() {
        guard Self.enabled, tap == nil, Date().timeIntervalSince(lastAttempt) > 5,
              !NSRunningApplication.runningApplications(withBundleIdentifier: Self.spotifyID).isEmpty else { return }
        lastAttempt = Date()

        guard #available(macOS 14.2, *) else { return }
        let processes = SpotifyTap.spotifyAudioProcesses()
        guard !processes.isEmpty else { return }   // Spotify ещё ни разу не издал звук

        let newTap = SpotifyTap()
        do {
            try newTap.start(processes: processes,
                             onBeat: { [weak self] period in
                                 DispatchQueue.main.async { self?.realBeat(period: period) }
                             },
                             onSound: { [weak self] in
                                 DispatchQueue.main.async { self?.lastSound = Date() }
                             })
            tap = newTap
        } catch {
            NSLog("CodexFriend: не удалось подключиться к звуку Spotify: \(error)")
            newTap.stop()
        }
    }

    private func stopTap() {
        if #available(macOS 14.2, *) {
            (tap as? SpotifyTap)?.stop()
        }
        tap = nil
    }

    private func realBeat(period: Double) {
        guard Self.enabled else { return }
        lastSound = Date()
        if !isActive { tick() }
        emitBeat(period: period)
    }

    private func emitBeat(period: Double) {
        beatIndex += 1
        onBeat?(BeatInfo(time: Date().timeIntervalSinceReferenceDate, period: period, index: beatIndex))
    }

    private func setActive(_ active: Bool) {
        guard active != isActive else { return }
        isActive = active
        onActiveChanged?(active)
    }
}
