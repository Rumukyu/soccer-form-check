//
//  HomeTabView.swift
//  Soccer Form Check
//
//  Created by 吉澤祐希 on 2026/04/23.
//

import SwiftUI
import SwiftData

struct HomeTabView: View {
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            TabView{
                MainView()
                    .tabItem {
                        Image(systemName: "house.fill")
                        Text("ホーム")
                    }
                VideoPickerView()
                    .tabItem {
                        Image(systemName: "camera")
                        Text("撮影")
                    }
                Text("分析履歴")
                    .tabItem {
                        Image(systemName: "clock.fill")
                        Text("履歴")
                    }
            }
            .navigationTitle("Soccer Form Check")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                            .foregroundStyle(Color.appPrimary)
                    }
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
        }
    }
}

#Preview {
    HomeTabView()
        .modelContainer(previewContainer)
}
