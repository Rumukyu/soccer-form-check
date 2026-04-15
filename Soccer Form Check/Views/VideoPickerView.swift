import SwiftUI

struct VideoPickerView: View {
    var onSave: () -> Void = {}
    @State private var showCamera = false
    @State private var showLibrary = false
    @State private var videoURL: URL?
    @State private var navigateToResult = false

    var body: some View {
        NavigationStack {
        ZStack {
            Color.gray.opacity(0.15)
                .ignoresSafeArea()
            VStack(spacing: 24) {
                Text("動画を選択")
                    .font(.largeTitle)
                    .fontWeight(.bold)

                Text("フォームチェックしたい動画を\n撮影またはライブラリから選んでください")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                if let url = videoURL {
                    VStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 60))
                            .foregroundStyle(.green)
                        Text("動画が選択されました")
                            .font(.headline)
                        Text(url.lastPathComponent)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding()
                    .background(.white, in: RoundedRectangle(cornerRadius: 12))
                    .padding(.horizontal)
                }
                

                VStack(spacing: 16) {
                    Button {
                        if UIImagePickerController.isSourceTypeAvailable(.camera) {
                            showCamera = true
                        }
                    } label: {
                        HStack {
                            Image(systemName: "camera.fill")
                            Text("撮影する")
                                .fontWeight(.bold)
                        }
                        .font(.title2)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.blue.opacity(0.85), in: RoundedRectangle(cornerRadius: 16))
                    }

                    Button {
                        showLibrary = true
                    } label: {
                        HStack {
                            Image(systemName: "photo.on.rectangle")
                            Text("ライブラリから選ぶ")
                                .fontWeight(.bold)
                        }
                        .font(.title2)
                        .foregroundStyle(.blue)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(.white, in: RoundedRectangle(cornerRadius: 16))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16)
                                .stroke(Color.blue, lineWidth: 2)
                        )
                    }
                }
                .padding(.horizontal, 32)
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
        } // NavigationStack
    }
}

#Preview {
    VideoPickerView()
}
