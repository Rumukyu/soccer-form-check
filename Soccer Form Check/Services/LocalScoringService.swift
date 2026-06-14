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
    case nose = 0, leftEye = 1, rightEye = 2, leftEar = 3, rightEar = 4
    case leftShoulder = 5, rightShoulder = 6, leftElbow = 7, rightElbow = 8
    case leftWrist = 9, rightWrist = 10, leftHip = 11, rightHip = 12
    case leftKnee = 13, rightKnee = 14, leftAnkle = 15, rightAnkle = 16
}

// MARK: - LocalScoringService
struct LocalScoringService {
    
    private let confidenceThreshold: Double = 0.3

    // MARK: - Public API
    func calculateScores(from frames: [YOLOFrame], skillType: SkillType) -> LocalScores {
        guard frames.count >= 3 else {
            return LocalScores(totalScore: 0, footScore: 0, timingScore: 0, bodyScore: 0)
        }

        switch skillType {
        case .shoot:
            return calculateShootScores(frames: frames)
        case .pass:
            return calculatePassScores(frames: frames)
        case .dribble:
            return calculateDribbleScores(frames: frames)
        }
    }

    // MARK: - スキル別メイン計算ロジック
    
    private func calculateShootScores(frames: [YOLOFrame]) -> LocalScores {
        let body = calcBodyScore(frames: frames)
        let impactData = findImpactFrame(frames: frames)
        
        // シュート：可動域と最高速度（インパクトの強さ）を重視
        let kickRange = calcMaxMotionRange(frames: frames)
        let velocityScore = min(50, Int((impactData?.velocity ?? 0) * 0.5))
        let rangeScore = min(50, Int(kickRange * 0.4))
        let foot = clamp(velocityScore + rangeScore)
        
        let timing = calcTimingScore(impactFrame: impactData?.frame)
        
        // 重み付け: 足元の力強さ 50%, 体幹 20%, タイミング 30%
        let total = Int(Double(body) * 0.2 + Double(foot) * 0.5 + Double(timing) * 0.3)
        return LocalScores(totalScore: clamp(total), footScore: foot, timingScore: timing, bodyScore: body)
    }

    private func calculatePassScores(frames: [YOLOFrame]) -> LocalScores {
        let body = calcBodyScore(frames: frames)
        let impactData = findImpactFrame(frames: frames)
        
        // パス：軸足のブレの少なさと、ミート時の「足の開き（面作り）」を重視
        let stability = calcPlantFootStability(frames: frames)
        let stabilityScore = max(0, 50 - Int(stability * 8))
        
        var orientationScore = 25
        if let impactFrame = impactData?.frame,
           let legAngle = calcKickingLegOrientation(frame: impactFrame) {
            // インサイドパスの理想：すねが外側に開いている（角度が大きい）
            orientationScore = min(50, Int(legAngle * 1.5))
        }
        let foot = clamp(stabilityScore + orientationScore)
        
        let timing = calcTimingScore(impactFrame: impactData?.frame)
        
        // 重み付け: 姿勢の安定性 40%, 足元の正確性 40%, タイミング 20%
        let total = Int(Double(body) * 0.4 + Double(foot) * 0.4 + Double(timing) * 0.2)
        return LocalScores(totalScore: clamp(total), footScore: foot, timingScore: timing, bodyScore: body)
    }

    private func calculateDribbleScores(frames: [YOLOFrame]) -> LocalScores {
        let body = calcBodyScore(frames: frames)
        
        // ドリブル：両足の動きの滑らかさ（加速度の急激な変化がないか）
        let smoothness = calcBothFeetSmoothness(frames: frames)
        let foot = clamp(Int(smoothness * 100))
        
        // ドリブルは「インパクト」という概念が薄いため、平均的なテンポを評価
        let timing = calcDribbleRhythmScore(frames: frames)
        
        // 重み付け: 足元の滑らかさ 50%, バランス(体幹) 30%, リズム 20%
        let total = Int(Double(body) * 0.3 + Double(foot) * 0.5 + Double(timing) * 0.2)
        return LocalScores(totalScore: clamp(total), footScore: foot, timingScore: timing, bodyScore: body)
    }

    // MARK: - 共通スコア計算コンポーネント

    private func calcBodyScore(frames: [YOLOFrame]) -> Int {
        var trunkAngles: [Double] = []
        for frame in frames {
            if let angle = calcTrunkAngle(frame: frame) { trunkAngles.append(angle) }
        }
        guard !trunkAngles.isEmpty else { return 50 }

        let meanAngle = trunkAngles.reduce(0, +) / Double(trunkAngles.count)
        let variance = trunkAngles.map { pow($0 - meanAngle, 2) }.reduce(0, +) / Double(trunkAngles.count)
        
        let angleScore = max(0, 60 - Int(abs(meanAngle) * 4))
        let stabilityScore = max(0, 40 - Int(sqrt(variance) * 5))
        return clamp(angleScore + stabilityScore)
    }

    private func calcTimingScore(impactFrame: YOLOFrame?) -> Int {
        guard let frame = impactFrame else { return 50 }
        
        // インパクト時の姿勢評価（体幹の起き上がり＋膝のタメ）
        let trunkScore = max(0, 50 - Int(abs(calcTrunkAngle(frame: frame) ?? 15) * 3))
        let kneeDeviation = abs((calcKneeAngle(frame: frame) ?? 150) - 150)
        let kneeScore = max(0, 50 - Int(kneeDeviation * 0.8))
        
        return clamp(trunkScore + kneeScore)
    }

    // MARK: - 足元解析・インパクト検出ロジック

    /// 足首の速度が最大になるフレーム（＝ボールをミートした瞬間）を特定
    private func findImpactFrame(frames: [YOLOFrame]) -> (frame: YOLOFrame, velocity: Double)? {
        var maxVel: Double = 0
        var peakFrame: YOLOFrame? = nil
        
        for i in 1..<frames.count {
            let prev = frames[i - 1], curr = frames[i]
            let leftVel = calcVelocity(prev: prev, curr: curr, keypoint: .leftAnkle) ?? 0
            let rightVel = calcVelocity(prev: prev, curr: curr, keypoint: .rightAnkle) ?? 0
            let currentMax = max(leftVel, rightVel)
            
            if currentMax > maxVel {
                maxVel = currentMax
                peakFrame = curr
            }
        }
        return peakFrame != nil ? (peakFrame!, maxVel) : nil
    }

    /// 蹴り足（すね）がどれだけ外側に開いているかを推定（インサイドキックの面作り）
    private func calcKickingLegOrientation(frame: YOLOFrame) -> Double? {
        // Y座標の高い（浮いている）方が蹴り足と推定
        let leftAnkle = keypoint(frame: frame, .leftAnkle)
        let rightAnkle = keypoint(frame: frame, .rightAnkle)
        let isLeft = (leftAnkle?.y ?? 0) < (rightAnkle?.y ?? 0)
        
        let hipKP: COCOKeypoint = isLeft ? .leftHip : .rightHip
        let kneeKP: COCOKeypoint = isLeft ? .leftKnee : .rightKnee
        let ankleKP: COCOKeypoint = isLeft ? .leftAnkle : .rightAnkle

        guard let hip = keypoint(frame: frame, hipKP),
              let knee = keypoint(frame: frame, kneeKP),
              let ankle = keypoint(frame: frame, ankleKP) else { return nil }

        // 膝から足首へのベクトル（すねの向き）
        let legVector = (x: ankle.x - knee.x, y: ankle.y - knee.y)
        let magLeg = sqrt(legVector.x * legVector.x + legVector.y * legVector.y)
        guard magLeg > 0 else { return nil }
        
        // 垂直線に対する角度（外に開くほど角度がつく）
        let dot = legVector.y // 垂直ベクトル(0,1)との内積
        let cosAngle = max(-1, min(1, dot / magLeg))
        return acos(cosAngle) * 180.0 / .pi
    }

    // MARK: - ヘルパーメソッド（抜粋・既存のものを利用）
    
    private func calcTrunkAngle(frame: YOLOFrame) -> Double? { /* 既存コード通り */ return 0 }
    private func calcKneeAngle(frame: YOLOFrame) -> Double? { /* 既存コード通り */ return 150 }
    private func calcMaxMotionRange(frames: [YOLOFrame]) -> Double { /* 既存コード通り */ return 100 }
    private func calcPlantFootStability(frames: [YOLOFrame]) -> Double { /* 既存コード通り */ return 5 }
    private func calcBothFeetSmoothness(frames: [YOLOFrame]) -> Double { /* 既存コード通り */ return 0.8 }
    private func calcDribbleRhythmScore(frames: [YOLOFrame]) -> Int { return 70 }
    
    private func keypoint(frame: YOLOFrame, _ kp: COCOKeypoint) -> YOLOKeypoint? { /* 既存 */ return nil }
    private func calcVelocity(prev: YOLOFrame, curr: YOLOFrame, keypoint kp: COCOKeypoint) -> Double? { /* 既存 */ return nil }
    private func clamp(_ value: Int) -> Int { min(100, max(0, value)) }
}
