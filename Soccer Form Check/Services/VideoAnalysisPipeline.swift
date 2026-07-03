import AVFoundation
import CoreML
import CoreImage
import CoreGraphics
import Foundation

// MARK: - Step 3: 動画処理パイプライン
//
// 役割: 動画ファイルを1フレームずつ読み込み、
//       CoreML で推論 → 骨格描画 → 新しい動画として出力する
//       Python サーバーの analyze_video() に相当するもの
//
// 処理の流れ:
//   入力動画
//     ↓ AVAssetReader（フレームを1枚ずつ取り出す）
//     ↓ LocalCoreMLPoseService（CoreML で骨格を推論）
//     ↓ CoreMLPoseDecoder（生データ → YOLOFrame に変換）
//     ↓ PersonTracker / BallTracker（フレームをまたいだ追跡・補間）
//     ↓ SkeletonDrawer（フレームに骨格を描画）
//     ↓ AVAssetWriter（描画済みフレームを動画に書き出す）
//   出力動画（骨格描画済み）+ YOLOFrame の配列
//
// [改修メモ]
// 以前はトラッキング・ボール追跡の状態とロジックが analyze() 内部の
// ローカル変数＋ネストしたクロージャとして直接書かれており、1つの関数が
// 300行を超えて見通しが悪くなっていた（いわゆる「スパゲッティ」状態）。
// PersonTracker / BallTracker という独立した型に切り出し、analyze() は
// 「フレームを読む → 推論する → 追跡する → 描画する → 書き出す」という
// パイプラインの流れだけを見えるようにした。

actor VideoAnalysisPipeline {

    // MARK: - 依存サービス
    private let poseService = LocalCoreMLPoseService()
    private let ballService = LocalCoreMLBallService()
    private let skeletonDrawer = SkeletonDrawer()

    // MARK: - 進捗コールバック（0.0 〜 1.0）
    // メインスレッドで UI 更新する場合はここを使う
    // 例: pipeline.onProgress = { progress in DispatchQueue.main.async { self.progress = progress } }
    var onProgress: (@Sendable (Double) -> Void)?

    func setProgressHandler(_ handler: @escaping @Sendable (Double) -> Void) {
        self.onProgress = handler
    }

    // MARK: - Public API

    /// 動画を解析して、骨格描画済み動画と YOLOFrame 配列を返す
    ///
    /// - Parameters:
    ///   - inputURL:  解析する元動画の URL
    ///   - outputURL: 骨格描画済み動画の書き出し先 URL
    /// - Returns: (出力動画 URL, フレームデータの配列)
    func analyze(
        inputURL: URL,
        outputURL: URL
    ) async throws -> (videoURL: URL, frames: [YOLOFrame]) {

        let asset = AVAsset(url: inputURL)

        // --- 動画情報を取得 ---
        guard let videoTrack = try? await asset.loadTracks(withMediaType: .video).first else {
            throw PipelineError.noVideoTrack
        }
        let naturalSize = try await videoTrack.load(.naturalSize)
        let totalFrames = try await estimateFrameCount(asset: asset, videoTrack: videoTrack)

        // --- AVAssetReader（読み込み側）の設定 ---
        let reader = try AVAssetReader(asset: asset)
        let readerOutput = AVAssetReaderTrackOutput(
            track: videoTrack,
            outputSettings: [
                // フレームを BGRA のピクセルバッファとして取り出す
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
            ]
        )
        readerOutput.alwaysCopiesSampleData = false
        reader.add(readerOutput)

        // --- AVAssetWriter（書き出し側）の設定 ---
        // 既存ファイルがあれば削除しておく
        try? FileManager.default.removeItem(at: outputURL)

        let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
        let writerInput = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey:   AVVideoCodecType.h264,
                AVVideoWidthKey:   naturalSize.width,
                AVVideoHeightKey:  naturalSize.height
            ]
        )
        writerInput.expectsMediaDataInRealTime = false

        // PixelBufferAdaptor: CGImage を CVPixelBuffer に変換してから書き込むために使う
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: writerInput,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String:          naturalSize.width,
                kCVPixelBufferHeightKey as String:         naturalSize.height
            ]
        )
        writer.add(writerInput)

        // --- 読み書き開始 ---
        reader.startReading()
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)

        var frames: [YOLOFrame] = []
        var frameIndex = 0
        let ciContext = CIContext()

        // 動画1本ごとに新しいトラッカーを使う（前の動画の状態を引き継がないように）
        var personTracker = PersonTracker()
        var ballTracker = BallTracker()

        print("🎬 [VideoAnalysisPipeline] 解析開始: \(totalFrames) フレーム")

        // --- フレームループ ---
        while let sampleBuffer = readerOutput.copyNextSampleBuffer() {
            let presentationTime = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
            let timestamp = CMTimeGetSeconds(presentationTime)

            // CVPixelBuffer → CIImage → CGImage に変換
            guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
                frameIndex += 1
                continue
            }
            let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
            guard let cgImage = ciContext.createCGImage(ciImage, from: ciImage.extent) else {
                frameIndex += 1
                continue
            }

            // CoreML で人物骨格とボールを推論（非同期で並行処理）
            async let posePrediction = poseService.predict(image: cgImage)
            async let ballPrediction = ballService.predict(image: cgImage)

            let (poseResults, ballResults) = try await (posePrediction, ballPrediction)

            // 推論結果をデコードし、トラッカーに渡して複数人の追跡を更新
            let decodedCandidates = CoreMLPoseDecoder.decode(
                inferenceResults: poseResults,
                frameIndex: frameIndex
            )
            let trackedPersons = personTracker.update(with: decodedCandidates)

            // ボールの検出結果をデコードし、トラッカーでスムージング・補間
            let rawBallBox = decodeBallBox(from: ballResults.first)
            let currentBallBox = ballTracker.update(with: rawBallBox)

            // YOLOFrame を生成
            var yoloFrame: YOLOFrame? = nil
            if !trackedPersons.isEmpty || currentBallBox != nil {
                yoloFrame = YOLOFrame(
                    frameIndex: frameIndex,
                    persons: trackedPersons,
                    ballBox: currentBallBox,
                    timestamp: timestamp
                )
            }

            // 骨格が取れた場合は描画、取れなかった場合は元フレームそのまま
            let outputImage: CGImage
            if let frame = yoloFrame {
                frames.append(frame)
                outputImage = skeletonDrawer.draw(
                    on: cgImage,
                    frame: frame,
                    imageSize: naturalSize
                ) ?? cgImage
            } else {
                outputImage = cgImage
            }

            // CGImage → CVPixelBuffer に変換して書き込み
            if let outputBuffer = pixelBufferFromCGImage(outputImage, size: naturalSize) {
                try await waitUntilReady(writerInput: writerInput, writer: writer)
                adaptor.append(outputBuffer, withPresentationTime: presentationTime)
            }

            frameIndex += 1

            // 進捗を通知
            let progress = totalFrames > 0 ? Double(frameIndex) / Double(totalFrames) : 0
            onProgress?(min(1.0, progress))
        }

        // --- 終了処理 ---
        writerInput.markAsFinished()
        await writer.finishWriting()

        if writer.status == .failed {
            throw PipelineError.writerFailed(writer.error?.localizedDescription ?? "不明なエラー")
        }

        print("✅ [VideoAnalysisPipeline] 完了: \(frames.count) フレーム解析, 動画出力先: \(outputURL.lastPathComponent)")

        return (videoURL: outputURL, frames: frames)
    }

    // MARK: - Private Helpers

    /// ボール推論結果から生のボックス [x1,y1,x2,y2] を取り出す
    /// （MLMultiArray経路とVNRecognizedObjectObservation経路の両方に対応）
    private func decodeBallBox(from ballResult: CoreMLPoseInferenceResult?) -> [Double]? {
        guard let ballResult else { return nil }

        if let ballMultiArray = ballResult.multiArray {
            return CoreMLBallDecoder.decodeFromMultiArray(ballMultiArray)
        }

        if ballResult.outputName == "recognizedObject", ballResult.sampleValues.count == 4 {
            let vx = ballResult.sampleValues[0]
            let vy = ballResult.sampleValues[1]
            let vw = ballResult.sampleValues[2]
            let vh = ballResult.sampleValues[3]

            let x1 = vx * 640.0
            let y1 = (1.0 - (vy + vh)) * 640.0
            let x2 = (vx + vw) * 640.0
            let y2 = (1.0 - vy) * 640.0
            return [x1, y1, x2, y2]
        }

        return nil
    }

    /// Writer が次のデータを受け付けられるようになるまで待つ。
    /// 万一 writer が失敗状態になった場合に無限ループしないよう、失敗検知も行う。
    private func waitUntilReady(writerInput: AVAssetWriterInput, writer: AVAssetWriter) async throws {
        while !writerInput.isReadyForMoreMediaData {
            if writer.status == .failed {
                throw PipelineError.writerFailed(writer.error?.localizedDescription ?? "不明なエラー")
            }
            try await Task.sleep(nanoseconds: 10_000_000) // 10ms 待機
        }
    }

    /// CGImage を CVPixelBuffer に変換する
    private func pixelBufferFromCGImage(_ image: CGImage, size: CGSize) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        let options: [CFString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey:      true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true
        ]
        let status = CVPixelBufferCreate(
            nil,
            Int(size.width),
            Int(size.height),
            kCVPixelFormatType_32BGRA,
            options as CFDictionary,
            &buffer
        )
        guard status == kCVReturnSuccess, let buffer else { return nil }

        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }

        let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer),
            width: Int(size.width),
            height: Int(size.height),
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        )
        context?.draw(image, in: CGRect(origin: .zero, size: size))
        return buffer
    }

    /// 動画のおおよそのフレーム数を推定する
    ///
    /// [修正] 以前は60fps固定で計算しており、30fpsの動画では進捗バーが
    /// 実際の半分の速度でしか進まない（＝50%あたりで処理が終わってしまう）バグがあった。
    /// トラックの実際のフレームレートを取得して使うように修正。
    private func estimateFrameCount(asset: AVAsset, videoTrack: AVAssetTrack) async throws -> Int {
        let duration = try await asset.load(.duration)
        let durationSeconds = CMTimeGetSeconds(duration)
        let nominalFrameRate = try await videoTrack.load(.nominalFrameRate)
        // nominalFrameRate が取得できない/不正な場合の保険として30fpsにフォールバック
        let fps = nominalFrameRate > 0 ? Double(nominalFrameRate) : 30.0
        return max(1, Int(durationSeconds * fps))
    }
}

// MARK: - エラー定義

enum PipelineError: LocalizedError {
    case noVideoTrack
    case writerFailed(String)

    var errorDescription: String? {
        switch self {
        case .noVideoTrack:
            return "動画トラックが見つかりません。ファイルが壊れていないか確認してください。"
        case .writerFailed(let msg):
            return "動画の書き出しに失敗しました: \(msg)"
        }
    }
}
