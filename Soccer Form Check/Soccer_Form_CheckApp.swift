//
//  Soccer_Form_CheckApp.swift
//  Soccer Form Check
//
//  Created by 吉澤祐希 on 2026/03/25.
//

import SwiftUI
import SwiftData

@main
struct Soccer_Form_CheckApp: App {
    private let modelContainer: ModelContainer = {
        let isPreview = ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
        let config = ModelConfiguration(isStoredInMemoryOnly: isPreview)
        return try! ModelContainer(for: SoccerData.self, configurations: config)
    }()

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                HomeTabView()
            }
        }
        .modelContainer(modelContainer)
    }
}
