import Foundation

// MARK: - BallTracker
//
// 役割: ボールの検出結果をフレームをまたいでスムージング・補間する。
//       元々 VideoAnalysisPipeline.analyze() のフレームループ内に直接
//       書かれていたローカル変数＋ロジックを独立した型として切り出したもの。
//
// 動作:
//   - 検出位置が直前の位置から近ければ、指数移動平均でスムージングして採用
//   - 遠く離れた位置に「瞬間移動」した場合は誤検出とみなし、直前位置を維持
//   - 検出が途切れても maxMissedFrames の間は直前位置を維持
//
// 使い方:
//   var ballTracker = BallTracker()   // 動画1本ごとに新しいインスタンスを使うこと
//   let currentBox = ballTracker.update(with: rawDetectedBox)

struct BallTracker {

    /// 検出が途切れても直前位置を維持するフレーム数
    var maxMissedFrames = 10
    /// スムージングの重み（大きいほど新しい検出位置を信用する）
    var smoothingAlpha = 0.6
    /// これを超える移動は誤検出とみなす距離（モデル入力座標系のピクセル）
    var maxJumpDistance = 150.0

    private var lastSmoothedBox: [Double]?
    private var consecutiveMissedFrames = 0

    /// このフレームで検出されたボールのボックス（未検出なら nil）を渡し、
    /// スムージング・補間済みのボックスを受け取る
    mutating func update(with detectedBox: [Double]?) -> [Double]? {
        guard let detectedBox else {
            return handleMissedDetection()
        }

        guard let lastBox = lastSmoothedBox else {
            lastSmoothedBox = detectedBox
            consecutiveMissedFrames = 0
            return detectedBox
        }

        let distance = centerDistance(lastBox, detectedBox)
        guard distance < maxJumpDistance else {
            // 急激な位置ジャンプは誤検出（背景の別オブジェクトなど）とみなす
            return handleMissedDetection()
        }

        let smoothed = zip(detectedBox, lastBox).map {
            smoothingAlpha * $0 + (1 - smoothingAlpha) * $1
        }
        lastSmoothedBox = smoothed
        consecutiveMissedFrames = 0
        return smoothed
    }

    private mutating func handleMissedDetection() -> [Double]? {
        guard let lastBox = lastSmoothedBox, consecutiveMissedFrames < maxMissedFrames else {
            lastSmoothedBox = nil
            return nil
        }
        consecutiveMissedFrames += 1
        return lastBox
    }

    private func centerDistance(_ a: [Double], _ b: [Double]) -> Double {
        let aCx = (a[0] + a[2]) / 2, aCy = (a[1] + a[3]) / 2
        let bCx = (b[0] + b[2]) / 2, bCy = (b[1] + b[3]) / 2
        return sqrt(pow(aCx - bCx, 2) + pow(aCy - bCy, 2))
    }
}
