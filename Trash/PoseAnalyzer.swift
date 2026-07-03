import AVFoundation
import UIKit

// MARK: - MediaPipe ランドマーク番号
enum PoseLandmark: Int {
    case nose           = 0
    case leftShoulder   = 11
    case rightShoulder  = 12
    case leftElbow      = 13
    case rightElbow     = 14
    case leftWrist      = 15
    case rightWrist     = 16
    case leftHip        = 23
    case rightHip       = 24
    case leftKnee       = 25
    case rightKnee      = 26
    case leftAnkle      = 27
    case rightAnkle     = 28
}

// MARK: - Types

struct PoseFrame {
    let time: CMTime
    let joints: [Int: CGPoint]    // MediaPipe ランドマーク番号 → 座標
    let confidence: [Int: Float]
}

struct BodyAngle {
    let trunkAngle: Double    // 体幹の傾き
    let kneeAngle: Double     // 膝の角度
    let hipAngle: Double      // 腰の角度
}

// MARK: - PoseAnalyzer

actor PoseAnalyzer {


    private var previousFrame: PoseFrame?
    private let smoothingFactor: Float = 0.7  // 0.0～1.0: 値が大きいほど過去フレームを重視

        private var isRunningInPreviews: Bool {
            ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
        }

        init() {
            // Defer heavy native model initialization until actually needed.
            // Do not load the MediaPipe model in Xcode Previews to avoid JIT/native linking.
        }

        private func loadModelIfNeeded() {
            // MediaPipe is removed. Left empty for future YOLO integration.
        }

    // MARK: - フレーム抽出

    func extractFrames(from url: URL, interval: Double = 0.1) async throws -> [CGImage] {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let duration = try await asset.load(.duration)
        let times = stride(from: 0.0, to: duration.seconds, by: interval).map {
            CMTime(seconds: $0, preferredTimescale: 600)
        }
        var frames: [CGImage] = []
        for time in times {
            let image = try await generator.image(at: time).image
            frames.append(image)
        }
        return frames
    }

    // MARK: - 骨格検出

    func detectPose(in image: CGImage) async throws -> PoseFrame? {
        // MediaPipe integration has been removed in favor of YOLO.
        // Returns nil temporarily until YOLO integration is fully piped into this logic.
        return nil
    }

    // MARK: - 時間的平滑化

    private func smoothJoints(
        current: [Int: CGPoint],
        previous: [Int: CGPoint]?,
        confidences: [Int: Float]
    ) -> [Int: CGPoint] {
        guard let prev = previous else { return current }

        var smoothed: [Int: CGPoint] = [:]
        for (index, currentPoint) in current {
            guard let previousPoint = prev[index] else {
                smoothed[index] = currentPoint
                continue
            }

            let confidence = confidences[index] ?? 0.5
            let adaptiveFactor = smoothingFactor * confidence  // 信頼度に基づいて平滑化度を調整

            let smoothX = Float(previousPoint.x) * adaptiveFactor +
                         Float(currentPoint.x) * (1 - adaptiveFactor)
            let smoothY = Float(previousPoint.y) * adaptiveFactor +
                         Float(currentPoint.y) * (1 - adaptiveFactor)

            smoothed[index] = CGPoint(x: CGFloat(smoothX), y: CGFloat(smoothY))
        }
        return smoothed
    }

    func detectPoses(in frames: [CGImage]) async throws -> [PoseFrame] {
        var poses: [PoseFrame] = []
        for frame in frames {
            if var pose = try? await detectPose(in: frame) {
                // 平滑化を適用
                let smoothedJoints = smoothJoints(
                    current: pose.joints,
                    previous: previousFrame?.joints,
                    confidences: pose.confidence
                )
                pose = PoseFrame(
                    time: pose.time,
                    joints: smoothedJoints,
                    confidence: pose.confidence
                )
                previousFrame = pose
                poses.append(pose)
            }
        }
        return poses
    }

    // MARK: - 平滑化係数の調整

    func setSmoothingFactor(_ factor: Float) {
        // 注: Swiftの特性上、プロパティを正確に変更するためには別の実装が必要
        // 簡易版として、事前に定数値を調整してください
    }

    // MARK: - ミート瞬間検出

    func detectMeetFrame(from poses: [PoseFrame], videoURL: URL) -> UIImage? {
        // TODO: 足首の加速度変化からミート瞬間のフレームを検出
        return nil
    }

    // MARK: - 角度計算

    func calcBodyAngle(from pose: PoseFrame) -> BodyAngle? {
        // TODO: 肩・腰・膝の座標から体幹角度・膝角度・腰角度を計算
        return nil
    }

    // MARK: - スコア計算

    func calcBodyScore(from angles: [BodyAngle]) -> Int {
        // TODO: 体幹の安定性をスコア化（0〜100）
        return 0
    }

    func calcTimingScore(from poses: [PoseFrame]) -> Int {
        // TODO: ミート瞬間のタイミングをスコア化
        return 0
    }

    func calcFootScore(from poses: [PoseFrame]) -> Int {
        // TODO: 足元（足首・膝の位置）をスコア化
        return 0
    }
}
