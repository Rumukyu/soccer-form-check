# テスト方針 — Soccer Form Check

## フレームワーク
**Swift Testing**（`import Testing`）を使う。XCTest は新規テストには使わない。

## テストの書き方（基本）

```swift
import Testing
@testable import Soccer_Form_Check

@Test("スコアが0〜100にクランプされる")
func scoreIsClamped() {
    // GeminiAnalysisService のロジックをテストするには
    // protocol でモックを差し込む
}
```

## GeminiAnalysisService のテスト方針

`actor` かつ Gemini API への実通信があるため、**プロトコルで抽象化**してモックを使う。

```swift
// 将来の抽象化イメージ
protocol AnalysisServiceProtocol {
    func analyze(videoURL: URL, skillType: SkillType) async throws -> AnalysisResult
}

// テスト用モック
struct MockAnalysisService: AnalysisServiceProtocol {
    func analyze(videoURL: URL, skillType: SkillType) async throws -> AnalysisResult {
        AnalysisResult(totalScore: 75, footScore: 80, timingScore: 70, bodyScore: 75, feedback: "テスト用フィードバック")
    }
}
```

## Preview 用サンプルデータ

`SoccerDataSamples.swift` の `previewContainer` を使う。

```swift
#Preview {
    AnalysisResults(soccerData: SoccerData.samples[0])
        .modelContainer(previewContainer)
}
```

**ルール**: Preview では `previewContainer` 以外を使わない。本番 DB を汚染しない。

## テスト対象の優先順位

| 優先度 | 対象 | 理由 |
|---|---|---|
| 高 | `GeminiAnalysisService` のスコアパース | JSON パースの境界条件が多い |
| 高 | `clampScore` ロジック | 0〜100 の保証がコアロジック |
| 中 | `SoccerData` の初期化 | データモデルの整合性 |
| 低 | SwiftUI ビュー | UI テストは Xcode Preview で代替 |

## Vision フレームワークのテスト

`VNDetectHumanBodyPoseRequest` は**実機のみ動作**。シミュレータではスキップする。

```swift
@Test("実機のみ: ポーズ抽出")
func poseExtractionOnDevice() throws {
    #if targetEnvironment(simulator)
    throw XCTSkip("実機のみ実行可能")
    #endif
    // 実機テストコード
}
```

## CI での注意
- Gemini API キーが必要なテストは実行しない（モックで代替）
- Vision テストは実機テストジョブでのみ実行
