import SwiftUI

struct SkeletonOverlayView: View {
    var currentFrame: YOLOFrame?
    var actualKneeAngle: Double?
    
    // SkeletonDrawerにある定義をここにコピーするのはOKです
    private let skeletonConnections: [(Int, Int)] = [
        (0, 1), (0, 2), (1, 3), (2, 4), (5, 6), (5, 7), (7, 9),
        (6, 8), (8, 10), (5, 11), (6, 12), (11, 12), (11, 13),
        (13, 15), (12, 14), (14, 16)
    ]

    var body: some View {
        GeometryReader { geometry in
            Canvas { context, size in
                guard let frame = currentFrame else { return }
                
                // 座標を画面サイズに合わせて変換
                func toCGPoint(_ kp: YOLOKeypoint?) -> CGPoint? {
                    guard let kp = kp, kp.confidence > 0.3 else { return nil }
                    // 描画エリアの幅と高さを使って正規化座標を変換
                    return CGPoint(x: kp.x * size.width, y: (1.0 - kp.y) * size.height)
                }

                // 線を描く処理（ここは SkeletonDrawer のロジックを SwiftUI 風にしたもの）
                var path = Path()
                for (i, j) in skeletonConnections {
                    guard i < frame.keypoints.count, j < frame.keypoints.count else { continue }
                    if let p1 = toCGPoint(frame.keypoints[i]), let p2 = toCGPoint(frame.keypoints[j]) {
                        path.move(to: p1)
                        path.addLine(to: p2)
                    }
                }
                context.stroke(path, with: .color(.red), lineWidth: 4.0)
            }
        }
        .allowsHitTesting(false)
    }
}
