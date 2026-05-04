import Foundation

// MARK: - ローカルスコアリング結果

struct LocalScores {
    let totalScore: Int
    let footScore: Int
    let timingScore: Int
    let bodyScore: Int
}

// MARK: - COCO 17 キーポイントインデックス

private enum COCOKeypoint: Int {
    case nose           = 0
    case leftEye        = 1
    case rightEye       = 2
    case leftEar        = 3
    case rightEar       = 4
    case leftShoulder   = 5
    case rightShoulder  = 6
    case leftElbow      = 7
    case rightElbow     = 8
    case leftWrist      = 9
    case rightWrist     = 10
    case leftHip        = 11
    case rightHip       = 12
    case leftKnee       = 13
    case rightKnee      = 14
    case leftAnkle      = 15
    case rightAnkle     = 16
}

// MARK: - LocalScoringService

/// YOLO 座標データからスコアをローカルで計算するサービス
/// Gemini API を使わずに、幾何学的な計算でスコアを算出する
struct LocalScoringService {

    /// 信頼度のしきい値（これ以下のキーポイントは無視）
    private let confidenceThreshold: Double = 0.3

    // MARK: - Public API

    /// YOLO フレームデータからスコアを計算する
    /// - Parameters:
    ///   - frames: YOLO から取得したフレームデータ
    ///   - skillType: スキルタイプ（シュート / パス / ドリブル）
    /// - Returns: 計算されたスコア
    func calculateScores(from frames: [YOLOFrame], skillType: SkillType) -> LocalScores {
        guard !frames.isEmpty else {
            return LocalScores(totalScore: 0, footScore: 0, timingScore: 0, bodyScore: 0)
        }

        let body = calcBodyScore(frames: frames)
        let foot = calcFootScore(frames: frames, skillType: skillType)
        let timing = calcTimingScore(frames: frames)

        // 総合スコア: 重み付き平均（体幹 30%, 足元 40%, タイミング 30%）
        let total = Int(Double(body) * 0.3 + Double(foot) * 0.4 + Double(timing) * 0.3)

        return LocalScores(
            totalScore: clamp(total),
            footScore: clamp(foot),
            timingScore: clamp(timing),
            bodyScore: clamp(body)
        )
    }

    // MARK: - Body Score（体幹安定性）

    /// 肩→腰のラインが垂直からどれだけブレていないかを評価する
    /// - フレーム間の体幹角度のばらつきが少ないほど高得点
    /// - 平均姿勢が直立に近いほど高得点
    private func calcBodyScore(frames: [YOLOFrame]) -> Int {
        var trunkAngles: [Double] = []

        for frame in frames {
            guard let angle = calcTrunkAngle(frame: frame) else { continue }
            trunkAngles.append(angle)
        }

        guard !trunkAngles.isEmpty else { return 50 } // データ不足時のデフォルト

        // 平均角度（垂直 = 0°が理想）
        let meanAngle = trunkAngles.reduce(0, +) / Double(trunkAngles.count)
        let absAngle = abs(meanAngle)

        // 角度のばらつき（標準偏差）
        let variance = trunkAngles.map { pow($0 - meanAngle, 2) }.reduce(0, +) / Double(trunkAngles.count)
        let stdDev = sqrt(variance)

        // スコアリング:
        // 平均角度が小さい（直立に近い）ほど高得点 → 最大 60 点分
        // ばらつきが小さい（安定している）ほど高得点 → 最大 40 点分
        let angleScore = max(0, 60 - Int(absAngle * 4))       // 15° で 0 点
        let stabilityScore = max(0, 40 - Int(stdDev * 5))     // 8° で 0 点

        return clamp(angleScore + stabilityScore)
    }

    /// 1フレームの体幹角度を計算する（垂直方向からの角度、度数法）
    private func calcTrunkAngle(frame: YOLOFrame) -> Double? {
        guard let shoulderMid = midpoint(frame: frame, .leftShoulder, .rightShoulder),
              let hipMid = midpoint(frame: frame, .leftHip, .rightHip) else {
            return nil
        }

        // atan2 で垂直方向（Y軸）からの角度を計算
        // 画像座標系: Y は下向きが正なので、hipMid.y > shoulderMid.y が直立
        let dx = shoulderMid.x - hipMid.x
        let dy = hipMid.y - shoulderMid.y // 正なら直立方向

        let radians = atan2(dx, dy)
        return radians * 180.0 / .pi
    }

    // MARK: - Foot Score（足元の技術）

    /// 蹴り足の軌跡と軸足の安定性を評価する
    /// - 蹴り足の可動域が大きいほど高得点（力強いキック）
    /// - 軸足がブレていないほど高得点
    private func calcFootScore(frames: [YOLOFrame], skillType: SkillType) -> Int {
        // 各足首の軌跡を収集
        var leftAnklePositions: [(x: Double, y: Double)] = []
        var rightAnklePositions: [(x: Double, y: Double)] = []

        for frame in frames {
            if let left = keypoint(frame: frame, .leftAnkle) {
                leftAnklePositions.append((left.x, left.y))
            }
            if let right = keypoint(frame: frame, .rightAnkle) {
                rightAnklePositions.append((right.x, right.y))
            }
        }

        guard !leftAnklePositions.isEmpty, !rightAnklePositions.isEmpty else {
            return 50
        }

        // どちらの足が蹴り足かを推定: 可動域が大きい方 = 蹴り足
        let leftRange = calcMotionRange(positions: leftAnklePositions)
        let rightRange = calcMotionRange(positions: rightAnklePositions)

        let kickRange: Double
        let plantStability: Double

        if leftRange > rightRange {
            kickRange = leftRange
            plantStability = calcStability(positions: rightAnklePositions)
        } else {
            kickRange = rightRange
            plantStability = calcStability(positions: leftAnklePositions)
        }

        // ドリブルの場合は両足の動きの滑らかさを重視
        if skillType == .dribble {
            let smoothness = calcSmoothness(positions: leftAnklePositions)
                + calcSmoothness(positions: rightAnklePositions)
            let smoothnessScore = min(50, Int(smoothness * 25))
            let stabilityScore = min(50, Int(plantStability * 10))
            return clamp(smoothnessScore + stabilityScore)
        }

        // シュート・パスの場合
        // 蹴り足の可動域スコア（最大 50 点）
        let kickScore = min(50, Int(kickRange * 0.5))

        // 軸足の安定性スコア（最大 50 点）
        // stability が大きい = ブレが大きい → 減点
        let stabilityScore = max(0, 50 - Int(plantStability * 8))

        return clamp(kickScore + stabilityScore)
    }

    // MARK: - Timing Score（タイミング）

    /// インパクトの瞬間（足首の最大速度時）の体の準備状態を評価する
    /// - 最大速度フレームを検出（= インパクト瞬間）
    /// - そのフレームでの体幹角度と膝の角度を評価
    private func calcTimingScore(frames: [YOLOFrame]) -> Int {
        guard frames.count >= 3 else { return 50 }

        // 各フレーム間の足首速度を計算
        var velocities: [(frameIndex: Int, velocity: Double)] = []

        for i in 1..<frames.count {
            let prev = frames[i - 1]
            let curr = frames[i]

            // 両足首の速度のうち大きい方（蹴り足）
            let leftVel = calcVelocity(prev: prev, curr: curr, keypoint: .leftAnkle)
            let rightVel = calcVelocity(prev: prev, curr: curr, keypoint: .rightAnkle)
            let maxVel = max(leftVel ?? 0, rightVel ?? 0)

            velocities.append((frameIndex: i, velocity: maxVel))
        }

        // 最大速度フレームを検出（= インパクト瞬間）
        guard let peakFrame = velocities.max(by: { $0.velocity < $1.velocity }),
              peakFrame.frameIndex < frames.count else {
            return 50
        }

        let impactFrame = frames[peakFrame.frameIndex]

        // インパクト瞬間での体幹角度を評価（直立に近いほど良い）
        let trunkAngle = calcTrunkAngle(frame: impactFrame)
        let trunkScore: Int
        if let angle = trunkAngle {
            trunkScore = max(0, 35 - Int(abs(angle) * 3))
        } else {
            trunkScore = 15
        }

        // インパクト瞬間での膝の角度を評価（適度に曲がっているのが理想）
        let kneeAngle = calcKneeAngle(frame: impactFrame)
        let kneeScore: Int
        if let angle = kneeAngle {
            // 理想的な膝角度は 140-160°（軽く曲がっている）
            let deviation = abs(angle - 150)
            kneeScore = max(0, 35 - Int(deviation * 0.7))
        } else {
            kneeScore = 15
        }

        // インパクトの速度自体も評価（速いほど良い、最大 30 点）
        let speedScore = min(30, Int(peakFrame.velocity * 0.3))

        return clamp(trunkScore + kneeScore + speedScore)
    }

    // MARK: - ヘルパー関数

    /// キーポイントの座標を取得（信頼度チェック付き）
    private func keypoint(frame: YOLOFrame, _ kp: COCOKeypoint) -> YOLOKeypoint? {
        guard kp.rawValue < frame.keypoints.count else { return nil }
        let point = frame.keypoints[kp.rawValue]
        return point.confidence >= confidenceThreshold ? point : nil
    }

    /// 2つのキーポイントの中点を計算
    private func midpoint(frame: YOLOFrame, _ kp1: COCOKeypoint, _ kp2: COCOKeypoint) -> (x: Double, y: Double)? {
        guard let p1 = keypoint(frame: frame, kp1),
              let p2 = keypoint(frame: frame, kp2) else {
            return nil
        }
        return ((p1.x + p2.x) / 2, (p1.y + p2.y) / 2)
    }

    /// 3点間の角度を計算（度数法）
    private func angleBetween(
        a: (x: Double, y: Double),
        b: (x: Double, y: Double),  // 頂点
        c: (x: Double, y: Double)
    ) -> Double {
        let ba = (x: a.x - b.x, y: a.y - b.y)
        let bc = (x: c.x - b.x, y: c.y - b.y)

        let dot = ba.x * bc.x + ba.y * bc.y
        let magBA = sqrt(ba.x * ba.x + ba.y * ba.y)
        let magBC = sqrt(bc.x * bc.x + bc.y * bc.y)

        guard magBA > 0, magBC > 0 else { return 180 }

        let cosAngle = max(-1, min(1, dot / (magBA * magBC)))
        return acos(cosAngle) * 180.0 / .pi
    }

    /// 軸足膝の角度（腰-膝-足首の角度）を計算
    private func calcKneeAngle(frame: YOLOFrame) -> Double? {
        // 軸足を推定: 左右の足首でY座標が低い方（地面に近い方）が軸足
        let leftAnkle = keypoint(frame: frame, .leftAnkle)
        let rightAnkle = keypoint(frame: frame, .rightAnkle)

        let useLeft: Bool
        if let l = leftAnkle, let r = rightAnkle {
            useLeft = l.y > r.y  // Y が大きい方 = 画面下 = 地面に近い = 軸足
        } else {
            useLeft = leftAnkle != nil
        }

        let hipKP: COCOKeypoint = useLeft ? .leftHip : .rightHip
        let kneeKP: COCOKeypoint = useLeft ? .leftKnee : .rightKnee
        let ankleKP: COCOKeypoint = useLeft ? .leftAnkle : .rightAnkle

        guard let hip = keypoint(frame: frame, hipKP),
              let knee = keypoint(frame: frame, kneeKP),
              let ankle = keypoint(frame: frame, ankleKP) else {
            return nil
        }

        return angleBetween(
            a: (hip.x, hip.y),
            b: (knee.x, knee.y),
            c: (ankle.x, ankle.y)
        )
    }

    /// 位置リストから可動域（最大移動距離）を計算
    private func calcMotionRange(positions: [(x: Double, y: Double)]) -> Double {
        guard positions.count >= 2 else { return 0 }

        var maxDist: Double = 0
        for i in 0..<positions.count {
            for j in (i + 1)..<positions.count {
                let dx = positions[j].x - positions[i].x
                let dy = positions[j].y - positions[i].y
                let dist = sqrt(dx * dx + dy * dy)
                maxDist = max(maxDist, dist)
            }
        }
        return maxDist
    }

    /// 位置リストからブレ（標準偏差）を計算
    private func calcStability(positions: [(x: Double, y: Double)]) -> Double {
        guard positions.count >= 2 else { return 0 }

        let meanX = positions.map(\.x).reduce(0, +) / Double(positions.count)
        let meanY = positions.map(\.y).reduce(0, +) / Double(positions.count)

        let variance = positions.map { pos in
            let dx = pos.x - meanX
            let dy = pos.y - meanY
            return dx * dx + dy * dy
        }.reduce(0, +) / Double(positions.count)

        return sqrt(variance)
    }

    /// 位置リストの動きの滑らかさを計算（加速度の変化が小さいほど滑らか）
    private func calcSmoothness(positions: [(x: Double, y: Double)]) -> Double {
        guard positions.count >= 3 else { return 1.0 }

        var accelerationChanges: [Double] = []
        for i in 2..<positions.count {
            let ax = (positions[i].x - 2 * positions[i-1].x + positions[i-2].x)
            let ay = (positions[i].y - 2 * positions[i-1].y + positions[i-2].y)
            accelerationChanges.append(sqrt(ax * ax + ay * ay))
        }

        let avgChange = accelerationChanges.reduce(0, +) / Double(accelerationChanges.count)
        // 小さいほど滑らか → 1/(1+x) で正規化
        return 1.0 / (1.0 + avgChange * 0.01)
    }

    /// フレーム間のキーポイント速度を計算
    private func calcVelocity(prev: YOLOFrame, curr: YOLOFrame, keypoint kp: COCOKeypoint) -> Double? {
        guard let p = keypoint(frame: prev, kp),
              let c = keypoint(frame: curr, kp) else {
            return nil
        }
        let dx = c.x - p.x
        let dy = c.y - p.y
        return sqrt(dx * dx + dy * dy)
    }

    /// スコアを 0-100 に制限
    private func clamp(_ value: Int) -> Int {
        min(100, max(0, value))
    }
}
