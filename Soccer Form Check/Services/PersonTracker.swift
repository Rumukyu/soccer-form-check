import Foundation

// MARK: - PersonTracker
//
// 役割: フレームをまたいだ選手のトラッキング状態を管理する。
//       元々 VideoAnalysisPipeline.analyze() の中に直接書かれていたロジックを
//       独立した型として切り出したもの（可読性・テスト容易性のため）。
//
// 主な変更点（旧実装からの修正）:
//   1. missedFrames 中（検出が一瞬途切れた0.5秒間）は、直前のフレーム間の
//      移動速度から位置を外挿し、フリーズではなく自然な補間で出力する。
//   2. 出力フィルタから `missedFrames == 0` 条件を外し、外挿中のフレームも
//      描画・採点データに含める（以前は「猶予期間中は内部でIDを維持するだけで
//      出力には一切現れない」という、計画書の意図とズレた挙動になっていた）。
//
// 使い方:
//   var tracker = PersonTracker()   // 動画1本ごとに新しいインスタンスを使うこと
//   let trackedPersons = tracker.update(with: decodedCandidates)

struct PersonTracker {

    /// トラックの内部状態
    struct Track {
        var id: Int
        /// 直近の検出 or 外挿ボックス [x1, y1, x2, y2]
        var box: [Double]
        /// 直近の検出 or 外挿キーポイント
        var keypoints: [YOLOKeypoint]
        /// フレーム間の中心移動速度（ピクセル/フレーム、指数移動平均で平滑化）
        var velocity: (dx: Double, dy: Double)
        /// 連続未検出フレーム数
        var missedFrames: Int
        /// 累計検出フレーム数（新規トラックのノイズ除去に使用）
        var totalFrames: Int
        /// このフレームが実検出ではなく速度外挿によるものかどうか
        var isExtrapolated: Bool
    }

    // MARK: - Config

    /// 猶予期間: 何フレーム連続で未検出でもトラックを維持するか（≈0.5秒 @30fps）
    var maxMissedFramesForTrack = 15
    /// 最低追跡フレーム数: これ未満のトラックはノイズとみなし出力しない
    var minTrackAge = 3
    /// マッチングに使うIoU閾値
    var iouMatchThreshold = 0.5
    /// 速度推定の指数移動平均の重み（大きいほど直近の動きを重視）
    var velocitySmoothing = 0.5

    // MARK: - State

    private(set) var activeTracks: [Track] = []
    private var nextTrackID = 0

    /// 現在アクティブなトラックのうち、外挿中（実検出でない）のIDセット
    /// SkeletonDrawer側で描画スタイルを変える等、将来の拡張用に公開
    var currentlyExtrapolatedIDs: Set<Int> {
        Set(activeTracks.filter { $0.isExtrapolated }.map { $0.id })
    }

    // MARK: - Public API

    /// 1フレーム分の検出候補を渡し、トラッキング済みの人物リストを受け取る
    mutating func update(with candidates: [YOLOPerson]) -> [YOLOPerson] {
        let pairs = buildCandidatePairs(candidates: candidates)
        let (assignments, matchedTrackIndices, matchedCandIndices) = greedyMatch(pairs: pairs)

        var updated: [Track] = []
        updated.reserveCapacity(activeTracks.count + candidates.count)

        // --- マッチしたトラックを更新（速度も再計算） ---
        for (tIdx, candIdx) in assignments {
            let track = activeTracks[tIdx]
            let candidate = candidates[candIdx]
            let newVelocity = estimateVelocity(
                previousBox: track.box,
                newBox: candidate.personBox,
                previousVelocity: track.velocity
            )
            updated.append(Track(
                id: track.id,
                box: candidate.personBox,
                keypoints: candidate.keypoints,
                velocity: newVelocity,
                missedFrames: 0,
                totalFrames: track.totalFrames + 1,
                isExtrapolated: false
            ))
        }

        // --- マッチしなかったトラック: 猶予期間内なら速度で外挿して維持 ---
        for (tIdx, track) in activeTracks.enumerated() {
            guard !matchedTrackIndices.contains(tIdx) else { continue }
            let newMissed = track.missedFrames + 1
            guard newMissed <= maxMissedFramesForTrack else { continue } // 猶予切れで消滅

            updated.append(Track(
                id: track.id,
                box: extrapolate(box: track.box, velocity: track.velocity),
                keypoints: extrapolate(keypoints: track.keypoints, velocity: track.velocity),
                // 外挿フレームでは速度そのものは更新しない（急停止していた場合の暴走を避けるため）
                velocity: track.velocity,
                missedFrames: newMissed,
                totalFrames: track.totalFrames,
                isExtrapolated: true
            ))
        }

        // --- マッチしなかった候補: 新規トラック ---
        for (cIdx, candidate) in candidates.enumerated() {
            guard !matchedCandIndices.contains(cIdx) else { continue }
            let newID = nextTrackID
            nextTrackID += 1
            updated.append(Track(
                id: newID,
                box: candidate.personBox,
                keypoints: candidate.keypoints,
                velocity: (0, 0),
                missedFrames: 0,
                totalFrames: 1,
                isExtrapolated: false
            ))
        }

        activeTracks = updated

        // 出力: 最低追跡フレーム数を満たすものだけを対象にする。
        // 旧実装にあった `missedFrames == 0` 条件は外し、外挿中のフレームも出力する。
        return activeTracks
            .filter { $0.totalFrames >= minTrackAge }
            .map { YOLOPerson(id: $0.id, personBox: $0.box, keypoints: $0.keypoints) }
    }

    // MARK: - Matching

    private struct IoUPair {
        let trackIdx: Int
        let candIdx: Int
        let iou: Double
    }

    private func buildCandidatePairs(candidates: [YOLOPerson]) -> [IoUPair] {
        var pairs: [IoUPair] = []
        for (tIdx, track) in activeTracks.enumerated() {
            for (cIdx, candidate) in candidates.enumerated() {
                let iou = Self.calculateIoU(box1: track.box, box2: candidate.personBox)
                if iou >= iouMatchThreshold {
                    pairs.append(IoUPair(trackIdx: tIdx, candIdx: cIdx, iou: iou))
                }
            }
        }
        return pairs
    }

    /// IoUの高い順に貪欲マッチング（1トラック・1候補は1回しかマッチしない）
    private func greedyMatch(
        pairs: [IoUPair]
    ) -> (assignments: [(Int, Int)], matchedTracks: Set<Int>, matchedCands: Set<Int>) {
        let sorted = pairs.sorted { $0.iou > $1.iou }
        var matchedTrackIndices = Set<Int>()
        var matchedCandIndices = Set<Int>()
        var assignments: [(Int, Int)] = []

        for pair in sorted {
            if matchedTrackIndices.contains(pair.trackIdx) || matchedCandIndices.contains(pair.candIdx) {
                continue
            }
            assignments.append((pair.trackIdx, pair.candIdx))
            matchedTrackIndices.insert(pair.trackIdx)
            matchedCandIndices.insert(pair.candIdx)
        }
        return (assignments, matchedTrackIndices, matchedCandIndices)
    }

    // MARK: - Velocity / Extrapolation

    private func estimateVelocity(
        previousBox: [Double],
        newBox: [Double],
        previousVelocity: (dx: Double, dy: Double)
    ) -> (dx: Double, dy: Double) {
        let prevCx = (previousBox[0] + previousBox[2]) / 2
        let prevCy = (previousBox[1] + previousBox[3]) / 2
        let newCx = (newBox[0] + newBox[2]) / 2
        let newCy = (newBox[1] + newBox[3]) / 2

        let instantDx = newCx - prevCx
        let instantDy = newCy - prevCy

        // 指数移動平均で1フレームだけの検出ノイズによる速度の暴れを緩和
        let dx = velocitySmoothing * instantDx + (1 - velocitySmoothing) * previousVelocity.dx
        let dy = velocitySmoothing * instantDy + (1 - velocitySmoothing) * previousVelocity.dy
        return (dx, dy)
    }

    private func extrapolate(box: [Double], velocity: (dx: Double, dy: Double)) -> [Double] {
        [box[0] + velocity.dx, box[1] + velocity.dy, box[2] + velocity.dx, box[3] + velocity.dy]
    }

    private func extrapolate(keypoints: [YOLOKeypoint], velocity: (dx: Double, dy: Double)) -> [YOLOKeypoint] {
        keypoints.map { kp in
            YOLOKeypoint(x: kp.x + velocity.dx, y: kp.y + velocity.dy, confidence: kp.confidence)
        }
    }

    // MARK: - IoU

    private static func calculateIoU(box1: [Double], box2: [Double]) -> Double {
        let xA = max(box1[0], box2[0])
        let yA = max(box1[1], box2[1])
        let xB = min(box1[2], box2[2])
        let yB = min(box1[3], box2[3])

        let interArea = max(0.0, xB - xA) * max(0.0, yB - yA)
        guard interArea > 0 else { return 0.0 }

        let box1Area = (box1[2] - box1[0]) * (box1[3] - box1[1])
        let box2Area = (box2[2] - box2[0]) * (box2[3] - box2[1])
        let unionArea = box1Area + box2Area - interArea
        guard unionArea > 0 else { return 0.0 }

        return interArea / unionArea
    }
}
