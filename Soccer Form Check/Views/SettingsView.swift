import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) var dismiss
    @AppStorage("use_frame_skipping") private var useFrameSkipping = true
    @AppStorage("analysis_server_url") private var serverUrl = "http://localhost:5001"

    var body: some View {
        NavigationStack {
            ZStack {
                Color.appBackground
                    .ignoresSafeArea()
                
                Form {
                    Section(header: Text("一般設定").foregroundStyle(Color.appTextSecondary)) {
                        Toggle("フレームスキップを使用", isOn: $useFrameSkipping)
                            .foregroundStyle(Color.appText)
                        
                        HStack {
                            Text("サーバーURL")
                                .foregroundStyle(Color.appText)
                            Spacer()
                            TextField("URL", text: $serverUrl)
                                .multilineTextAlignment(.trailing)
                                .foregroundStyle(Color.appTextSecondary)
                        }
                    }
                    .listRowBackground(Color.appSurface)
                    
                    Section(header: Text("アプリ情報").foregroundStyle(Color.appTextSecondary)) {
                        HStack {
                            Text("バージョン")
                                .foregroundStyle(Color.appText)
                            Spacer()
                            Text("1.0.0")
                                .foregroundStyle(Color.appTextSecondary)
                        }
                    }
                    .listRowBackground(Color.appSurface)
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("設定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完了") {
                        dismiss()
                    }
                    .foregroundStyle(Color.appPrimary)
                }
            }
        }
    }
}

#Preview {
    SettingsView()
}
