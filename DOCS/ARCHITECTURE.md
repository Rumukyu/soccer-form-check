# Soccer Form Check — アーキテクチャとファイル説明

## 概要
このドキュメントは、ローカルで動作するサッカーのフォーム解析アプリ「Soccer Form Check」の設計概要と主要ファイルの説明を日本語でまとめたものです。

目的: 動画から人物のキーポイント（骨格）とボールを検出し、骨格描画済み動画を作成、スコアリングとフィードバックを生成して保存する。

主要な処理フロー:
1. ユーザーが動画を選択または撮影
2. フレーム毎に CoreML 推論（ポーズモデル / 検出モデル）を実行
3. 推論出力を `YOLOFrame` にデコード（キーポイント、ボックス）
4. `SkeletonDrawer` で骨格を描画し、描画済みフレームを `AVAssetWriter` で動画へ出力
5. フレーム列から `LocalScoringService` がスコアを算出
6. `LocalFeedbackService` がスコアに基づく助言を生成
7. `SoccerData` を生成して保存（SwiftData）

---

## セットアップと実行（開発者向け）
- 開発: Xcode でプロジェクトを開き、ターゲットを指定してビルド／実行します。
- CoreML モデル: `yolo11n.mlmodelc` と `yolo11n-pose.mlmodelc`（または `.mlpackage` を変換して `.mlmodelc`）をアプリバンドルに配置する必要があります。サービスはバンドル内を参照してロードします。
- 一時出力: 解析済み動画は一時ディレクトリへ書き出され、その参照を `SoccerData.analyzedVideoURL` に保存します。

---

## 重要ファイル（要点と場所）
- アプリ起点
  - [Soccer_Form_CheckApp.swift](Soccer%20Form%20Check/Soccer%20Form%20Check/Soccer_Form_CheckApp.swift#L1): アプリのエントリ。`ModelContainer` を初期化し `HomeTabView` を表示。

- Models
  - [Models/SoccerData.swift](Soccer%20Form%20Check/Soccer%20Form%20Check/Models/SoccerData.swift#L1): 永続化モデル。スコア、フィードバック、動画パス、解析フレームJSON 等を保持。
  - [Models/SoccerDataSamples.swift](Soccer%20Form%20Check/Soccer%20Form%20Check/Models/SoccerDataSamples.swift#L1): プレビュー用サンプルデータとメモリ内`ModelContainer`初期化。
  - [Models/Config.swift](Soccer%20Form%20Check/Soccer%20Form%20Check/Models/Config.swift#L1): 各種定数（YOLOサーバURL、LLM設定等）。
  - [Models/AppTheme.swift](Soccer%20Form%20Check/Soccer%20Form%20Check/Models/AppTheme.swift#L1): カラーテーマと16進色パーサ。

- Services（推論・デコード・描画・パイプライン）
  - [Services/LocalCoreMLPoseService.swift](Soccer%20Form%20Check/Soccer%20Form%20Check/Services/LocalCoreMLPoseService.swift#L1): ポーズ推論（`yolo11n-pose`）を Vision 経由で実行し、`MLMultiArray` 等を返す。
  - [Services/LocalCoreMLBallService.swift](Soccer%20Form%20Check/Soccer%20Form%20Check/Services/LocalCoreMLBallService.swift#L1): 物体検出（`yolo11n`）でボールを検出。
  - [Services/CoreMLPoseDecoder.swift](Soccer%20Form%20Check/Soccer%20Form%20Check/Services/CoreMLPoseDecoder.swift#L1): CoreML の生出力（`MLMultiArray`）を `YOLOFrame`/`YOLOKeypoint` に変換するデコーダ。
  - [Services/SkeletonDrawer.swift](Soccer%20Form%20Check/Soccer%20Form%20Check/Services/SkeletonDrawer.swift#L1): `YOLOFrame` を受け取り CGImage に骨格・関節点・ボール枠を描画する。
  - [Services/VideoAnalysisPipeline.swift](Soccer%20Form%20Check/Soccer%20Form%20Check/Services/VideoAnalysisPipeline.swift#L1): AVAssetReader/Writer を用いたフレーム処理パイプライン。推論→デコード→描画→書き出し を統括する。
  - [Services/LocalScoringService.swift](Soccer%20Form%20Check/Soccer%20Form%20Check/Services/LocalScoringService.swift#L1): フレーム列からスキル別のスコア（足元/タイミング/ボディ/総合）を計算するルールベースロジック。
  - [Services/LocalFeedbackService.swift](Soccer%20Form%20Check/Soccer%20Form%20Check/Services/LocalFeedbackService.swift#L1): スコアに基づく定型フィードバックを生成する。

- ViewModels
  - [ViewModels/StartAnalysisViewModel.swift](Soccer%20Form%20Check/Soccer%20Form%20Check/ViewModels/StartAnalysisViewModel.swift#L1): 解析ワークフローの Orchestration。`VideoAnalysisPipeline` を呼び出し、結果を `SoccerData` に纏める。

- Views（代表）
  - [Views/HomeTabView.swift](Soccer%20Form%20Check/Soccer%20Form%20Check/Views/HomeTabView.swift#L1): タブナビゲーション。
  - [Views/MainView.swift](Soccer%20Form%20Check/Soccer%20Form%20Check/Views/MainView.swift#L1): ホーム（履歴表示、解析開始）。
  - [Views/VideoPickerView.swift](Soccer%20Form%20Check/Soccer%20Form%20Check/Views/VideoPickerView.swift#L1): 動画選択 UI。
  - [Views/StartAnalysisView.swift](Soccer%20Form%20Check/Soccer%20Form%20Check/Views/StartAnalysisView.swift#L1): 解析オプション入力→解析開始。
  - [Views/AnalysisResults.swift](Soccer%20Form%20Check/Soccer%20Form%20Check/Views/AnalysisResults.swift#L1): 結果表示（動画再生・スコア・保存）。

---

## 動画解析の詳細フロー（技術的要点）
- フレーム取得: `AVAssetReader` で BGRA ピクセルバッファを取得し、`CIContext` 経由で `CGImage` を生成。
- 推論: `LocalCoreMLPoseService` と `LocalCoreMLBallService` に対して `VNCoreMLRequest` を投げる。両推論は `async let` で同時実行して待機。
- デコード: `CoreMLPoseDecoder.decodeFromMultiArray` で `MLMultiArray` を読み、人物 confidence が最大のアンカーを採用し、cx/cy/w/h と 17 キーポイントを抽出。
- 描画: `SkeletonDrawer.draw(on:frame:imageSize:)` が YOLO の正規化座標を CG 座標系へスケーリングおよび Y 反転して描画。
- 書き出し: 描画済み `CGImage` を `CVPixelBuffer` 化し `AVAssetWriterInputPixelBufferAdaptor` で書き込み。
- スコア算出: `LocalScoringService` がトランク角、膝角、足首速度などを元にスキル別スコアを合成。

---

## 開発上の注意点 / TODO（短め）
- CoreML モデルは大きく、バンドルサイズに注意。必要ならサーバー活用やオンデマンドダウンロードを検討。
- `LocalScoringService` の補助メソッド（角度/速度計算など）は精度調整が可能。単体テストを準備すると良い。
- リアルタイム処理を目指すならフレームスキップや軽量モデルを利用、`MLModelConfiguration.computeUnits` を GPU/ANE に合わせる。
- 型定義（`YOLOFrame`, `YOLOKeypoint` 等）の実装場所を確認しておく（プロジェクト内の `YOLOModels.swift` 等）。

---

## 今後の拡張案
- LLM を用いた詳細な自然言語フィードバック（`Models/Config.swift` にある `geminiBaseURL` を利用）
- モデル交換を簡単にするプラグイン化（モデル仕様を抽象化）
- E2E テストと小さな合成データセットで回帰テストを整備

---

作成日: 2026-06-16

