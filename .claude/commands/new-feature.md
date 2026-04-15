# /new-feature

新しいSwiftUIビューを追加するときのひな形を生成する。

## 手順
1. ファイル名・View名を確認する
2. 以下のひな形を生成する:

```swift
import SwiftUI
import SwiftData

struct <ViewName>: View {

    @Environment(\.modelContext) var context

    var body: some View {
        Text("<ViewName>")
    }
}

#Preview {
    <ViewName>()
        .modelContainer(previewContainer)
}
```

3. MainView や NavigationStack への導線追加が必要か確認する
