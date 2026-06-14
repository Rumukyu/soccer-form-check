import Foundation

// MARK: - YOLO サーバーレスポンス用の Codable モデル

/// サーバーからのレスポンス全体
struct YOLOResponse: Codable {
    let status: String
    let videoId: String
    let downloadUrl: String
    let frames: [YOLOFrame]
}

/// 1フレーム分の解析データ
struct YOLOFrame: Codable {
    let frameIndex: Int
    let personBox: [Double]
    let keypoints: [YOLOKeypoint]
    let ballBox: [Double]?
}

/// 1つのキーポイント（関節）
struct YOLOKeypoint: Codable {
    let x: Double
    let y: Double
    let confidence: Double
}

// MARK: - YOLO Analysis Service

/// ローカルの Python YOLO サーバー (localhost:8000) に動画を送信して
/// 骨格座標データと解析済み動画 URL を取得するサービス
actor YOLOAnalysisService {
    private let serverBaseURL = AppConfig.yoloServerURL

    // MARK: - Public API

    /// 動画ファイルを YOLO サーバーに送信して解析結果を取得する
    /// - Parameter videoURL: 解析する動画ファイルの URL
    /// - Returns: YOLOResponse（座標データ + 解析済み動画 URL）
    func analyze(videoURL: URL) async throws -> YOLOResponse {
        let boundary = "boundary-\(UUID().uuidString)"

        // リクエスト構築
        let url = URL(string: "\(serverBaseURL)/analyze")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 300 // 長い動画に対応するため5分

        // テンポラリファイルに multipart ボディを組み立てて書き出す（メモリ節約）
        let tempFileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)

        let filename = videoURL.lastPathComponent

        // ヘッダー部分を書き込み
        var header = Data()
        header.append("--\(boundary)\r\n".data(using: .utf8)!)
        header.append("Content-Disposition: form-data; name=\"file\"; filename=\"\(filename)\"\r\n".data(using: .utf8)!)
        header.append("Content-Type: video/mp4\r\n\r\n".data(using: .utf8)!)
        try header.write(to: tempFileURL)

        // 動画本体 + フッターをファイルに追記
        let fileHandle = try FileHandle(forWritingTo: tempFileURL)
        fileHandle.seekToEndOfFile()
        let videoData = try Data(contentsOf: videoURL)
        fileHandle.write(videoData)
        fileHandle.write("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
        try fileHandle.close()

        // ファイルから直接ストリーム送信（メモリに全体を保持しない）
        let (data, response) = try await URLSession.shared.upload(for: request, fromFile: tempFileURL)

        // テンポラリファイルを削除
        try? FileManager.default.removeItem(at: tempFileURL)

        // HTTP ステータスコード確認
        if let httpResponse = response as? HTTPURLResponse,
           !(200..<300).contains(httpResponse.statusCode) {
            let raw = String(data: data, encoding: .utf8) ?? ""
            throw YOLOError.httpError(httpResponse.statusCode, raw)
        }

        // JSON デコード（snake_case → camelCase 自動変換）
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase

        do {
            let yoloResponse = try decoder.decode(YOLOResponse.self, from: data)
            print("✅ YOLO 解析完了: \(yoloResponse.frames.count) フレーム")
            return yoloResponse
        } catch {
            let raw = String(data: data, encoding: .utf8) ?? ""
            print("🔴 YOLO レスポンスデコード失敗: \(error)")
            print("🔴 生データ: \(raw.prefix(500))")
            throw YOLOError.decodeFailed(raw)
        }
    }

    /// 解析済み動画のフル URL を生成する
    /// - Parameter downloadPath: サーバーから返された download_url (例: "/video/xxx.mp4")
    /// - Returns: フル URL (例: "http://127.0.0.1:8000/video/xxx.mp4")
    func fullVideoURL(for downloadPath: String) -> URL? {
        URL(string: "\(serverBaseURL)\(downloadPath)")
    }

    /// Pythonサーバー経由でOllama（Gemma等）にフィードバック生成をリクエストする
    func generateFeedback(totalScore: Int, skillType: String) async throws -> String {
        let url = URL(string: "\(serverBaseURL)/feedback")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 60 // LLMの推論には時間がかかる場合がある

        let body: [String: Any] = [
            "total_score": totalScore,
            "skill_type": skillType
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)

        if let httpResponse = response as? HTTPURLResponse,
           !(200..<300).contains(httpResponse.statusCode) {
            throw YOLOError.httpError(httpResponse.statusCode, "フィードバックの取得に失敗しました")
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let feedback = json["feedback"] as? String else {
            throw YOLOError.decodeFailed("フィードバックのデコードに失敗しました")
        }

        return feedback
    }
}

// MARK: - エラー定義

enum YOLOError: LocalizedError {
    case httpError(Int, String)
    case decodeFailed(String)
    case connectionFailed

    var errorDescription: String? {
        switch self {
        case .httpError(let code, let raw):
            return "YOLO サーバーエラー (\(code)): \(raw)"
        case .decodeFailed(let raw):
            return "レスポンスのデコードに失敗しました: \(raw.prefix(200))"
        case .connectionFailed:
            return "YOLO サーバー (localhost:8000) に接続できません。Python サーバーが起動しているか確認してください。"
        }
    }
}
