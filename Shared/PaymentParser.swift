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
    /// 충전이라는 말이 있지만 통장으로 들어온 돈.
    var isIncoming = false
    /// 충전했다는 말인지 다른 것을 결제했다는 말인지 확실하지 않다.
    var isUnsureCharge = false
    /// 결제한 돈의 일부만 돌려받음.
    var isPartial = false
    /// 내역에 보일 자세한 종류.
    var type: EntryType?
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

    /// 금액을 읽은 알림에서 계좌번호나 카드번호처럼 긴 번호를 가린다. 통장을 구별하는 끝 네 자리와 금액은 남긴다.
    static func maskedAccounts(_ text: String) -> String {
        text.replacingOccurrences(
            of: #"(?<![0-9])(?!20[0-9]{2}-[01][0-9]-)[0-9*]{2,6}(-[0-9*]{2,8}){2,3}(?![0-9])|(?<![0-9])[0-9]{4}( [0-9*]{4}){3}(?![0-9])|(?<![0-9,.₩￦])[0-9]{5,}(?![0-9,.]| ?(원|KRW))"#,
            with: "••••", options: .regularExpression)
    }

    static func parse(_ raw: String, accountNames: [String] = [], fromWallet: Bool = false) -> ParsedPayment {
        // "₩5,500"과 "1만 5천원"도 "5,500원"처럼 읽는다.
        let all = spelledOut(raw.precomposedStringWithCanonicalMapping.replacingOccurrences(
            of: #"(?:₩|￦|KRW) ?([0-9][0-9,]*)(?:\.00)?"#, with: "$1원", options: .regularExpression)
            .replacingOccurrences(of: #"([0-9])(?:\.00)? ?KRW"#, with: "$1원", options: .regularExpression))
        let ignored = ParsedPayment(amount: nil, kind: .ignored)

        if matches(all, #"\(광고\)|\[광고\]|실패|거절|거부|한도 ?초과|잔액 ?부족"#)
            || matches(all, #"(결제|승인|출금|이체|송금|입금|납부)[^\n]{0,10}(않았|못했|못 했|안 ?됐|안 ?되었)"#) { return ignored }

        // 인증번호 알림에도 "결제"나 "이체"가 들어 있을 수 있다. 어떤 경우에도 기록하지 않는다.
        if matches(all, "인증 ?번호|인증 ?코드|본인 ?확인|보안 ?코드|비밀번호|OTP") { return ignored }

        // "결제 완료! 다음에 결제하면 할인"처럼 뒤에 붙은 안내는 떼고 읽는다.
        let (main, doubtful) = withoutSideNotes(withoutAsides(all))
        // "취소 불가"는 취소했다는 말이 아니다.
        let text = main.replacingOccurrences(of: noCancel, with: " ", options: .regularExpression)
        func has(_ words: String...) -> Bool { words.contains { text.contains($0) } }

        let amounts = findAmounts(text)
        let words = actionWords(text)
        func says(_ pattern: String) -> Bool { matches(words, pattern) }
        // "친구님이 5,000원을 보냈어요"는 받은 돈이다. "회원님이"나 "친구님께"가 있으면 내가 보낸 돈이다.
        let toMe = text.replacingOccurrences(of: #"(회원|고객)님(께|에게|한테)"#, with: "", options: .regularExpression)
        let sentToMe = matches(toMe, #"님이[^\n]*(보냈|송금)"#) && !matches(toMe, #"(회원|고객)님이|님께|에게|한테"#)
        let store = says("결제|승인|사용|일시불|할부|구매 ?(완료|했)|이용 ?(금액|액|완료|했)|썼")
        let back = has("취소", "환불")
        let charge = says("충전")
        var out = store || says("출금|인출|보냈|보냄|송금|이체|납부|빠져나갔|나갔")
        var into = says("입금|받았|받음|들어왔|들어옴") || sentToMe
        var merchant = findMerchant(text, accountNames)
        var betweenMine = false

        // "내 통장 → 홍길동"은 보낸 돈, "홍길동 → 내 통장"은 받은 돈이다.
        if !store, !back, out || into, let (from, to) = arrow(text, accountNames) {
            if from.isEmpty != to.isEmpty {
                out = from.isEmpty
                into = !out
                merchant = from + to
            } else if from.isEmpty { betweenMine = true }
        }
        // 다른 말이 없으면 금액 앞의 +, - 로 방향을 안다.
        if !out && !into && !back && !charge {
            into = matches(text, #"\+ ?[0-9][0-9,]* ?원"#)
            out = !into && matches(text, #"(^|\s)[-−–] ?[0-9][0-9,]* ?원"#)
        }
        guard !amounts.isEmpty || out || into || back || charge else { return ignored }
        // "카드 사용 패턴을 분석했어요"처럼 숫자도 없고 돈이 오갔다는 말도 없는 소식.
        if amounts.isEmpty, !matches(text, "[0-9]|결제|승인|출금|입금|이체|송금|취소|환불|보냈|충전") { return ignored }

        if isNews(text, amounts) { return ignored }

        // "출금 가능 금액 50,000원"처럼 얼마 남았는지만 알리는 글.
        if isHelp(text), !moved(text) { return ignored }

        func unsure() -> ParsedPayment { ParsedPayment(amount: amounts.first, kind: .unknown, merchant: merchant) }
        // 아직 돈이 움직이지 않은 안내. 이미 끝났다는 말이 함께 있으면 확인함으로 보낸다.
        if isPending(text) {
            let done = has("승인", "완료") || matches(text, #"(결제|출금|입금|이체)(했|됐|되었|하였)"#)
            return done ? unsure() : ParsedPayment(amount: amounts.first, kind: .ignored)
        }
        // 광고나 설정 안내에도 "결제"와 금액이 함께 나온다. 돈이 움직였다는 말도 있으면 확인함으로 보낸다.
        if isOffer(text) || isSettingChange(text) {
            return moved(text) ? unsure() : ParsedPayment(amount: amounts.first, kind: .ignored)
        }
        if !out && !into && !back && !charge,
           matches(text, "이벤트|쿠폰|혜택|특가|시세|환율|목표가|주가|상승|하락|추천") { return ignored }

        var result = unsure()
        result.isCharge = charge
        result.isIncoming = charge && into && !out
        // "교통카드 충전 10,000원 결제 완료"는 상품권으로 교통카드를 충전한 것일 수 있다.
        result.isUnsureCharge = charge && (doubtful || matches(text, #"결제[이가을를]? ?(완료|했|됐|되었)|승인"#)
            && !matches(text, #"충전[이을를]? ?(완료|했|됐|되었|하였)"#))
        result.isChargeCancel = charge && back && !matches(text, #"(결제|승인|사용|이용)[을를]? ?(취소|환불)"#)
        result.isPartial = matches(text, #"(부분|일부) ?(결제 ?|승인 ?)?(취소|환불)"#)
        result.amounts = amounts
        result.balance = firstMatch(text, #"(?:잔액|잔여)[^0-9\n]{0,6}([0-9][0-9,]*) ?원"#).flatMap(number)
            .flatMap { $0 <= LedgerData.maxAmount ? $0 : nil }
        if doubtful { return result }
        // 금액이 여럿이면 "결제금액 13,000원"처럼 무엇인지 적힌 하나를 고른다. 그래도 모르면 사람이 고른다.
        if amounts.count > 1, !charge, let named = namedAmount(text) { result.amount = named }
        else if amounts.count != 1 { return result }

        if back {
            // "입금 취소"는 환불과 방향이 반대라서 사람이 확인한다.
            guard !into || store || has("환불") else { return result }
            result.kind = .cancel
            result.type = !has("취소") ? .refund : !store && says("송금|이체|출금|보냈") ? .moveCancel : .cancel
        } else if charge || betweenMine || (says("입금") && says("출금")) {
            result.looksLikeTransfer = true
        } else if into && (has("결제", "승인") || says("사용|일시불") || (!sentToMe && says("출금|인출|납부|빠져나갔"))) {
            // 낸 돈인지 받은 돈인지 확실하지 않다.
            return result
        } else if into {
            // "오늘은 이자 받는 날!" 같은 제목이 보낸 사람 이름이 되지 않게 한다.
            if text.contains("이자"), !sentToMe { result.merchant = "이자" }
            result.kind = .income
            result.type = has("이자") ? .interest : has("캐시백", "적립금") ? .cashback
                : sentToMe || has("송금", "보냈", "받았") ? .received : .deposit
        } else if out {
            result.kind = .expense
            result.isBankMove = !store && says("출금|인출|보냈|보냄|송금|이체|납부|나갔")
            result.type = matches(text, "자동 ?(이체|납부)|정기 ?이체") ? .autopay
                : !result.isBankMove ? .payment
                : says("인출") || has("ATM", "현금") ? .cash
                : says("송금|이체|보냈|보냄") ? .sent : says("납부") ? .autopay : .withdrawal
            let named = matches(text, "카드 ?대금|카드 ?값|결제 ?대금")
            let card = firstMatch(text.replacingOccurrences(of: "체크카드", with: ""), #"([가-힣A-Za-z]{2,}카드)"#)
            // 가게 이름이 따로 있으면 체크카드로 결제해 통장에서 빠진 것이다.
            let bill = result.isBankMove && card != nil && (merchant.isEmpty || merchant == card)
            if named || bill {
                result.isCardBill = true
                result.isBankMove = true
                result.type = .cardBill
                result.merchant = card ?? "카드대금"
            }
        } else if fromWallet {
            // 지갑 알림은 "결제"라는 말 없이 가게와 금액만 올 수 있다.
            result.kind = .expense
            result.type = .payment
            // 지갑은 카드 이름, 가게, 금액 순서로 알린다고 한다.
            let lines = text.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            if lines.count >= 3, findAmounts(lines[1]).isEmpty { result.merchant = String(lines[1].prefix(40)) }
        }
        return result
    }

    // MARK: 글 다듬기

    private static func number(_ text: String) -> Int? { Int(text.replacingOccurrences(of: ",", with: "")) }

    /// "1만 5천원", "3만 2,000원"을 "15000원", "32000원"으로 바꾼다.
    private static func spelledOut(_ text: String) -> String {
        let pattern = #"(?<![0-9,.])(?:([0-9][0-9,]{0,6})억 ?)?(?:([0-9][0-9,]{0,6})만 ?)?(?:([0-9])천 ?)?([0-9][0-9,]{0,6})? ?원"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        var result = text
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            let parts = (1...4).map { Range(match.range(at: $0), in: text).flatMap { number(String(text[$0])) } }
            guard parts[0] != nil || parts[1] != nil || parts[2] != nil, let range = Range(match.range, in: result) else { continue }
            let value = zip(parts, [100_000_000, 10_000, 1_000, 1]).reduce(0) { $0 + ($1.0 ?? 0) * $1.1 }
            result.replaceSubrange(range, with: "\(value)원")
        }
        return result
    }

    /// 돈이 움직였다는 문장이 따로 있으면 광고, 예정, 문의 안내 문장을 뺀다.
    /// 끝났다는 말이 확실하지 않으면 doubtful 로 알려 사람이 확인하게 한다.
    private static func withoutSideNotes(_ text: String) -> (text: String, doubtful: Bool) {
        let parts = text.replacingOccurrences(of: #"([.!?])\s+"#, with: "$1\n", options: .regularExpression)
            .components(separatedBy: "\n")
        let kept = parts.filter { !(isPending($0) || isOffer($0) || isSettingChange($0) || isHelp($0)) }
        guard kept.count < parts.count else { return (text, false) }
        let rest = kept.joined(separator: "\n")
        guard !findAmounts(rest).isEmpty else { return (text, false) }
        // "출금 예정 안내"나 "정기결제 등록 완료" 제목 아래의 금액은 아직 나가지 않은 돈일 수 있다.
        if let amount = parts.firstIndex(where: { !findAmounts($0).isEmpty }),
           parts[..<amount].contains(where: { isPending($0) || isSettingChange($0) }),
           !matches(rest, #"(결제|출금|입금|이체|송금|납부)[이가을를]? ?(했|됐|되었|하였|완료)"#) { return (rest, true) }
        if moved(rest) || kept.count + parts.filter(isHelp).count == parts.count { return (rest, false) }
        return matches(actionWords(rest), "결제|출금|입금|이체|송금") ? (rest, true) : (text, false)
    }

    private static let noCancel =
        #"(취소|환불)([ ·/,및]*(취소|환불))?([은는이가을를]|시)? ?(불가|가능|수수료|규정|정책|문의|안 ?(됩|돼|되)|할 수 (없|있)|(되|하)지 ?않)[^\n]*"#

    /// "(최대 5% 적립)"이나 "문의:1588-0000"처럼 결제 옆에 덧붙인 말을 뺀다. 빼고도 결제로 읽힐 때만 뺀다.
    private static func withoutAsides(_ text: String) -> String {
        var rest = text.replacingOccurrences(
            of: #"(고객센터|문의)[ :：]*(전화)?[ :：]*[0-9][0-9-]{3,}"#, with: " ", options: .regularExpression)
        for aside in all(text, #"\([^()\n]*\)"#).compactMap({ $0[0] })
        where isOffer(aside) || isHelp(aside) || matches(aside, noCancel) {
            rest = rest.replacingOccurrences(of: aside, with: " ")
        }
        let paid = matches(rest, "결제|승인|일시불|할부|출금|입금|이체|송금|사용") && !findAmounts(rest).isEmpty
        return paid ? rest : text
    }

    /// 양쪽이 모두 있는 "보낸 쪽 → 받은 쪽". 내 통장 쪽은 빈 글자로 돌려준다.
    private static func arrow(_ text: String, _ accountNames: [String]) -> (from: String, to: String)? {
        // 정규식 하나로 찾으면 긴 글에서 몇 초씩 걸려서, 화살표로 나눈 뒤 양쪽을 본다.
        let marked = text.replacingOccurrences(of: #"\s*(?:→|➔|➜|⇒|->)\s*"#, with: "→", options: .regularExpression)
        for line in marked.components(separatedBy: "\n") {
            let parts = line.components(separatedBy: "→")
            for (left, right) in zip(parts, parts.dropFirst()) {
                let from = left.components(separatedBy: ">").last ?? "", to = right.components(separatedBy: ">")[0]
                if matches(from, "[가-힣A-Za-z]"), matches(to, "[가-힣A-Za-z]") {
                    return (side(from, accountNames), side(to, accountNames))
                }
            }
        }
        return nil
    }

    /// 화살표 한쪽의 이름. 등록하지 않은 은행은 남의 것일 수 있으므로 내 통장으로 보지 않는다.
    private static func side(_ text: String, _ accountNames: [String]) -> String {
        let name = findMerchant(text, accountNames)
        guard name.isEmpty, !text.contains("통장"), !text.contains("내 계좌") else { return name }
        return text.split(whereSeparator: \.isWhitespace)
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "()[]<>·,:-.!")) }
            .first { word in
                matches(word, #"^[가-힣A-Za-z]+(은행|뱅크|페이|카드)$"#) && !accountNames.contains { !$0.isEmpty && word.hasPrefix($0) }
            } ?? ""
    }

    // MARK: 말뜻

    /// 돈의 방향을 정할 때 볼 글. "입출금통장"이나 "충전소"처럼 방향과 상관없는 말을 뺀다.
    private static func actionWords(_ text: String) -> String {
        func without(_ pattern: String, _ text: String) -> String {
            text.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
        }
        var base = without(#"입출금|충전 ?(소|기|잔액)|충전금(?= ?(사용|결제|에서|으로))"#, text)
        if matches(text, "결제|승인|사용|일시불|출금|이체") {
            base = without(#"(할인|적립|캐시백|혜택|포인트|쿠폰|스탬프)[을를도]? ?(받았|받음)"#, base)
        }
        // 계좌를 가리키는 말을 빼도 방향을 아는 말이 남아 있을 때만 뺀다.
        let short = without(#"(입금|출금) ?(계좌(?! ?이체)|은행|통장|가능[^\n]*)"#, base)
        return matches(short, "결제|승인|출금|보냈|사용|송금|이체|입금|받았|인출|납부") ? short : base
    }

    /// 앞으로 나갈 돈을 미리 알리는 글.
    private static func isPending(_ text: String) -> Bool {
        var rest = text.replacingOccurrences(
            of: #"적립 ?예정|청구 ?할인|결제 ?일시"#, with: " ", options: .regularExpression)
        // 취소는 끝났고 돈만 나중에 돌아온다는 뜻이다.
        if rest.contains("취소") {
            rest = rest.replacingOccurrences(of: #"환불 ?예정"#, with: " ", options: .regularExpression)
        }
        return matches(rest, #"예정|요청|청구|결제일|명세서|(결제|승인|입금|이체|송금) ?(대기|확인 ?중|진행 ?중)|(입금|결제|납부|송금|이체)해 ?주세요|미납|연체"#)
            || matches(rest, #"(^|\s)(내일|모레|곧) [^\n]*(돼요|됩니다|진행|빠져나|나가요|나갑니다)"#)
    }

    /// "결제하면 3,000원 드려요"처럼 조건을 걸거나 권하는 글.
    private static func isOffer(_ text: String) -> Bool {
        matches(text, #"(결제|송금|이체|충전|사용|입금|출금|구매|이용|가입|초대|신청)(하면|하시면|하고|하시고|하세요|해 ?보세요| ?시 )"#)
            || matches(text, #"원[^\n]{0,8}(받으세요|받아 ?가세요|받아 ?보세요|(?<!알려)(?<!알려 )(?<!안내)(?<!감사)드(려요|립니다|릴게요))"#)
            || matches(text, #"원 ?이상|최대 ?[0-9]|원[^\n]{0,8}(받기|받으러)"#)
    }

    /// 제목은 "카드 결제"여도 복권, 보상, 혜택, 소비 분석만 알리는 글. 끝난 거래나 읽지 못한 금액이 있으면 소식으로 보지 않는다.
    private static func isNews(_ text: String, _ amounts: [Int]) -> Bool {
        if matches(text, #"(결제|승인|출금|입금|이체|송금|취소|환불)[이가을를]? ?(했|됐|되었|하였|완료)"#) { return false }
        if matches(text, #"쓴 카테고리|(소비|지출) ?(분석|카테고리|리포트)"#) { return true }
        guard amounts.isEmpty, matches(text, "복권|보상|미션|응모|혜택|쿠폰|할인") else { return false }
        let rest = text.replacingOccurrences(
            of: #"[0-9][0-9,]* ?원 ?(중복 ?)?(할인|적립|캐시백|쿠폰)"#, with: " ", options: .regularExpression)
        return !matches(rest, "[0-9]{3,}|[0-9],[0-9]{3}")
    }

    /// 알림 끝에 붙는 문의나 취소 방법 안내.
    private static func isHelp(_ text: String) -> Bool {
        matches(text, noCancel) || matches(text, #"취소(하려면|하시려면|를 원|는 )|문의|고객센터|본인이 아니|본인 거래가 아니|(출금|이체|송금|결제|사용|이용) ?가능 ?(금액|액|한도)"#)
    }

    /// 한도나 정기결제 설정이 바뀌었다는 글.
    private static func isSettingChange(_ text: String) -> Bool {
        matches(text, #"한도[^\n]*(변경|상향|하향|증액|감액|조정)"#)
            || matches(text, #"(해지|변경|등록|신청|개설|가입)[이가을를]? ?(됐|되었|했|하였|완료)"#)
    }

    /// 돈이 이미 움직였다는 말.
    private static func moved(_ text: String) -> Bool {
        matches(text, #"승인|잔액|보냈|받았|나갔|들어왔|썼|(결제|출금|입금|이체|송금|충전|취소|환불|인출|납부|구매|사용)[이가을를]? ?(했|됐|되었|하였|완료)"#)
    }

    // MARK: 금액

    /// 결제 금액으로 볼 수 있는 서로 다른 금액들. 잔액, 누적, 할인, 적립 금액은 뺀다.
    private static func findAmounts(_ text: String) -> [Int] {
        let found = amounts(in: text)
        guard found.isEmpty else { return found }
        // "주문 18,000원 결제 완료"처럼 다른 금액이 없으면 그것이 낸 돈이다.
        var rest = text
        if matches(text, #"결제|승인"#) { rest = rest.replacingOccurrences(of: "주문", with: " ") }
        // "이번 달 관리비 150,000원 출금"은 낸 돈이고, "이번 달 사용금액"은 지금까지 쓴 돈이다.
        if matches(text, "출금|이체|납부"), !matches(text, "누적|합계|총|금액|동안|까지|대비|보다|평균|썼|쓴|사용|이용|예산") {
            rest = rest.replacingOccurrences(of: #"(이번|지난) ?달"#, with: " ", options: .regularExpression)
        }
        return rest == text ? [] : amounts(in: rest)
    }

    private static func amounts(in text: String) -> [Int] {
        var text = text
        // "캐시백 1,200원 입금"은 통장에 들어온 돈이다.
        if matches(text, #"(캐시백|적립금)[^\n]{0,20}(입금|들어왔)"#) {
            text = text.replacingOccurrences(of: "캐시백|적립금", with: " ", options: .regularExpression)
        }
        var found: [Int] = []
        let pattern = #"((?:잔액|잔여|보유|누적|한도|할인|적립|캐시백|포인트|수수료|정가|원가|주문|가능|최대|최소)(?: ?금액)?[은이]?|이번 ?달(?! ?첫)[^0-9\n]*|지난 ?[주달][^0-9\n]*)?[ :]*(?<![0-9,.])(?<![0-9][eE])([0-9][0-9,]*) ?원( ?(적립|할인|캐시백|쿠폰))?"#
        for match in all(text, pattern) where match[1] == nil && match[3] == nil {
            guard let value = match[2].flatMap(number), (1...LedgerData.maxAmount).contains(value), !found.contains(value) else { continue }
            found.append(value)
        }
        return found
    }

    /// 여러 금액 가운데 "결제금액 13,000원"이나 "13,000원 결제"처럼 무엇인지 적힌 하나.
    private static func namedAmount(_ text: String) -> Int? {
        let action = "(?:결제|승인|출금|입금|이체|송금|사용|이용|취소|환불|인출|납부)"
        for pattern in ["(?<!예정 )" + action + #" ?(?:금액|액)[ :]*([0-9][0-9,]*) ?원"#, #"(?<![0-9,.])([0-9][0-9,]*) ?원[을이]? ?"# + action] {
            let found = Set(all(text, pattern).compactMap { $0[1].flatMap(number) })
                .filter { (1...LedgerData.maxAmount).contains($0) }
            if found.count == 1 { return found.first }
            if found.count > 1 { return nil }
        }
        return nil
    }

    // MARK: 가게나 상대방

    private static func findMerchant(_ text: String, _ accountNames: [String]) -> String {
        func clean(_ part: String) -> String {
            part.split(whereSeparator: \.isWhitespace).map(String.init)
                .filter { !isNoise($0, accountNames) }.joined(separator: " ")
                .trimmingCharacters(in: CharacterSet(charactersIn: " ()[]<>·,:-.!+−–"))
        }
        // 무엇인지 적혀 있으면 그것이 가장 확실하다.
        for pattern in [#"(?:가맹점명?|사용처|이용처|결제처|받는 ?(?:분|사람)|보낸 ?(?:분|사람)|입금자명?|적요|거래처|내용)\s*[:：]\s*([^\n|,]+)"#,
                        #"([^\n]+?)에서 *(?:총 *)?[0-9]"#, #"([^\s]+)님(?:이|에게|께|한테|으로부터)"#, #"([^\s]+)(?:에게|한테)"#] {
            for match in all(text, pattern) {
                let name = clean(match[1] ?? "")
                if !name.isEmpty { return String(name.prefix(40)) }
            }
        }
        var withoutMoney = text.replacingOccurrences(
            of: #"\([^()\n]*(예정|할인|적립|사용)[^()\n]*\)|이번 ?달 첫|(?:USD|JPY|EUR|CNY|GBP|US\$|\$|¥|€) ?[0-9][0-9,.]*|[0-9][0-9,]* ?원[가-힣]?"#, with: " ", options: .regularExpression)
        // "우리동네카드_체크 · 가게"의 앞쪽은 낸 카드다.
        withoutMoney = withoutMoney.replacingOccurrences(
            of: #"(?m)^[^\n·|]*카드[^\n·|]* · (?=[^\n]*[가-힣A-Za-z])"#, with: "", options: .regularExpression)
        // 제목의 "여행 통장💜 (1234)"나 내 통장 이름은 가게가 아니다.
        withoutMoney = withoutMoney.replacingOccurrences(
            of: #"(?m)^[^\n|(]*\([0-9*]{3,}\) *$"#, with: " ", options: .regularExpression)
        for name in accountNames where name.contains(" ") || name.contains("통장") {
            let letters = name.filter { !$0.isWhitespace }.map { NSRegularExpression.escapedPattern(for: String($0)) }
            guard letters.count >= 2 else { continue }
            withoutMoney = withoutMoney.replacingOccurrences(
                of: "(?<![가-힣A-Za-z0-9])" + letters.joined(separator: " ?") + "(?![가-힣A-Za-z])", with: " ", options: .regularExpression)
        }
        for line in withoutMoney.components(separatedBy: CharacterSet(charactersIn: "\n|/")) {
            let name = clean(line)
            if !name.isEmpty { return String(name.prefix(40)) }
        }
        return ""
    }

    private static let actions = ["결제", "승인", "출금", "입금", "입출금", "취소", "환불", "송금", "이체", "자동이체", "자동납부", "정기결제", "정기이체",
                                  "보냈", "보냄", "받았", "받음", "들어왔", "나갔", "빠져나갔", "사용", "잔액", "잔여", "누적", "한도", "일시불", "할부",
                                  "충전", "적립", "할인", "예정", "인출", "납부", "구매", "해외결제", "해외승인", "알려드", "안내", "감사", "부분취소", "일부취소"]
    private static let fillers: Set<String> = [
        "완료", "완료!", "알림", "정가", "원가", "총", "체크", "신용", "금액", "이용", "이용금액", "계좌", "내", "내통장", "남은", "Web발신", "국외발신", "돈", "님", "포인트",
        "Apple", "Pay", "상품권", "회원", "고객", "회원님", "고객님", "해외", "국내", "ATM", "현금", "USD", "JPY", "EUR", "CNY", "거래", "내역", "부분", "일부", "썼어요", "캐시백",
        "됐어요", "됐습니다", "되었습니다", "했어요", "했습니다", "정상", "처리"]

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
