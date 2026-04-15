# AGENTS.md — Soccer Form Check

## プロジェクト固有エージェント

`.claude/agents/` に配置されているカスタムエージェント:

| エージェント | ファイル | 用途 |
|---|---|---|
| ui-builder | `agents/ui-builder.md` | SwiftUI ビューの新規作成・修正 |
| data-modeler | `agents/data-modeler.md` | SoccerData モデルの設計・変更 |

## グローバルエージェント（よく使うもの）

| エージェント | 使うタイミング |
|---|---|
| `planner` | 新機能の設計・実装計画を立てるとき |
| `code-reviewer` | コードを書いたあと、必ず実行 |
| `tdd-guide` | 新機能・バグ修正のとき（テスト先行） |
| `security-reviewer` | API キーや外部通信まわりを触ったとき |
| `build-error-resolver` | ビルドエラーが出たとき |

## このプロジェクトでのエージェント活用パターン

### 新機能追加
```
1. planner → 設計
2. tdd-guide → テスト先行で実装
3. code-reviewer → レビュー
4. security-reviewer → セキュリティ確認（API/通信が絡む場合）
```

### UI 修正
```
1. ui-builder → SwiftUI コンポーネント設計
2. code-reviewer → レビュー
```

### データモデル変更
```
1. data-modeler → SoccerData スキーマ設計
2. code-reviewer → SwiftData マイグレーション確認
```

## 注意事項
- `GeminiAnalysisService` は `actor` なので並行性に注意
- Vision フレームワーク関連は実機テストが必要（シミュレータ不可）
- SwiftData のスキーマ変更は必ず `VersionedSchema` + `MigrationPlan` を伴う
