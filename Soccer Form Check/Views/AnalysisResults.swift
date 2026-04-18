import SwiftUI
import AVKit
import SwiftData
import Foundation

struct AnalysisResults: View {
    @State private var isLoading = false
    let soccerData: SoccerData
    var onSave: () -> Void = {}

    var body: some View {
        if isLoading {
            VStack {
                ProgressView()
                Text("読み込み中...")
            }
        } else {
            ResultContentView(soccerData: soccerData, onSave: onSave)
        }
    }
}

struct ResultContentView: View {
    let soccerData: SoccerData
    var onSave: () -> Void = {}
    @Environment(\.modelContext) private var modelContext
    @State private var player: AVPlayer?

    var body: some View {
        VStack {
            Text("分析結果")
                .font(.title)
                .fontWeight(.bold)
                .padding(.bottom, 20)
            Divider()
            if let player {
                VideoPlayer(player: player)
                    .frame(width: 300, height: 150)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .shadow(radius: 6)
            }
            Text("\(soccerData.totalScore)")
                .font(.largeTitle)
                .fontWeight(.semibold)
                .foregroundStyle(soccerData.totalScore >= 70 ? .blue : soccerData.totalScore >= 50 ? .yellow : .red)
            Text("総合スコア(\(soccerData.skillType.rawValue))")
                .foregroundStyle(.black.opacity(0.5))
            HStack(spacing: 16) {
                ForEach([("足元", soccerData.footScore), ("タイミング", soccerData.timingScore), ("ボディ", soccerData.bodyScore)], id: \.0) { label, score in
                    VStack {
                        Text("\(score)")
                            .font(.title2)
                            .fontWeight(.bold)
                            .foregroundStyle(score >= 70 ? .green : score >= 50 ? .yellow : .red)
                        Text(label)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(score >= 70 ? .green.opacity(0.1) : score >= 50 ? .yellow.opacity(0.1) : .red.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                }
            }
            .padding(.horizontal)
            .padding(.top,16)
            Text("AIフィードバック")
                .font(.title2)
                .fontWeight(.semibold)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal,30)
                .padding(.top, 20)
                .padding(.bottom,10)
            Text(soccerData.feedback)
                .padding(.horizontal,30)
            Spacer()
        }
        .onAppear {
            // 優先: YOLO 解析済み動画（骨格描画付き）を再生
            if !soccerData.analyzedVideoURL.isEmpty,
               let url = URL(string: soccerData.analyzedVideoURL) {
                print("🎬 解析済み動画を再生: \(url)")
                player = AVPlayer(url: url)
                player?.play()
                return
            }

            // フォールバック: 元の動画を再生
            let path = soccerData.videoPath
            guard !path.isEmpty, FileManager.default.fileExists(atPath: path) else { return }
            player = AVPlayer(url: URL(fileURLWithPath: path))
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("保存") {
                    modelContext.insert(soccerData)
                    onSave()
                }
            }
        }
    }
}

#Preview {
    AnalysisResults(soccerData: SoccerData.samples[0])
        .modelContainer(previewContainer)
}
