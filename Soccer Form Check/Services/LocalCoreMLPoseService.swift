import CoreGraphics
import CoreML
import Foundation
import Vision

// MARK: - Core ML Pose Inference Types

struct CoreMLPoseInferenceResult {
    let outputName: String
    let shape: [NSNumber]
    let sampleValues: [Double]
    /// CoreML が返した生の MLMultiArray（デコーダで直接使用する）
    let multiArray: MLMultiArray?
}

enum LocalCoreMLPoseError: LocalizedError {
    case modelNotFound
    case modelLoadFailed(String)
    case noOutput
    case unsupportedOutput(String)

    var errorDescription: String? {
        switch self {
        case .modelNotFound:
            return "yolo11n-pose.mlpackage がアプリバンドルに見つかりません。Core ML 変換後に Soccer Form Check フォルダへ追加してください。"
        case .modelLoadFailed(let message):
            return "Core ML pose モデルの読み込みに失敗しました: \(message)"
        case .noOutput:
            return "Core ML pose モデルから出力が返りませんでした。"
        case .unsupportedOutput(let type):
            return "未対応の Core ML 出力形式です: \(type)"
        }
    }
}

// MARK: - Local Core ML Pose Service

/// YOLO pose Core ML モデルを iOS 上で単一画像推論するためのサービス。
/// まずはモデルのロードと推論成立を検証し、後続で YOLOFrame へのデコードを追加する。
actor LocalCoreMLPoseService {
    private let modelResourceName = "yolo11n-pose"
    private var visionModel: VNCoreMLModel?

    func predict(image: CGImage) async throws -> [CoreMLPoseInferenceResult] {
        let request = VNCoreMLRequest(model: try loadVisionModel()) { request, error in
            if let error {
                print("Core ML pose inference failed: \(error.localizedDescription)")
            }
        }
        request.imageCropAndScaleOption = .scaleFill

        let handler = VNImageRequestHandler(cgImage: image, orientation: .up)
        try handler.perform([request])

        guard let observations = request.results, !observations.isEmpty else {
            throw LocalCoreMLPoseError.noOutput
        }

        return try observations.map(makeInferenceResult)
    }

    private func loadVisionModel() throws -> VNCoreMLModel {
        if let visionModel {
            return visionModel
        }

        guard let url = Bundle.main.url(forResource: modelResourceName, withExtension: "mlmodelc") else {
            throw LocalCoreMLPoseError.modelNotFound
        }

        do {
            let configuration = MLModelConfiguration()
            configuration.computeUnits = .all
            let model = try MLModel(contentsOf: url, configuration: configuration)
            let visionModel = try VNCoreMLModel(for: model)
            self.visionModel = visionModel
            return visionModel
        } catch {
            throw LocalCoreMLPoseError.modelLoadFailed(error.localizedDescription)
        }
    }

    private func makeInferenceResult(from observation: VNObservation) throws -> CoreMLPoseInferenceResult {
        if let featureObservation = observation as? VNCoreMLFeatureValueObservation {
            let featureValue = featureObservation.featureValue
            if let multiArray = featureValue.multiArrayValue {
                // multiArray 本体をそのまま保持する（デコーダが直接参照するため）
                return CoreMLPoseInferenceResult(
                    outputName: featureObservation.featureName,
                    shape: multiArray.shape,
                    sampleValues: sampleValues(from: multiArray, limit: 12), // デバッグ確認用
                    multiArray: multiArray
                )
            }

            throw LocalCoreMLPoseError.unsupportedOutput(featureValue.type.typeDescription)
        }

        if let recognizedObservation = observation as? VNRecognizedObjectObservation {
            let box = recognizedObservation.boundingBox
            return CoreMLPoseInferenceResult(
                outputName: "recognizedObject",
                shape: [4],
                sampleValues: [
                    Double(box.origin.x),
                    Double(box.origin.y),
                    Double(box.size.width),
                    Double(box.size.height)
                ],
                multiArray: nil
            )
        }

        throw LocalCoreMLPoseError.unsupportedOutput(String(describing: type(of: observation)))
    }

    private func sampleValues(from multiArray: MLMultiArray, limit: Int) -> [Double] {
        let count = min(multiArray.count, limit)
        return (0..<count).map { index in
            multiArray[index].doubleValue
        }
    }
}

extension MLFeatureType {
    var typeDescription: String {
        switch self {
        case .invalid: return "invalid"
        case .int64: return "int64"
        case .double: return "double"
        case .string: return "string"
        case .image: return "image"
        case .multiArray: return "multiArray"
        case .dictionary: return "dictionary"
        case .sequence: return "sequence"
        case .state: return "state"
        @unknown default: return "unknown"
        }
    }
}
