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

/// 左足・右足のどちらを見るかを表す
private enum LegSide {
    case left, right
}

// MARK: - LocalScoringService
//
// [改修メモ] 以前は以下の4関数が固定値を返す「スタブ」のままで、
// リファレンス未登録時の経験則ベース採点のうち可動域・軸足安定性・
// 滑らかさ・リズムが実質何も評価していなかった。今回、既存の
// calcVelocity / findImpactFrame 等の仕組みを流用する形で実装した。
//
//   - calcMaxMotionRange      (旧: 常に 100 固定)
//   - calcPlantFootStability  (旧: 常に 5   固定)
//   - calcBothFeetSmoothness  (旧: 常に 0.8 固定)
//   - calcDribbleRhythmScore  (旧: 常に 70  固定)
//
// 注意: 各計算式に含まれる係数（*0.3, *0.02, *150 など）はヒューリスティックな
// 初期値であり、実データでのキャリブレーションが別途必要。
struct LocalScoringService {
    
    private let confidenceThreshold: Double = 0.3
    private let referenceScoringService = ReferenceScoringService()

    // MARK: - Public API
    
    /// スコアを計算する（リファレンスがあればDTWベース、なければ経験則ベース）
    func calculateScores(
        from frames: [YOLOFrame],
        skillType: SkillType,
        personID: Int = 0,
        shootType: ShootType? = nil
    ) -> LocalScores {
        guard frames.count >= 3 else {
            return LocalScores(totalScore: 0, footScore: 0, timingScore: 0, bodyScore: 0)
        }

        // リファレンスが存在する場合はDTWベースの比較採点
        if let refFrames = ReferenceDataManager.loadFrames(skillType: skillType, shootType: shootType),
           let refInfo = ReferenceDataManager.loadInfo(skillType: skillType, shootType: shootType) {
            print("📏 [LocalScoringService] リファレンスベース採点を使用 (\(refInfo.id))")
            return referenceScoringService.calculateScores(
                targetFrames: frames,
                referenceFrames: refFrames,
                targetPersonID: personID,
                referencePersonID: refInfo.personID
            )
        }

        // リファレンスがない場合は従来の経験則ベース
        switch skillType {
        case .shoot:
            return calculateShootScores(frames: frames, personID: personID)
        case .pass:
            return calculatePassScores(frames: frames, personID: personID)
        case .dribble:
            return calculateDribbleScores(frames: frames, personID: personID)
        }
    }


    // MARK: - スキル別メイン計算ロジック
    
    private func calculateShootScores(frames: [YOLOFrame], personID: Int) -> LocalScores {
        let body = calcBodyScore(frames: frames, personID: personID)
        let impactData = findImpactFrame(frames: frames, personID: personID)
        
        // シュート：可動域と最高速度（インパクトの強さ）を重視
        let kickRange = calcMaxMotionRange(frames: frames, personID: personID)
        let velocityScore = min(50, Int((impactData?.velocity ?? 0) * 0.5))
        let rangeScore = min(50, Int(kickRange * 0.4))
        let foot = clamp(velocityScore + rangeScore)
        
        let timing = calcTimingScore(impactFrame: impactData?.frame, personID: personID)
        
        // 重み付け: 足元の力強さ 50%, 体幹 20%, タイミング 30%
        let total = Int(Double(body) * 0.2 + Double(foot) * 0.5 + Double(timing) * 0.3)
        return LocalScores(totalScore: clamp(total), footScore: foot, timingScore: timing, bodyScore: body)
    }

    private func calculatePassScores(frames: [YOLOFrame], personID: Int) -> LocalScores {
        let body = calcBodyScore(frames: frames, personID: personID)
        let impactData = findImpactFrame(frames: frames, personID: personID)
        
        // パス：軸足のブレの少なさと、ミート時の「足の開き（面作り）」を重視
        let stability = calcPlantFootStability(frames: frames, personID: personID)
        let stabilityScore = max(0, 50 - Int(stability * 8))
        
        var orientationScore = 25
        if let impactFrame = impactData?.frame,
           let legAngle = calcKickingLegOrientation(frame: impactFrame, personID: personID) {
            // インサイドパスの理想：すねが外側に開いている（角度が大きい）
            orientationScore = min(50, Int(legAngle * 1.5))
        }
        let foot = clamp(stabilityScore + orientationScore)
        
        let timing = calcTimingScore(impactFrame: impactData?.frame, personID: personID)
        
        // 重み付け: 姿勢の安定性 40%, 足元の正確性 40%, タイミング 20%
        let total = Int(Double(body) * 0.4 + Double(foot) * 0.4 + Double(timing) * 0.2)
        return LocalScores(totalScore: clamp(total), footScore: foot, timingScore: timing, bodyScore: body)
    }

    private func calculateDribbleScores(frames: [YOLOFrame], personID: Int) -> LocalScores {
        let body = calcBodyScore(frames: frames, personID: personID)
        
        // ドリブル：両足の動きの滑らかさ（加速度の急激な変化がないか）
        let smoothness = calcBothFeetSmoothness(frames: frames, personID: personID)
        let foot = clamp(Int(smoothness * 100))
        
        // ドリブルは「インパクト」という概念が薄いため、平均的なテンポを評価
        let timing = calcDribbleRhythmScore(frames: frames, personID: personID)
        
        // 重み付け: 足元の滑らかさ 50%, バランス(体幹) 30%, リズム 20%
        let total = Int(Double(body) * 0.3 + Double(foot) * 0.5 + Double(timing) * 0.2)
        return LocalScores(totalScore: clamp(total), footScore: foot, timingScore: timing, bodyScore: body)
    }

    // MARK: - 共通スコア計算コンポーネント

    private func calcBodyScore(frames: [YOLOFrame], personID: Int) -> Int {
        var trunkAngles: [Double] = []
        for frame in frames {
            if let angle = calcTrunkAngle(frame: frame, personID: personID) { trunkAngles.append(angle) }
        }
        guard !trunkAngles.isEmpty else { return 50 }

        let meanAngle = trunkAngles.reduce(0, +) / Double(trunkAngles.count)
        let variance = trunkAngles.map { pow($0 - meanAngle, 2) }.reduce(0, +) / Double(trunkAngles.count)
        
        let angleScore = max(0, 60 - Int(abs(meanAngle) * 4))
        let stabilityScore = max(0, 40 - Int(sqrt(variance) * 5))
        return clamp(angleScore + stabilityScore)
    }

    private func calcTimingScore(impactFrame: YOLOFrame?, personID: Int) -> Int {
        guard let frame = impactFrame else { return 50 }

        // インパクト時の姿勢評価（体幹の起き上がり＋膝のタメ）
        // 膝角度は蹴り足側を見る（以前は常に左脚固定になっていたのを修正）
        let side = kickingLegSide(frame: frame, personID: personID)
        let trunkScore = max(0, 50 - Int(abs(calcTrunkAngle(frame: frame, personID: personID) ?? 15) * 3))
        let kneeDeviation = abs((kneeAngle(frame: frame, personID: personID, side: side) ?? 150) - 150)
        let kneeScore = max(0, 50 - Int(kneeDeviation * 0.8))
        
        return clamp(trunkScore + kneeScore)
    }

    // MARK: - 足元解析・インパクト検出ロジック

    /// 足首の速度が最大になるフレーム（＝ボールをミートした瞬間）を特定
    private func findImpactFrame(frames: [YOLOFrame], personID: Int) -> (frame: YOLOFrame, velocity: Double)? {
        var maxVel: Double = 0
        var peakFrame: YOLOFrame? = nil
        
        for i in 1..<frames.count {
            let prev = frames[i - 1], curr = frames[i]
            let leftVel = calcVelocity(prev: prev, curr: curr, personID: personID, keypoint: .leftAnkle) ?? 0
            let rightVel = calcVelocity(prev: prev, curr: curr, personID: personID, keypoint: .rightAnkle) ?? 0
            let currentMax = max(leftVel, rightVel)
            
            if currentMax > maxVel {
                maxVel = currentMax
                peakFrame = curr
            }
        }
        return peakFrame != nil ? (peakFrame!, maxVel) : nil
    }

    /// 蹴り足（すね）がどれだけ外側に開いているかを推定（インサイドキックの面作り）
    private func calcKickingLegOrientation(frame: YOLOFrame, personID: Int) -> Double? {
        let side = kickingLegSide(frame: frame, personID: personID)

        guard let hip = keypoint(frame: frame, personID: personID, hipKeypoint(side)),
              let knee = keypoint(frame: frame, personID: personID, kneeKeypoint(side)),
              let ankle = keypoint(frame: frame, personID: personID, ankleKeypoint(side)) else { return nil }
        _ = hip // 将来的な拡張（腰基準の判定）用に受け取りのみ残す

        // 膝から足首へのベクトル（すねの向き）
        let legVector = (x: ankle.x - knee.x, y: ankle.y - knee.y)
        let magLeg = sqrt(legVector.x * legVector.x + legVector.y * legVector.y)
        guard magLeg > 0 else { return nil }
        
        // 垂直線に対する角度（外に開くほど角度がつく）
        let dot = legVector.y // 垂直ベクトル(0,1)との内積
        let cosAngle = max(-1, min(1, dot / magLeg))
        return acos(cosAngle) * 180.0 / .pi
    }

    /// インパクト時にどちらが蹴り足かを推定する。
    /// Y座標が小さい（＝画面上で高い位置＝浮いている）方を蹴り足とみなす。
    /// 両足とも検出できない場合は右足をデフォルトとする。
    private func kickingLegSide(frame: YOLOFrame, personID: Int) -> LegSide {
        let leftAnkle = keypoint(frame: frame, personID: personID, .leftAnkle)
        let rightAnkle = keypoint(frame: frame, personID: personID, .rightAnkle)
        guard let leftY = leftAnkle?.y, let rightY = rightAnkle?.y else {
            return leftAnkle != nil ? .left : .right
        }
        return leftY < rightY ? .left : .right
    }

    private func hipKeypoint(_ side: LegSide) -> COCOKeypoint { side == .left ? .leftHip : .rightHip }
    private func kneeKeypoint(_ side: LegSide) -> COCOKeypoint { side == .left ? .leftKnee : .rightKnee }
    private func ankleKeypoint(_ side: LegSide) -> COCOKeypoint { side == .left ? .leftAnkle : .rightAnkle }

    // MARK: - ヘルパーメソッド
    
    private func getPerson(in frame: YOLOFrame, id: Int) -> YOLOPerson? {
        frame.persons.first(where: { $0.id == id })
    }

    private func keypoint(frame: YOLOFrame, personID: Int, _ kp: COCOKeypoint) -> YOLOKeypoint? {
        guard let person = getPerson(in: frame, id: personID) else { return nil }
        guard kp.rawValue < person.keypoints.count else { return nil }
        let keypoint = person.keypoints[kp.rawValue]
        return keypoint.confidence >= confidenceThreshold ? keypoint : nil
    }

    private func personBoxHeight(frame: YOLOFrame, personID: Int) -> Double? {
        guard let person = getPerson(in: frame, id: personID), person.personBox.count == 4 else { return nil }
        let height = person.personBox[3] - person.personBox[1]
        return height > 0 ? height : nil
    }

    private func calcVelocity(prev: YOLOFrame, curr: YOLOFrame, personID: Int, keypoint kp: COCOKeypoint) -> Double? {
        guard let p1 = keypoint(frame: prev, personID: personID, kp),
              let p2 = keypoint(frame: curr, personID: personID, kp) else { return nil }
        
        let dx = p2.x - p1.x
        let dy = p2.y - p1.y
        let dt = curr.timestamp - prev.timestamp
        guard dt > 0 else { return 0.0 }
        
        return sqrt(dx * dx + dy * dy) / dt
    }

    private func calcTrunkAngle(frame: YOLOFrame, personID: Int) -> Double? {
        guard let shoulder = keypoint(frame: frame, personID: personID, .leftShoulder),
              let hip = keypoint(frame: frame, personID: personID, .leftHip) else { return nil }
        
        let dx = shoulder.x - hip.x
        let dy = shoulder.y - hip.y
        let angle = atan2(dy, dx) * 180.0 / .pi
        return angle
    }

    /// 指定した側の膝角度（股関節-膝-足首のなす角、度数）を計算する。
    /// 以前は左脚専用の calcKneeAngle しかなく、蹴り足が右の場合でも
    /// 左脚を見てしまう問題があったため、side を指定できる形に一般化した。
    private func kneeAngle(frame: YOLOFrame, personID: Int, side: LegSide) -> Double? {
        guard let hip = keypoint(frame: frame, personID: personID, hipKeypoint(side)),
              let knee = keypoint(frame: frame, personID: personID, kneeKeypoint(side)),
              let ankle = keypoint(frame: frame, personID: personID, ankleKeypoint(side)) else { return nil }
        
        let v1 = (x: hip.x - knee.x, y: hip.y - knee.y)
        let v2 = (x: ankle.x - knee.x, y: ankle.y - knee.y)
        
        let dot = v1.x * v2.x + v1.y * v2.y
        let mag1 = sqrt(v1.x * v1.x + v1.y * v1.y)
        let mag2 = sqrt(v2.x * v2.x + v2.y * v2.y)
        
        guard mag1 > 0 && mag2 > 0 else { return nil }
        let cosAngle = dot / (mag1 * mag2)
        return acos(max(-1.0, min(1.0, cosAngle))) * 180.0 / .pi
    }

    private func standardDeviation(_ values: [Double]) -> Double {
        guard values.count > 1 else { return 0 }
        let mean = values.reduce(0, +) / Double(values.count)
        let variance = values.map { pow($0 - mean, 2) }.reduce(0, +) / Double(values.count)
        return sqrt(variance)
    }

    // MARK: - 実装済みスコア計算（旧スタブ）

    /// 蹴り足の可動域: インパクト時に蹴り足と判定された脚の膝角度が、
    /// クリップ全体でどれだけ変化したか（最大-最小）を可動域とみなす。
    /// テイクバックからフォロースルーまでの振りが大きいほど値が大きくなる。
    private func calcMaxMotionRange(frames: [YOLOFrame], personID: Int) -> Double {
        guard let impact = findImpactFrame(frames: frames, personID: personID) else { return 0 }
        let side = kickingLegSide(frame: impact.frame, personID: personID)

        let angles = frames.compactMap { kneeAngle(frame: $0, personID: personID, side: side) }
        guard let minAngle = angles.min(), let maxAngle = angles.max() else { return 0 }
        return maxAngle - minAngle
    }

    /// 軸足（蹴り足の反対側）の安定性: インパクト前後の軸足首の位置ブレを
    /// 標準偏差で評価し、人物の体格（バウンディングボックスの高さ）で正規化する。
    /// 値が大きいほど「ブレている＝不安定」を意味する（呼び出し側でスコアを減点する形で使用）。
    private func calcPlantFootStability(frames: [YOLOFrame], personID: Int) -> Double {
        guard let impact = findImpactFrame(frames: frames, personID: personID),
              let impactIndex = frames.firstIndex(where: { $0.frameIndex == impact.frame.frameIndex }) else {
            return 0
        }

        let kickingSide = kickingLegSide(frame: impact.frame, personID: personID)
        let plantSide: LegSide = kickingSide == .left ? .right : .left

        // インパクト前後5フレームの軸足首位置を集計
        let windowRadius = 5
        let lowerBound = max(0, impactIndex - windowRadius)
        let upperBound = min(frames.count - 1, impactIndex + windowRadius)
        guard lowerBound < upperBound else { return 0 }

        var xs: [Double] = []
        var ys: [Double] = []
        for i in lowerBound...upperBound {
            if let ankle = keypoint(frame: frames[i], personID: personID, ankleKeypoint(plantSide)) {
                xs.append(ankle.x)
                ys.append(ankle.y)
            }
        }
        guard xs.count >= 2 else { return 0 }

        let bodyHeight = personBoxHeight(frame: frames[impactIndex], personID: personID) ?? 200.0
        let stdX = standardDeviation(xs)
        let stdY = standardDeviation(ys)
        let wobble = sqrt(stdX * stdX + stdY * stdY)

        // 体格に対する相対的なブレ（%）を、既存の `stability * 8` という
        // スコア換算式と釣り合うスケールに変換する（要チューニング）
        return (wobble / bodyHeight) * 100 * 0.3
    }

    /// 両足の動きの滑らかさ: 足首速度のジャーク（加速度の変化率）のRMSを求め、
    /// ジャークが小さいほど滑らか（0〜1、1が最も滑らか）とみなす。
    private func calcBothFeetSmoothness(frames: [YOLOFrame], personID: Int) -> Double {
        guard frames.count >= 4 else { return 0.5 }

        let leftJerk = jerkRMS(frames: frames, personID: personID, keypoint: .leftAnkle)
        let rightJerk = jerkRMS(frames: frames, personID: personID, keypoint: .rightAnkle)
        let avgJerk = (leftJerk + rightJerk) / 2

        // ジャークが小さいほど滑らか。0.02 は経験的なスケール定数（要チューニング）。
        let smoothness = 1.0 / (1.0 + avgJerk * 0.02)
        return max(0.0, min(1.0, smoothness))
    }

    private func jerkRMS(frames: [YOLOFrame], personID: Int, keypoint kp: COCOKeypoint) -> Double {
        var velocities: [Double] = []
        for i in 1..<frames.count {
            if let v = calcVelocity(prev: frames[i - 1], curr: frames[i], personID: personID, keypoint: kp) {
                velocities.append(v)
            }
        }
        guard velocities.count >= 3 else { return 0 }

        var jerks: [Double] = []
        for i in 2..<velocities.count {
            let accelPrev = velocities[i - 1] - velocities[i - 2]
            let accelCurr = velocities[i] - velocities[i - 1]
            jerks.append(abs(accelCurr - accelPrev))
        }
        guard !jerks.isEmpty else { return 0 }
        let meanSquare = jerks.map { $0 * $0 }.reduce(0, +) / Double(jerks.count)
        return sqrt(meanSquare)
    }

    /// ドリブルのリズムスコア: 足首速度の局所ピーク（＝タッチの瞬間）を検出し、
    /// タッチ間隔の変動係数（CV = 標準偏差 / 平均）が小さいほど「一定のリズム」とみなす。
    private func calcDribbleRhythmScore(frames: [YOLOFrame], personID: Int) -> Int {
        let touchTimestamps = detectTouchMoments(frames: frames, personID: personID)
        guard touchTimestamps.count >= 3 else { return 50 } // タッチが少なすぎて判定不能なので中間値

        var intervals: [Double] = []
        for i in 1..<touchTimestamps.count {
            intervals.append(touchTimestamps[i] - touchTimestamps[i - 1])
        }
        let mean = intervals.reduce(0, +) / Double(intervals.count)
        guard mean > 0 else { return 50 }
        let variance = intervals.map { pow($0 - mean, 2) }.reduce(0, +) / Double(intervals.count)
        let cv = sqrt(variance) / mean // 変動係数（小さいほど一定リズム）

        let score = 100 - Int(cv * 150) // 150 は経験的な係数（要チューニング）
        return clamp(score)
    }

    /// 足首の速度が局所的にピークになる瞬間を「タッチ」とみなして検出する
    private func detectTouchMoments(frames: [YOLOFrame], personID: Int) -> [Double] {
        var velocities: [(timestamp: Double, velocity: Double)] = []
        for i in 1..<frames.count {
            let leftV = calcVelocity(prev: frames[i - 1], curr: frames[i], personID: personID, keypoint: .leftAnkle) ?? 0
            let rightV = calcVelocity(prev: frames[i - 1], curr: frames[i], personID: personID, keypoint: .rightAnkle) ?? 0
            velocities.append((frames[i].timestamp, max(leftV, rightV)))
        }
        guard velocities.count >= 3 else { return [] }

        var peaks: [Double] = []
        for i in 1..<(velocities.count - 1) {
            let prev = velocities[i - 1].velocity
            let curr = velocities[i].velocity
            let next = velocities[i + 1].velocity
            if curr > prev && curr > next && curr > 0 {
                peaks.append(velocities[i].timestamp)
            }
        }
        return peaks
    }

    private func clamp(_ value: Int) -> Int {
        min(100, max(0, value))
    }
}
