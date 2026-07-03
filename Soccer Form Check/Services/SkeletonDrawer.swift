import CoreGraphics
import UIKit

// MARK: - Step 2: 骨格描画サービス
//
// 役割: YOLOFrame の座標データを受け取り、
//       フレーム画像（CGImage）の上に骨格線・関節点・ボール枠を描画する
//
// 使い方:
//   let drawer = SkeletonDrawer()
//   let annotatedImage = drawer.draw(on: cgImage, frame: yoloFrame, imageSize: size)

struct SkeletonDrawer {

    // MARK: - 描画設定

    /// 骨格線の色（赤）
    var skeletonColor: UIColor = .red

    /// 骨格線の太さ
    var lineWidth: CGFloat = 3.0

    /// 関節点の半径
    var jointRadius: CGFloat = 5.0

    /// 関節点の色（黄）
    var jointColor: UIColor = .yellow

    /// ボール枠の色（青）
    var ballBoxColor: UIColor = .blue

    /// 有効とみなすキーポイント confidence の閾値
    var keypointThreshold: Double = 0.3

    // MARK: - COCO 骨格の接続定義
    //
    // 各タプルは「このキーポイントとこのキーポイントを線でつなぐ」という意味
    // インデックスは COCO 17 キーポイントの番号に対応:
    //   0:鼻  1:左目  2:右目  3:左耳  4:右耳
    //   5:左肩  6:右肩  7:左肘  8:右肘  9:左手首  10:右手首
    //   11:左腰  12:右腰  13:左膝  14:右膝  15:左足首  16:右足首

    private let skeletonConnections: [(Int, Int)] = [
        // 上半身
        (0, 1), (0, 2),           // 鼻 - 目
        (1, 3), (2, 4),           // 目 - 耳
        (5, 6),                   // 左肩 - 右肩
        (5, 7), (7, 9),           // 左腕
        (6, 8), (8, 10),          // 右腕
        // 体幹
        (5, 11), (6, 12),         // 肩 - 腰
        (11, 12),                 // 左腰 - 右腰
        // 下半身
        (11, 13), (13, 15),       // 左脚
        (12, 14), (14, 16)        // 右脚
    ]

    // MARK: - Public API

    /// CGImage の上に骨格を描画して新しい CGImage を返す
    ///
    /// - Parameters:
    ///   - image: 描画対象の元フレーム画像
    ///   - frame: CoreMLPoseDecoder が返した YOLOFrame
    ///   - imageSize: 元画像のサイズ（座標のスケール変換に使う）
    /// - Returns: 骨格が描画された新しい CGImage
    func draw(
        on image: CGImage,
        frame: YOLOFrame,
        imageSize: CGSize
    ) -> CGImage? {

        // CGContext を作成（元画像と同じサイズ・色空間）
        guard let context = CGContext(
            data: nil,
            width: image.width,
            height: image.height,
            bitsPerComponent: image.bitsPerComponent,
            bytesPerRow: 0,
            space: image.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: image.bitmapInfo.rawValue
        ) else {
            print("⚠️ [SkeletonDrawer] CGContext の作成に失敗しました")
            return nil
        }

        // 元画像を先に描画（背景）
        let rect = CGRect(origin: .zero, size: CGSize(width: image.width, height: image.height))
        context.draw(image, in: rect)

        // CoreML（YOLO）の座標系と CoreGraphics の座標系の違いに注意:
        //   YOLO    : 左上が原点、Y 軸は下向き
        //   CoreGraphics: 左下が原点、Y 軸は上向き（flipped）
        // → Y 座標を「imageHeight - y」に変換する必要がある

        let scaleX = CGFloat(image.width)  / CGFloat(CoreMLPoseDecoder.modelInputSize)
        let scaleY = CGFloat(image.height) / CGFloat(CoreMLPoseDecoder.modelInputSize)

        // 座標変換ヘルパー（YOLO座標 → CoreGraphics座標）
        func toPoint(_ kp: YOLOKeypoint) -> CGPoint {
            let x = CGFloat(kp.x) * scaleX
            let y = CGFloat(image.height) - CGFloat(kp.y) * scaleY  // Y 軸反転
            return CGPoint(x: x, y: y)
        }

        // 1. 骨格線を描画
        context.setLineWidth(lineWidth)
        context.setLineCap(.round)

        for person in frame.persons {
            context.setStrokeColor(skeletonColor.cgColor)
            for (i, j) in skeletonConnections {
                guard i < person.keypoints.count, j < person.keypoints.count else { continue }
                let kp1 = person.keypoints[i]
                let kp2 = person.keypoints[j]

                // confidence が閾値未満のキーポイントは描画しない
                guard kp1.confidence >= keypointThreshold,
                      kp2.confidence >= keypointThreshold else { continue }

                let p1 = toPoint(kp1)
                let p2 = toPoint(kp2)

                context.move(to: p1)
                context.addLine(to: p2)
            }
            context.strokePath()

            // 2. 関節点（丸）を描画
            context.setFillColor(jointColor.cgColor)
            for kp in person.keypoints {
                guard kp.confidence >= keypointThreshold else { continue }
                let p = toPoint(kp)
                let dotRect = CGRect(
                    x: p.x - jointRadius,
                    y: p.y - jointRadius,
                    width: jointRadius * 2,
                    height: jointRadius * 2
                )
                context.fillEllipse(in: dotRect)
            }
        }

        // 3. ボールの枠を描画（検出されている場合のみ）
        if let ballBox = frame.ballBox, ballBox.count == 4 {
            context.setStrokeColor(ballBoxColor.cgColor)
            context.setLineWidth(lineWidth)

            let bx1 = CGFloat(ballBox[0]) * scaleX
            let by1 = CGFloat(image.height) - CGFloat(ballBox[3]) * scaleY  // Y 軸反転（y2）
            let bx2 = CGFloat(ballBox[2]) * scaleX
            let by2 = CGFloat(image.height) - CGFloat(ballBox[1]) * scaleY  // Y 軸反転（y1）

            let ballRect = CGRect(x: bx1, y: by1, width: bx2 - bx1, height: by2 - by1)
            context.stroke(ballRect)
        }

        return context.makeImage()
    }
}
