import Foundation

/// 파일 읽기, 쓰기, 백업, CSV.
enum LedgerFile {
    static let name = "ledger.json"

    static func encode(_ data: LedgerData) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(data)
    }

    static func decode(_ raw: Data) throws -> LedgerData {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let data = try decoder.decode(LedgerData.self, from: raw)
        try data.validate()
        return data
    }

    static func write(_ data: LedgerData, to url: URL) throws {
        try encode(data).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func csv(_ data: LedgerData, timeZone: TimeZone = .current) -> Data {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        let accounts = Dictionary(data.accounts.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        let categories = Dictionary(data.categories.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        let engine = BudgetEngine(data: data)
        var lines = ["날짜,종류,금액,내용,분류,카드·통장,합계 포함,메모,상품권 금액"]
        for entry in data.entries.sorted(by: { $0.date < $1.date }) {
            lines.append([
                formatter.string(from: entry.date), entry.trade.title, String(entry.amount), entry.merchant,
                entry.categoryID.flatMap { categories[$0] } ?? "",
                entry.accountID.flatMap { accounts[$0] } ?? "",
                engine.isCounted(entry) ? "포함" : "제외", entry.memo,
                entry.face.map { String($0) } ?? "",
            ].map(field).joined(separator: ","))
        }
        // 엑셀이 한글을 올바르게 읽도록 BOM 을 붙인다.
        return Data([0xEF, 0xBB, 0xBF]) + Data(lines.joined(separator: "\r\n").utf8)
    }

    private static func field(_ text: String) -> String {
        var value = text
        // 엑셀이 내용을 수식으로 실행하지 않게 한다.
        if let first = value.first, "=+-@\t\r".contains(first) { value = "'" + value }
        guard value.contains(where: { ",\"\n\r\r\n".contains($0) }) else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
