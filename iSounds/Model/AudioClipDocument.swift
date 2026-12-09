//
//  AudioClipDocument.swift
//  iSounds
//
//  Created by Sulochana Premadasa on 2026-12-08.
//

import SwiftUI
import UniformTypeIdentifiers

/// Wraps a bundled sound file so `fileExporter` can save it to the Files app.
/// The file is copied byte for byte, so the original format, extension and quality are kept.
struct AudioClipDocument: FileDocument {

    static var readableContentTypes: [UTType] { [] }

    static var writableContentTypes: [UTType] {
        [.mp3, .wav, .mpeg4Audio, UTType("com.apple.m4a-audio")].compactMap { $0 }
    }

    let sourceURL: URL

    init(sourceURL: URL) {
        self.sourceURL = sourceURL
    }

    /// Importing isn't supported; the document only exists to export bundled clips.
    init(configuration: ReadConfiguration) throws {
        throw CocoaError(.featureUnsupported)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        try FileWrapper(url: sourceURL, options: .immediate)
    }
}
