import SwiftUI

struct SkeletonOverlayView: View {
    let frame: YOLOFrame
    var selectedPersonID: Int = 0

    private let bones: [(Int, Int)] = [
        (0, 5), (0, 6), (5, 6),
        (5, 7), (6, 8), (7, 9), (8, 10),
        (5, 11), (6, 12), (11, 12),
        (11, 13), (12, 14), (13, 15), (14, 16)
    ]

    var body: some View {
        GeometryReader { _ in
            Canvas { context, size in
                for person in frame.persons {
                    let isSelected = person.id == selectedPersonID
                    let lineColor = isSelected ? Color.appPrimary.opacity(0.8) : Color.gray.opacity(0.4)
                    let jointColor = isSelected ? Color.appPrimary : Color.gray.opacity(0.5)
                    let lineWidth: CGFloat = isSelected ? 2.5 : 1.5
                    
                    for (indexA, indexB) in bones {
                        guard
                            person.keypoints.indices.contains(indexA),
                            person.keypoints.indices.contains(indexB)
                        else { continue }

                        let a = person.keypoints[indexA]
                        let b = person.keypoints[indexB]
                        guard a.confidence > 0.3, b.confidence > 0.3 else { continue }

                        let ptA = convert(x: a.x, y: a.y, in: size)
                        let ptB = convert(x: b.x, y: b.y, in: size)

                        var path = Path()
                        path.move(to: ptA)
                        path.addLine(to: ptB)
                        context.stroke(path, with: .color(lineColor), lineWidth: lineWidth)
                    }

                    for keypoint in person.keypoints where keypoint.confidence > 0.3 {
                        let pt = convert(x: keypoint.x, y: keypoint.y, in: size)
                        let rect = CGRect(x: pt.x - 4, y: pt.y - 4, width: 8, height: 8)
                        context.fill(Path(ellipseIn: rect), with: .color(jointColor))
                    }
                }

                // ボールの枠を描画（検出されている場合のみ）
                if let ballBox = frame.ballBox, ballBox.count == 4 {
                    let pt1 = convert(x: ballBox[0], y: ballBox[1], in: size)
                    let pt2 = convert(x: ballBox[2], y: ballBox[3], in: size)
                    let ballRect = CGRect(x: pt1.x, y: pt1.y, width: pt2.x - pt1.x, height: pt2.y - pt1.y)
                    context.stroke(Path(ballRect), with: .color(.blue), lineWidth: 2)
                }
            }
        }
    }

    private func convert(x: Double, y: Double, in size: CGSize) -> CGPoint {
        CGPoint(
            x: x / 640.0 * size.width,
            y: y / 640.0 * size.height
        )
    }
}

#Preview {
    let mockFrame = YOLOFrame(
        frameIndex: 0,
        persons: [
            YOLOPerson(
                id: 0,
                personBox: [200, 80, 440, 560],
                keypoints: [
                    YOLOKeypoint(x: 320, y: 100, confidence: 0.95),
                    YOLOKeypoint(x: 310, y: 90, confidence: 0.9),
                    YOLOKeypoint(x: 330, y: 90, confidence: 0.9),
                    YOLOKeypoint(x: 300, y: 100, confidence: 0.8),
                    YOLOKeypoint(x: 340, y: 100, confidence: 0.8),
                    YOLOKeypoint(x: 280, y: 200, confidence: 0.95),
                    YOLOKeypoint(x: 360, y: 200, confidence: 0.95),
                    YOLOKeypoint(x: 260, y: 300, confidence: 0.9),
                    YOLOKeypoint(x: 380, y: 300, confidence: 0.9),
                    YOLOKeypoint(x: 240, y: 380, confidence: 0.85),
                    YOLOKeypoint(x: 400, y: 380, confidence: 0.85),
                    YOLOKeypoint(x: 290, y: 350, confidence: 0.95),
                    YOLOKeypoint(x: 350, y: 350, confidence: 0.95),
                    YOLOKeypoint(x: 285, y: 460, confidence: 0.9),
                    YOLOKeypoint(x: 355, y: 460, confidence: 0.9),
                    YOLOKeypoint(x: 280, y: 560, confidence: 0.9),
                    YOLOKeypoint(x: 360, y: 560, confidence: 0.9)
                ]
            )
        ],
        ballBox: nil
    )

    ZStack {
        Color.black
        SkeletonOverlayView(frame: mockFrame, selectedPersonID: 0)
    }
    .frame(width: 300, height: 400)
}
