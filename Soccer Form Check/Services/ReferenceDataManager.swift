import Foundation

// MARK: - ReferenceDataManager
//
// 役割: お手本動画を解析した骨格データ（[YOLOFrame]）を
//       アプリのDocumentsディレクトリにJSON形式で保存・読み込みする。
//       スキルタイプ＋シュートタイプごとに1つのリファレンスを管理する。

struct ReferenceDataManager {

    // MARK: - リファレンス情報
    struct ReferenceInfo: Codable, Identifiable {
        let id: String            // "shoot_carve" などの識別キー
        let skillType: SkillType
        let shootType: ShootType?
        let personID: Int         // お手本で選択した選手のID
        let registeredDate: Date
        let frameCount: Int
    }

    // MARK: - Private

    private static var referenceDirectory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let dir = docs.appendingPathComponent("ReferenceData", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func referenceKey(skillType: SkillType, shootType: ShootType?) -> String {
        if let shootType = shootType {
            return "\(skillType.rawValue)_\(shootType.rawValue)"
        }
        return skillType.rawValue
    }

    private static func framesFileURL(for key: String) -> URL {
        referenceDirectory.appendingPathComponent("ref_frames_\(key).json")
    }

    private static func infoFileURL(for key: String) -> URL {
        referenceDirectory.appendingPathComponent("ref_info_\(key).json")
    }

    // MARK: - Public API

    /// お手本の骨格フレームデータを保存する
    static func save(
        frames: [YOLOFrame],
        skillType: SkillType,
        shootType: ShootType?,
        personID: Int
    ) throws {
        let key = referenceKey(skillType: skillType, shootType: shootType)

        // フレームデータをJSON保存
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let framesData = try encoder.encode(frames)
        try framesData.write(to: framesFileURL(for: key))

        // メタ情報を保存
        let info = ReferenceInfo(
            id: key,
            skillType: skillType,
            shootType: shootType,
            personID: personID,
            registeredDate: Date(),
            frameCount: frames.count
        )
        let infoData = try encoder.encode(info)
        try infoData.write(to: infoFileURL(for: key))

        print("✅ [ReferenceDataManager] リファレンス保存完了: \(key) (\(frames.count) frames, personID=\(personID))")
    }

    /// お手本の骨格フレームデータを読み込む
    static func loadFrames(skillType: SkillType, shootType: ShootType?) -> [YOLOFrame]? {
        let key = referenceKey(skillType: skillType, shootType: shootType)
        let url = framesFileURL(for: key)

        guard FileManager.default.fileExists(atPath: url.path) else { return nil }

        do {
            let data = try Data(contentsOf: url)
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            return try decoder.decode([YOLOFrame].self, from: data)
        } catch {
            print("⚠️ [ReferenceDataManager] リファレンス読み込み失敗: \(error)")
            return nil
        }
    }

    /// お手本のメタ情報を読み込む
    static func loadInfo(skillType: SkillType, shootType: ShootType?) -> ReferenceInfo? {
        let key = referenceKey(skillType: skillType, shootType: shootType)
        let url = infoFileURL(for: key)

        guard FileManager.default.fileExists(atPath: url.path) else { return nil }

        do {
            let data = try Data(contentsOf: url)
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            return try decoder.decode(ReferenceInfo.self, from: data)
        } catch {
            print("⚠️ [ReferenceDataManager] メタ情報読み込み失敗: \(error)")
            return nil
        }
    }

    /// 登録済みリファレンスの一覧を取得
    static func listAll() -> [ReferenceInfo] {
        let dir = referenceDirectory
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: nil
        ) else { return [] }

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase

        return files
            .filter { $0.lastPathComponent.hasPrefix("ref_info_") }
            .compactMap { url -> ReferenceInfo? in
                guard let data = try? Data(contentsOf: url) else { return nil }
                return try? decoder.decode(ReferenceInfo.self, from: data)
            }
            .sorted { $0.registeredDate > $1.registeredDate }
    }

    /// リファレンスを削除する
    static func delete(skillType: SkillType, shootType: ShootType?) {
        let key = referenceKey(skillType: skillType, shootType: shootType)
        try? FileManager.default.removeItem(at: framesFileURL(for: key))
        try? FileManager.default.removeItem(at: infoFileURL(for: key))
        print("🗑️ [ReferenceDataManager] リファレンス削除: \(key)")
    }

    /// リファレンスが存在するか確認
    static func exists(skillType: SkillType, shootType: ShootType?) -> Bool {
        let key = referenceKey(skillType: skillType, shootType: shootType)
        return FileManager.default.fileExists(atPath: framesFileURL(for: key).path)
    }
}
