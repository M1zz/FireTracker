import Foundation

// Errors surfaced to the UI as Korean status messages.
enum PriceError: LocalizedError {
    case badURL
    case http(Int)
    case decode
    case empty
    case missingKey(String)
    case message(String)

    var errorDescription: String? {
        switch self {
        case .badURL:            return String(localized: "잘못된 요청 주소")
        case .http(let c):       return String(localized: "서버 오류 (HTTP \(c))")
        case .decode:            return String(localized: "응답을 해석할 수 없습니다")
        case .empty:             return String(localized: "결과가 없습니다")
        case .missingKey(let k): return String(localized: "\(k) API 키가 필요합니다 (설정 탭에서 입력)")
        case .message(let m):    return m
        }
    }
}

// Stateless network layer for live asset valuation. `autoValue` 와 배당은 표기 통화
// (Currency.current)로 바꾼 값을 돌려주므로 호출부는 그대로 `Asset.amount` 에 넣는다.
// 시장이 주는 값(원 · 달러)에 환율을 곱하는 곳은 `inDisplay` 하나뿐이고, 환율을 못 받으면
// 값을 내지 않고 실패한다 — 틀린 숫자를 보여 주느니 직접 입력으로 남긴다.
enum PriceService {

    // 앱 내장 Finnhub 키(미국 주식). 설정에 사용자가 따로 키를 넣지 않아도
    // 미국 주식 시세가 바로 동작하도록 기본 제공한다.
    // ⚠️ 공개 저장소에 노출됨 — 도용·차단 시 finnhub.io에서 재발급할 것.
    static let defaultFinnhubKey = "d8lbq1pr01qtamgtumogd8lbq1pr01qtamgtump0"

    // Unified dispatch used by the asset editor: given a holding's definition,
    // returns its current value and the per-unit price, both in the display currency.
    static func autoValue(assetClass: AssetClass,
                          symbol: String,
                          name: String,
                          quantity: Double,
                          currency: String,
                          date: Date,
                          finnhubKey: String,
                          kisAppKey: String,
                          kisAppSecret: String,
                          dataGoKey: String) async throws -> (amount: Double, unit: Double) {
        switch assetClass {
        case .crypto:
            let unit = try await inDisplay(cryptoUnitKRW(symbol: symbol), from: "KRW")
            return (unit * quantity, unit)
        case .stocks, .fund:
            // 주식·ETF: 미국=Finnhub, 국내=Yahoo(키 불필요).
            let unit = currency == "USD"
                ? try await inDisplay(usStockUnitUSD(symbol: symbol, finnhubKey: finnhubKey), from: "USD")
                : try await inDisplay(yahooKRStock(code: symbol).price, from: "KRW")
            return (unit * quantity, unit)
        case .realEstate:
            let value = try await inDisplay(
                apartmentKRW(lawdCd: symbol, aptName: name, date: date, serviceKey: dataGoKey), from: "KRW")
            return (value, value)
        default:
            throw PriceError.message(String(localized: "이 자산 종류는 자동 시세를 지원하지 않습니다"))
        }
    }

    private static func json(_ url: URL, headers: [String: String] = [:]) async throws -> Any {
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw PriceError.http(http.statusCode)
        }
        return try JSONSerialization.jsonObject(with: data)
    }

    // MARK: - 암호화폐 (업비트, 인증 불필요)
    // symbol: "BTC" → market "KRW-BTC". Returns KRW price per coin.
    static func cryptoUnitKRW(symbol: String) async throws -> Double {
        let code = symbol.uppercased()
            .replacingOccurrences(of: "KRW-", with: "")
            .trimmingCharacters(in: .whitespaces)
        guard !code.isEmpty else { throw PriceError.message(String(localized: "코인 심볼을 입력하세요 (예: BTC)")) }
        guard let url = URL(string: "https://api.upbit.com/v1/ticker?markets=KRW-\(code)") else {
            throw PriceError.badURL
        }
        let result = try await json(url)
        guard let arr = result as? [[String: Any]],
              let first = arr.first,
              let price = first["trade_price"] as? Double else {
            throw PriceError.message(String(localized: "'\(code)' 시세를 찾을 수 없습니다"))
        }
        return price
    }

    // MARK: - 환율 (open.er-api.com, 인증 불필요)

    /// 시장이 준 값(`from` 통화)을 표기 통화로. 같은 통화면 그대로 — 네트워크를 타지 않는다.
    /// 환율표에 두 통화 중 하나라도 없으면 실패한다(어림값을 내지 않는다).
    static func inDisplay(_ value: Double, from: String) async throws -> Double {
        let to = Currency.current.code
        guard from != to else { return value }
        let rates = try await FXStore.shared.usdRates()
        guard let f = rates[from], let t = rates[to], f > 0, t > 0 else {
            throw PriceError.message(String(localized: "환율을 가져오지 못했습니다"))
        }
        return value * t / f
    }

    /// 1달러가 각 통화로 얼마인가. 통화 쌍은 이 표 하나로 구한다(to ÷ from).
    fileprivate static func fetchUSDRates() async throws -> [String: Double] {
        guard let url = URL(string: "https://open.er-api.com/v6/latest/USD") else { throw PriceError.badURL }
        let result = try await json(url)
        guard let obj = result as? [String: Any],
              let rates = obj["rates"] as? [String: Any] else {
            throw PriceError.message(String(localized: "환율을 가져오지 못했습니다"))
        }
        return rates.compactMapValues { ($0 as? NSNumber)?.doubleValue }
    }

    // MARK: - 국내 주식 (Yahoo Finance, 키 불필요) → (KRW 단가, 종목명)
    // 6자리 코드에 .KS(코스피)·.KQ(코스닥)를 차례로 붙여 조회한다. KRW로 바로 옴.
    /// 국내 종목코드 — 2023년부터 새 ETF 등은 '0167A0' 처럼 영문이 섞인 6자리다.
    static func krCode(_ s: String) -> String {
        s.uppercased().filter { $0.isASCII && ($0.isNumber || $0.isLetter) }
    }

    // MARK: - 이름으로 종목 찾기 (네이버 증권 자동완성, 키 불필요)

    /// 종목명으로 찾은 후보. 국내(KRW)·미국(USD)만 — 앱이 시세를 받을 수 있는 시장.
    struct SymbolCandidate: Hashable, Identifiable {
        let code: String       // 국내 6자리 · 미국 티커
        let name: String       // 네이버의 한글 이름 — 잘린 이름을 이걸로 채운다
        let market: String     // KOSPI · KOSDAQ · NYSE · NASDAQ …
        let isUS: Bool
        var id: String { (isUS ? "US:" : "KR:") + code }
        var currency: String { isUS ? "USD" : "KRW" }
    }

    static func searchSymbols(_ query: String) async -> [SymbolCandidate] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 || q.allSatisfy(\.isASCII),
              var comps = URLComponents(string: "https://ac.stock.naver.com/ac") else { return [] }
        comps.queryItems = [URLQueryItem(name: "q", value: q), URLQueryItem(name: "target", value: "stock")]
        guard let url = comps.url,
              let obj = try? await json(url, headers: ["User-Agent": "Mozilla/5.0"]) as? [String: Any],
              let items = obj["items"] as? [[String: Any]] else { return [] }
        return items.compactMap { it in
            guard let code = it["code"] as? String, let name = it["name"] as? String,
                  let nation = it["nationCode"] as? String, nation == "KOR" || nation == "USA" else { return nil }
            return SymbolCandidate(code: code, name: name,
                                   market: (it["typeCode"] as? String) ?? "", isUS: nation == "USA")
        }
    }

    /// 후보 중 고를 것 — 이름이 똑같으면 그것, 아니면 이름이 그렇게 시작하는 것.
    /// 시작하는 후보가 여럿이면 첫째를 고르되 '애매함'으로 알린다(잘린 이름일 때 흔함).
    /// 잘린 이름(truncated)이면 '똑같은 이름·티커'를 믿지 않는다 — 'SOL'(잘린 ETF 이름)이
    /// 미국 티커 SOL 에 붙는 일을 막는다.
    static func bestSymbol(for query: String, in cands: [SymbolCandidate],
                           truncated: Bool = false) -> (pick: SymbolCandidate?, ambiguous: Bool) {
        func norm(_ s: String) -> String { s.lowercased().filter { !$0.isWhitespace && $0 != "." && $0 != "…" } }
        let q = norm(query)
        guard !q.isEmpty else { return (nil, false) }
        if !truncated, let exact = cands.first(where: { norm($0.name) == q || norm($0.code) == q }) { return (exact, false) }
        let prefixed = cands.filter { norm($0.name).hasPrefix(q) }
        if prefixed.count == 1 { return (prefixed[0], false) }
        if let first = prefixed.first { return (first, true) }
        return (cands.first, cands.first != nil)
    }

    /// 국내 종목 현재가 — 네이버. 여러 후보를 한꺼번에 볼 때 쓴다(Yahoo 는 몰아서 부르면 막힌다).
    static func naverKRPrice(code: String) async -> Double? {
        guard let url = URL(string: "https://m.stock.naver.com/api/stock/\(krCode(code))/basic"),
              let obj = try? await json(url, headers: ["User-Agent": "Mozilla/5.0"]) as? [String: Any],
              let text = obj["closePrice"] as? String else { return nil }
        return Double(text.replacingOccurrences(of: ",", with: ""))
    }

    static func yahooKRStock(code: String) async throws -> (price: Double, name: String) {
        let iscd = krCode(code)
        guard iscd.count == 6 else { throw PriceError.message(String(localized: "종목코드 6자리를 입력하세요 (예: 005930)")) }
        for suffix in [".KS", ".KQ"] {
            guard let url = URL(string: "https://query1.finance.yahoo.com/v8/finance/chart/\(iscd)\(suffix)?interval=1d&range=1d") else { continue }
            let result = try? await json(url, headers: ["User-Agent": "Mozilla/5.0"])
            if let obj = result as? [String: Any],
               let chart = obj["chart"] as? [String: Any],
               let arr = chart["result"] as? [[String: Any]],
               let meta = arr.first?["meta"] as? [String: Any],
               let price = meta["regularMarketPrice"] as? Double, price > 0 {
                let name = (meta["longName"] as? String) ?? (meta["shortName"] as? String) ?? ""
                return (price, name)
            }
        }
        throw PriceError.message(String(localized: "'\(iscd)' 국내 시세를 찾을 수 없습니다"))
    }

    // MARK: - 티커·종목코드로 종목 이름 조회 (best-effort, 실패 시 빈 문자열)
    // 미국 주식 → Finnhub 회사명, 암호화폐 → 업비트 한글 이름. 그 외는 빈 값.
    static func lookupName(assetClass: AssetClass, symbol: String, currency: String,
                           finnhubKey: String) async throws -> String {
        let sym = symbol.trimmingCharacters(in: .whitespaces)
        guard !sym.isEmpty else { return "" }
        switch assetClass {
        case .stocks, .fund:
            if currency == "USD" {
                // 미국: Finnhub 회사명 → 비면(ETF 등) Yahoo로 보완.
                let key = finnhubKey.isEmpty ? defaultFinnhubKey : finnhubKey
                if let url = URL(string: "https://finnhub.io/api/v1/stock/profile2?symbol=\(sym.uppercased())&token=\(key)"),
                   let obj = try? await json(url) as? [String: Any],
                   let n = obj["name"] as? String, !n.isEmpty {
                    return n
                }
                return (try? await yahooName(sym.uppercased())) ?? ""
            } else {
                // 국내: Yahoo 종목명.
                return (try? await yahooKRStock(code: sym).name) ?? ""
            }
        case .crypto:
            guard let url = URL(string: "https://api.upbit.com/v1/market/all?isDetails=false") else { return "" }
            let arr = try await json(url) as? [[String: Any]]
            let want = "KRW-\(sym.uppercased())"
            return (arr?.first { ($0["market"] as? String) == want }?["korean_name"] as? String) ?? ""
        default:
            return ""
        }
    }

    // MARK: - 배당 (Yahoo events=div, 키 불필요) → 연간 주당 배당(현지 통화)
    static func yahooAnnualDividend(yahooSymbol: String) async throws -> Double {
        guard let url = URL(string: "https://query1.finance.yahoo.com/v8/finance/chart/\(yahooSymbol)?interval=1d&range=1y&events=div") else { return 0 }
        let obj = try await json(url, headers: ["User-Agent": "Mozilla/5.0"]) as? [String: Any]
        let result = ((obj?["chart"] as? [String: Any])?["result"] as? [[String: Any]])?.first
        let divs = (result?["events"] as? [String: Any])?["dividends"] as? [String: Any] ?? [:]
        return divs.values.compactMap { ($0 as? [String: Any])?["amount"] as? Double }.reduce(0, +)
    }

    // 주식·ETF의 예상 연간 주당 배당을 표기 통화로. 미국은 달러, 국내(.KS/.KQ)는 원에서 바꾼다.
    static func annualDividendPerShare(assetClass: AssetClass, symbol: String, currency: String) async throws -> Double {
        let sym = symbol.trimmingCharacters(in: .whitespaces)
        guard !sym.isEmpty, assetClass == .stocks || assetClass == .fund else { return 0 }
        if currency == "USD" {
            let d = try await yahooAnnualDividend(yahooSymbol: sym.uppercased())
            return d > 0 ? try await inDisplay(d, from: "USD") : 0
        } else {
            let code = krCode(sym)
            for suffix in [".KS", ".KQ"] {
                if let d = try? await yahooAnnualDividend(yahooSymbol: code + suffix), d > 0 {
                    return try await inDisplay(d, from: "KRW")
                }
            }
            return 0
        }
    }

    // Yahoo Finance에서 심볼(접미사 포함 가능)의 종목명만 조회. 미국 티커 보완용.
    static func yahooName(_ symbol: String) async throws -> String {
        guard let url = URL(string: "https://query1.finance.yahoo.com/v8/finance/chart/\(symbol)?interval=1d&range=1d") else { return "" }
        let obj = try await json(url, headers: ["User-Agent": "Mozilla/5.0"]) as? [String: Any]
        let meta = ((obj?["chart"] as? [String: Any])?["result"] as? [[String: Any]])?.first?["meta"] as? [String: Any]
        return (meta?["longName"] as? String) ?? (meta?["shortName"] as? String) ?? ""
    }

    // MARK: - 미국 주식 (Finnhub, 키 필요) → USD per share
    static func usStockUnitUSD(symbol: String, finnhubKey: String) async throws -> Double {
        // 사용자가 키를 따로 넣지 않으면 앱 내장 기본 키를 쓴다.
        let key = finnhubKey.isEmpty ? defaultFinnhubKey : finnhubKey
        guard !key.isEmpty else { throw PriceError.missingKey(String(localized: "Finnhub(미국주식)")) }
        let sym = symbol.uppercased().trimmingCharacters(in: .whitespaces)
        guard !sym.isEmpty else { throw PriceError.message(String(localized: "티커를 입력하세요 (예: AAPL)")) }
        guard let url = URL(string: "https://finnhub.io/api/v1/quote?symbol=\(sym)&token=\(key)") else {
            throw PriceError.badURL
        }
        let result = try await json(url)
        guard let obj = result as? [String: Any],
              let usd = obj["c"] as? Double, usd > 0 else {
            throw PriceError.message(String(localized: "'\(sym)' 시세를 찾을 수 없습니다"))
        }
        return usd
    }

    // MARK: - 국내 주식 (한국투자증권 KIS, 키 필요) → KRW per share
    static func krStockUnitKRW(code: String, appKey: String, appSecret: String) async throws -> Double {
        guard !appKey.isEmpty, !appSecret.isEmpty else { throw PriceError.missingKey(String(localized: "한국투자증권(국내주식)")) }
        let iscd = krCode(code)
        guard iscd.count == 6 else { throw PriceError.message(String(localized: "종목코드 6자리를 입력하세요 (예: 005930)")) }

        let token = try await KISTokenStore.shared.token(appKey: appKey, appSecret: appSecret)
        let base = "https://openapi.koreainvestment.com:9443"
        let path = "/uapi/domestic-stock/v1/quotations/inquire-price"
        guard let url = URL(string: "\(base)\(path)?FID_COND_MRKT_DIV_CODE=J&FID_INPUT_ISCD=\(iscd)") else {
            throw PriceError.badURL
        }
        let headers = [
            "authorization": "Bearer \(token)",
            "appkey": appKey,
            "appsecret": appSecret,
            "tr_id": "FHKST01010100",
            "custtype": "P"
        ]
        let result = try await json(url, headers: headers)
        guard let obj = result as? [String: Any] else { throw PriceError.decode }
        if let msg = obj["msg1"] as? String,
           let rt = obj["rt_cd"] as? String, rt != "0",
           (obj["output"] as? [String: Any])?["stck_prpr"] == nil {
            throw PriceError.message(msg.trimmingCharacters(in: .whitespaces))
        }
        guard let output = obj["output"] as? [String: Any],
              let priceStr = output["stck_prpr"] as? String,
              let price = Double(priceStr), price > 0 else {
            throw PriceError.message(String(localized: "'\(iscd)' 시세를 찾을 수 없습니다"))
        }
        return price
    }

    // MARK: - 부동산 (국토부 아파트 실거래가, 키 필요) → KRW
    // Looks back up to 6 months from `date` for the most recent matching trade.
    static func apartmentKRW(lawdCd: String,
                             aptName: String,
                             date: Date,
                             serviceKey: String) async throws -> Double {
        guard !serviceKey.isEmpty else { throw PriceError.missingKey(String(localized: "공공데이터포털(부동산)")) }
        let code5 = String(lawdCd.filter { $0.isNumber }.prefix(5))
        guard code5.count == 5 else { throw PriceError.message(String(localized: "법정동코드 5자리를 입력하세요 (예: 11680)")) }

        let cal = Calendar(identifier: .gregorian)
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyyMM"

        for back in 0..<6 {
            guard let month = cal.date(byAdding: .month, value: -back, to: date) else { continue }
            let ymd = fmt.string(from: month)
            if let amount = try await apartmentMonthKRW(code5: code5, ymd: ymd, aptName: aptName, serviceKey: serviceKey) {
                return amount
            }
        }
        throw PriceError.message(String(localized: "최근 6개월 내 일치하는 실거래가가 없습니다"))
    }

    private static func apartmentMonthKRW(code5: String,
                                          ymd: String,
                                          aptName: String,
                                          serviceKey: String) async throws -> Double? {
        // data.go.kr decoded service keys contain +,/,= — encode fully to avoid the
        // common double-encoding failure.
        let encodedKey: String = serviceKey.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? serviceKey
        let endpoint: String = "https://apis.data.go.kr/1613000/RTMSDataSvcAptTrade/getRTMSDataSvcAptTrade"
        let params: [String] = [
            "serviceKey=\(encodedKey)",
            "LAWD_CD=\(code5)",
            "DEAL_YMD=\(ymd)",
            "numOfRows=200",
            "pageNo=1"
        ]
        let urlString: String = endpoint + "?" + params.joined(separator: "&")
        guard let url = URL(string: urlString) else { throw PriceError.badURL }

        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw PriceError.http(http.statusCode)
        }

        let parser = XMLParser(data: data)
        let delegate = AptTradeXMLDelegate()
        parser.delegate = delegate
        guard parser.parse() else { return nil }

        var items = delegate.items
        let needle = aptName.trimmingCharacters(in: .whitespaces)
        if !needle.isEmpty {
            items = items.filter { ($0["aptNm"] ?? "").contains(needle) }
        }
        guard !items.isEmpty else { return nil }

        func dayKey(_ d: [String: String]) -> Int {
            let year: Int = Int(d["dealYear"] ?? "0") ?? 0
            let month: Int = Int(d["dealMonth"] ?? "0") ?? 0
            let day: Int = Int(d["dealDay"] ?? "0") ?? 0
            return year * 10000 + month * 100 + day
        }
        guard let latest = items.max(by: { dayKey($0) < dayKey($1) }) else { return nil }
        let amtStr = (latest["dealAmount"] ?? "")
            .replacingOccurrences(of: ",", with: "")
            .trimmingCharacters(in: .whitespaces)
        guard let manWon = Double(amtStr) else { return nil }
        return manWon * 10_000   // 거래금액 단위: 만원
    }
}

// 환율표를 잠깐 기억한다 — 종목마다 다시 받지 않게(갱신 한 번에 수십 번 부른다).
actor FXStore {
    static let shared = FXStore()
    private var cached: (rates: [String: Double], at: Date)?

    func usdRates() async throws -> [String: Double] {
        if let c = cached, Date().timeIntervalSince(c.at) < 600 { return c.rates }
        let rates = try await PriceService.fetchUSDRates()
        cached = (rates, Date())
        return rates
    }
}

// Caches the KIS OAuth token (valid ~24h, issuance rate-limited to 1/min).
actor KISTokenStore {
    static let shared = KISTokenStore()
    private var cached: (token: String, expiry: Date, key: String)?

    func token(appKey: String, appSecret: String) async throws -> String {
        if let c = cached, c.key == appKey, c.expiry > Date().addingTimeInterval(60) {
            return c.token
        }
        guard let url = URL(string: "https://openapi.koreainvestment.com:9443/oauth2/tokenP") else {
            throw PriceError.badURL
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 15
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "content-type")
        let body: [String: String] = [
            "grant_type": "client_credentials",
            "appkey": appKey,
            "appsecret": appSecret
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, resp) = try await URLSession.shared.data(for: req)
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            if let msg = obj?["error_description"] as? String { throw PriceError.message(msg) }
            throw PriceError.http(http.statusCode)
        }
        guard let token = obj?["access_token"] as? String else { throw PriceError.decode }
        let expiresIn = (obj?["expires_in"] as? Double) ?? 86_400
        cached = (token, Date().addingTimeInterval(expiresIn), appKey)
        return token
    }
}

// Minimal XML parser that collects <item> rows from the 국토부 response.
private final class AptTradeXMLDelegate: NSObject, XMLParserDelegate {
    var items: [[String: String]] = []
    private var current: [String: String] = [:]
    private var value = ""
    private static let fields: Set<String> = [
        "dealAmount", "aptNm", "dealYear", "dealMonth", "dealDay", "excluUseAr"
    ]

    func parser(_ parser: XMLParser, didStartElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?,
                attributes attributeDict: [String: String] = [:]) {
        value = ""
        if elementName == "item" { current = [:] }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        value += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?) {
        if Self.fields.contains(elementName) {
            current[elementName] = value.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if elementName == "item" { items.append(current) }
    }
}
