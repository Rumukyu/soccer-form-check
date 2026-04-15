import SwiftData
import Foundation

extension SoccerData {
    static var samples: [SoccerData] {
        [
            SoccerData(
                title: "シュート練習",
                date: Date(),
                skillType: .shoot,
                totalScore: 82,
                footScore: 80,
                timingScore: 85,
                bodyScore: 20,
                feedback: "軸足の位置が安定していてシュートの精度が高いです。インパクトの瞬間に体重移動をもう少し意識しましょう。",
                videoPath: "sample1.mp4"
            ),
            SoccerData(
                title: "パス練習",
                date: Date().addingTimeInterval(-86400),
                skillType: .pass,
                totalScore: 75,
                footScore: 70,
                timingScore: 78,
                bodyScore: 77,
                feedback: "パスのタイミングは良いですが、軸足がやや不安定です。フォロースルーを意識すると精度が上がります。",
                videoPath: "sample2.mp4"
            ),
            SoccerData(
                title: "ドリブル練習",
                date: Date().addingTimeInterval(-172800),
                skillType: .dribble,
                totalScore: 68,
                footScore: 65,
                timingScore: 70,
                bodyScore: 69,
                feedback: "ボールコントロールは良いですが、体の向きをもっと意識して相手をかわす動きを練習しましょう。",
                videoPath: "sample3.mp4"
            ),
        ]
    }
}

@MainActor
var previewContainer: ModelContainer = {
    let config = ModelConfiguration(isStoredInMemoryOnly: true)
    let container = try! ModelContainer(for: SoccerData.self, configurations: config)
    SoccerData.samples.forEach { container.mainContext.insert($0) }
    return container
}()
