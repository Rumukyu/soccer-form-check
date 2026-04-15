import Foundation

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

    // MARK: - Public API

    func analyze(videoURL: URL, skillType: SkillType) async throws -> AnalysisResult {
        let fileURI = try await uploadVideo(videoURL: videoURL)
        try await waitForFileActive(fileURI: fileURI)
        return try await callGeminiWithVideo(fileURI: fileURI, skillType: skillType)
    }

    // MARK: - File API: アップロード

    private func uploadVideo(videoURL: URL) async throws -> String {
        let videoData = try Data(contentsOf: videoURL)
        let mimeType = "video/mp4"
        let boundary = "boundary-\(UUID().uuidString)"

        // アップロード用エンドポイントは /upload/v1beta/files（/v1beta/files ではない）
        let uploadURL = URL(string: "https://generativelanguage.googleapis.com/upload/v1beta/files?key=\(apiKey)")!
        var request = URLRequest(url: uploadURL, timeoutInterval: 120)
        request.httpMethod = "POST"
        request.setValue("multipart/related; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        // multipart/related ボディを組み立て
        var body = Data()
        // メタデータパート
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Type: application/json; charset=UTF-8\r\n\r\n".data(using: .utf8)!)
        body.append("{\"file\":{\"display_name\":\"soccer_video\"}}\r\n".data(using: .utf8)!)
        // 動画データパート
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Type: \(mimeType)\r\n\r\n".data(using: .utf8)!)
        body.append(videoData)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
        request.httpBody = body

        let (data, response) = try await URLSession.shared.data(for: request)
        if let httpResponse = response as? HTTPURLResponse,
           !(200..<300).contains(httpResponse.statusCode) {
            let raw = String(data: data, encoding: .utf8) ?? ""
            throw GeminiError.httpError(httpResponse.statusCode, raw)
        }

        guard
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let file = json["file"] as? [String: Any],
            let uri = file["uri"] as? String
        else {
            let raw = String(data: data, encoding: .utf8) ?? ""
            print("🔴 アップロードレスポンス: \(raw)")
            throw GeminiError.uploadFailed(String(data: data, encoding: .utf8) ?? "")
        }

        print("✅ アップロード完了: \(uri)")
        return uri
    }

    // MARK: - File API: 処理完了を待つ

    private func waitForFileActive(fileURI: String) async throws {
        // fileURI から name を抽出: "https://.../v1beta/files/abc123" → "files/abc123"
        guard let name = fileURI.components(separatedBy: "/v1beta/").last else { return }
        let statusURL = URL(string: "\(baseURL)/\(name)?key=\(apiKey)")!

        for attempt in 1...20 {
            try await Task.sleep(nanoseconds: 2_000_000_000) // 2秒待機
            let (data, _) = try await URLSession.shared.data(from: statusURL)
            guard
                let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                let state = json["state"] as? String
            else { continue }

            print("📂 ファイル状態 (\(attempt)): \(state)")
            if state == "ACTIVE" { return }
            if state == "FAILED" { throw GeminiError.fileProcessingFailed }
        }
        throw GeminiError.fileProcessingTimeout
    }

    // MARK: - Gemini API: 動画で分析

    private func callGeminiWithVideo(fileURI: String, skillType: SkillType) async throws -> AnalysisResult {
        let url = URL(string: "\(baseURL)/models/\(model):generateContent?key=\(apiKey)")!

        let prompt = makePrompt(for: skillType)
        let body: [String: Any] = [
            "contents": [[
                "parts": [
                    ["fileData": ["mimeType": "video/mp4", "fileUri": fileURI]],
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

    // MARK: - プロンプト

    private func makePrompt(for skillType: SkillType) -> String {
        let skillName: String
        switch skillType {
        case .pass:     skillName = "パス"
        case .shoot:    skillName = "シュート"
        case .dribble:  skillName = "ドリブル"
        }
        return """
        この動画はサッカーの\(skillName)練習です。プレイヤーのフォームを分析し、以下のJSON形式のみで返してください。説明や他のテキストは不要です。

        {
          "totalScore": 総合スコア(0-100の整数),
          "footScore": 足の使い方スコア(0-100の整数),
          "timingScore": タイミングスコア(0-100の整数),
          "bodyScore": 体の軸・姿勢スコア(0-100の整数),
          "feedback": "具体的な改善アドバイス（日本語、2〜3文）"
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

        guard
            let jsonEnd = responseText.lastIndex(of: "}"),
            let jsonStart = responseText[...jsonEnd].lastIndex(of: "{"),
            let jsonData = String(responseText[jsonStart...jsonEnd]).data(using: .utf8),
            let resultJSON = try JSONSerialization.jsonObject(with: jsonData) as? [String: Any]
        else {
            print("🔴 JSONパース失敗: \(responseText)")
            throw GeminiError.jsonParseFailed(responseText)
        }

        return AnalysisResult(
            totalScore: clampScore(resultJSON["totalScore"] as? Int),
            footScore: clampScore(resultJSON["footScore"] as? Int),
            timingScore: clampScore(resultJSON["timingScore"] as? Int),
            bodyScore: clampScore(resultJSON["bodyScore"] as? Int),
            feedback: resultJSON["feedback"] as? String ?? ""
        )
    }

    private func clampScore(_ value: Int?) -> Int {
        min(100, max(0, value ?? 0))
    }
}

// MARK: - エラー定義

enum GeminiError: LocalizedError {
    case httpError(Int, String)
    case uploadFailed(String)
    case fileProcessingFailed
    case fileProcessingTimeout
    case invalidResponse(String)
    case jsonParseFailed(String)

    var errorDescription: String? {
        switch self {
        case .httpError(let code, let raw): return "HTTPエラー \(code): \(raw)"
        case .uploadFailed(let raw):        return "動画のアップロードに失敗しました: \(raw)"
        case .fileProcessingFailed:         return "動画の処理に失敗しました"
        case .fileProcessingTimeout:        return "動画の処理がタイムアウトしました"
        case .invalidResponse(let raw):     return "レスポンスの形式が不正です: \(raw)"
        case .jsonParseFailed(let text):    return "JSONのパースに失敗しました: \(text)"
        }
    }
}
