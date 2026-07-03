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
    @State private var playbackManager: PosePlaybackManager?
    @State private var videoAspectRatio: CGFloat = 16.0 / 9.0

    // Dynamic scores & feedback states
    @State private var selectedPersonID: Int = 0
    @State private var totalScore: Int = 0
    @State private var footScore: Int = 0
    @State private var timingScore: Int = 0
    @State private var bodyScore: Int = 0
    @State private var feedback: String = ""

    private let scoringService = LocalScoringService()
    private let feedbackService = LocalFeedbackService()

    var body: some View {
        ZStack {
            Color.appBackground.ignoresSafeArea()
            VStack {
                Text("分析結果")
                    .font(.title)
                    .fontWeight(.bold)
                    .foregroundStyle(Color.appText)
                    .padding(.bottom, 20)
                Divider()
                
                if let player = player {
                    ZStack {
                        Color.black
                            .aspectRatio(videoAspectRatio, contentMode: .fit)
                        
                        VideoPlayer(player: player)
                            .aspectRatio(videoAspectRatio, contentMode: .fit)
                        
                        if let playbackManager = playbackManager, let currentFrame = playbackManager.currentFrame {
                            SkeletonOverlayView(frame: currentFrame, selectedPersonID: selectedPersonID)
                                .aspectRatio(videoAspectRatio, contentMode: .fit)
                                .allowsHitTesting(false)
                        }
                    }
                    .frame(maxWidth: 320)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .shadow(radius: 6)
                }

                // 複数人いる場合、解析対象の選手を選択するピッカー
                if let pm = playbackManager, pm.availablePersonIDs.count > 1 {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("解析対象の選手を選択:")
                            .font(.caption)
                            .foregroundStyle(Color.appTextSecondary)
                            .padding(.horizontal)
                        
                        Picker("選手選択", selection: $selectedPersonID) {
                            ForEach(pm.availablePersonIDs, id: \.self) { id in
                                Text("選手 \(id + 1)")
                                    .tag(id)
                            }
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal)
                        .onChange(of: selectedPersonID) { _, newValue in
                            updateScoresAndFeedback(for: newValue, pm: pm)
                        }
                    }
                    .padding(.top, 10)
                }
                
                Text("\(totalScore)")
                    .font(.largeTitle)
                    .fontWeight(.semibold)
                    .foregroundStyle(totalScore >= 70 ? Color.appPrimary : totalScore >= 50 ? Color.appTertiary : .red)
                Text("総合スコア(\(soccerData.skillType.rawValue))")
                    .foregroundStyle(Color.appTextSecondary)
                HStack(spacing: 16) {
                    ForEach([("足元", footScore), ("タイミング", timingScore), ("ボディ", bodyScore)], id: \.0) { label, score in
                        VStack {
                            Text("\(score)")
                                .font(.title2)
                                .fontWeight(.bold)
                                .foregroundStyle(score >= 70 ? Color.appPrimary : score >= 50 ? Color.appTertiary : .red)
                            Text(label)
                                .font(.caption)
                                .foregroundStyle(Color.appTextSecondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.appSurface, in: RoundedRectangle(cornerRadius: 12))
                    }
                }
                .padding(.horizontal)
                .padding(.top,16)
                Text("AIフィードバック")
                    .font(.title2)
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.appText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal,30)
                    .padding(.top, 20)
                    .padding(.bottom,10)
                Text(feedback)
                    .foregroundStyle(Color.appText)
                    .padding(.horizontal,30)
                Spacer()
            }
        }
        .onAppear {
            let pm = PosePlaybackManager(framesJSON: soccerData.analysisFramesJSON)
            playbackManager = pm
            
            // デフォルトの選手選択とスコア初期化
            if let firstID = pm.availablePersonIDs.first {
                selectedPersonID = firstID
            }
            updateScoresAndFeedback(for: selectedPersonID, pm: pm)

            let url: URL?
            if !soccerData.analyzedVideoURL.isEmpty {
                if soccerData.analyzedVideoURL.starts(with: "file://") {
                    url = URL(string: soccerData.analyzedVideoURL)
                } else {
                    url = URL(fileURLWithPath: soccerData.analyzedVideoURL)
                }
            } else {
                let path = soccerData.videoPath
                if !path.isEmpty && FileManager.default.fileExists(atPath: path) {
                    url = URL(fileURLWithPath: path)
                } else {
                    url = nil
                }
            }
            
            if let url = url {
                print("🎬 再生動画URL: \(url)")
                let avPlayer = AVPlayer(url: url)
                player = avPlayer
                playbackManager?.startMonitoring(player: avPlayer)
                updateAspectRatio(for: avPlayer)
                avPlayer.play()
            }
        }
        .onDisappear {
            playbackManager?.stopMonitoring()
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("保存") {
                    // 選択された選手の結果を保存
                    soccerData.totalScore = totalScore
                    soccerData.footScore = footScore
                    soccerData.timingScore = timingScore
                    soccerData.bodyScore = bodyScore
                    soccerData.feedback = feedback
                    
                    modelContext.insert(soccerData)
                    onSave()
                }
            }
        }
    }
    
    private func updateScoresAndFeedback(for personID: Int, pm: PosePlaybackManager) {
        let frames = pm.allFrames
        let scores = scoringService.calculateScores(from: frames, skillType: soccerData.skillType, personID: personID)
        
        self.totalScore = scores.totalScore
        self.footScore = scores.footScore
        self.timingScore = scores.timingScore
        self.bodyScore = scores.bodyScore
        self.feedback = feedbackService.generateFeedback(scores: scores, skillType: soccerData.skillType)
    }

    private func updateAspectRatio(for player: AVPlayer) {
        guard let asset = player.currentItem?.asset else { return }
        Task {
            guard let track = try? await asset.loadTracks(withMediaType: .video).first else { return }
            if let size = try? await track.load(.naturalSize) {
                var width = size.width
                var height = size.height
                if let transform = try? await track.load(.preferredTransform) {
                    let angle = atan2(transform.b, transform.a) * 180 / .pi
                    if abs(angle) == 90 || abs(angle) == 270 {
                        swap(&width, &height)
                    }
                }
                
                if width > 0 && height > 0 {
                    let ratio = width / height
                    await MainActor.run {
                        self.videoAspectRatio = ratio
                    }
                }
            }
        }
    }
}

#Preview {
    AnalysisResults(soccerData: SoccerData.samples[0])
        .modelContainer(previewContainer)
}
