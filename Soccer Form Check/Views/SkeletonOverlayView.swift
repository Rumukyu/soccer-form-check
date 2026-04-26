import SwiftUI
import CoreMedia

struct SkeletonOverlayView: View {
    let pose: PoseFrame

    // 繋ぐ関節のペア（MediaPipe ランドマーク番号）
    private let bones: [(Int, Int)] = [
        (PoseLandmark.nose.rawValue,          PoseLandmark.leftShoulder.rawValue),
        (PoseLandmark.nose.rawValue,          PoseLandmark.rightShoulder.rawValue),
        (PoseLandmark.leftShoulder.rawValue,  PoseLandmark.rightShoulder.rawValue),
        (PoseLandmark.leftShoulder.rawValue,  PoseLandmark.leftElbow.rawValue),
        (PoseLandmark.rightShoulder.rawValue, PoseLandmark.rightElbow.rawValue),
        (PoseLandmark.leftElbow.rawValue,     PoseLandmark.leftWrist.rawValue),
        (PoseLandmark.rightElbow.rawValue,    PoseLandmark.rightWrist.rawValue),
        (PoseLandmark.leftShoulder.rawValue,  PoseLandmark.leftHip.rawValue),
        (PoseLandmark.rightShoulder.rawValue, PoseLandmark.rightHip.rawValue),
        (PoseLandmark.leftHip.rawValue,       PoseLandmark.rightHip.rawValue),
        (PoseLandmark.leftHip.rawValue,       PoseLandmark.leftKnee.rawValue),
        (PoseLandmark.rightHip.rawValue,      PoseLandmark.rightKnee.rawValue),
        (PoseLandmark.leftKnee.rawValue,      PoseLandmark.leftAnkle.rawValue),
        (PoseLandmark.rightKnee.rawValue,     PoseLandmark.rightAnkle.rawValue),
    ]

    var body: some View {
        GeometryReader { _ in
            Canvas { context, size in
                // 骨格ラインを描画
                for (indexA, indexB) in bones {
                    guard
                        let a = pose.joints[indexA],
                        let b = pose.joints[indexB]
                    else { continue }

                    let ptA = convert(a, in: size)
                    let ptB = convert(b, in: size)

                    var path = Path()
                    path.move(to: ptA)
                    path.addLine(to: ptB)
                    context.stroke(path, with: .color(.appPrimary.opacity(0.8)), lineWidth: 2)
                }

                // 関節を点で描画
                for (_, point) in pose.joints {
                    let pt = convert(point, in: size)
                    let rect = CGRect(x: pt.x - 5, y: pt.y - 5, width: 10, height: 10)
                    context.fill(Path(ellipseIn: rect), with: .color(.appPrimary))
                }
            }
        }
    }

    // MediaPipe座標（左上原点・Y下向き・0〜1正規化）→ SwiftUI座標に変換
    private func convert(_ point: CGPoint, in size: CGSize) -> CGPoint {
        CGPoint(
            x: point.x * size.width,
            y: point.y * size.height
        )
    }
}

#Preview {
    let mockPose = PoseFrame(
        time: .zero,
        joints: [
            PoseLandmark.nose.rawValue:          CGPoint(x: 0.5,  y: 0.10),
            PoseLandmark.rightShoulder.rawValue: CGPoint(x: 0.62, y: 0.28),
            PoseLandmark.leftShoulder.rawValue:  CGPoint(x: 0.38, y: 0.28),
            PoseLandmark.rightHip.rawValue:      CGPoint(x: 0.58, y: 0.50),
            PoseLandmark.leftHip.rawValue:       CGPoint(x: 0.42, y: 0.50),
            PoseLandmark.rightKnee.rawValue:     CGPoint(x: 0.60, y: 0.70),
            PoseLandmark.leftKnee.rawValue:      CGPoint(x: 0.40, y: 0.70),
            PoseLandmark.rightAnkle.rawValue:    CGPoint(x: 0.61, y: 0.90),
            PoseLandmark.leftAnkle.rawValue:     CGPoint(x: 0.39, y: 0.90),
        ],
        confidence: [:]
    )

    ZStack {
        Color.black
        SkeletonOverlayView(pose: mockPose)
    }
    .frame(width: 300, height: 400)
}
