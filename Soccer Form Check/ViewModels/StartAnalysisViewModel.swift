import SwiftUI
import AVKit
import Observation

@Observable
class StartAnalysisViewModel {
    var videoURL: URL
    var onSave: () -> Void
    
    var selectedSkill: SkillType? = .shoot
    var selectedCondition: ConditionType? = nil
    var freeMemo = ""
    var isAnalysisStarted = false
    var analysisData: SoccerData? = nil
    var player: AVPlayer?
    var isLoading = false
    var loadingMessage = ""
    var errorMessage: String? = nil
    
    private var yoloService: YOLOAnalysisService?
    private let scoringService = LocalScoringService()
    private let feedbackService = LocalFeedbackService()
    
    init(videoURL: URL, onSave: @escaping () -> Void) {
        self.videoURL = videoURL
        self.onSave = onSave
        self.player = AVPlayer(url: videoURL)
    }
    
    func setupServices() {
        let isPreview = ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
        if isPreview { return }
        
        if yoloService == nil {
            yoloService = YOLOAnalysisService()
        }
    }
    
    func startAnalysis() {
        guard let condition = selectedCondition,
              let skillType = selectedSkill,
              let yoloService = yoloService else { return }
        
        Task { @MainActor in
            isLoading = true
            do {
                // === Step 1: YOLO サーバーで骨格座標を取得 ===
                loadingMessage = "解析中...\n動画をYOLOサーバーに送信しています"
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

                // === Step 2: ローカルでスコアを計算 ===
                loadingMessage = "スコアを計算中..."
                let scores = scoringService.calculateScores(
                    from: yoloResponse.frames,
                    skillType: skillType
                )

                // === Step 3: ローカルでフィードバック生成 ===
                loadingMessage = "フィードバックを作成中..."
                let feedback = feedbackService.generateFeedback(
                    scores: scores,
                    skillType: skillType
                )

                // === SoccerData を作成 ===
                analysisData = SoccerData(
                    title: condition.rawValue,
                    date: Date(),
                    skillType: skillType,
                    conditionType: condition,
                    totalScore: scores.totalScore,
                    footScore: scores.footScore,
                    timingScore: scores.timingScore,
                    bodyScore: scores.bodyScore,
                    feedback: feedback,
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
    }
}
