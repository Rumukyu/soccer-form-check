# アーキテクチャ — Soccer Form Check

## 全体構成

```
┌─────────────────────────────────────────┐
│               SwiftUI Layer             │
│  MainView → VideoPickerView             │
│           → StartAnalysisView           │
│           → AnalysisResults             │
│           → DetailView                  │
└────────────────────┬────────────────────┘
                     │
┌────────────────────▼────────────────────┐
│           Service Layer (actor)         │
│         GeminiAnalysisService           │
│  ┌──────────────┐  ┌──────────────────┐ │
│  │ Vision       │  │ Gemini API       │ │
│  │ extractPoses │  │ callGemini       │ │
│  │ detectMeet   │  │                  │ │
│  └──────────────┘  └──────────────────┘ │
└────────────────────┬────────────────────┘
                     │
┌────────────────────▼────────────────────┐
│           Data Layer (SwiftData)        │
│              SoccerData (@Model)        │
└─────────────────────────────────────────┘
```

## 分析パイプライン詳細

```
動画 URL
  ↓
extractPoses(from:skillType:)
  └─ AVAssetImageGenerator でフレーム抽出（TODO）
  └─ VNDetectHumanBodyPoseRequest で関節点取得（TODO）
  → [[String: Any]]（各フレームの座標データ）
  ↓
detectMeetFrame(from:)
  └─ 足首の加速度変化からミート瞬間を検出（TODO）
  → UIImage?（ミート瞬間の画像）
  ↓
callGemini(poses:meetFrame:skillType:)
  └─ 座標 JSON + 画像 → Gemini API
  └─ レスポンス JSON をパース
  → AnalysisResult
  ↓
SoccerData として modelContext.insert()
```

## 主要コンポーネント

### GeminiAnalysisService（actor）
- **責務**: Vision でのポーズ抽出 + Gemini API 呼び出し
- **actor にした理由**: API 呼び出しの状態（進行中かどうか）を安全に管理するため
- **APIキー取得**: 起動時に `Secrets.plist` から読み込み。なければ `fatalError`
- **現在のモデル**: `gemma-3-12b-it`（無料枠、テスト用）
- **本番モデル**: `gemini-2.5-flash-preview-04-17`（要課金）

### SoccerData（@Model）
- SwiftData の永続化エンティティ
- `SkillType` は `enum`（pass / shoot / dribble）
- スコアはすべて 0–100 の `Int`（`clampScore` で保証）

### AnalysisResults / ResultContentView
- `AnalysisResults`: ローディング状態の制御
- `ResultContentView`: 実際の結果表示 + 保存ボタン
- 同じファイルに共存しているが、機能的に一体（分離不要）

## データフロー（ユーザー操作）

```
[分析を開始] タップ
  → VideoPickerView（シート表示）
  → 動画選択 / 撮影
  → StartAnalysisView（skillType 選択 + 分析実行）
  → GeminiAnalysisService.analyze()
  → AnalysisResults（結果表示）
  → [保存] タップ → modelContext.insert(soccerData)
  → MainView のリストに追加（@Query が自動更新）
```

## 設計上の決定事項

| 決定 | 理由 |
|---|---|
| `actor` for GeminiAnalysisService | 並行 API 呼び出しの安全な管理 |
| `@Query` をビューに直接 | ViewModelを挟まない SwiftData のイディオム |
| `Secrets.plist` でキー管理 | xcconfig より実装が簡単（トレードオフあり → security.md 参照）|
| `previewContainer` を共通化 | Preview で実 DB を汚染しないため |
