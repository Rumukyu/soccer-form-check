import SwiftUI
import SwiftData
import AVKit

struct DetailView: View {
    let soccerData: SoccerData
    @State private var player: AVPlayer?

    var body: some View {
        VStack {
            Text("分析結果")
                .font(.title)
                .fontWeight(.bold)
                .padding(.bottom, 20)
            Divider()
            if let player {
                VideoPlayer(player: player)
                    .frame(width: 300, height: 150)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .shadow(radius: 6)
            }
            Text("\(soccerData.totalScore)")
                .font(.largeTitle)
                .fontWeight(.semibold)
                .foregroundStyle(soccerData.totalScore >= 70 ? .blue : .yellow)
            Text("総合スコア(\(soccerData.skillType.rawValue))")
                .foregroundStyle(.black.opacity(0.5))
            HStack(spacing: 16) {
                ForEach([("足元", soccerData.footScore), ("タイミング", soccerData.timingScore), ("ボディ", soccerData.bodyScore)], id: \.0) { label, score in
                    VStack {
                        Text("\(score)")
                            .font(.title2)
                            .fontWeight(.bold)
                            .foregroundStyle(score >= 70 ? .green : score >= 50 ? .yellow : .red)
                        Text(label)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(score >= 70 ? .green.opacity(0.1) : .yellow.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                }
            }
            .padding(.horizontal)
            .padding(.top, 16)
            Text("AIフィードバック")
                .font(.title2)
                .fontWeight(.semibold)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 30)
                .padding(.top, 20)
                .padding(.bottom, 10)
            Text(soccerData.feedback)
                .padding(.horizontal, 30)
            Spacer()
        }
        .onAppear {
            player = AVPlayer(url: URL(fileURLWithPath: soccerData.videoPath))
        }
    }
}

#Preview {
    NavigationStack {
        DetailView(soccerData: SoccerData.samples[0])
    }
    .modelContainer(previewContainer)
}
