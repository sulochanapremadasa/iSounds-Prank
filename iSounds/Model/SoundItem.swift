//
//  SoundItem.swift
//  iSounds
//
//  Created by Sulochana Premadasa on 2026-10-26.
//

import Foundation
import UniformTypeIdentifiers

struct SoundItem: Identifiable, Hashable {
    let id = UUID()
    let name: String
    let duration: String       // Only duration remains
    let iconName: String
    let filename: String
    let fileExtension: String
    let isFree : Bool
}

extension SoundItem {
    /// Location of the audio file in the bundle: the "Sounds" folder first, then the bundle root.
    var fileURL: URL? {
        Bundle.main.url(forResource: filename, withExtension: fileExtension, subdirectory: "Sounds")
            ?? Bundle.main.url(forResource: filename, withExtension: fileExtension)
    }

    /// Identity that stays the same across launches (`id` is regenerated every launch),
    /// used to persist timers and to match notifications back to a clip.
    var stableKey: String {
        "\(filename).\(fileExtension)"
    }

    /// Uniform type of the original file, e.g. `public.mp3`, `com.apple.m4a-audio`, `com.microsoft.waveform-audio`.
    var contentType: UTType {
        UTType(filenameExtension: fileExtension) ?? .audio
    }

    /// File name suggested when exporting, without the internal "-free" marker.
    var exportFilename: String {
        filename.replacingOccurrences(of: "-free", with: "", options: .caseInsensitive)
    }
}
