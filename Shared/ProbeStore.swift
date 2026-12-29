import Foundation

/// 받은 알림마다 남기는 기록. 자동화가 제대로 전달했는지 확인할 때 쓴다.
struct ProbeRecord: Codable, Identifiable {
    var id = UUID()
    var date = Date()
    var raw: String
    var amount: Int?
    var kind: PaymentKind
    var wasLocked: Bool
    var display = "표시 안 함"
    /// 가계부에서 어떻게 처리했는지.
    var note: String?
}

enum ProbeStore {
    private static var file: URL {
        let folder = SharedFolder.url
            ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return folder.appendingPathComponent("probe.json")
    }

    static func load() -> [ProbeRecord] {
        guard let data = try? Data(contentsOf: file) else { return [] }
        return (try? JSONDecoder().decode([ProbeRecord].self, from: data)) ?? []
    }

    /// 폰이 잠겨 있어도 쓸 수 있도록 "첫 잠금 해제 이후" 보호 등급으로 저장한다.
    static func save(_ records: [ProbeRecord]) throws {
        let data = try JSONEncoder().encode(Array(records.prefix(100)))
        try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func add(_ record: ProbeRecord) throws {
        try save([record] + load())
    }

    static func setDisplay(_ text: String, for id: UUID) throws {
        var records = load()
        guard let index = records.firstIndex(where: { $0.id == id }) else { return }
        records[index].display = text
        try save(records)
    }
}

func won(_ value: Int) -> String {
    let formatter = NumberFormatter()
    formatter.numberStyle = .decimal
    formatter.locale = Locale(identifier: "ko_KR")
    return (formatter.string(from: NSNumber(value: value)) ?? "\(value)") + "원"
}
