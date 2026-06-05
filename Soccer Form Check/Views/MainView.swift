import SwiftUI
import SwiftData

// MARK: - MainView
struct MainView: View {
    @Environment(\.modelContext) var context
    @Query(sort: \SoccerData.date) var soccerDataList: [SoccerData]
    @State private var showVideoPicker = false

    var body: some View {
        ZStack {
            Color.appBackground.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 0) {
                    headerSection
                    startButton
                    recentSectionHeader
                    analysisContent
                }
            }
        }
        .sheet(isPresented: $showVideoPicker) {
            VideoPickerView(onSave: { showVideoPicker = false })
        }
    }
}

// MARK: - Header & Actions
private extension MainView {
    var headerSection: some View {
        VStack(spacing: 4) {
            Text("おかえりなさい")
                .font(.largeTitle)
                .fontWeight(.bold)
                .foregroundStyle(Color.appText)
                .padding(.top)

            Text("今日のプレーを向上させる準備はいいですか？")
                .foregroundStyle(Color.appTextSecondary)
                .padding(.bottom, 10)
        }
    }

    var startButton: some View {
        Button {
            showVideoPicker = true
        } label: {
            Text("分析を開始")
                .font(.title)
                .fontWeight(.bold)
                .foregroundStyle(.white)
                .frame(maxWidth: 250)
        }
        .padding(25)
        .background(Color.appPrimary, in: RoundedRectangle(cornerRadius: 20))
        .padding(.horizontal)
    }

    var recentSectionHeader: some View {
        Text("最近の分析")
            .font(.title2)
            .fontWeight(.bold)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal)
            .padding(.top, 20)
    }
}

// MARK: - Analysis Content
private extension MainView {
    @ViewBuilder
    var analysisContent: some View {
        if soccerDataList.isEmpty {
            emptyState
        } else {
            VStack(spacing: 0) {
                // 直近の解析だけ円グラフカードを表示
                if let latest = soccerDataList.last {
                    let previousScore = soccerDataList.count > 1
                        ? soccerDataList[soccerDataList.count - 2].totalScore
                        : nil
                    NavigationLink(destination: DetailView(soccerData: latest)) {
                        LatestAnalysisCard(
                            data: latest,
                            previousScore: previousScore
                        )
                    }
                    .buttonStyle(.plain)
                }

                // 履歴リスト（最新カードの次に新しいものから表示）
                ForEach(Array(soccerDataList.dropLast().reversed())) { soccerData in
                    NavigationLink(destination: DetailView(soccerData: soccerData)) {
                        AnalysisRowView(soccerData: soccerData)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    var emptyState: some View {
        Text("データがありません")
            .font(.body)
            .fontWeight(.bold)
            .foregroundStyle(Color.appTextSecondary)
            .padding(.top, 20)
    }
}

// MARK: - Latest Analysis Card（円グラフ付き）
struct LatestAnalysisCard: View {
    let data: SoccerData
    let previousScore: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            ScoreCircleView(score: data.totalScore)
            statusBadge
            feedbackSection
            Divider().background(Color.gray.opacity(0.5))
            metricsRow
        }
        .padding(24)
        .background(Color(red: 0.08, green: 0.08, blue: 0.08))
        .cornerRadius(24)
        .overlay(
            RoundedRectangle(cornerRadius: 24)
                .stroke(
                    LinearGradient(
                        colors: [.green.opacity(0.5), .clear],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        )
        .padding()
    }

    // 解析ステータスバッジ
    private var statusBadge: some View {
        HStack(spacing: 6) {
            Circle()
                .frame(width: 8, height: 8)
                .foregroundColor(.green)
            Text("解析済み")
                .font(.caption)
                .fontWeight(.bold)
                .foregroundColor(.green)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(Color.green.opacity(0.1))
        .clipShape(Capsule())
    }

    // タイトル＋フィードバック
    private var feedbackSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("最新の\(data.skillType.rawValue)解析")
                .font(.title2)
                .bold()
                .foregroundColor(.white)

            if let prev = previousScore {
                let diff = data.totalScore - prev
                let direction = diff >= 0 ? "向上" : "低下"
                Text("前回のセッションから\(data.skillType.rawValue)フォームが\(abs(diff))% \(direction)しました。\(data.feedback)")
                    .font(.subheadline)
                    .foregroundColor(.gray)
                    .lineSpacing(4)
            } else {
                Text(data.feedback)
                    .font(.subheadline)
                    .foregroundColor(.gray)
                    .lineSpacing(4)
            }
        }
    }

    // 下部メトリクス
    private var metricsRow: some View {
        HStack {
            MetricItem(label: "ボディ", value: data.bodyScore, color: .green)
            Spacer()
            MetricItem(label: "足元", value: data.footScore, color: .orange)
            Spacer()
            MetricItem(label: "タイミング", value: data.timingScore, color: .blue)
        }
    }
}

// MARK: - Score Circle
struct ScoreCircleView: View {
    let score: Int

    var body: some View {
        HStack {
            Spacer()
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.1), lineWidth: 14)

                Circle()
                    .trim(from: 0, to: CGFloat(score) / 100)
                    .stroke(
                        AngularGradient(
                            gradient: Gradient(colors: [.green.opacity(0.5), .green]),
                            center: .center
                        ),
                        style: StrokeStyle(lineWidth: 14, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .shadow(color: .green.opacity(0.3), radius: 10)

                VStack(spacing: -4) {
                    Text("\(score)")
                        .font(.system(size: 64, weight: .black, design: .rounded))
                        .foregroundColor(.white)
                    Text("SCORE")
                        .font(.caption)
                        .fontWeight(.black)
                        .foregroundColor(.gray)
                        .kerning(1.5)
                }
            }
            .frame(width: 180, height: 180)
            Spacer()
        }
    }
}

// MARK: - Analysis Row（履歴リスト行）
struct AnalysisRowView: View {
    let soccerData: SoccerData

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(soccerData.title)
                    .font(.headline)
                    .fontWeight(.bold)
                    .foregroundStyle(Color.appText)

                Text(soccerData.date.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption)
                    .foregroundStyle(Color.appTextSecondary)

                HStack {
                    TagView(
                        label: soccerData.footScore >= 70 ? "軸足◎" : "軸足△",
                        color: soccerData.footScore >= 70 ? .appPrimary : .appTertiary
                    )
                    TagView(
                        label: soccerData.timingScore >= 70 ? "タイミング◎" : "タイミング△",
                        color: soccerData.timingScore >= 70 ? .appPrimary : .appTertiary
                    )
                }
            }

            Spacer()

            Text("\(soccerData.totalScore)")
                .font(.title)
                .fontWeight(.bold)
                .foregroundStyle(soccerData.totalScore >= 70 ? Color.appPrimary : Color.appTertiary)
        }
        .contentShape(Rectangle())
        .padding()
        .background(Color(hex: "262A26"), in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.appPrimary.opacity(0.18), lineWidth: 1)
        }
        .padding(.horizontal)
        .padding(.vertical, 4)
    }
}

// MARK: - Metric Item
struct MetricItem: View {
    let label: String
    let value: Int
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption)
                .foregroundColor(.gray)
            HStack(alignment: .lastTextBaseline, spacing: 2) {
                Text("\(value)")
                    .font(.title3)
                    .bold()
                    .foregroundColor(color)
                Text(label)
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.8))
            }
        }
    }
}

// MARK: - Preview
#Preview {
    NavigationStack {
        MainView()
    }
    .modelContainer(previewContainer)
}
