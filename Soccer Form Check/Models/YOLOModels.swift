import Foundation

/// 1フレーム分の骨格・ボール解析データ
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
