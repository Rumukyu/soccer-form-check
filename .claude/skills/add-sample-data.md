# skill: add-sample-data

新しいモデルプロパティが追加されたとき、SoccerDataSamples.swift の仮データを自動で更新する。

## トリガー条件
- SoccerData.swift が編集されてプロパティが追加・変更されたとき

## 実行内容
1. SoccerData.swift の `init` を確認して変更点を把握する
2. SoccerDataSamples.swift の `samples` を新しいプロパティに合わせて更新する
3. コンパイルエラーが出ないことを確認する
