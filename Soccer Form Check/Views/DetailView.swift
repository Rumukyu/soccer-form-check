import SwiftUI
import SwiftData
import AVKit

struct DetailView: View {
    let soccerData: SoccerData

    var body: some View {
        ZStack {
            Color.appBackground.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    ScoreCircleView(score: soccerData.totalScore)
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
        }
        .navigationTitle(soccerData.title)
        .navigationBarTitleDisplayMode(.inline)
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
            Text("\(soccerData.skillType.rawValue)解析")
                .font(.title2)
                .bold()
                .foregroundColor(.white)

            Text(soccerData.feedback)
                .font(.subheadline)
                .foregroundColor(.gray)
                .lineSpacing(4)
        }
    }

    // 下部メトリクス
    private var metricsRow: some View {
        HStack {
            MetricItem(label: "ボディ", value: soccerData.bodyScore, color: .green)
            Spacer()
            MetricItem(label: "足元", value: soccerData.footScore, color: .orange)
            Spacer()
            MetricItem(label: "タイミング", value: soccerData.timingScore, color: .blue)
        }
    }
}

#Preview {
    NavigationStack {
        DetailView(soccerData: SoccerData.samples[0])
    }
    .modelContainer(previewContainer)
}
