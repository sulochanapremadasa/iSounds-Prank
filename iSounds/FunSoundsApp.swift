//
//  iSoundsApp.swift
//  iSounds
//
//  Created by Sulochana Premadasa on 2026-10-26.
//

import SwiftUI
import GoogleMobileAds

@main
struct FunSoundsApp: App {
    @Environment(\.scenePhase) private var scenePhase
    // Handles sound timer notifications, including taps that launch the app.
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    
    init() {
        // Initialize the Google Mobile Ads SDK
        MobileAds.shared.start(completionHandler: nil)
    }
    
    var body: some Scene {
        WindowGroup {
            ContentView()
                .onChange(of: scenePhase) { _, newPhase in
                    SoundTimerManager.shared.scenePhaseChanged(to: newPhase)
                    if newPhase == .active {
                        Task {
                            await ProManager.shared.updatePurchasedStatus()
                        }
                    }
                }
        }
    }
}
