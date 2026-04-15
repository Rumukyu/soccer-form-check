# Swift / SwiftUI コーディングルール

## 基本方針
- 過剰な抽象化をしない。シンプルに書く
- 不要なコメント・docstring は追加しない
- 使われていないコードは削除する

## SwiftUI
- `body` は読みやすく分割する（複雑なら subview に切り出す）
- `@State` はできるだけスコープを狭く保つ
- Preview には必ず `previewContainer` を使い、実データに依存させない

## SwiftData
- `@Model` クラスへの変更は必ず `modelContext.insert` / `delete` を通す
- `@Query` はビューに直接書く（ViewModelに隠さない）

## 命名
- 型名: UpperCamelCase
- 変数・関数名: lowerCamelCase
- プロパティ名は省略しない（`btn` → `button`）
