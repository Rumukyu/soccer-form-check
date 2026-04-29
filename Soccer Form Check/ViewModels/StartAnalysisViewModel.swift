import SwiftUI
import AVKit
import Observation

@Observable
class StartAnalysisViewModel {
    var videoURL: URL
    var onSave: () -> Void
    
    var selectedSkill: SkillType? = nil
    var selectedCondition: ConditionType? = nil
    var isAnalysisStarted = false
    var analysisData: SoccerData? = nil
    var player: AVPlayer?
    var isLoading = false
    var loadingMessage = ""
    var errorMessage: String? = nil
    
    private var yoloService: YOLOAnalysisService?
    private var geminiService: GeminiAnalysisService?
    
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
        if geminiService == nil {
            geminiService = GeminiAnalysisService()
        }
    }
    
    func startAnalysis() {
        guard let condition = selectedCondition,
              let skillType = selectedSkill,
              let yoloService = yoloService,
              let geminiService = geminiService else { return }
        
        Task { @MainActor in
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
                    title: condition.rawValue,
                    date: Date(),
                    skillType: skillType,
                    conditionType: condition,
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
    }
}
