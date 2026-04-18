import SwiftData
import Foundation

enum SkillType: String, Codable {
    case pass = "パス"
    case shoot = "シュート"
    case dribble = "ドリブル"
}

@Model
class SoccerData {
    var title: String
    var date: Date
    var skillType: SkillType
    var totalScore: Int
    var footScore: Int
    var timingScore: Int
    var bodyScore: Int
    var feedback: String
    var videoPath: String
    var analysisFramesJSON: String   // [YOLOFrame] を JSON 文字列で保存
    var analyzedVideoURL: String     // 解析済み動画（骨格描画付き）のURL

    init(
        title: String,
        date: Date,
        skillType: SkillType,
        totalScore: Int,
        footScore: Int,
        timingScore: Int,
        bodyScore: Int,
        feedback: String,
        videoPath: String,
        analysisFramesJSON: String = "[]",
        analyzedVideoURL: String = ""
    ) {
        self.title = title
        self.date = date
        self.skillType = skillType
        self.totalScore = totalScore
        self.footScore = footScore
        self.timingScore = timingScore
        self.bodyScore = bodyScore
        self.feedback = feedback
        self.videoPath = videoPath
        self.analysisFramesJSON = analysisFramesJSON
        self.analyzedVideoURL = analyzedVideoURL
    }
}
