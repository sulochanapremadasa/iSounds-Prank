//
//  TimerStatusBanner.swift
//  iSounds
//
//  Created by Sulochana Premadasa on 2026-12-08.
//

import SwiftUI

/// Shows a ringing Loop alarm, the active sound timer, a timer that finished without playing,
/// or a looping clip, with the matching Stop / Cancel / Play control.
/// Renders nothing when none of these apply.
struct TimerStatusBanner: View {
    @ObservedObject var viewModel: SoundsViewModel
    private let timerManager = SoundTimerManager.shared

    var body: some View {
        if let ringing = timerManager.ringingTimer {
            card(
                icon: "alarm.fill",
                title: ringing.soundName,
                subtitle: { Text("Looping alarm") },
                actions: {
                    capsuleButton("Stop", isProminent: true) {
                        timerManager.stopRinging()
                    }
                    .accessibilityLabel("Stop alarm")
                }
            )
        } else if let timer = timerManager.activeTimer {
            card(
                icon: "timer",
                title: timer.soundName,
                subtitle: {
                    HStack(spacing: 4) {
                        Text(timer.mode == .loop ? "Loops in" : "Plays in")
                        Text(timerInterval: Date.now...max(timer.endDate, Date.now), countsDown: true)
                            .monospacedDigit()
                    }
                },
                actions: {
                    capsuleButton("Cancel", isProminent: false) {
                        timerManager.cancel()
                    }
                    .accessibilityLabel("Cancel timer")
                }
            )
        } else if let finished = timerManager.finishedTimer {
            card(
                icon: "bell.fill",
                title: "Timer finished",
                subtitle: { Text(finished.soundName) },
                actions: {
                    capsuleButton(finished.mode == .loop ? "Start Loop" : "Play", isProminent: true) {
                        timerManager.playFinishedTimer(mode: finished.mode)
                    }
                    Button {
                        timerManager.dismissFinishedTimer()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(Color("AppSecondaryText"))
                            .frame(width: 32, height: 32)
                    }
                    .accessibilityLabel("Dismiss")
                }
            )
        } else if viewModel.isLooping, let sound = viewModel.currentlyPlayingSound {
            card(
                icon: "repeat",
                title: sound.name,
                subtitle: { Text("Looping") },
                actions: {
                    capsuleButton("Stop", isProminent: true) {
                        viewModel.stopPlayback()
                    }
                    .accessibilityLabel("Stop looping")
                }
            )
        }
    }

    private func card<Subtitle: View, Actions: View>(
        icon: String,
        title: String,
        @ViewBuilder subtitle: () -> Subtitle,
        @ViewBuilder actions: () -> Actions
    ) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color("AppAccent").opacity(0.15))
                    .frame(width: 40, height: 40)

                Image(systemName: icon)
                    .foregroundColor(Color("AppAccent"))
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                    .foregroundColor(Color("AppPrimaryText"))
                    .lineLimit(1)
                subtitle()
                    .font(.caption)
                    .foregroundColor(Color("AppSecondaryText"))
            }

            Spacer()

            actions()
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color("CardBackground"))
        )
        .accessibilityElement(children: .contain)
    }

    private func capsuleButton(_ title: String, isProminent: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundColor(isProminent ? .white : Color("AppAccent"))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(
                    Capsule()
                        .fill(isProminent ? Color("AppAccent") : Color("AppAccent").opacity(0.15))
                )
        }
    }
}
