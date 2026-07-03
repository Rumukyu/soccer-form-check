import CoreGraphics
import CoreML
import Foundation
import Vision

// MARK: - Local Core ML Ball Service

/// YOLO 検出モデル（yolo11n）を iOS 上で単一画像推論し、ボールを検出するためのサービス。
actor LocalCoreMLBallService {
    private let modelResourceName = "yolo11n"
    private var visionModel: VNCoreMLModel?

    func predict(image: CGImage) async throws -> [CoreMLPoseInferenceResult] {
        let request = VNCoreMLRequest(model: try loadVisionModel()) { request, error in
            if let error {
                print("Core ML ball inference failed: \(error.localizedDescription)")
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
                return CoreMLPoseInferenceResult(
                    outputName: featureObservation.featureName,
                    shape: multiArray.shape,
                    sampleValues: sampleValues(from: multiArray, limit: 12),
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
