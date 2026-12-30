import Foundation

/// 가게 이름으로 분류를 고른다. 인터넷을 쓰지 않고 아이폰 안에서만 처리한다.
extension LedgerData {
    /// 1. 같은 가게에 직접 고른 분류  2. 분류에 적어 둔 단어  3. 같은 가게(지점이 달라도)의 지난 분류  4. 흔한 가게 이름
    func suggestedCategory(for merchant: String) -> UUID? {
        let name = Self.plain(merchant)
        guard !name.isEmpty else { return nil }
        if let id = rememberedCategory(for: merchant, pickedOnly: true) { return id }
        let listed = categories.flatMap { category in category.words.map { (word: Self.plain($0), id: category.id) } }
        if let found = listed.filter({ name.contains($0.word) }).max(by: { $0.word.count < $1.word.count }) { return found.id }
        if let id = rememberedCategory(for: merchant) { return id }

        var best: (length: Int, names: [String])?
        for topic in Self.topics {
            for word in topic.words where word.count > (best?.length ?? 0) && name.contains(word) {
                best = (word.count, topic.names)
            }
        }
        for wanted in best?.names ?? [] {
            if let category = categories.first(where: { $0.name.contains(wanted) }) { return category.id }
        }
        return nil
    }

    /// 같은 가게에서 마지막으로 쓴 분류. "동네카페 역삼점"과 "동네카페 강남점"은 같은 가게로 본다.
    func rememberedCategory(for merchant: String, pickedOnly: Bool = false) -> UUID? {
        let name = Self.plain(merchant), brand = Self.brand(merchant)
        guard !name.isEmpty else { return nil }
        let known = Set(categories.map(\.id))
        let used = entries.filter { entry in
            entry.categoryID.map(known.contains) == true && (!pickedOnly || entry.picked == true)
        }
        return (used.filter { Self.plain($0.merchant) == name }.max { $0.date < $1.date }
            ?? used.filter { Self.brand($0.merchant) == brand }.max { $0.date < $1.date })?.categoryID
    }

    private static func plain(_ text: String) -> String {
        text.lowercased().filter { !$0.isWhitespace }
    }

    /// 지점 이름을 뺀 가게 이름.
    private static func brand(_ text: String) -> String {
        let bare = text.replacingOccurrences(of: #"\([^)]*\)|㈜|주식회사"#, with: " ", options: .regularExpression)
        var words = bare.split(whereSeparator: \.isWhitespace).map(String.init)
        if words.count > 1, let last = words.last, last.hasSuffix("점") { words.removeLast() }
        return plain(words.joined())
    }

    /// 분류 이름에 names 중 하나가 들어 있으면 그 분류로 넣는다. 앞에 적은 이름을 먼저 찾는다.
    private static let topics: [(names: [String], words: [String])] = [
        (["카페", "커피", "간식", "식비", "음식"], [
            "카페", "커피", "coffee", "cafe", "스타벅스", "투썸", "이디야", "메가엠지씨", "메가mgc", "컴포즈", "빽다방", "할리스", "폴바셋",
            "공차", "베이커리", "제과", "빵집", "파리바게뜨", "파리바게트", "뚜레쥬르", "던킨", "배스킨", "설빙", "아이스크림", "디저트", "도넛"]),
        (["식비", "음식", "식사", "외식"], [
            "식당", "김밥", "분식", "치킨", "피자", "버거", "맥도날드", "롯데리아", "맘스터치", "써브웨이", "서브웨이", "국밥", "국수", "칼국수", "냉면",
            "라멘", "우동", "초밥", "스시", "돈까스", "돈카츠", "떡볶이", "족발", "보쌈", "갈비", "고기", "삼겹", "곱창", "한식", "중식", "일식",
            "짜장", "반점", "마라탕", "찌개", "해장국", "샐러드", "샌드위치", "도시락", "반찬", "떡집", "정육", "수산", "푸드", "배달의민족", "배민",
            "우아한형제들", "요기요", "쿠팡이츠", "포차", "주점", "호프", "구내식당", "학생식당", "학식", "편의점", "gs25", "지에스25", "세븐일레븐",
            "이마트24", "미니스톱", "씨유"]),
        (["생활", "마트", "장보기", "식비"], [
            "마트", "슈퍼", "이마트", "홈플러스", "롯데마트", "코스트코", "트레이더스", "하나로", "시장", "다이소", "올리브영", "세탁", "미용실", "헤어",
            "이발", "통신", "인터넷요금", "전기요금", "한국전력", "도시가스", "수도요금", "관리비", "보험", "생활용품"]),
        (["교통", "차량", "자동차"], [
            "택시", "버스", "지하철", "교통", "티머니", "캐시비", "코레일", "철도", "ktx", "srt", "고속도로", "하이패스", "톨게이트", "주유", "주차",
            "충전소", "오일", "쏘카", "그린카", "따릉이", "킥보드", "항공"]),
        (["여가", "문화", "취미", "놀이"], [
            "영화", "시네마", "cgv", "메가박스", "롯데시네마", "노래방", "노래연습장", "코인노래", "pc방", "피시방", "볼링", "당구", "게임", "스팀", "steam",
            "넥슨", "넷플릭스", "netflix", "유튜브", "youtube", "티빙", "웨이브", "디즈니", "멜론", "지니뮤직", "스포티파이", "공연", "티켓", "인터파크",
            "박물관", "미술관", "헬스", "휘트니스", "피트니스", "수영", "테니스", "숙박", "호텔", "야놀자", "여기어때", "놀이공원"]),
        (["쇼핑", "의류", "생활"], [
            "쿠팡", "11번가", "지마켓", "옥션", "네이버페이", "스마트스토어", "무신사", "지그재그", "에이블리", "유니클로", "자라", "나이키", "아디다스", "신발",
            "의류", "옷가게", "백화점", "아울렛", "온라인몰", "쇼핑", "알리익스프레스", "아마존", "amazon", "가전", "하이마트", "전자랜드"]),
        (["의료", "건강", "병원"], ["병원", "의원", "치과", "약국", "한의원", "내과", "외과", "안과", "피부과", "이비인후과", "정형외과", "메디컬", "안경"]),
        (["교육", "공부", "학습"], ["서점", "문고", "교보", "알라딘", "예스24", "yes24", "학원", "대학교", "독서실", "스터디", "문구", "인쇄", "복사", "강의", "수강", "등록금"]),
    ]
}

extension SpendCategory {
    /// 이 분류로 넣을 단어들.
    var words: [String] {
        (keywords ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}
