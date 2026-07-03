import SwiftUI
import SwiftData
import AVKit

struct DetailView: View {
    let soccerData: SoccerData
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

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    ScoreCircleView(score: totalScore)
                    statusBadge
                    feedbackSection
                    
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
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .shadow(radius: 6)
                        .padding(.vertical, 8)

                        // 複数人いる場合、選択用セグメントピッカーを表示
                        if let pm = playbackManager, pm.availablePersonIDs.count > 1 {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("解析対象の選手を選択:")
                                    .font(.caption)
                                    .foregroundStyle(.gray)
                                
                                Picker("選手選択", selection: $selectedPersonID) {
                                    ForEach(pm.availablePersonIDs, id: \.self) { id in
                                        Text("選手 \(id + 1)")
                                            .tag(id)
                                    }
                                }
                                .pickerStyle(.segmented)
                                .onChange(of: selectedPersonID) { _, newValue in
                                    updateScoresAndFeedback(for: newValue, pm: pm)
                                }
                            }
                            .padding(.vertical, 6)
                        }
                    }
                    
                    Divider().background(Color.gray.opacity(0.5))
                    metricsRow
                }
                .padding(24)
                .background(Color(red: 0.08, green: 0.08, blue: 0.08))
                .cornerRadius(24)
                .overlay(
                    RoundedRectangle(cornerRadius: 24)
                        .stroke(
                            LinearGradient(
                                colors: [.green.opacity(0.5), .clear],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1
                        )
                )
                .padding()
            }
        }
        .navigationTitle(soccerData.title)
        .navigationBarTitleDisplayMode(.inline)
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
                print("🎬 DetailView再生動画URL: \(url)")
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

    // 解析ステータスバッジ
    private var statusBadge: some View {
        HStack(spacing: 6) {
            Circle()
                .frame(width: 8, height: 8)
                .foregroundColor(.green)
            Text("解析済み")
                .font(.caption)
                .fontWeight(.bold)
                .foregroundColor(.green)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(Color.green.opacity(0.1))
        .clipShape(Capsule())
    }

    // タイトル＋フィードバック
    private var feedbackSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(soccerData.skillType.rawValue)解析")
                .font(.title2)
                .bold()
                .foregroundColor(.white)

            Text(feedback)
                .font(.subheadline)
                .foregroundColor(.gray)
                .lineSpacing(4)
        }
    }

    // 下部メトリクス
    private var metricsRow: some View {
        HStack {
            MetricItem(label: "ボディ", value: bodyScore, color: .green)
            Spacer()
            MetricItem(label: "足元", value: footScore, color: .orange)
            Spacer()
            MetricItem(label: "タイミング", value: timingScore, color: .blue)
        }
    }
}

#Preview {
    NavigationStack {
        DetailView(soccerData: SoccerData.samples[0])
    }
    .modelContainer(previewContainer)
}
