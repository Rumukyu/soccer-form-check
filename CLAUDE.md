# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Build & Run

```bash
# ビルド（シミュレータ）
xcodebuild build \
  -project "Soccer Form Check.xcodeproj" \
  -scheme "Soccer Form Check" \
  -destination 'platform=iOS Simulator,name=iPhone 16'

# テスト実行
xcodebuild test \
  -project "Soccer Form Check.xcodeproj" \
  -scheme "Soccer Form Check" \
  -destination 'platform=iOS Simulator,name=iPhone 16'
```

Vision フレームワーク（`VNDetectHumanBodyPoseRequest`）は**実機のみ動作**。シミュレータでは `#if targetEnvironment(simulator)` でスキップすること。

## アーキテクチャ

### フォルダ構成

```
Soccer Form Check/
├── Views/          — SwiftUI 画面
├── Models/         — SwiftData モデル・サンプルデータ
├── Services/       — ビジネスロジック（actor）
├── VideoPicker.swift     — UIImagePickerController ラッパー
└── Soccer_Form_CheckApp.swift
```

### 3層構造

```
SwiftUI Layer  →  Views/{MainView, VideoPickerView, StartAnalysisView, AnalysisResults, DetailView}
Service Layer  →  Services/GeminiAnalysisService (actor) + Services/PoseAnalyzer (actor)
Data Layer     →  Models/SoccerData (@Model, SwiftData)
```

### ユーザーフロー

```
MainView → VideoPickerView（動画選択）
         → StartAnalysisView（種目選択 + フレーム抽出 + 分析実行）
         → AnalysisResults（結果表示 + 保存）
         → DetailView（保存済み詳細）
```

### 分析パイプライン（実装状況）

| ステップ | 担当 | 状態 |
|---|---|---|
| フレーム抽出 | `PoseAnalyzer.extractFrames` | ✅ 実装済み |
| 骨格検出 | `PoseAnalyzer.detectPose` | 🔨 実装中（ループ内が空） |
| ミート瞬間検出 | `PoseAnalyzer.detectMeetFrame` | ❌ TODO |
| 角度・スコア計算 | `PoseAnalyzer.calcBodyAngle` など | ❌ TODO |
| Gemini API 呼び出し | `GeminiAnalysisService.callGemini` | ✅ 動作（固定JSONを返す暫定実装） |

## 重要なルール

- **`MainView.swift` は変更禁止** — 変更が必要なら必ず確認を取ること
- **Preview には必ず `previewContainer` を使う** — `Models/SoccerDataSamples.swift` に定義済み
- **`@Query` はビューに直接書く** — ViewModelに隠さない（SwiftData のイディオム）
- **`modelContext.insert()` は `AnalysisResults` の保存ボタン経由のみ**
- **`PoseAnalyzer` と `GeminiAnalysisService` はどちらも `actor`** — 呼び出しは `await` 必須
- **`Unread files cannot be modified.`

## Gemini API

`Secrets.plist`（`.gitignore` 済み）に `GeminiAPIKey` を格納。`Bundle.main` から読み込む。

- テスト中モデル: `gemma-4-31b-it`（無料枠）
- 本番モデル: `gemini-2.5-flash-preview-04-17`（要課金、動画対応）

APIレスポンスのデバッグ: `callGemini` 内の `print("🔴 APIレスポンス生データ:")` を確認。

## デバッグ用コード（削除予定）

`StartAnalysisView` にフレーム抽出確認用の横スクロールプレビューが入っている（`// TODO: 確認後に削除` コメントあり）。Vision 実装完了後に削除する。

## 詳細ドキュメント

- アーキテクチャ詳細 → `.claude/rules/architecture.md`
- テスト方針 → `.claude/rules/testing.md`
- セキュリティ → `.claude/rules/security.md`
