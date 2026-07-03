import Foundation

struct YOLOPerson: Codable, Identifiable {
    let id: Int
    let personBox: [Double]
    let keypoints: [YOLOKeypoint]
}

struct YOLOFrame: Codable {
    let frameIndex: Int
    let persons: [YOLOPerson]
    let ballBox: [Double]?
    let timestamp: Double

    init(frameIndex: Int, persons: [YOLOPerson], ballBox: [Double]?, timestamp: Double = 0.0) {
        self.frameIndex = frameIndex
        self.persons = persons
        self.ballBox = ballBox
        self.timestamp = timestamp
    }
}

/// 1つのキーポイント（関節）
struct YOLOKeypoint: Codable {
    let x: Double
    let y: Double
    let confidence: Double
}
