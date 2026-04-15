import SwiftUI
import AVKit
import SwiftData

struct StartAnalysisView: View {
    let videoURL: URL
    var onSave: () -> Void = {}
    @State private var selectedSkill: String? = nil
    @State private var isAnalysisStarted = false
    @State private var analysisData: SoccerData? = nil
    @State private var player: AVPlayer?
    @State private var isLoading = false
    @State private var loadingMessage = ""
    @State private var errorMessage: String? = nil
    @State private var extractedFrames: [CGImage] = []
    @State private var detectedPoses: [PoseFrame] = []
    @State private var service: GeminiAnalysisService?
    @State private var analyzer: PoseAnalyzer?

    var body: some View {
            VStack{
                Text("動画を確認")
                    .font(.title)
                    .fontWeight(.bold)
                    .padding(.bottom,20)
                Divider()
                if let player {
                    VideoPlayer(player: player)
                        .frame(width:300, height:150)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .shadow(radius: 6)
                }

                // TODO: 確認後に削除 — フレーム抽出・骨格デバッグ用
                if !extractedFrames.isEmpty {
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach(extractedFrames.indices, id: \.self) { i in
                                ZStack {
                                    Image(uiImage: UIImage(cgImage: extractedFrames[i]))
                                        .resizable()
                                        .scaledToFit()
                                        .frame(height: 120)
                                    if i < detectedPoses.count {
                                        SkeletonOverlayView(pose: detectedPoses[i])
                                            .frame(height: 120)
                                    }
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                            }
                        }
                        .padding(.horizontal)
                    }
                }
                Text("分析する種目を選択")
                    .font(.title2)
                    .fontWeight(.bold)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.top, 40)
                HStack(spacing: 8) {
                    ForEach(["パス", "シュート", "ドリブル"], id: \.self) { skill in
                        Button(skill) {
                            selectedSkill = skill
                        }
                        .fontWeight(.heavy)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                        .background(selectedSkill == skill ? Color.blue : Color.blue.opacity(0.3), in: RoundedRectangle(cornerRadius: 40))
                        .foregroundStyle(.white)
                    }
                }
                .padding(.bottom, 10)
                Text(selectedSkill.map { "\($0)を分析します" } ?? "種目を選んでください")
                    .font(.subheadline)
                    .foregroundStyle(selectedSkill != nil ? Color.blue : Color.secondary)
                    .padding(.bottom, 20)
                if isLoading {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text(loadingMessage)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 20)
                } else {
                    Button {
                        guard let skill = selectedSkill,
                              let skillType = SkillType(rawValue: skill),
                              let service = service else { return }
                        Task {
                            isLoading = true
                            loadingMessage = "動画をアップロード中..."
                            do {
                                let result = try await service.analyze(videoURL: videoURL, skillType: skillType)
                                loadingMessage = "AI が分析中..."
                                analysisData = SoccerData(
                                    title: skill,
                                    date: Date(),
                                    skillType: skillType,
                                    totalScore: result.totalScore,
                                    footScore: result.footScore,
                                    timingScore: result.timingScore,
                                    bodyScore: result.bodyScore,
                                    feedback: result.feedback,
                                    videoPath: videoURL.path
                                )
                                isAnalysisStarted = true
                            } catch {
                                errorMessage = "分析に失敗しました: \(error.localizedDescription)"
                            }
                            isLoading = false
                        }
                    } label: {
                        Text("分析を開始")
                            .font(.title)
                            .fontWeight(.bold)
                            .foregroundStyle(.white)
                            .frame(maxWidth: 250)
                            .padding(.vertical, 14)
                            .background(Color.blue, in: RoundedRectangle(cornerRadius: 20))
                    }
                }
                Spacer()
            }
            .onAppear {
                let isPreview = ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"

                // Preview（Canvas）の場合はネイティブ/重い初期化を避ける
                if isPreview {
                    // 最低限の表示準備のみ行う
                    player = AVPlayer(url: videoURL)
                    return
                }

                // 遅延初期化（実機/シミュレータ時のみ）
                if analyzer == nil {
                    analyzer = PoseAnalyzer()
                }
                if service == nil {
                    service = GeminiAnalysisService()
                }

                player = AVPlayer(url: videoURL)

                Task {
                    guard let analyzer = analyzer else { return }
                    extractedFrames = (try? await analyzer.extractFrames(from: videoURL)) ?? []
                    detectedPoses = (try? await analyzer.detectPoses(in: extractedFrames)) ?? []
                }
            }
            .alert("エラー", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK") { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
            .navigationDestination(isPresented: $isAnalysisStarted) {
                if let data = analysisData {
                    AnalysisResults(soccerData: data, onSave: onSave)
                }
            }
        }
    }

#Preview {
    StartAnalysisView(videoURL: URL(string: "https://www.w3schools.com/html/mov_bbb.mp4")!)
        .modelContainer(previewContainer)
}
