//
//  MotionDeskApp.swift
//  MotionDesk
//
//  Created by Jack Ormondroyd on 17/04/2026.
//

import SwiftUI

@main
struct MotionDeskApp: App {
    @StateObject private var store = MotionDeskStore()
    @StateObject private var miniPlayer = LibraryMiniPlayerController()

    var body: some Scene {
        WindowGroup {
            ContentView(miniPlayer: miniPlayer)
                .environmentObject(store)
        }
    }
}
