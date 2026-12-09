//
//  SoundTimerManager.swift
//  iSounds
//
//  Created by Sulochana Premadasa on 2026-12-08.
//

import SwiftUI
import Observation
import AlarmKit

/// How the clip plays when a timer finishes.
enum TimerPlaybackMode: String, Codable, CaseIterable, Identifiable {
    case once
    case loop

    var id: String { rawValue }

    var title: String {
        switch self {
        case .once: return "Play Once"
        case .loop: return "Loop"
        }
    }
}

/// What iOS uses to play the clip if the app isn't on screen when the timer ends.
enum TimerBackgroundAlert: String, Codable {
    /// AlarmKit alarm (Loop): rings the clip on repeat until stopped.
    case alarm
    /// Local notification: plays the clip once.
    case notification
}

/// A countdown for one clip. The end date is the source of truth, so the remaining time
/// stays correct across navigation, backgrounding and relaunching the app.
struct ActiveSoundTimer: Codable, Equatable, Identifiable {
    /// Also used as the identifier of the matching alarm or notification.
    let id: UUID
    /// `SoundItem.stableKey` of the clip.
    let soundKey: String
    let soundName: String
    /// The clip's file name in the app bundle, used as the alarm or notification sound.
    let soundFileName: String
    let mode: TimerPlaybackMode
    let duration: TimeInterval
    let endDate: Date
    /// `nil` while scheduling, or when the user allowed neither alarms nor notifications.
    var backgroundAlert: TimerBackgroundAlert?
}

/// Asks the Sounds list to start a clip. Each request has its own `id` so two
/// identical requests in a row still trigger `onChange`.
struct TimerPlaybackRequest: Equatable {
    let id = UUID()
    let soundKey: String
    let mode: TimerPlaybackMode
}

/// Owns the single active sound timer.
///
/// - While the app is on screen, an in-app task fires at the end date and the clip plays
///   through `SoundsViewModel`, so it can be stopped from the app.
/// - While the app is in the background, suspended or terminated, iOS plays the clip itself:
///   Loop timers ring as an AlarmKit alarm until the user stops them, and Play Once timers
///   play once through a local notification.
@Observable
final class SoundTimerManager {

    static let shared = SoundTimerManager()

    /// The timer that is counting down, if any. Only one runs at a time.
    private(set) var activeTimer: ActiveSoundTimer?
    /// A timer that finished without its clip fully playing (no background alert was allowed,
    /// the Loop fallback notification played it once, or Record & Share was open).
    /// The UI offers Play / Start Loop for it.
    private(set) var finishedTimer: ActiveSoundTimer?
    /// A Loop timer whose alarm is ringing right now. The UI offers Stop.
    private(set) var ringingTimer: ActiveSoundTimer?
    /// Set when a clip should start now; the Sounds list performs the playback.
    private(set) var playbackRequest: TimerPlaybackRequest?

    /// Set while Record & Share is open, so a finishing timer doesn't play into the recording.
    var isRecordingFlowActive = false

    @ObservationIgnored private var countdownTask: Task<Void, Never>?
    @ObservationIgnored private var alarmObserverTask: Task<Void, Never>?
    @ObservationIgnored private var isInForeground = true
    /// Ids of this app's ringing alarms; `nil` until AlarmKit reports for the first time.
    @ObservationIgnored private var alertingAlarmIDs: Set<UUID>?
    /// The Loop timer whose alarm was cancelled so the app could play the clip itself.
    @ObservationIgnored private var handedOverTimerID: UUID?
    @ObservationIgnored private let storageKey = "activeSoundTimer"

    /// How long before the end the in-app countdown takes over from the alarm, so both never ring.
    private let alarmHandoverLeadTime: TimeInterval = 1

    private init() {
        activeTimer = loadPersistedTimer()
        observeAlarms()
        // `onChange(of: scenePhase)` doesn't report the initial phase, so recover a stored timer here.
        reconcile()
    }

    // MARK: - Scheduling

    /// Starts a timer, replacing any existing one. The caller confirms the replacement with the user first.
    func start(sound: SoundItem, duration: TimeInterval, mode: TimerPlaybackMode) async {
        guard let soundFileName = sound.fileURL?.lastPathComponent else { return }
        cancel()
        finishedTimer = nil

        let timer = ActiveSoundTimer(
            id: UUID(),
            soundKey: sound.stableKey,
            soundName: sound.name,
            soundFileName: soundFileName,
            mode: mode,
            duration: duration,
            endDate: Date().addingTimeInterval(duration)
        )
        activeTimer = timer
        persist(timer)
        startCountdown(for: timer)

        let backgroundAlert = await scheduleBackgroundAlert(for: timer)

        // The user may have cancelled or replaced the timer while permission was being asked.
        guard activeTimer?.id == timer.id else {
            removeBackgroundAlert(for: timer)
            return
        }
        activeTimer?.backgroundAlert = backgroundAlert
        persist(activeTimer)

        // A very short timer may already have handed over to the app before the alarm was scheduled.
        if backgroundAlert == .alarm, handedOverTimerID == timer.id {
            TimerAlarmService.cancel(timerID: timer.id)
        }
    }

    /// Loop prefers an alarm (keeps ringing while the app is closed), falling back to a notification.
    private func scheduleBackgroundAlert(for timer: ActiveSoundTimer) async -> TimerBackgroundAlert? {
        if timer.mode == .loop, await TimerAlarmService.requestAuthorizationIfNeeded() {
            do {
                try await TimerAlarmService.schedule(timer, soundFileName: timer.soundFileName)
                return .alarm
            } catch {
                print("Could not schedule timer alarm: \(error.localizedDescription)")
            }
        }
        if await TimerNotificationService.requestAuthorizationIfNeeded() {
            do {
                try await TimerNotificationService.schedule(timer, soundFileName: timer.soundFileName)
                return .notification
            } catch {
                print("Could not schedule timer notification: \(error.localizedDescription)")
            }
        }
        return nil
    }

    private func removeBackgroundAlert(for timer: ActiveSoundTimer) {
        TimerNotificationService.remove(timerID: timer.id)
        TimerAlarmService.cancel(timerID: timer.id)
    }

    /// Cancels the countdown and its alarm or notification.
    func cancel() {
        if let activeTimer {
            removeBackgroundAlert(for: activeTimer)
        }
        clearActiveTimer()
    }

    /// Stops a Loop alarm that is ringing.
    func stopRinging() {
        guard let ringingTimer else { return }
        TimerAlarmService.stop(timerID: ringingTimer.id)
        self.ringingTimer = nil
    }

    /// Plays the clip of a timer that finished without playing.
    func playFinishedTimer(mode: TimerPlaybackMode) {
        guard let finishedTimer else { return }
        self.finishedTimer = nil
        playbackRequest = TimerPlaybackRequest(soundKey: finishedTimer.soundKey, mode: mode)
    }

    func dismissFinishedTimer() {
        finishedTimer = nil
    }

    /// Called by the Sounds list once it has started the requested clip.
    func consumePlaybackRequest() {
        playbackRequest = nil
    }

    func isActive(for sound: SoundItem) -> Bool {
        activeTimer?.soundKey == sound.stableKey
    }

    // MARK: - App lifecycle

    /// Keeps the in-app countdown in step with the app's state.
    /// In the background the alarm or notification takes over, so the app never plays at the same time.
    func scenePhaseChanged(to phase: ScenePhase) {
        switch phase {
        case .active:
            isInForeground = true
            reconcile()
        case .background:
            isInForeground = false
            countdownTask?.cancel()
            countdownTask = nil
            restoreAlarmIfHandedOver()
        default:
            break
        }
    }

    /// The app left the screen in the last second, after the alarm was cancelled for in-app playback.
    /// Schedule it again so the Loop still rings.
    private func restoreAlarmIfHandedOver() {
        guard let timer = activeTimer, timer.id == handedOverTimerID, timer.backgroundAlert == .alarm else { return }
        handedOverTimerID = nil
        Task {
            try? await TimerAlarmService.schedule(
                timer,
                soundFileName: timer.soundFileName,
                at: max(timer.endDate, Date().addingTimeInterval(1))
            )
        }
    }

    /// Restarts the countdown, or works out what happened to a timer that finished while the app was away.
    private func reconcile() {
        guard let timer = activeTimer else { return }
        if timer.endDate > Date() {
            if countdownTask == nil {
                startCountdown(for: timer)
            }
            return
        }

        clearActiveTimer()
        switch timer.backgroundAlert {
        case .alarm:
            // The alarm rang without opening the app. Offer Stop while it's still ringing;
            // AlarmKit's updates clear this once it stops (or right away if it isn't ringing).
            if alertingAlarmIDs == nil || alertingAlarmIDs?.contains(timer.id) == true {
                ringingTimer = timer
            }
        case .notification:
            // Play Once already played through the notification. A Loop fallback only played once,
            // so offer to start the loop.
            if timer.mode == .loop {
                finishedTimer = timer
            }
        case nil:
            // Nothing could alert in the background; offer to play it now.
            finishedTimer = timer
        }
    }

    private func startCountdown(for timer: ActiveSoundTimer) {
        countdownTask?.cancel()
        countdownTask = Task { [weak self, alarmHandoverLeadTime] in
            let untilHandover = timer.endDate.timeIntervalSinceNow - alarmHandoverLeadTime
            if untilHandover > 0 {
                do { try await Task.sleep(for: .seconds(untilHandover)) } catch { return }
            }
            self?.handOverAlarm(for: timer)

            let untilEnd = timer.endDate.timeIntervalSinceNow
            if untilEnd > 0 {
                do { try await Task.sleep(for: .seconds(untilEnd)) } catch { return }
            }
            self?.fire(timer)
        }
    }

    /// The app is on screen just before a Loop timer ends: cancel the alarm so only the app plays.
    private func handOverAlarm(for timer: ActiveSoundTimer) {
        guard activeTimer?.id == timer.id, isInForeground, timer.mode == .loop else { return }
        TimerAlarmService.cancel(timerID: timer.id)
        handedOverTimerID = timer.id
    }

    /// The countdown ended while the app is on screen.
    private func fire(_ timer: ActiveSoundTimer) {
        guard activeTimer?.id == timer.id, isInForeground else { return }
        removeBackgroundAlert(for: timer)
        clearActiveTimer()

        if isRecordingFlowActive {
            finishedTimer = timer
        } else {
            playbackRequest = TimerPlaybackRequest(soundKey: timer.soundKey, mode: timer.mode)
        }
    }

    private func clearActiveTimer() {
        countdownTask?.cancel()
        countdownTask = nil
        activeTimer = nil
        handedOverTimerID = nil
        persist(nil)
    }

    // MARK: - Alarms

    /// Tracks which alarms are ringing, so a Loop that started while the app was away can be stopped in-app.
    private func observeAlarms() {
        alarmObserverTask = Task { [weak self] in
            for await alarms in AlarmManager.shared.alarmUpdates {
                self?.alarmsChanged(TimerAlarmService.alertingIDs(in: alarms))
            }
        }
    }

    private func alarmsChanged(_ alerting: Set<UUID>) {
        alertingAlarmIDs = alerting
        if let timer = activeTimer, alerting.contains(timer.id) {
            clearActiveTimer()
            ringingTimer = timer
        }
        if let ringingTimer, !alerting.contains(ringingTimer.id) {
            self.ringingTimer = nil
        }
    }

    // MARK: - Notifications

    /// The notification arrived while the app is in the foreground. Its sound is suppressed,
    /// so make sure the in-app timer fires (it may be a moment behind the notification).
    func handleForegroundDelivery(timerID: String) {
        guard let activeTimer, activeTimer.id.uuidString == timerID else { return }
        fire(activeTimer)
    }

    /// The user tapped the notification or one of its actions.
    /// - Parameter playback: How to play the clip in the app, or `nil` to just open the app.
    func handleNotificationResponse(timerID: String, soundKey: String, playback: TimerPlaybackMode?) {
        // The timer may still be stored (cold launch) or already handled by `reconcile()`.
        if activeTimer?.id.uuidString == timerID {
            clearActiveTimer()
        }
        if finishedTimer?.id.uuidString == timerID {
            finishedTimer = nil
        }
        guard let playback else { return }

        if isRecordingFlowActive {
            finishedTimer = ActiveSoundTimer(
                id: UUID(uuidString: timerID) ?? UUID(),
                soundKey: soundKey,
                soundName: soundName(forKey: soundKey),
                soundFileName: soundKey,
                mode: playback,
                duration: 0,
                endDate: Date()
            )
        } else {
            playbackRequest = TimerPlaybackRequest(soundKey: soundKey, mode: playback)
        }
    }

    private func soundName(forKey key: String) -> String {
        // Mirrors the readable-name rule used when loading the library.
        let filename = (key as NSString).deletingPathExtension
        return filename
            .replacingOccurrences(of: "-free", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
            .capitalized
    }

    // MARK: - Persistence

    private func persist(_ timer: ActiveSoundTimer?) {
        if let timer, let data = try? JSONEncoder().encode(timer) {
            UserDefaults.standard.set(data, forKey: storageKey)
        } else {
            UserDefaults.standard.removeObject(forKey: storageKey)
        }
    }

    private func loadPersistedTimer() -> ActiveSoundTimer? {
        guard let data = UserDefaults.standard.data(forKey: storageKey) else { return nil }
        return try? JSONDecoder().decode(ActiveSoundTimer.self, from: data)
    }
}
