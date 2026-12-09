//
//  TimerNotificationService.swift
//  iSounds
//
//  Created by Sulochana Premadasa on 2026-12-08.
//

import UIKit
import UserNotifications

/// Schedules the local notification that plays a Play Once timer's clip when iSounds isn't
/// on screen (backgrounded, locked or terminated). Loop timers use `TimerAlarmService`, and
/// only fall back to a notification when alarms aren't allowed.
enum TimerNotificationService {

    nonisolated enum Category {
        static let once = "SOUND_TIMER_ONCE"
        static let loop = "SOUND_TIMER_LOOP"
    }

    nonisolated enum Action {
        static let playAgain = "SOUND_TIMER_PLAY_AGAIN"
        static let startLoop = "SOUND_TIMER_START_LOOP"
    }

    nonisolated enum UserInfoKey {
        static let timerID = "timerID"
        static let soundKey = "soundKey"
        static let mode = "mode"
    }

    /// Registers the notification actions. Called once at launch.
    static func registerCategories() {
        let playAgain = UNNotificationAction(identifier: Action.playAgain, title: "Play Again", options: [.foreground])
        let startLoop = UNNotificationAction(identifier: Action.startLoop, title: "Start Loop", options: [.foreground])
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(identifier: Category.once, actions: [playAgain], intentIdentifiers: []),
            UNNotificationCategory(identifier: Category.loop, actions: [startLoop], intentIdentifiers: [])
        ])
    }

    // MARK: - Permission

    /// Asks for permission the first time it's needed.
    /// - Returns: `true` when the app may show alerts.
    static func requestAuthorizationIfNeeded() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined:
            return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        case .authorized, .provisional, .ephemeral:
            return true
        case .denied:
            return false
        @unknown default:
            return false
        }
    }

    // MARK: - Scheduling

    /// - Parameter soundFileName: The clip's file name in the app bundle, e.g. `fart-loud.wav`.
    ///   The bundled clips are Linear PCM `.wav` files under 30 seconds, so iOS plays them directly.
    static func schedule(_ timer: ActiveSoundTimer, soundFileName: String) async throws {
        let content = UNMutableNotificationContent()
        content.title = "⏰ \(timer.soundName)"
        content.body = timer.mode == .loop
            ? "Your timer finished. Tap to start looping."
            : "Your timer finished."
        content.categoryIdentifier = timer.mode == .loop ? Category.loop : Category.once
        content.interruptionLevel = .timeSensitive
        content.userInfo = [
            UserInfoKey.timerID: timer.id.uuidString,
            UserInfoKey.soundKey: timer.soundKey,
            UserInfoKey.mode: timer.mode.rawValue
        ]
        content.sound = UNNotificationSound(named: UNNotificationSoundName(soundFileName))

        let trigger = UNTimeIntervalNotificationTrigger(
            timeInterval: max(1, timer.endDate.timeIntervalSinceNow),
            repeats: false
        )
        let request = UNNotificationRequest(identifier: timer.id.uuidString, content: content, trigger: trigger)
        try await UNUserNotificationCenter.current().add(request)
    }

    static func remove(timerID: UUID) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [timerID.uuidString])
        center.removeDeliveredNotifications(withIdentifiers: [timerID.uuidString])
    }
}

// MARK: - App delegate

/// Becomes the notification center delegate before launch finishes, which iOS requires
/// for taps that cold-launch the app to be delivered.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {

    func application(
        _ application: UIApplication,
        willFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        TimerNotificationService.registerCategories()
        return true
    }

    /// The app is in the foreground. The in-app timer already plays the clip, so the
    /// notification's own sound and banner are suppressed to avoid playing it twice.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping @Sendable (UNNotificationPresentationOptions) -> Void
    ) {
        let identifier = notification.request.identifier
        let category = notification.request.content.categoryIdentifier
        let isSoundTimer = category == TimerNotificationService.Category.once
            || category == TimerNotificationService.Category.loop
        Task { @MainActor in
            if isSoundTimer {
                SoundTimerManager.shared.handleForegroundDelivery(timerID: identifier)
                completionHandler([])
            } else {
                completionHandler([.banner, .list, .sound])
            }
        }
    }

    /// The user tapped the notification or one of its actions.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping @Sendable () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo
        let timerID = userInfo[TimerNotificationService.UserInfoKey.timerID] as? String
        let soundKey = userInfo[TimerNotificationService.UserInfoKey.soundKey] as? String
        let modeValue = userInfo[TimerNotificationService.UserInfoKey.mode] as? String
        let actionIdentifier = response.actionIdentifier

        Task { @MainActor in
            if let timerID, let soundKey {
                // Play Once already played through the notification, so a plain tap just opens the app.
                // A Loop notification (alarms not allowed) only played once, so a tap starts the loop.
                let playback: TimerPlaybackMode?
                switch actionIdentifier {
                case TimerNotificationService.Action.playAgain:
                    playback = .once
                case TimerNotificationService.Action.startLoop:
                    playback = .loop
                case UNNotificationDefaultActionIdentifier:
                    playback = modeValue == TimerPlaybackMode.loop.rawValue ? .loop : nil
                default:
                    playback = nil
                }
                SoundTimerManager.shared.handleNotificationResponse(timerID: timerID, soundKey: soundKey, playback: playback)
            }
            completionHandler()
        }
    }
}
