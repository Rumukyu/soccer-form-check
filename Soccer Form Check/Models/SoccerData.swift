import SwiftData
import Foundation

enum SkillType: String, Codable, CaseIterable {
    case pass = "パス"
    case shoot = "シュート"
    case dribble = "ドリブル"
}
enum ShootType: String, Codable, CaseIterable {
    case impact = "インパクト"
    case carve = "カーブ"
    case normal = "普通"
}

enum ConditionType: String, Codable, CaseIterable {
    case excellent = "絶好調"
    case good = "好調"
    case normal = "普通"
    case tired = "疲労感"
    case pain = "痛みあり"
}

@Model
class SoccerData {
    var title: String
    var date: Date
    var skillType: SkillType
    var conditionType: ConditionType?
    var shootType: ShootType?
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
        conditionType: ConditionType? = nil,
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
        self.conditionType = conditionType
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
