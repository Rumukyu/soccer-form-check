import SwiftUI

struct VideoPickerView: View {
    var onSave: () -> Void = {}
    @State private var showCamera = false
    @State private var showLibrary = false
    @State private var videoURL: URL?
    @State private var navigateToResult = false
    
    var body: some View {
        NavigationStack{
            ZStack {
                Color.appBackground
                    .ignoresSafeArea()
                
                ScrollView {
                    VStack(spacing: 24) {
                        
                        VStack(alignment: .leading, spacing: 8) {
                            Text("動画を選択")
                                .font(.title)
                                .fontWeight(.bold)
                                .foregroundStyle(Color.white)
                            
                            Text("解析するプレイ動画をアップロード、またはカメラで撮影してください。")
                                .font(.subheadline)
                                .foregroundStyle(Color(hex: "bccbb9"))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 24)
                        
                        if let url = videoURL {
                            VStack(spacing: 8) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 60))
                                    .foregroundStyle(Color.appPrimary)
                                Text("動画が選択されました")
                                    .font(.headline)
                                    .foregroundStyle(Color.appText)
                                Text(url.lastPathComponent)
                                    .font(.caption)
                                    .foregroundStyle(Color.appTextSecondary)
                            }
                            .padding()
                            .background(Color.appSurface, in: RoundedRectangle(cornerRadius: 12))
                        }
                        
                        // Selection Options
                        VStack(spacing: 16) {
                            // Camera Capture Card
                            Button {
                                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                                    showCamera = true
                                }
                            } label: {
                                VStack(spacing: 16) {
                                    ZStack {
                                        Circle()
                                            .fill(Color.appPrimary.opacity(0.1))
                                            .frame(width: 80, height: 80)
                                            .shadow(color: Color.appPrimary.opacity(0.1), radius: 10)
                                        Image(systemName: "video.fill")
                                            .font(.system(size: 32))
                                            .foregroundStyle(Color.appPrimary)
                                    }
                                    
                                    VStack(spacing: 8) {
                                        Text("カメラで撮影")
                                            .font(.title3)
                                            .fontWeight(.bold)
                                            .foregroundStyle(Color.white)
                                        
                                        Text("今すぐ撮影を開始する")
                                            .font(.subheadline)
                                            .foregroundStyle(Color(hex: "bccbb9"))
                                    }
                                    
                                    Text("撮影を開始")
                                        .font(.subheadline)
                                        .fontWeight(.bold)
                                        .foregroundStyle(Color(hex: "003914"))
                                        .padding(.horizontal, 32)
                                        .padding(.vertical, 12)
                                        .background(Color.appPrimary, in: Capsule())
                                        .shadow(color: Color.appPrimary.opacity(0.3), radius: 5, y: 4)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(32)
                                .background(
                                    RoundedRectangle(cornerRadius: 16)
                                        .fill(Color(hex: "282a2b"))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16)
                                        .stroke(Color.white.opacity(0.05), lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                            
                            // Upload Card
                            Button {
                                showLibrary = true
                            } label: {
                                VStack(spacing: 16) {
                                    ZStack {
                                        Circle()
                                            .fill(Color(hex: "1e2020"))
                                            .frame(width: 80, height: 80)
                                        Image(systemName: "icloud.and.arrow.up.fill")
                                            .font(.system(size: 32))
                                            .foregroundStyle(Color(hex: "bccbb9"))
                                    }
                                    
                                    VStack(spacing: 8) {
                                        Text("動画をアップロード")
                                            .font(.title3)
                                            .fontWeight(.bold)
                                            .foregroundStyle(Color.white)
                                        
                                        Text("ドラッグ＆ドロップまたはファイル選択")
                                            .font(.subheadline)
                                            .foregroundStyle(Color(hex: "bccbb9"))
                                    }
                                    
                                    Text("ファイルを選択")
                                        .font(.subheadline)
                                        .fontWeight(.bold)
                                        .foregroundStyle(Color.white)
                                        .padding(.horizontal, 32)
                                        .padding(.vertical, 12)
                                        .background(Color.clear)
                                        .overlay(
                                            Capsule()
                                                .stroke(Color.white.opacity(0.2), lineWidth: 1)
                                        )
                                }
                                .frame(maxWidth: .infinity)
                                .padding(32)
                                .background(
                                    RoundedRectangle(cornerRadius: 16)
                                        .fill(Color(hex: "282a2b"))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16)
                                        .strokeBorder(Color.white.opacity(0.05), style: StrokeStyle(lineWidth: 1, dash: [5]))
                                )
                            }
                            .buttonStyle(.plain)
                        }
                        
                        // Guidelines Card
                        VStack(alignment: .leading, spacing: 16) {
                            HStack(spacing: 8) {
                                Image(systemName: "info.circle")
                                    .foregroundStyle(Color.appPrimary)
                                Text("撮影時の注意点")
                                    .font(.caption)
                                    .fontWeight(.bold)
                                    .foregroundStyle(Color.white)
                                    .tracking(1)
                            }
                            
                            VStack(alignment: .leading, spacing: 12) {
                                GuidelineItem(text: "全身がフレーム内に収まっていること")
                                GuidelineItem(text: "十分な明るさがある環境で撮影すること")
                                GuidelineItem(text: "カメラは三脚等で固定されていること")
                                GuidelineItem(text: "解像度1080p以上、60fps推奨")
                            }
                        }
                        .padding(24)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 16)
                                .fill(Color(hex: "1a1c1c"))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 16)
                                .stroke(Color.white.opacity(0.05), lineWidth: 1)
                        )
                        
                        Spacer(minLength: 40)
                    }
                    .padding(.horizontal, 24)
                }
            }
            .sheet(isPresented: $showCamera) {
                VideoPicker(sourceType: .camera, videoURL: $videoURL)
                    .ignoresSafeArea()
            }
            .sheet(isPresented: $showLibrary) {
                VideoPicker(sourceType: .photoLibrary, videoURL: $videoURL)
                    .ignoresSafeArea()
            }
            .onChange(of: videoURL) { _, url in
                guard url != nil else { return }
                navigateToResult = true
            }
            .navigationDestination(isPresented: $navigateToResult) {
                if let url = videoURL {
                    StartAnalysisView(videoURL: url, onSave: onSave)
                }
            }
        }
    }
}

struct GuidelineItem: View {
    let text: String
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Color.appPrimary)
                .font(.system(size: 16))
                .padding(.top, 2)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(Color(hex: "bccbb9"))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

#Preview {
    NavigationStack {
        VideoPickerView()
    }
}
