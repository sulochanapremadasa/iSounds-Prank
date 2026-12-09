//
//  MoreOptionsView.swift
//  iSounds
//
//  Created by Sulochana Premadasa on 2026-12-08.
//

import SwiftUI

/// Per-clip screen pushed from the Sounds list: play, record & share, download and timer.
/// Every user can open it for every clip; the actions keep their own access rules.
struct MoreOptionsView: View {
    let sound: SoundItem
    /// Shared with the Sounds list so Play/Stop stays in sync on both screens.
    @ObservedObject var viewModel: SoundsViewModel

    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var proManager = ProManager.shared
    private let timerManager = SoundTimerManager.shared

    @State private var showPaywall = false
    @State private var recordingSound: SoundItem?
    @State private var showSetTimer = false
    @State private var exportDocument: AudioClipDocument?
    @State private var isExporting = false
    @State private var alertMessage: AlertMessage?

    /// Same rule as the Sounds list: free clips for everyone, the rest for Pro.
    private var isAccessible: Bool {
        sound.isFree || proManager.isProUser
    }

    private var isPlaying: Bool {
        viewModel.currentlyPlayingID == sound.id
    }

    var body: some View {
        ZStack {
            Color("AppBackground")
                .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    topBar
                    clipCard

                    TimerStatusBanner(viewModel: viewModel)
                        .padding(.horizontal)

                    VStack(alignment: .leading, spacing: 8) {
                        sectionTitle("PLAY & SHARE")

                        OptionRow(
                            icon: isPlaying ? "stop.fill" : "play.fill",
                            title: isPlaying ? "Stop" : "Play",
                            subtitle: isPlaying ? "Playing now" : "Hear this clip",
                            isLocked: !isAccessible,
                            showsProBadge: false,
                            action: playTapped
                        )

                        OptionRow(
                            icon: "video.fill",
                            title: "Record and Share",
                            subtitle: "Film a reaction with this sound",
                            isLocked: !isAccessible,
                            showsProBadge: false,
                            action: recordTapped
                        )
                    }
                    .padding(.horizontal)

                    VStack(alignment: .leading, spacing: 8) {
                        sectionTitle("PRO TOOLS")

                        OptionRow(
                            icon: "arrow.down.circle.fill",
                            title: "Download Sound Clip",
                            subtitle: "Save the original sound clip to Files",
                            isLocked: !proManager.isProUser,
                            showsProBadge: !proManager.isProUser,
                            action: downloadTapped
                        )

                        OptionRow(
                            icon: "timer",
                            title: "Set Timer",
                            subtitle: timerManager.isActive(for: sound)
                                ? "Timer running for this clip"
                                : "Play this clip after a countdown",
                            isLocked: !proManager.isProUser,
                            showsProBadge: !proManager.isProUser,
                            action: timerTapped
                        )
                    }
                    .padding(.horizontal)
                }
                .padding(.vertical)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .bottom) {
            if !proManager.isProUser {
                AdMobBannerView(adUnitID: Constant.AdMob.admobBannerID)
                    .frame(height: 50)
                    .frame(maxWidth: .infinity)
                    .background(Color("AppBackground"))
            }
        }
        .fullScreenCover(isPresented: $showPaywall) {
            PaywallView()
        }
        .fullScreenCover(item: $recordingSound) { sound in
            RecordFlowView(sound: sound)
        }
        .sheet(isPresented: $showSetTimer) {
            SetTimerView(sound: sound)
                .presentationDragIndicator(.visible)
                .tint(Color("AppAccent"))
        }
        .fileExporter(
            isPresented: $isExporting,
            document: exportDocument,
            contentTypes: [sound.contentType],
            defaultFilename: sound.exportFilename,
            onCompletion: { result in
                exportDocument = nil
                switch result {
                case .success:
                    alertMessage = AlertMessage(title: "Saved to Files", message: "\(sound.name) was saved in its original format.")
                case .failure(let error):
                    alertMessage = AlertMessage(title: "Couldn't Save Sound", message: error.localizedDescription)
                }
            },
            onCancellation: {
                // Cancelling the picker is a normal choice, not an error.
                exportDocument = nil
            }
        )
        .alert(
            alertMessage?.title ?? "",
            isPresented: Binding(
                get: { alertMessage != nil },
                set: { if !$0 { alertMessage = nil } }
            ),
            presenting: alertMessage
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { message in
            Text(message.message)
        }
    }

    // MARK: - Actions

    private func playTapped() {
        guard isAccessible else {
            showPaywall = true
            return
        }
        if isPlaying {
            viewModel.stopPlayback()
        } else if !viewModel.startPlayback(for: sound) {
            alertMessage = .missingFile(for: sound)
        }
    }

    private func recordTapped() {
        guard isAccessible else {
            showPaywall = true
            return
        }
        viewModel.stopPlayback()
        recordingSound = sound
    }

    private func downloadTapped() {
        guard proManager.isProUser else {
            showPaywall = true
            return
        }
        guard let url = sound.fileURL, FileManager.default.isReadableFile(atPath: url.path) else {
            alertMessage = .missingFile(for: sound)
            return
        }
        exportDocument = AudioClipDocument(sourceURL: url)
        isExporting = true
    }

    private func timerTapped() {
        guard proManager.isProUser else {
            showPaywall = true
            return
        }
        guard sound.fileURL != nil else {
            alertMessage = .missingFile(for: sound)
            return
        }
        showSetTimer = true
    }

    // MARK: - Subviews

    private var topBar: some View {
        HStack {
            Button(action: { dismiss() }) {
                ZStack {
                    Circle()
                        .fill(Color("CardBackground"))
                        .frame(width: 44, height: 44)
                        .shadow(color: Color.black.opacity(0.05), radius: 5, x: 0, y: 2)

                    Image(systemName: "chevron.left")
                        .font(.headline)
                        .foregroundColor(Color("AppAccent"))
                }
            }
            .accessibilityLabel("Back")

            Spacer()

            HStack {
                Image(systemName: "waveform")
                Text("Sound Studio")
            }
            .font(.caption)
            .fontWeight(.bold)
            .foregroundColor(Color("AppAccent"))

            Spacer()

            // Balances the back button so the title stays centered.
            Color.clear
                .frame(width: 44, height: 44)
        }
        .padding(.horizontal)
    }

    private var clipCard: some View {
        HStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color("AppAccent").opacity(0.15))
                    .frame(width: 72, height: 72)

                Image(systemName: sound.iconName)
                    .font(.title)
                    .foregroundColor(isAccessible ? Color("AppAccent") : Color("AppAccent").opacity(0.50))
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(sound.name)
                    .font(.title2)
                    .fontWeight(.bold)
                    .foregroundColor(Color("AppPrimaryText"))
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    Text(sound.duration)
                        .font(.subheadline)
                        .foregroundColor(Color("AppSecondaryText"))

//                    Text(sound.fileExtension.uppercased())
//                        .font(.caption2)
//                        .bold()
//                        .padding(.horizontal, 8)
//                        .padding(.vertical, 3)
//                        .background(Color("AppAccent").opacity(0.15))
//                        .foregroundColor(Color("AppAccent"))
//                        .clipShape(Capsule())

                    if !isAccessible {
                        Label("Pro", systemImage: "lock.fill")
                            .font(.caption2)
                            .bold()
                            .foregroundColor(Color("AppSecondaryText"))
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color("CardBackground"))
        )
        .padding(.horizontal)
        .accessibilityElement(children: .combine)
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.caption)
            .fontWeight(.semibold)
            .foregroundColor(Color("AppSecondaryText"))
    }
}

/// One action card on the More Options screen, styled like the Settings rows.
private struct OptionRow: View {
    let icon: String
    let title: String
    let subtitle: String
    /// Shows a lock instead of the chevron; tapping still runs `action`, which opens the paywall.
    let isLocked: Bool
    let showsProBadge: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color("AppAccent").opacity(0.15))
                        .frame(width: 40, height: 40)

                    Image(systemName: icon)
                        .foregroundColor(isLocked ? Color("AppAccent").opacity(0.50) : Color("AppAccent"))
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(title)
                            .font(.headline)
                            .foregroundColor(isLocked ? Color("AppPrimaryText").opacity(0.50) : Color("AppPrimaryText"))

                        if showsProBadge {
                            Text("PRO")
                                .font(.caption2)
                                .bold()
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color("AppAccent"))
                                .foregroundColor(.white)
                                .clipShape(Capsule())
                        }
                    }
                    Text(subtitle)
                        .font(.caption)
                        .foregroundColor(Color("AppSecondaryText"))
                }

                Spacer()

                Image(systemName: isLocked ? "lock.fill" : "chevron.right")
                    .font(.subheadline)
                    .foregroundColor(Color("AppSecondaryText"))
            }
            .padding()
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color("CardBackground"))
            )
        }
        .buttonStyle(.plain)
        .accessibilityHint(isLocked ? "Requires iSounds Pro" : "")
    }
}

/// Title and message for the alerts shown on the More Options screen.
private struct AlertMessage {
    let title: String
    let message: String

    static func missingFile(for sound: SoundItem) -> AlertMessage {
        AlertMessage(title: "Sound Not Found", message: "The audio file for \(sound.name) couldn't be found.")
    }
}

#Preview {
    let viewModel = SoundsViewModel()
    NavigationStack {
        if let sound = viewModel.sounds.first {
            MoreOptionsView(sound: sound, viewModel: viewModel)
        }
    }
}
