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
    @State private var yoloService: YOLOAnalysisService?
    @State private var geminiService: GeminiAnalysisService?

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
                            .scaleEffect(1.2)
                        Text(loadingMessage)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.vertical, 20)
                } else {
                    Button {
                        guard let skill = selectedSkill,
                              let skillType = SkillType(rawValue: skill),
                              let yoloService = yoloService,
                              let geminiService = geminiService else { return }
                        Task {
                            isLoading = true
                            do {
                                // === Step 1: YOLO サーバーで骨格座標を取得 ===
                                loadingMessage = "🖥️ M4 Macで解析中...\n動画をYOLOサーバーに送信しています"
                                let yoloResponse = try await yoloService.analyze(videoURL: videoURL)

                                // 解析済み動画の URL を構築
                                let analyzedVideoURLString: String
                                if let fullURL = await yoloService.fullVideoURL(for: yoloResponse.downloadUrl) {
                                    analyzedVideoURLString = fullURL.absoluteString
                                } else {
                                    analyzedVideoURLString = ""
                                }

                                // フレームデータを JSON 文字列にエンコード
                                let encoder = JSONEncoder()
                                encoder.keyEncodingStrategy = .convertToSnakeCase
                                let framesData = try encoder.encode(yoloResponse.frames)
                                let framesJSON = String(data: framesData, encoding: .utf8) ?? "[]"

                                // === Step 2: Gemini に座標データを送ってフィードバック取得 ===
                                loadingMessage = "🤖 AIがフィードバック作成中...\n座標データを分析しています"
                                let result = try await geminiService.analyzeWithCoordinates(
                                    frames: yoloResponse.frames,
                                    skillType: skillType
                                )

                                // === SoccerData を作成 ===
                                analysisData = SoccerData(
                                    title: skill,
                                    date: Date(),
                                    skillType: skillType,
                                    totalScore: result.totalScore,
                                    footScore: result.footScore,
                                    timingScore: result.timingScore,
                                    bodyScore: result.bodyScore,
                                    feedback: result.feedback,
                                    videoPath: videoURL.path,
                                    analysisFramesJSON: framesJSON,
                                    analyzedVideoURL: analyzedVideoURLString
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
                    player = AVPlayer(url: videoURL)
                    return
                }

                // サービスの遅延初期化（実機/シミュレータ時のみ）
                if yoloService == nil {
                    yoloService = YOLOAnalysisService()
                }
                if geminiService == nil {
                    geminiService = GeminiAnalysisService()
                }

                player = AVPlayer(url: videoURL)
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
