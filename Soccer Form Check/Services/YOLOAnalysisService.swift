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
        let videoData = try Data(contentsOf: videoURL)
        let boundary = "boundary-\(UUID().uuidString)"

        // リクエスト構築
        let url = URL(string: "\(serverBaseURL)/analyze")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 300 // 長い動画に対応するため5分

        // multipart/form-data ボディを組み立て
        var body = Data()

        // ファイルパート
        let filename = videoURL.lastPathComponent
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"file\"; filename=\"\(filename)\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: video/mp4\r\n\r\n".data(using: .utf8)!)
        body.append(videoData)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)

        request.httpBody = body

        // 送信
        let (data, response) = try await URLSession.shared.data(for: request)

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
