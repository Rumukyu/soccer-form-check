# /review

指定されたSwiftファイルのコードレビューを行う。

## チェック項目
- [ ] SwiftUI のベストプラクティスに従っているか
- [ ] SwiftData の操作が正しいか
- [ ] メモリリーク・retain cycle の懸念がないか
- [ ] Preview が正しく動作するか（previewContainer を使っているか）
- [ ] 不要なコード・コメントがないか
- [ ] 命名規則（rules/swift.md）に従っているか

## 出力形式
問題点を列挙し、修正案をコードで示す。
