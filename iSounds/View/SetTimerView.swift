//
//  SetTimerView.swift
//  iSounds
//
//  Created by Sulochana Premadasa on 2026-12-08.
//

import SwiftUI
import UserNotifications

/// Lets a Pro user pick a countdown and whether the clip plays once or loops when it ends.
struct SetTimerView: View {
    let sound: SoundItem

    @Environment(\.dismiss) private var dismiss
    private let timerManager = SoundTimerManager.shared

    @State private var selectedPreset: TimeInterval? = 60
    @State private var hours = 0
    @State private var minutes = 1
    @State private var seconds = 0
    @State private var mode: TimerPlaybackMode = .once
    @State private var notificationsDenied = false
    @State private var alarmsDenied = false
    @State private var showReplaceConfirmation = false
    @State private var isStarting = false

    private let presets: [TimeInterval] = [30, 60, 300, 600, 900, 1800, 3600]
    private let minimumDuration: TimeInterval = 5

    private var duration: TimeInterval {
        selectedPreset ?? TimeInterval(hours * 3600 + minutes * 60 + seconds)
    }

    var body: some View {
        ZStack {
            Color("AppBackground")
                .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header

                    // Countdown
                    VStack(alignment: .leading, spacing: 8) {
                        sectionTitle("COUNTDOWN")

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 80), spacing: 10)], spacing: 10) {
                            ForEach(presets, id: \.self) { preset in
                                chip(title: Self.label(for: preset), isSelected: selectedPreset == preset) {
                                    selectedPreset = preset
                                }
                            }
                            chip(title: "Custom", isSelected: selectedPreset == nil) {
                                selectedPreset = nil
                            }
                        }

                        if selectedPreset == nil {
                            HStack(spacing: 0) {
                                wheel(selection: $hours, range: 0..<24, unit: "hr")
                                wheel(selection: $minutes, range: 0..<60, unit: "min")
                                wheel(selection: $seconds, range: 0..<60, unit: "sec")
                            }
                            .frame(height: 150)
                            .padding(.horizontal, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .fill(Color("CardBackground"))
                            )
                        }
                    }
                    .padding(.horizontal)

                    // Playback mode
                    VStack(alignment: .leading, spacing: 8) {
                        sectionTitle("WHEN IT ENDS")

                        Picker("When it ends", selection: $mode) {
                            ForEach(TimerPlaybackMode.allCases) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)

                        Text(mode == .loop
                             ? "Repeats this clip until you stop it, even if iSounds is closed or your phone is locked. Sounds play in Silent mode too."
                             : "Plays this clip one time, even if iSounds is closed or your phone is locked. In Silent mode your phone vibrates instead.")
                            .font(.caption)
                            .foregroundColor(Color("AppSecondaryText"))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal)

                    if let warning = permissionWarning {
                        permissionWarningView(warning)
                            .padding(.horizontal)
                    }

                    Button(action: startTapped) {
                        Text("Start Timer")
                            .font(.headline)
                            .fontWeight(.semibold)
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(
                                RoundedRectangle(cornerRadius: 24, style: .continuous)
                                    .fill(Color("AppAccent"))
                            )
                            .opacity(duration < minimumDuration || isStarting ? 0.5 : 1)
                    }
                    .disabled(duration < minimumDuration || isStarting)
                    .padding(.horizontal)
                }
                .padding(.vertical)
            }
        }
        .task {
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            notificationsDenied = settings.authorizationStatus == .denied
            alarmsDenied = TimerAlarmService.isDenied
        }
        .alert("Replace current timer?", isPresented: $showReplaceConfirmation) {
            Button("Replace", role: .destructive) { start() }
            Button("Keep Current", role: .cancel) {}
        } message: {
            if let active = timerManager.activeTimer {
                Text("Only one timer can run at a time. The timer for \(active.soundName) will be cancelled.")
            }
        }
    }

    // MARK: - Actions

    private func startTapped() {
        if timerManager.activeTimer != nil {
            showReplaceConfirmation = true
        } else {
            start()
        }
    }

    private func start() {
        isStarting = true
        Task {
            await timerManager.start(sound: sound, duration: duration, mode: mode)
            isStarting = false
            dismiss()
        }
    }

    // MARK: - Subviews

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Image(systemName: "timer")
                    Text(sound.name)
                }
                .font(.caption)
                .fontWeight(.bold)
                .foregroundColor(Color("AppAccent"))

                Text("Set Timer")
                    .font(.largeTitle)
                    .fontWeight(.bold)
                    .foregroundColor(Color("AppPrimaryText"))
            }

            Spacer()

            Button(action: { dismiss() }) {
                ZStack {
                    Circle()
                        .fill(Color("CardBackground"))
                        .frame(width: 44, height: 44)
                        .shadow(color: Color.black.opacity(0.05), radius: 5, x: 0, y: 2)

                    Image(systemName: "xmark")
                        .font(.headline)
                        .foregroundColor(Color("AppSecondaryText"))
                }
            }
            .accessibilityLabel("Close")
            .padding(.top, 4)
        }
        .padding(.horizontal)
    }

    /// Explains what won't work in the background with the permissions the user has denied.
    private var permissionWarning: String? {
        switch mode {
        case .loop where alarmsDenied:
            return notificationsDenied
                ? "Alarms and notifications are off, so the loop can only start while iSounds is open."
                : "Alarms are off, so if iSounds is closed you'll get a one-time alert. Tap it to start the loop."
        case .once where notificationsDenied:
            return "Notifications are off, so the clip can only play while iSounds is open."
        default:
            return nil
        }
    }

    private func permissionWarningView(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "bell.slash.fill")
                .font(.caption)
            VStack(alignment: .leading, spacing: 6) {
                Text(message)
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Turn On in Settings") {
                    // The app's Settings page holds both the Alarms and Notifications switches.
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .font(.caption.weight(.semibold))
                .foregroundColor(Color("AppAccent"))
            }
        }
        .foregroundColor(.orange)
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color("CardBackground"))
        )
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.caption)
            .fontWeight(.semibold)
            .foregroundColor(Color("AppSecondaryText"))
    }

    private func chip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundColor(isSelected ? .white : Color("AppPrimaryText"))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(isSelected ? Color("AppAccent") : Color("CardBackground"))
                )
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func wheel(selection: Binding<Int>, range: Range<Int>, unit: String) -> some View {
        Picker(unit, selection: selection) {
            ForEach(range, id: \.self) { value in
                Text("\(value) \(unit)").tag(value)
            }
        }
        .pickerStyle(.wheel)
        .frame(maxWidth: .infinity)
        .clipped()
    }

    /// Short label for a preset, e.g. "30 sec", "5 min", "1 hr".
    private static func label(for preset: TimeInterval) -> String {
        let seconds = Int(preset)
        if seconds < 60 { return "\(seconds) sec" }
        if seconds < 3600 { return "\(seconds / 60) min" }
        return "\(seconds / 3600) hr"
    }
}

#Preview {
    SetTimerView(sound: SoundItem(name: "Fart Funny", duration: "0:03", iconName: "waveform", filename: "fart-funny-free", fileExtension: "mp3", isFree: true))
}
