import Foundation
import CoreGraphics
import CoreML

// ==========================================
// 1. データ構造（構造体）の定義
// ==========================================
// デコードした結果を綺麗にまとめるための「箱」
struct DetectionResult {
    let classIndex: Int
    let confidence: Float
    let rect: CGRect
}

// ==========================================
// 2. 解析ロジック（クラス）の定義
// ==========================================
class YOLOParser {
    
    let confidenceThreshold: Float = 0.5
    let numClasses = 1 // ⚠️「人」のみなら1、ボールも入れるなら2
    let numAnchors = 8400
    
    func decodeYOLOOutput(output: MLMultiArray) -> [DetectionResult] {
        var results: [DetectionResult] = []
        
        guard let pointer = try? UnsafeBufferPointer<Float32>(output) else {
            return []
        }
        
        for i in 0..<numAnchors {
            let xIdx = 0 * numAnchors + i
            let yIdx = 1 * numAnchors + i
            let wIdx = 2 * numAnchors + i
            let hIdx = 3 * numAnchors + i
            
            let x = CGFloat(pointer[xIdx])
            let y = CGFloat(pointer[yIdx])
            let w = CGFloat(pointer[wIdx])
            let h = CGFloat(pointer[hIdx])
            
            var maxConfidence: Float = 0.0
            var bestClassIndex = 0
            
            for classId in 0..<numClasses {
                let confIdx = (4 + classId) * numAnchors + i
                let confidence = pointer[confIdx]
                if confidence > maxConfidence {
                    maxConfidence = confidence
                    bestClassIndex = classId
                }
            }
            
            if maxConfidence > confidenceThreshold {
                // 中心座標から左上座標に変換
                let rect = CGRect(
                    x: x - (w / 2),
                    y: y - (h / 2),
                    width: w,
                    height: h
                )
                
                let detection = DetectionResult(
                    classIndex: bestClassIndex,
                    confidence: maxConfidence,
                    rect: rect
                )
                results.append(detection)
            }
        }
        
        // 3. 重複を削る処理を呼び出す
        return nonMaximumSuppression(boxes: results, iouThreshold: 0.45)
    }
    
    // NMS処理（重複した四角枠を間引く）
    private func nonMaximumSuppression(boxes: [DetectionResult], iouThreshold: Float) -> [DetectionResult] {
        let sortedBoxes = boxes.sorted { $0.confidence > $1.confidence }
        var selectedBoxes: [DetectionResult] = []
        var activeIndices = Array(repeating: true, count: sortedBoxes.count)
        
        for i in 0..<sortedBoxes.count {
            if !activeIndices[i] { continue }
            
            let boxA = sortedBoxes[i]
            selectedBoxes.append(boxA)
            
            for j in (i + 1)..<sortedBoxes.count {
                if !activeIndices[j] { continue }
                
                let boxB = sortedBoxes[j]
                
                if boxA.classIndex == boxB.classIndex {
                    let intersection = boxA.rect.intersection(boxB.rect)
                    let intersectionArea = intersection.width * intersection.height
                    
                    if intersectionArea > 0 {
                        let areaA = boxA.rect.width * boxA.rect.height
                        let areaB = boxB.rect.width * boxB.rect.height
                        let unionArea = areaA + areaB - intersectionArea
                        let iou = Float(intersectionArea / unionArea)
                        
                        if iou > iouThreshold {
                            activeIndices[j] = false
                        }
                    }
                }
            }
        }
        return selectedBoxes
    }
}
