import Foundation

// MARK: - ReferenceScoringService
//
// 役割: お手本動画の骨格データと解析対象の骨格データを比較してスコアを算出する。
//       DTW（動的時間伸縮法）を用いて時間軸のズレを吸収しつつ、
//       フレーム間のポーズ類似度を計算する。
//
// お手本の人が100点になるよう、距離0=100点、最大許容距離=0点とスケーリング。

struct ReferenceScoringService {

    // MARK: - COCO Keypoint Groups

    /// 体幹部位（ボディスコア用）: 両肩・両腰
    private static let bodyKeypointIndices = [5, 6, 11, 12]

    /// 足元部位（足元スコア用）: 両膝・両足首
    private static let footKeypointIndices = [13, 14, 15, 16]

    /// 全身（タイミングスコアのDTWワーピング計算用）
    private static let allKeypointIndices = Array(0..<17)

    // MARK: - Public API

    /// お手本と対象のフレーム列を比較してスコアを返す
    ///
    /// - Parameters:
    ///   - targetFrames: 解析対象の動画のフレーム列
    ///   - referenceFrames: お手本動画のフレーム列
    ///   - targetPersonID: 解析対象で選択されている選手ID
    ///   - referencePersonID: お手本で選択されている選手ID
    /// - Returns: LocalScores（総合・足元・タイミング・ボディ）
    func calculateScores(
        targetFrames: [YOLOFrame],
        referenceFrames: [YOLOFrame],
        targetPersonID: Int,
        referencePersonID: Int
    ) -> LocalScores {
        // 各フレームから指定選手の正規化キーポイントを抽出
        let targetPoses = extractNormalizedPoses(from: targetFrames, personID: targetPersonID)
        let referencePoses = extractNormalizedPoses(from: referenceFrames, personID: referencePersonID)

        guard targetPoses.count >= 3, referencePoses.count >= 3 else {
            print("⚠️ [ReferenceScoringService] フレーム数不足: target=\(targetPoses.count), ref=\(referencePoses.count)")
            return LocalScores(totalScore: 0, footScore: 0, timingScore: 0, bodyScore: 0)
        }

        // --- ボディスコア: 体幹部位のDTW距離 ---
        let bodyDist = dtwDistance(
            seq1: targetPoses, seq2: referencePoses,
            keypointIndices: Self.bodyKeypointIndices
        )
        let bodyScore = distanceToScore(bodyDist, maxDist: 0.5)

        // --- 足元スコア: 脚部位のDTW距離 ---
        let footDist = dtwDistance(
            seq1: targetPoses, seq2: referencePoses,
            keypointIndices: Self.footKeypointIndices
        )
        let footScore = distanceToScore(footDist, maxDist: 0.6)

        // --- タイミングスコア: DTWのワーピングパスの直線性 ---
        let (_, warpPath) = dtwWithPath(
            seq1: targetPoses, seq2: referencePoses,
            keypointIndices: Self.allKeypointIndices
        )
        let timingScore = warpingLinearityScore(path: warpPath, len1: targetPoses.count, len2: referencePoses.count)

        // 重み付き合計
        let total = Int(Double(bodyScore) * 0.25 + Double(footScore) * 0.45 + Double(timingScore) * 0.30)
        let clampedTotal = min(100, max(0, total))

        print("📊 [ReferenceScoringService] スコア: body=\(bodyScore) foot=\(footScore) timing=\(timingScore) total=\(clampedTotal)")

        return LocalScores(
            totalScore: clampedTotal,
            footScore: footScore,
            timingScore: timingScore,
            bodyScore: bodyScore
        )
    }

    // MARK: - Pose Normalization

    /// フレーム列から指定選手のキーポイントを正規化して抽出
    /// 正規化: 人物バウンディングボックス内の相対座標（0〜1）に変換
    private func extractNormalizedPoses(from frames: [YOLOFrame], personID: Int) -> [NormalizedPose] {
        var poses: [NormalizedPose] = []

        for frame in frames {
            guard let person = frame.persons.first(where: { $0.id == personID }) else { continue }
            let box = person.personBox
            guard box.count == 4 else { continue }

            let bx = box[0], by = box[1], bw = box[2] - box[0], bh = box[3] - box[1]
            guard bw > 0, bh > 0 else { continue }

            var normalizedKps: [(x: Double, y: Double, conf: Double)] = []
            for kp in person.keypoints {
                let nx = (kp.x - bx) / bw
                let ny = (kp.y - by) / bh
                normalizedKps.append((x: nx, y: ny, conf: kp.confidence))
            }

            // 有効なキーポイントが半分以上あるフレームのみ使用
            let validCount = normalizedKps.filter { $0.conf >= 0.3 }.count
            if validCount >= 9 {
                poses.append(NormalizedPose(keypoints: normalizedKps, timestamp: frame.timestamp))
            }
        }

        return poses
    }

    // MARK: - DTW (Dynamic Time Warping)

    /// 2つのポーズ列間のDTW距離を計算
    private func dtwDistance(
        seq1: [NormalizedPose],
        seq2: [NormalizedPose],
        keypointIndices: [Int]
    ) -> Double {
        let (dist, _) = dtwWithPath(seq1: seq1, seq2: seq2, keypointIndices: keypointIndices)
        return dist
    }

    /// DTW距離とワーピングパスの両方を返す
    private func dtwWithPath(
        seq1: [NormalizedPose],
        seq2: [NormalizedPose],
        keypointIndices: [Int]
    ) -> (distance: Double, path: [(Int, Int)]) {
        let n = seq1.count
        let m = seq2.count

        // コスト行列（DTWテーブル）
        var dtw = Array(repeating: Array(repeating: Double.infinity, count: m + 1), count: n + 1)
        dtw[0][0] = 0.0

        for i in 1...n {
            for j in 1...m {
                let cost = poseDistance(seq1[i - 1], seq2[j - 1], keypointIndices: keypointIndices)
                dtw[i][j] = cost + min(dtw[i - 1][j], dtw[i][j - 1], dtw[i - 1][j - 1])
            }
        }

        // ワーピングパスの復元（バックトラック）
        var path: [(Int, Int)] = []
        var i = n, j = m
        while i > 0 && j > 0 {
            path.append((i - 1, j - 1))
            let options = [
                (i - 1, j - 1, dtw[i - 1][j - 1]),
                (i - 1, j, dtw[i - 1][j]),
                (i, j - 1, dtw[i][j - 1])
            ]
            let best = options.min(by: { $0.2 < $1.2 })!
            i = best.0
            j = best.1
        }
        path.reverse()

        let normalizedDist = dtw[n][m] / Double(path.count > 0 ? path.count : 1)
        return (normalizedDist, path)
    }

    /// 2つのポーズ間の距離（指定キーポイント群のユークリッド距離の平均）
    private func poseDistance(
        _ p1: NormalizedPose,
        _ p2: NormalizedPose,
        keypointIndices: [Int]
    ) -> Double {
        var totalDist = 0.0
        var validCount = 0

        for idx in keypointIndices {
            guard idx < p1.keypoints.count, idx < p2.keypoints.count else { continue }
            let kp1 = p1.keypoints[idx]
            let kp2 = p2.keypoints[idx]

            // 両方のconfidenceが閾値以上の場合のみ比較
            guard kp1.conf >= 0.3, kp2.conf >= 0.3 else { continue }

            let dx = kp1.x - kp2.x
            let dy = kp1.y - kp2.y
            totalDist += sqrt(dx * dx + dy * dy)
            validCount += 1
        }

        return validCount > 0 ? totalDist / Double(validCount) : 1.0
    }

    // MARK: - Score Conversion

    /// DTW距離をスコア（0〜100）に変換
    /// distance=0 → 100点、distance>=maxDist → 0点
    private func distanceToScore(_ distance: Double, maxDist: Double) -> Int {
        let ratio = min(1.0, distance / maxDist)
        let score = (1.0 - ratio) * 100.0
        return min(100, max(0, Int(score)))
    }

    /// ワーピングパスの直線性からタイミングスコアを算出
    /// パスが対角線（線形）に近いほどタイミングが合っている
    private func warpingLinearityScore(path: [(Int, Int)], len1: Int, len2: Int) -> Int {
        guard !path.isEmpty, len1 > 0, len2 > 0 else { return 50 }

        let scale = Double(len2) / Double(len1)
        var deviationSum = 0.0

        for (i, j) in path {
            let expectedJ = Double(i) * scale
            let deviation = abs(Double(j) - expectedJ) / Double(len2)
            deviationSum += deviation
        }

        let avgDeviation = deviationSum / Double(path.count)
        // avgDeviation: 0 = 完全線形 → 100点、0.3以上 = リズムがずれすぎ → 0点
        let score = (1.0 - min(1.0, avgDeviation / 0.3)) * 100.0
        return min(100, max(0, Int(score)))
    }
}

// MARK: - Internal Data Structures

private struct NormalizedPose {
    let keypoints: [(x: Double, y: Double, conf: Double)]
    let timestamp: Double
}
