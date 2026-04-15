# セキュリティ — Soccer Form Check

## 現在の API キー管理

`Secrets.plist` に `GeminiAPIKey` を格納し、`Bundle.main` 経由で読み込む。

```swift
// GeminiAnalysisService.swift
guard
    let path = Bundle.main.path(forResource: "Secrets", ofType: "plist"),
    let dict = NSDictionary(contentsOfFile: path),
    let key = dict["GeminiAPIKey"] as? String,
    !key.isEmpty
else {
    fatalError("Secrets.plist に GeminiAPIKey が見つかりません")
}
```

## Secrets.plist のリスク

| リスク | 対策 |
|---|---|
| Git にコミットすると公開される | `.gitignore` に `Secrets.plist` を追加済み ✅ |
| アプリバイナリに埋め込まれる | 逆コンパイルで抽出可能（個人開発・学習用なら許容範囲） |
| チームで共有しにくい | 1Password や共有ドライブで配布する |

## .gitignore で除外されているもの
- `Secrets.plist` — API キーを含む
- `*.plist`（Secrets のみ対象） — 他の plist は含む場合あり

## チェックリスト（コミット前）

- [ ] `Secrets.plist` が `git status` に出ていないか確認
- [ ] API キーを文字列リテラルとしてソースコードに書いていないか確認
- [ ] `fatalError` のメッセージにキーの内容が含まれていないか確認

## Gemini API 通信のセキュリティ

- HTTPS 通信（ATS デフォルト有効）✅
- タイムアウト: 15 秒設定済み ✅
- HTTP エラーコードは `NSError` として上位に伝播 ✅
- レスポンスの JSON パースは `JSONSerialization` 経由（型安全ではないが範囲チェックあり）

## 将来改善したい点

1. **Keychain に移行**: `Secrets.plist` → iOS Keychain に保存するとバイナリ抽出リスクを下げられる
2. **バックエンドプロキシ**: API キーをサーバー側に隠す構成
3. **Codable でパース**: `JSONSerialization` を `Codable` struct に置き換えて型安全に

## 絶対にやってはいけないこと
- API キーをソースコード（`.swift`）にハードコードしない
- `Secrets.plist` を Git にコミットしない
- デバッグログに API キーを出力しない
