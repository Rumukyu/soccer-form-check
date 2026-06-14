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
//     ↓ SkeletonDrawer（フレームに骨格を描画）
//     ↓ AVAssetWriter（描画済みフレームを動画に書き出す）
//   出力動画（骨格描画済み）+ YOLOFrame の配列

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
        let totalFrames = try await estimateFrameCount(asset: asset)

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

        print("🎬 [VideoAnalysisPipeline] 解析開始: \(totalFrames) フレーム")

        // --- フレームループ ---
        while let sampleBuffer = readerOutput.copyNextSampleBuffer() {
            let presentationTime = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)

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

            // 推論結果を YOLOFrame に変換（骨格）
            var yoloFrame = CoreMLPoseDecoder.decode(
                inferenceResults: poseResults,
                frameIndex: frameIndex
            )

            // ボールの検出結果をデコードして結合
            if let ballResult = ballResults.first, let ballMultiArray = ballResult.multiArray {
                let ballBox = CoreMLBallDecoder.decodeFromMultiArray(ballMultiArray)
                
                if yoloFrame != nil {
                    // 骨格が取れている場合は、ボールの情報を追記
                    yoloFrame = YOLOFrame(
                        frameIndex: frameIndex,
                        personBox: yoloFrame!.personBox,
                        keypoints: yoloFrame!.keypoints,
                        ballBox: ballBox
                    )
                } else if let bBox = ballBox {
                    // 骨格は取れなかったがボールだけ検出できた場合
                    yoloFrame = YOLOFrame(
                        frameIndex: frameIndex,
                        personBox: [0, 0, 0, 0],
                        keypoints: [],
                        ballBox: bBox
                    )
                }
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
                // Writer が準備できるまで待つ
                while !writerInput.isReadyForMoreMediaData {
                    try await Task.sleep(nanoseconds: 10_000_000) // 10ms 待機
                }
                adaptor.append(outputBuffer, withPresentationTime: presentationTime)
            }

            frameIndex += 1

            // 進捗を通知
            let progress = totalFrames > 0 ? Double(frameIndex) / Double(totalFrames) : 0
            onProgress?(progress)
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
    private func estimateFrameCount(asset: AVAsset) async throws -> Int {
        let duration = try await asset.load(.duration)
        let durationSeconds = CMTimeGetSeconds(duration)
        // 60fps を想定した上限で推定
        return Int(durationSeconds * 60)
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
