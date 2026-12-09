//
//  TimerAlarmService.swift
//  iSounds
//
//  Created by Sulochana Premadasa on 2026-12-08.
//

import SwiftUI
import AlarmKit
import ActivityKit

/// AlarmKit needs a metadata type; the timer UI doesn't use any extra data.
nonisolated struct SoundTimerAlarmMetadata: AlarmMetadata {}

/// Schedules Loop timers as system alarms. An alarm rings the clip on repeat until the user
/// stops it, even when iSounds is in the background, terminated or the phone is locked,
/// and it plays through Silent mode and Focus.
///
/// It uses a fixed-time alarm rather than an AlarmKit countdown, so no widget extension is needed.
enum TimerAlarmService {

    /// Asks for permission the first time it's needed.
    /// - Returns: `true` when the app may schedule alarms.
    static func requestAuthorizationIfNeeded() async -> Bool {
        let manager = AlarmManager.shared
        switch manager.authorizationState {
        case .authorized:
            return true
        case .denied:
            return false
        case .notDetermined:
            return (try? await manager.requestAuthorization()) == .authorized
        @unknown default:
            return false
        }
    }

    static var isDenied: Bool {
        AlarmManager.shared.authorizationState == .denied
    }

    /// Schedules the alarm with the timer's id, playing the bundled clip file.
    /// - Parameters:
    ///   - soundFileName: File name in the app bundle, e.g. `fart-loud.wav`. The bundled clips are
    ///     Linear PCM `.wav` files, so the alarm plays them directly.
    ///   - date: When to ring; defaults to the timer's end date.
    static func schedule(_ timer: ActiveSoundTimer, soundFileName: String, at date: Date? = nil) async throws {
        let alert = AlarmPresentation.Alert(
            title: "🔊 \(timer.soundName)",
            secondaryButton: nil,
            secondaryButtonBehavior: nil
        )
        let attributes = AlarmAttributes<SoundTimerAlarmMetadata>(
            presentation: AlarmPresentation(alert: alert),
            tintColor: Color("AppAccent")
        )
        let configuration = AlarmManager.AlarmConfiguration<SoundTimerAlarmMetadata>.alarm(
            schedule: .fixed(date ?? timer.endDate),
            attributes: attributes,
            sound: .named(soundFileName)
        )
        _ = try await AlarmManager.shared.schedule(id: timer.id, configuration: configuration)
    }

    /// Removes a scheduled alarm, or silences it if it's already ringing.
    static func cancel(timerID: UUID) {
        try? AlarmManager.shared.cancel(id: timerID)
    }

    /// Stops an alarm that is ringing.
    static func stop(timerID: UUID) {
        try? AlarmManager.shared.stop(id: timerID)
        try? AlarmManager.shared.cancel(id: timerID)
    }

    /// Ids of this app's alarms that are ringing right now.
    static func alertingIDs(in alarms: [Alarm]) -> Set<UUID> {
        Set(alarms.filter { $0.state == .alerting }.map(\.id))
    }
}
