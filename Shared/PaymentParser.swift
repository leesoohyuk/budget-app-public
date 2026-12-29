import Foundation

enum PaymentKind: String, Codable {
    case expense = "지출"
    case income = "입금"
    case cancel = "취소"
    /// 돈이 움직인 것 같은데 확실하지 않다.
    case unknown = "확인 필요"
    /// 광고, 송금 요청, 결제 실패처럼 돈이 움직이지 않은 알림.
    case ignored = "결제 아님"
}

struct ParsedPayment: Equatable {
    var amount: Int?
    var kind: PaymentKind
    var merchant = ""
    /// 가게 결제가 아니라 계좌에서 나간 돈(출금, 송금, 이체).
    var isBankMove = false
    /// 카드값이 통장에서 빠진 것으로 보인다.
    var isCardBill = false
    /// 충전처럼 내 돈끼리 옮긴 것으로 보인다.
    var looksLikeTransfer = false
    /// 충전, 충전 취소.
    var isCharge = false
    /// 상품권 충전을 취소해 충전한 돈을 돌려받음. 상품권으로 한 결제의 취소와 방향이 반대다.
    var isChargeCancel = false
    /// 글에 나온 서로 다른 금액 모두.
    var amounts: [Int] = []
    /// 알림에 적힌 결제 뒤 잔액.
    var balance: Int?
}

/// 알림 글에서 금액, 종류, 가게를 읽는다. 실제 은행 알림을 받아 본 뒤 예시를 보태 다듬는다.
enum PaymentParser {
    static let maxLength = 1_000

    /// 결제가 아닌 알림에 남은 숫자를 모두 가린다.
    static func masked(_ text: String) -> String {
        text.replacingOccurrences(of: #"\d"#, with: "•", options: .regularExpression)
    }

    /// 금액을 읽지 못한 알림에서 인증번호나 계좌번호일 수 있는 긴 숫자를 가린다. 금액처럼 보이는 숫자는 남긴다.
    static func maskedCodes(_ text: String) -> String {
        text.replacingOccurrences(
            of: #"(?<![0-9,.])[0-9]{4,}(?![0-9,.]| ?원)"#, with: "••••", options: .regularExpression)
    }

    static func parse(_ raw: String, accountNames: [String] = [], fromWallet: Bool = false) -> ParsedPayment {
        // "₩5,500"도 "5,500원"처럼 읽는다.
        let text = raw.precomposedStringWithCanonicalMapping.replacingOccurrences(
            of: #"(?:₩|￦|KRW) ?([0-9][0-9,]*)(?:\.00)?"#, with: "$1원", options: .regularExpression)
        func has(_ words: String...) -> Bool { words.contains { text.contains($0) } }

        if has("(광고)", "[광고]", "실패", "거절", "거부") { return ParsedPayment(amount: nil, kind: .ignored) }

        // 인증번호 알림에도 "결제"나 "이체"가 들어 있을 수 있다. 어떤 경우에도 기록하지 않는다.
        if has("인증번호", "인증 번호", "인증코드", "본인확인", "본인 확인", "보안코드", "비밀번호", "OTP") {
            return ParsedPayment(amount: nil, kind: .ignored)
        }

        let amounts = findAmounts(text)
        let words = actionWords(text)
        func says(_ list: String...) -> Bool { list.contains { words.contains($0) } }
        // "친구님이 5,000원을 보냈어요"는 받은 돈이다. "회원님이"나 "친구님께"가 있으면 내가 보낸 돈이다.
        let toMe = text.replacingOccurrences(of: #"(회원|고객)님(께|에게|한테)"#, with: "", options: .regularExpression)
        let sentToMe = matches(toMe, #"님이[^\n]*보냈"#) && !matches(toMe, #"(회원|고객)님이|님께|에게|한테"#)
        let out = says("결제", "승인", "출금", "보냈", "사용", "송금", "이체")
        let into = says("입금", "받았") || sentToMe
        let back = has("취소", "환불")
        let charge = says("충전")
        guard !amounts.isEmpty || out || into || back || charge else { return ParsedPayment(amount: nil, kind: .ignored) }

        // 아직 돈이 움직이지 않은 안내. 이미 끝났다는 말이 함께 있으면 확인함으로 보낸다.
        if isPending(text) {
            let done = has("승인", "완료") || matches(text, #"(결제|출금|입금|이체)(했|됐|되었|하였)"#)
            if !done { return ParsedPayment(amount: amounts.first, kind: .ignored) }
            return ParsedPayment(amount: amounts.first, kind: .unknown, merchant: findMerchant(text, accountNames))
        }

        // 광고나 설정 안내에도 "결제"와 금액이 함께 나온다. 돈이 움직였다는 말도 있으면 확인함으로 보낸다.
        if isOffer(text) || isSettingChange(text) {
            guard moved(text) else { return ParsedPayment(amount: amounts.first, kind: .ignored) }
            return ParsedPayment(amount: amounts.first, kind: .unknown, merchant: findMerchant(text, accountNames))
        }

        var result = ParsedPayment(amount: amounts.first, kind: .unknown, merchant: findMerchant(text, accountNames))
        result.isCharge = charge
        result.isChargeCancel = charge && back && !matches(text, #"(결제|승인|사용|이용)[을를]? ?(취소|환불)"#)
        result.amounts = amounts
        result.balance = firstMatch(text, #"(?:잔액|잔여)[^0-9\n]{0,6}([0-9][0-9,]*) ?원"#)
            .flatMap { Int($0.replacingOccurrences(of: ",", with: "")) }
            .flatMap { $0 <= LedgerData.maxAmount ? $0 : nil }
        // 금액이 없거나 서로 다른 금액이 여럿이면 어느 것이 맞는지 알 수 없다.
        guard amounts.count == 1 else { return result }

        if back {
            // "입금 취소"는 환불과 방향이 반대라서 사람이 확인한다.
            result.kind = into && !has("결제", "승인", "사용", "환불") ? .unknown : .cancel
        } else if charge || (says("입금") && says("출금")) {
            result.looksLikeTransfer = true
        } else if into && has("결제", "승인") {
            // 낸 돈인지 받은 돈인지 확실하지 않다.
            return result
        } else if into {
            result.kind = .income
        } else if out {
            result.kind = .expense
            result.isBankMove = !has("결제", "승인", "사용")
            let named = has("카드대금", "카드값", "결제대금") && has("출금", "이체")
            let card = firstMatch(text.replacingOccurrences(of: "체크카드", with: ""), #"([가-힣A-Za-z]{2,}카드)"#)
            if named || (result.isBankMove && card != nil) {
                result.isCardBill = true
                result.merchant = card ?? "카드대금"
            }
        } else if fromWallet {
            // 지갑 알림은 "결제"라는 말 없이 가게와 금액만 올 수 있다.
            result.kind = .expense
            // 지갑은 카드 이름, 가게, 금액 순서로 알린다고 한다.
            let lines = text.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            if lines.count >= 3, findAmounts(lines[1]).isEmpty { result.merchant = String(lines[1].prefix(40)) }
        }
        return result
    }

    // MARK: 말뜻

    /// 돈의 방향을 정할 때 볼 글. "입출금통장"이나 "충전소"처럼 방향과 상관없는 말을 뺀다.
    private static func actionWords(_ text: String) -> String {
        func without(_ pattern: String, _ text: String) -> String {
            text.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
        }
        var base = without(#"입출금|충전 ?(소|기|잔액)|충전금(?= ?(사용|결제|에서|으로))"#, text)
        if matches(text, "결제|승인|사용") { base = without(#"(할인|적립|캐시백|혜택)[을를도]? ?받았"#, base) }
        // 계좌를 가리키는 말을 빼도 방향을 아는 말이 남아 있을 때만 뺀다.
        let short = without(#"(입금|출금) ?(계좌(?! ?이체)|은행|통장)"#, base)
        return matches(short, "결제|승인|출금|보냈|사용|송금|이체|입금|받았") ? short : base
    }

    /// 앞으로 나갈 돈을 미리 알리는 글.
    private static func isPending(_ text: String) -> Bool {
        var rest = text.replacingOccurrences(
            of: #"적립 ?예정|청구 ?할인|결제 ?일시"#, with: " ", options: .regularExpression)
        // 취소는 끝났고 돈만 나중에 돌아온다는 뜻이다.
        if rest.contains("취소") {
            rest = rest.replacingOccurrences(of: #"환불 ?예정"#, with: " ", options: .regularExpression)
        }
        return matches(rest, "예정|요청|청구|결제일|명세서")
            || matches(rest, #"(^|\s)(내일|모레|곧) [^\n]*(돼요|됩니다|진행|빠져나|나가요|나갑니다)"#)
    }

    /// "결제하면 3,000원 드려요"처럼 조건을 걸거나 권하는 글.
    private static func isOffer(_ text: String) -> Bool {
        matches(text, #"(결제|송금|이체|충전|사용|입금|출금)(하면|하시면|하고|하시고|하세요|해 ?보세요| ?시 )"#)
            || matches(text, #"원[^\n]{0,8}(받으세요|받아 ?가세요|받아 ?보세요|(?<!알려)(?<!알려 )(?<!안내)(?<!감사)드(려요|립니다|릴게요))"#)
            || matches(text, #"원 ?이상"#)
    }

    /// 한도나 정기결제 설정이 바뀌었다는 글.
    private static func isSettingChange(_ text: String) -> Bool {
        matches(text, #"한도[^\n]*(변경|상향|하향|증액|감액|조정)"#)
            || matches(text, #"(해지|변경|등록|신청|개설|가입)[이가을를]? ?(됐|되었|했|하였|완료)"#)
    }

    /// 돈이 이미 움직였다는 말.
    private static func moved(_ text: String) -> Bool {
        matches(text, #"승인|잔액|보냈|받았|(결제|출금|입금|이체|송금|충전|취소|환불)[이가을를]? ?(했|됐|되었|하였|완료)"#)
    }

    // MARK: 금액

    /// 결제 금액으로 볼 수 있는 서로 다른 금액들. 잔액, 누적, 할인, 적립 금액은 뺀다.
    private static func findAmounts(_ text: String) -> [Int] {
        var found: [Int] = []
        // 앞에 "만", "천"이 붙은 "1만 5000원"은 잘못 읽지 않도록 건너뛴다.
        let pattern = #"((?:잔액|잔여|누적|한도|할인|적립|캐시백|포인트|수수료)(?: ?금액)?|이번 ?달(?! ?첫)[^0-9\n]*|지난 ?[주달][^0-9\n]*)?[ :]*(?<![0-9,.만천])(?<!만 )(?<!천 )([0-9][0-9,]*) ?원( ?(적립|할인|캐시백|쿠폰))?"#
        for match in all(text, pattern) where match[1] == nil && match[3] == nil {
            guard let digits = match[2]?.replacingOccurrences(of: ",", with: ""), let value = Int(digits),
                  (1...LedgerData.maxAmount).contains(value), !found.contains(value) else { continue }
            found.append(value)
        }
        return found
    }

    // MARK: 가게나 상대방

    private static func findMerchant(_ text: String, _ accountNames: [String]) -> String {
        func clean(_ part: String) -> String {
            part.split(whereSeparator: \.isWhitespace).map(String.init)
                .filter { !isNoise($0, accountNames) }.joined(separator: " ")
                .trimmingCharacters(in: CharacterSet(charactersIn: " ()[]<>·,:-.!"))
        }
        for pattern in [#"([^\n]+?)에서 *(?:총 *)?[0-9]"#, #"([^\s]+)님(?:이|에게|께|한테|으로부터)"#, #"([^\s]+)(?:에게|한테)"#] {
            if let part = firstMatch(text, pattern) {
                let name = clean(part)
                if !name.isEmpty { return String(name.prefix(40)) }
            }
        }
        let withoutMoney = text.replacingOccurrences(
            of: #"\([^()\n]*(예정|할인|적립|사용)[^()\n]*\)|[0-9][0-9,]* ?원[가-힣]?"#, with: " ", options: .regularExpression)
        for line in withoutMoney.components(separatedBy: CharacterSet(charactersIn: "\n|/")) {
            let name = clean(line)
            if !name.isEmpty { return String(name.prefix(40)) }
        }
        return ""
    }

    private static let actions = ["결제", "승인", "출금", "입금", "입출금", "취소", "환불", "송금", "이체", "자동이체",
                                  "보냈", "받았", "사용", "잔액", "잔여", "누적", "한도", "일시불", "할부", "충전", "적립", "할인", "예정"]
    private static let fillers: Set<String> = [
        "완료", "완료!", "알림", "총", "체크", "신용", "금액", "이용", "계좌", "내", "남은", "Web발신", "돈", "안내", "부분취소", "님", "포인트", "Apple", "Pay", "상품권"]

    /// 가게 이름이 될 수 없는 낱말.
    private static func isNoise(_ token: String, _ accountNames: [String]) -> Bool {
        let word = token.trimmingCharacters(in: CharacterSet(charactersIn: "()[]<>·,:-.!"))
        guard word.contains(where: \.isLetter) else { return true }
        if fillers.contains(word) || word.contains("*") { return true }
        if actions.contains(where: { word.hasPrefix($0) }) { return true }
        if accountNames.contains(where: { word == $0 }) { return true }
        return matches(word, #"^[0-9]+(개월|월|일|시|분)$"#)
            || matches(word, #"^[가-힣A-Za-z]*(카드|은행|뱅크|페이|통장)([(\[]?[0-9*]*[)\]]?)(승인|결제|로|으로|에서)?$"#)
    }

    // MARK: 글자 찾기

    private static func all(_ text: String, _ pattern: String) -> [[String?]] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { match in
            (0..<match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } }
        }
    }

    private static func firstMatch(_ text: String, _ pattern: String) -> String? { all(text, pattern).first?[1] }
    private static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }
}
