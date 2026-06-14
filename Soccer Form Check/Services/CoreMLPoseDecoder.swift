import CoreML
import Vision
import Foundation

// MARK: - Step 1: CoreML デコーダ
//
// 役割: CoreML（YOLOモデル）が出力する「数字の塊（MLMultiArray）」を
//       アプリが使える YOLOFrame 構造体に変換する「翻訳機」
//
// YOLO pose モデルの出力形状: [1, 56, 8400]
//   - 1    = バッチ数（常に1）
//   - 56   = チャンネル数
//              ch 0    : 人物中心 X
//              ch 1    : 人物中心 Y
//              ch 2    : 人物の幅
//              ch 3    : 人物の高さ
//              ch 4    : 人物がいる確率（confidence）
//              ch 5-7  : 鼻 (x, y, conf)
//              ch 8-10 : 左目 (x, y, conf)
//              ch 11-13: 右目 (x, y, conf)
//              ...（17キーポイント × 3 = 51チャンネル）
//              ch 53-55: 右足首 (x, y, conf)
//   - 8400 = アンカー候補の数（この中から最も確信度の高い1つを選ぶ）

struct CoreMLPoseDecoder {

    // MARK: - 定数

    /// 人物として認識する最低 confidence（これ未満は「人がいない」と判断）
    static let personConfidenceThreshold: Double = 0.3

    /// キーポイントとして有効とみなす最低 confidence
    static let keypointConfidenceThreshold: Double = 0.3

    /// YOLO モデルの入力解像度（モデルのエクスポート時に指定した imgsz に合わせる）
    static let modelInputSize: Double = 640.0

    // MARK: - Public API

    /// CoreML 推論結果から YOLOFrame を生成する（本実装）
    ///
    /// - Parameters:
    ///   - inferenceResults: LocalCoreMLPoseService.predict() が返す配列
    ///   - frameIndex: 動画の何フレーム目か（ループカウンターをそのまま渡す）
    /// - Returns: デコード成功時は YOLOFrame、失敗時は nil
    static func decode(
        inferenceResults: [CoreMLPoseInferenceResult],
        frameIndex: Int
    ) -> YOLOFrame? {

        // 推論結果の最初の要素を使う
        guard let firstResult = inferenceResults.first else {
            print("⚠️ [CoreMLPoseDecoder] 推論結果が空です (frame: \(frameIndex))")
            return nil
        }

        // LocalCoreMLPoseService が保持している MLMultiArray 本体を取り出す
        guard let multiArray = firstResult.multiArray else {
            print("⚠️ [CoreMLPoseDecoder] multiArray が nil です (frame: \(frameIndex))")
            return nil
        }

        // MLMultiArray を使って本デコードを実行する
        return decodeFromMultiArray(multiArray, frameIndex: frameIndex)
    }

    /// 【本実装用】MLMultiArray を直接受け取って YOLOFrame に変換する
    ///
    /// LocalCoreMLPoseService を修正して MLMultiArray を返すようにしたら
    /// こちらのメソッドを使ってください
    ///
    /// - Parameters:
    ///   - multiArray: CoreML が返した生の MLMultiArray [1, 56, 8400]
    ///   - frameIndex: 動画のフレームインデックス
    static func decodeFromMultiArray(
        _ multiArray: MLMultiArray,
        frameIndex: Int
    ) -> YOLOFrame? {

        // shape の確認
        let shape = multiArray.shape.map { $0.intValue }
        guard shape.count == 3,
              shape[0] == 1,      // バッチ
              shape[1] >= 56,     // チャンネル（56以上あること）
              shape[2] > 0        // アンカー数
        else {
            print("⚠️ [CoreMLPoseDecoder] 想定外の出力形状: \(multiArray.shape)")
            return nil
        }

        let numAnchors = shape[2]

        // --- Step A: 最も confidence が高いアンカーを探す ---
        var bestAnchorIndex = 0
        var bestConfidence = 0.0

        for anchorIdx in 0..<numAnchors {
            // チャンネル 4 = 人物の confidence
            let conf = getValue(multiArray, batch: 0, channel: 4, anchor: anchorIdx)
            if conf > bestConfidence {
                bestConfidence = conf
                bestAnchorIndex = anchorIdx
            }
        }

        // confidence が閾値未満 = このフレームには人がいないと判断
        guard bestConfidence >= personConfidenceThreshold else {
            print("ℹ️ [CoreMLPoseDecoder] 人物が検出されませんでした (frame: \(frameIndex), conf: \(String(format: "%.2f", bestConfidence)))")
            return nil
        }

        // --- Step B: 人物のバウンディングボックスを取得 ---
        // YOLO の出力は cx, cy, w, h（中心座標 + 幅高さ）なので
        // xyxy（左上・右下）形式に変換する
        let cx = getValue(multiArray, batch: 0, channel: 0, anchor: bestAnchorIndex)
        let cy = getValue(multiArray, batch: 0, channel: 1, anchor: bestAnchorIndex)
        let bw = getValue(multiArray, batch: 0, channel: 2, anchor: bestAnchorIndex)
        let bh = getValue(multiArray, batch: 0, channel: 3, anchor: bestAnchorIndex)

        let x1 = cx - bw / 2
        let y1 = cy - bh / 2
        let x2 = cx + bw / 2
        let y2 = cy + bh / 2
        let personBox = [x1, y1, x2, y2]

        // --- Step C: 17 キーポイントを取り出す ---
        // チャンネル 5 から始まり、キーポイントごとに 3 チャンネル使う
        // チャンネル index = 5 + (キーポイント番号 × 3) + {0:x, 1:y, 2:conf}
        var keypoints: [YOLOKeypoint] = []

        for kpIdx in 0..<17 {
            let baseChannel = 5 + kpIdx * 3
            let kpX    = getValue(multiArray, batch: 0, channel: baseChannel,     anchor: bestAnchorIndex)
            let kpY    = getValue(multiArray, batch: 0, channel: baseChannel + 1, anchor: bestAnchorIndex)
            let kpConf = getValue(multiArray, batch: 0, channel: baseChannel + 2, anchor: bestAnchorIndex)
            keypoints.append(YOLOKeypoint(x: kpX, y: kpY, confidence: kpConf))
        }

        print("✅ [CoreMLPoseDecoder] フレーム \(frameIndex) デコード完了 (conf: \(String(format: "%.2f", bestConfidence)))")

        return YOLOFrame(
            frameIndex: frameIndex,
            personBox: personBox,
            keypoints: keypoints,
            ballBox: nil  // ボールは CoreMLBallDecoder で別途取得する
        )
    }

    // MARK: - Private Helpers

    /// MLMultiArray から [batch, channel, anchor] の値を安全に取り出す
    private static func getValue(
        _ array: MLMultiArray,
        batch: Int,
        channel: Int,
        anchor: Int
    ) -> Double {
        // MLMultiArray は [batch * stride0 + channel * stride1 + anchor * stride2] でアクセス
        let index = [batch, channel, anchor] as [NSNumber]
        return array[index].doubleValue
    }

    /// サンプル動作確認用: ダミーのキーポイントを生成する
    /// （実際の実装では削除してください）
    private static func makeDummyKeypoints() -> [YOLOKeypoint] {
        // COCO 17 キーポイントのざっくりした位置（画面中央の人物を想定）
        let positions: [(Double, Double)] = [
            (320, 100), // 0: 鼻
            (310, 90),  // 1: 左目
            (330, 90),  // 2: 右目
            (300, 100), // 3: 左耳
            (340, 100), // 4: 右耳
            (280, 200), // 5: 左肩
            (360, 200), // 6: 右肩
            (260, 300), // 7: 左肘
            (380, 300), // 8: 右肘
            (240, 380), // 9: 左手首
            (400, 380), // 10: 右手首
            (290, 350), // 11: 左腰
            (350, 350), // 12: 右腰
            (285, 460), // 13: 左膝
            (355, 460), // 14: 右膝
            (280, 560), // 15: 左足首
            (360, 560)  // 16: 右足首
        ]
        return positions.map { YOLOKeypoint(x: $0.0, y: $0.1, confidence: 0.9) }
    }
}

// MARK: - Step 1 補足: ボール検出デコーダ
//
// YOLO 検出モデル（yolo11n.mlpackage）の出力形状: [1, 84, 8400]
//   - 84 = 4(bbox) + 80(クラス数)
//   - クラス 32 = sports ball（サッカーボール）

struct CoreMLBallDecoder {

    static let ballClassIndex = 32           // COCO クラス: sports ball
    static let confidenceThreshold = 0.3

    /// MLMultiArray からボールのバウンディングボックスを取得する
    static func decodeFromMultiArray(_ multiArray: MLMultiArray) -> [Double]? {
        let shape = multiArray.shape.map { $0.intValue }
        guard shape.count == 3, shape[1] >= 84 else { return nil }

        let numAnchors = shape[2]

        var bestConf = 0.0
        var bestAnchor = 0

        for anchorIdx in 0..<numAnchors {
            // クラス confidence = チャンネル (4 + クラスインデックス)
            let classConf = multiArray[[0, 4 + ballClassIndex, anchorIdx] as [NSNumber]].doubleValue
            if classConf > bestConf {
                bestConf = classConf
                bestAnchor = anchorIdx
            }
        }

        guard bestConf >= confidenceThreshold else { return nil }

        // cx, cy, w, h → x1, y1, x2, y2 に変換
        let cx = multiArray[[0, 0, bestAnchor] as [NSNumber]].doubleValue
        let cy = multiArray[[0, 1, bestAnchor] as [NSNumber]].doubleValue
        let bw = multiArray[[0, 2, bestAnchor] as [NSNumber]].doubleValue
        let bh = multiArray[[0, 3, bestAnchor] as [NSNumber]].doubleValue

        return [cx - bw / 2, cy - bh / 2, cx + bw / 2, cy + bh / 2]
    }
}
