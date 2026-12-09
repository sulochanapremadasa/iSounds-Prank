//
//  SoundsViewModel.swift
//  iSounds
//
//  Created by Sulochana Premadasa on 2026-10-26.
//

import Foundation
import AVFoundation
import Combine
import MediaPlayer

class SoundsViewModel: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published private(set) var sounds: [SoundItem] = []
    @Published var currentlyPlayingID: UUID? = nil
    @Published var searchText: String = ""
    /// Whether the current clip repeats until stopped (set by Loop timers).
    @Published private(set) var isLooping = false
    
    private var player: AVAudioPlayer?
    /// Last clip started, so the Lock Screen play button can replay it.
    private var lastPlayed: (item: SoundItem, loops: Bool)?
    
    var filteredSounds: [SoundItem] {
        if searchText.isEmpty {
            return sounds
        } else {
            return sounds.filter{ $0.name.localizedStandardContains(searchText) }
        }
    }

    override init() {
        super.init()
        loadSoundsFromBundle()
        configureRemoteCommands()
    }

    private func loadSoundsFromBundle() {
        var loadedSounds: [SoundItem] = []
        let fileExtensions = ["mp3", "m4a", "wav", "aac"]
        var discoveredUrls: [URL] = []

        // 1. Check inside the "Sounds" folder reference subdirectory
        for ext in fileExtensions {
            if let urls = Bundle.main.urls(forResourcesWithExtension: ext, subdirectory: "Sounds") {
                discoveredUrls.append(contentsOf: urls)
            }
        }

        // 2. Fallback: Check the main bundle root
        if discoveredUrls.isEmpty {
            for ext in fileExtensions {
                if let urls = Bundle.main.urls(forResourcesWithExtension: ext, subdirectory: nil) {
                    discoveredUrls.append(contentsOf: urls)
                }
            }
        }

        // 3. Fallback: Search the resource path directly via FileManager if bundle lookups fail
        if discoveredUrls.isEmpty, let resourcePath = Bundle.main.resourcePath {
            let soundsFolderPath = (resourcePath as NSString).appendingPathComponent("Sounds")
            let fileManager = FileManager.default
            if let items = try? fileManager.contentsOfDirectory(atPath: soundsFolderPath) {
                for item in items {
                    let fullPath = (soundsFolderPath as NSString).appendingPathComponent(item)
                    let url = URL(fileURLWithPath: fullPath)
                    if fileExtensions.contains(url.pathExtension.lowercased()) {
                        discoveredUrls.append(url)
                    }
                }
            }
        }

        // Process found URLs into SoundItems
        for url in discoveredUrls {
            let filenameWithoutExtension = url.deletingPathExtension().lastPathComponent
            let fileExtension = url.pathExtension
            
            let isFreeClip = filenameWithoutExtension.lowercased().hasSuffix("-free")
            
            let cleanFilename = filenameWithoutExtension
                    .replacingOccurrences(of: "-free", with: "", options: .caseInsensitive)
            
            let readableName = cleanFilename
                .replacingOccurrences(of: "_", with: " ")
                .replacingOccurrences(of: "-", with: " ")
                .capitalized
            
            let durationString = getAudioDuration(url: url)
            
            let sound = SoundItem(
                name: readableName,
                duration: durationString,
                iconName: "waveform",
                filename: filenameWithoutExtension,
                fileExtension: fileExtension,
                isFree: isFreeClip
            )
            loadedSounds.append(sound)
        }

        self.sounds = loadedSounds.sorted { $0.name < $1.name }
    }

    private func getAudioDuration(url: URL) -> String {
        let asset = AVURLAsset(url: url)
        let durationSeconds = CMTimeGetSeconds(asset.duration)
        
        if durationSeconds.isNaN || durationSeconds.isInfinite {
            return "0:00"
        }
        
        let minutes = Int(durationSeconds) / 60
        let seconds = Int(durationSeconds) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }

    func togglePlay(for item: SoundItem) {
        // If the same item is already playing, stop it and reset state
        if currentlyPlayingID == item.id {
            stopPlayback()
            return
        }
        startPlayback(for: item)
    }

    /// Starts `item` from the beginning, replacing anything already playing.
    /// - Parameter loops: Repeats the clip until `stopPlayback()` is called.
    /// - Returns: `false` when the audio file is missing or can't be played.
    @discardableResult
    func startPlayback(for item: SoundItem, loops: Bool = false) -> Bool {
        player?.stop()

        // Try finding the file in the Sounds folder subdirectory first, then root bundle
        guard let url = item.fileURL else {
            print("Could not find audio file path for: \(item.filename).\(item.fileExtension)")
            currentlyPlayingID = nil
            isLooping = false
            return false
        }

        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)

            player = try AVAudioPlayer(contentsOf: url)
            player?.delegate = self // Set delegate to track when playback finishes
            player?.numberOfLoops = loops ? -1 : 0
            player?.play()
            currentlyPlayingID = item.id
            isLooping = loops
            lastPlayed = (item, loops)
            updateNowPlaying(for: item)
            return true
        } catch {
            print("Playback failed: \(error.localizedDescription)")
            currentlyPlayingID = nil
            isLooping = false
            return false
        }
    }

    /// Stops whatever sound is currently playing in the list.
    func stopPlayback() {
        player?.stop()
        currentlyPlayingID = nil
        isLooping = false
        updateNowPlaying(for: nil)
    }

    /// Looks up a clip by the identity stored with timers and notifications.
    func sound(forKey key: String) -> SoundItem? {
        sounds.first { $0.stableKey == key }
    }

    /// The clip that is playing right now, if any.
    var currentlyPlayingSound: SoundItem? {
        guard let currentlyPlayingID else { return nil }
        return sounds.first { $0.id == currentlyPlayingID }
    }

    // MARK: - Lock Screen controls

    /// Lets the user stop (or replay) the clip from the Lock Screen and Control Center,
    /// which matters once a looped clip keeps playing in the background.
    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.pauseCommand.addTarget { [weak self] _ in
            self?.stopPlayback()
            return .success
        }
        center.stopCommand.addTarget { [weak self] _ in
            self?.stopPlayback()
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            guard let self else { return .commandFailed }
            if self.currentlyPlayingID != nil {
                self.stopPlayback()
            } else if let lastPlayed = self.lastPlayed {
                self.startPlayback(for: lastPlayed.item, loops: lastPlayed.loops)
            }
            return .success
        }
        center.playCommand.addTarget { [weak self] _ in
            guard let self, let lastPlayed = self.lastPlayed else { return .commandFailed }
            self.startPlayback(for: lastPlayed.item, loops: lastPlayed.loops)
            return .success
        }
        // The app only plays short clips, so seeking and skipping aren't offered.
        center.nextTrackCommand.isEnabled = false
        center.previousTrackCommand.isEnabled = false
        center.changePlaybackPositionCommand.isEnabled = false
    }

    private func updateNowPlaying(for item: SoundItem?) {
        guard let item, let player else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: item.name,
            MPMediaItemPropertyArtist: "iSounds",
            MPMediaItemPropertyPlaybackDuration: player.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: player.currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: 1.0
        ]
    }

    // MARK: - AVAudioPlayerDelegate
    
    // Automatically called by iOS when the audio clip finishes playing to the end
    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        DispatchQueue.main.async {
            // Ignore a player that was already replaced by a newer clip.
            guard player === self.player else { return }
            self.currentlyPlayingID = nil
            self.isLooping = false
            self.updateNowPlaying(for: nil)
        }
    }
}
