import Foundation

// MARK: - Local Feedback Service

/// スコアリング結果から、通信なしでフォーム改善フィードバックを生成するサービス。
/// LLM による自由生成ではなく、スコアの低い観点を優先して安定した助言を返す。
struct LocalFeedbackService {

    func generateFeedback(scores: LocalScores, skillType: SkillType) -> String {
        let primary = weakestCategory(in: scores)
        let opening = openingSentence(totalScore: scores.totalScore, skillType: skillType)
        let advice = adviceSentence(for: primary, scores: scores, skillType: skillType)
        let closing = closingSentence(for: skillType)

        return [opening, advice, closing].joined(separator: " ")
    }

    private enum Category {
        case foot
        case timing
        case body
    }

    private func weakestCategory(in scores: LocalScores) -> Category {
        let ranked: [(Category, Int)] = [
            (.foot, scores.footScore),
            (.timing, scores.timingScore),
            (.body, scores.bodyScore)
        ]

        return ranked.min(by: { $0.1 < $1.1 })?.0 ?? .body
    }

    private func openingSentence(totalScore: Int, skillType: SkillType) -> String {
        switch totalScore {
        case 80...100:
            return "\(skillType.rawValue)のフォームは全体的に安定しています。"
        case 60..<80:
            return "\(skillType.rawValue)の形はできてきているので、細かいブレを整える段階です。"
        case 40..<60:
            return "\(skillType.rawValue)の動きに良い部分はありますが、安定性を上げる余地があります。"
        default:
            return "\(skillType.rawValue)の基本動作を一つずつ確認して、無理のないフォームから作り直しましょう。"
        }
    }

    private func adviceSentence(for category: Category, scores: LocalScores, skillType: SkillType) -> String {
        switch category {
        case .foot:
            return footAdvice(score: scores.footScore, skillType: skillType)
        case .timing:
            return timingAdvice(score: scores.timingScore, skillType: skillType)
        case .body:
            return bodyAdvice(score: scores.bodyScore, skillType: skillType)
        }
    }

    private func footAdvice(score: Int, skillType: SkillType) -> String {
        switch skillType {
        case .shoot:
            return score >= 65
                ? "蹴り足の振りは出ているので、軸足をボールの横に置いたままフォロースルーまで姿勢を保つと、さらに威力と精度が安定します。"
                : "まず軸足をボールの横で止め、蹴り足を大きく振り抜く意識を持つと、インパクトの力が逃げにくくなります。"
        case .pass:
            return score >= 65
                ? "足元の動きは悪くないので、インサイドの面を最後まで相手に向ける意識を加えると、パスの方向がそろいやすくなります。"
                : "軸足を目標方向へ向け、蹴る足の面を固定して押し出すように当てると、短い距離でもボールがぶれにくくなります。"
        case .dribble:
            return score >= 65
                ? "足首の動きは使えているので、左右のタッチ幅をそろえると、次の一歩に移りやすくなります。"
                : "ボールを大きく離しすぎず、足首の近くで小さく触る回数を増やすと、方向転換の準備がしやすくなります。"
        }
    }

    private func timingAdvice(score: Int, skillType: SkillType) -> String {
        switch skillType {
        case .shoot:
            return score >= 65
                ? "インパクトのタイミングは取れているので、踏み込みから振り抜きまでを一定のリズムでつなげると再現性が上がります。"
                : "踏み込みが終わる前に蹴り足が出ると力が分散するため、軸足が着いてからインパクトする順番を意識しましょう。"
        case .pass:
            return score >= 65
                ? "パスのタイミングは安定しているので、受け手の動き出しに合わせて少し早めに準備すると実戦で使いやすくなります。"
                : "ボールに触る直前で体が止まりやすいので、軸足を置くタイミングと蹴り出しを一つの流れにしましょう。"
        case .dribble:
            return score >= 65
                ? "タッチのリズムは作れているので、顔を上げる瞬間を増やすと次の判断につながります。"
                : "タッチの間隔が不安定になりやすいので、まず一定の歩幅と一定のリズムで運ぶ練習から始めましょう。"
        }
    }

    private func bodyAdvice(score: Int, skillType: SkillType) -> String {
        switch skillType {
        case .shoot:
            return score >= 65
                ? "体の軸は保てているので、蹴った後も胸が開きすぎないようにするとシュート方向が安定します。"
                : "上半身が左右に流れるとインパクトが弱くなるため、肩と腰のラインをボール方向に残して振り抜きましょう。"
        case .pass:
            return score >= 65
                ? "姿勢は安定しているので、蹴った後に体重を目標方向へ乗せるとパススピードが出やすくなります。"
                : "体が後ろに残るとパスが浮きやすいため、胸を軽く前に向けてボールを押し出す姿勢を作りましょう。"
        case .dribble:
            return score >= 65
                ? "体の軸は保てているので、上半身の向きで相手をずらす動きも加えると突破の選択肢が増えます。"
                : "上半身が起きすぎると切り返しが遅れるため、膝を軽く曲げて重心を少し低く保ちましょう。"
        }
    }

    private func closingSentence(for skillType: SkillType) -> String {
        switch skillType {
        case .shoot:
            return "次は同じ角度から3本続けて撮影し、軸足とインパクトの再現性を比べてみてください。"
        case .pass:
            return "次は同じ距離で数本撮影し、ボールの方向と体の向きがそろっているか確認してみてください。"
        case .dribble:
            return "次は同じコースで数本撮影し、タッチ幅と体のブレが小さくなっているか比べてみてください。"
        }
    }
}
