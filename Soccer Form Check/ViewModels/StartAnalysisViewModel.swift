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
    
    private let analysisPipeline = VideoAnalysisPipeline()
    private let scoringService = LocalScoringService()
    private let feedbackService = LocalFeedbackService()
    
    init(videoURL: URL, onSave: @escaping () -> Void) {
        self.videoURL = videoURL
        self.onSave = onSave
        self.player = AVPlayer(url: videoURL)
    }
    
    func setupServices() {
        // ローカル解析に移行したため、事前のサービスセットアップは不要です。
    }
    
    func startAnalysis() {
        guard let condition = selectedCondition,
              let skillType = selectedSkill else { return }
        
        Task { @MainActor in
            isLoading = true
            errorMessage = nil
            loadingMessage = "動画を解析中... (0%)"
            
            // 出力する描画済み動画の保存先（Temporary Directory 内に一時保存）
            let outputFileName = "analyzed-\(UUID().uuidString).mp4"
            let outputURL = FileManager.default.temporaryDirectory.appendingPathComponent(outputFileName)
            
            // パイプラインの進捗コールバックを登録
            await analysisPipeline.setProgressHandler { [weak self] progress in
                guard let self else { return }
                Task { @MainActor in
                    let percentage = Int(progress * 100)
                    self.loadingMessage = "動画を解析中... (\(percentage)%)"
                }
            }
            
            do {
                // === Step 1: ローカルで CoreML 推論＆骨格描画動画の生成 ===
                let result = try await analysisPipeline.analyze(
                    inputURL: videoURL,
                    outputURL: outputURL
                )
                
                let analyzedFrames = result.frames
                let localAnalyzedVideoURL = result.videoURL
                
                // フレームデータを JSON 文字列にエンコード
                let encoder = JSONEncoder()
                encoder.keyEncodingStrategy = .convertToSnakeCase
                let framesData = try encoder.encode(analyzedFrames)
                let framesJSON = String(data: framesData, encoding: .utf8) ?? "[]"
                
                // === Step 2: ローカルでスコアを計算 ===
                loadingMessage = "スコアを計算中..."
                let scores = scoringService.calculateScores(
                    from: analyzedFrames,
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
                    analyzedVideoURL: localAnalyzedVideoURL.absoluteString
                )
                isAnalysisStarted = true
            } catch {
                errorMessage = "分析に失敗しました: \(error.localizedDescription)"
            }
            isLoading = false
        }
    }
}
