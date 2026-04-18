import Foundation
import AVFoundation

struct AnalysisResult {
    let totalScore: Int
    let footScore: Int
    let timingScore: Int
    let bodyScore: Int
    let feedback: String
}

actor GeminiAnalysisService {
    private let apiKey: String
    private let model = "gemma-4-31b-it"
    private let baseURL = "https://generativelanguage.googleapis.com/v1beta"

    init() {
        // Preview（Canvas）では Secrets を読み込まず初期化失敗で落とさない
        if ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1" {
            self.apiKey = ""
            return
        }

        guard
            let path = Bundle.main.path(forResource: "Secrets", ofType: "plist"),
            let dict = NSDictionary(contentsOfFile: path),
            let key = dict["GeminiAPIKey"] as? String,
            !key.isEmpty
        else {
            fatalError("Secrets.plist に GeminiAPIKey が見つかりません")
        }
        self.apiKey = key
    }

    // MARK: - Public API（YOLO 座標データからの分析）

    /// YOLO から取得した座標データを Gemini に送信してスコア＋フィードバックを取得する
    func analyzeWithCoordinates(frames: [YOLOFrame], skillType: SkillType) async throws -> AnalysisResult {
        let prompt = makeCoordinatePrompt(frames: frames, skillType: skillType)
        return try await callGeminiWithText(prompt: prompt)
    }

    // MARK: - Gemini API: テキストのみで分析

    private func callGeminiWithText(prompt: String) async throws -> AnalysisResult {
        let url = URL(string: "\(baseURL)/models/\(model):generateContent?key=\(apiKey)")!

        let body: [String: Any] = [
            "contents": [[
                "parts": [
                    ["text": prompt]
                ]
            ]]
        ]

        var request = URLRequest(url: url, timeoutInterval: 60)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        if let httpResponse = response as? HTTPURLResponse,
           !(200..<300).contains(httpResponse.statusCode) {
            let raw = String(data: data, encoding: .utf8) ?? ""
            throw GeminiError.httpError(httpResponse.statusCode, raw)
        }

        return try parseResponse(data: data)
    }

    // MARK: - プロンプト（座標データ用）

    private func makeCoordinatePrompt(frames: [YOLOFrame], skillType: SkillType) -> String {
        let skillName: String
        switch skillType {
        case .pass:     skillName = "パス"
        case .shoot:    skillName = "シュート"
        case .dribble:  skillName = "ドリブル"
        }

        // 全フレームを送ると長すぎるので、等間隔で最大20フレームをサンプリング
        let sampledFrames: [YOLOFrame]
        if frames.count <= 20 {
            sampledFrames = frames
        } else {
            let step = frames.count / 20
            sampledFrames = stride(from: 0, to: frames.count, by: step).prefix(20).map { frames[$0] }
        }

        // 座標データをテキスト化
        var coordinateText = ""
        for frame in sampledFrames {
            coordinateText += "フレーム \(frame.frameIndex):\n"
            if !frame.personBox.isEmpty {
                coordinateText += "  人物バウンディングボックス: [\(frame.personBox.map { String(format: "%.1f", $0) }.joined(separator: ", "))]\n"
            }
            // COCO 17キーポイント名
            let keypointNames = [
                "鼻", "左目", "右目", "左耳", "右耳",
                "左肩", "右肩", "左肘", "右肘", "左手首", "右手首",
                "左腰", "右腰", "左膝", "右膝", "左足首", "右足首"
            ]
            for (i, kp) in frame.keypoints.enumerated() where kp.confidence > 0.3 {
                let name = i < keypointNames.count ? keypointNames[i] : "関節\(i)"
                coordinateText += "  \(name): (x=\(String(format: "%.1f", kp.x)), y=\(String(format: "%.1f", kp.y)), 信頼度=\(String(format: "%.2f", kp.confidence)))\n"
            }
            coordinateText += "\n"
        }

        return """
        以下は、サッカーの\(skillName)練習の動画から YOLOv11 で抽出した骨格座標データです。
        このデータを元にプレイヤーのフォームを分析してください。

        【座標データ（\(sampledFrames.count)フレーム分）】
        \(coordinateText)

        上記の座標データを分析し、以下のJSON形式のみで返してください。説明や他のテキストは不要です。

        {
          "totalScore": 総合スコア(0-100の整数),
          "footScore": 足の使い方スコア(0-100の整数),
          "timingScore": タイミングスコア(0-100の整数),
          "bodyScore": 体の軸・姿勢スコア(0-100の整数),
          "feedback": "具体的な改善アドバイス（絶対"日本語"、2〜3文）"
        }
        """
    }

    // MARK: - レスポンスパース

    private func parseResponse(data: Data) throws -> AnalysisResult {
        guard
            let geminiResponse = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let candidates = geminiResponse["candidates"] as? [[String: Any]],
            let content = candidates.first?["content"] as? [String: Any],
            let parts = content["parts"] as? [[String: Any]],
            let responseText = parts.first?["text"] as? String
        else {
            let raw = String(data: data, encoding: .utf8) ?? ""
            print("🔴 APIレスポンス生データ: \(raw)")
            throw GeminiError.invalidResponse(raw)
        }

        print("🟡 レスポンステキスト: \(responseText)")

        // JSONとしてパースを試みる
        if let jsonEnd = responseText.lastIndex(of: "}"),
           let jsonStart = responseText[...jsonEnd].lastIndex(of: "{"),
           let jsonData = String(responseText[jsonStart...jsonEnd]).data(using: .utf8),
           let resultJSON = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] {
            
            return AnalysisResult(
                totalScore: clampScore(resultJSON["totalScore"] as? Int ?? (resultJSON["totalScore"] as? String).flatMap(Int.init)),
                footScore: clampScore(resultJSON["footScore"] as? Int ?? (resultJSON["footScore"] as? String).flatMap(Int.init)),
                timingScore: clampScore(resultJSON["timingScore"] as? Int ?? (resultJSON["timingScore"] as? String).flatMap(Int.init)),
                bodyScore: clampScore(resultJSON["bodyScore"] as? Int ?? (resultJSON["bodyScore"] as? String).flatMap(Int.init)),
                feedback: resultJSON["feedback"] as? String ?? ""
            )
        }

        // JSONパースに失敗した場合は、正規表現でテキストから直接スコアを抽出する（Gemma等のMarkdown回答対策）
        print("⚠️ JSONパース失敗、テキストからの直接抽出を試みます...")
        let totalScore = extractInt(from: responseText, key: "totalScore") ?? 50
        let footScore = extractInt(from: responseText, key: "footScore") ?? 50
        let timingScore = extractInt(from: responseText, key: "timingScore") ?? 50
        let bodyScore = extractInt(from: responseText, key: "bodyScore") ?? 50
        let feedback = extractString(from: responseText, key: "feedback") ?? "結果を解析できませんでしたが、フォームの基本的な確認を行ってください。"

        return AnalysisResult(
            totalScore: clampScore(totalScore),
            footScore: clampScore(footScore),
            timingScore: clampScore(timingScore),
            bodyScore: clampScore(bodyScore),
            feedback: feedback
        )
    }

    private func extractInt(from text: String, key: String) -> Int? {
        let pattern = "\(key)`?\\s*:\\s*(\\d+)"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return Int(text[range])
    }
    
    private func extractString(from text: String, key: String) -> String? {
        // ダブルクォーテーションで囲まれている場合を優先
        let pattern = "\(key)`?\\s*:\\s*\"([^\"]+)\""
        if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let range = Range(match.range(at: 1), in: text) {
            return String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        
        // 囲まれていない場合は行末まで取得
        let fallbackPattern = "\(key)`?\\s*:\\s*([^\\n]+)"
        if let regex = try? NSRegularExpression(pattern: fallbackPattern, options: .caseInsensitive),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let range = Range(match.range(at: 1), in: text) {
            return String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return nil
    }

    private func clampScore(_ value: Int?) -> Int {
        min(100, max(0, value ?? 0))
    }
}

// MARK: - エラー定義

enum GeminiError: LocalizedError {
    case httpError(Int, String)
    case invalidResponse(String)
    case jsonParseFailed(String)

    var errorDescription: String? {
        switch self {
        case .httpError(let code, let raw): return "HTTPエラー \(code): \(raw)"
        case .invalidResponse(let raw):     return "レスポンスの形式が不正です: \(raw)"
        case .jsonParseFailed(let text):    return "JSONのパースに失敗しました: \(text)"
        }
    }
}
