import Foundation

// 나라별 소비자물가지수(CPI) — 2020년 = 100으로 맞춘 연평균 값.
//
// 출처: World Bank Open Data, Consumer price index (FP.CPI.TOTL).
//       원자료는 각국 통계기관(한국 통계청, 미국 BLS, 일본 총무성 등)이고
//       World Bank가 같은 기준으로 표준화해 제공한다.
// World Bank 최종 갱신: 2026-07-13 · 이 파일 생성: 2026-07-30
//
// ⚠️ 손으로 고치지 말 것 — `python3 scripts/fetch_cpi.py`로 다시 생성한다.
//    물가는 1년에 한 번 확정되므로 연초에 한 번 돌려주면 된다.

// 한 나라의 물가 시계열. values[0]이 firstYear의 지수이고 1년 간격으로 이어진다.
struct CPICountry: Identifiable, Hashable {
    let code: String
    let name: String
    let flag: String
    let symbol: String        // 통화 기호
    let symbolLeading: Bool   // 기호가 금액 앞에 붙는지
    let firstYear: Int
    let values: [Double]      // 2020년 = 100

    var id: String { code }
    /// 그 나라의 통화(KR → KRW). 표기 통화와 같은 돈인지 견줄 때 쓴다.
    var currencyCode: String? { Locale(identifier: "en_\(code)").currency?.identifier }
    var lastYear: Int { firstYear + values.count - 1 }

    // 표 밖의 연도는 가장 가까운 끝값으로 클램프한다(아직 확정 안 난 올해 포함).
    func cpi(_ year: Int) -> Double {
        guard !values.isEmpty else { return 100 }
        return values[min(max(year - firstYear, 0), values.count - 1)]
    }

    // from → to 구간의 누적 물가상승률.
    func inflation(from: Int, to: Int) -> Double {
        let a = cpi(from)
        guard a > 0 else { return 0 }
        return cpi(to) / a - 1
    }

    // 그 나라 통화로 금액 표기. 한국은 앱 공통 표기(억/만원)를 그대로 쓴다.
    func money(_ value: Double) -> String {
        if code == "KR" { return Fmt.money(value, in: .krw) }
        guard value.isFinite else { return symbol }
        let n = Int(value.rounded()).formatted()
        return symbolLeading ? "\(symbol)\(n)" : "\(n)\(symbol)"
    }
}

enum CPIData {
    /// 구매력 계산이 처음 고르는 나라 — 표기 통화를 쓰는 나라(원화 → 한국). 표에 없으면 한국.
    static var homeCode: String {
        all.first { $0.currencyCode == Currency.current.code }?.code ?? "KR"
    }

    static let baseYear = 2020
    static let sourceUpdated = "2026-07-13"

    static let all: [CPICountry] = [
        CPICountry(code: "KR", name: String(localized: "한국"), flag: "🇰🇷",
                   symbol: Fmt.isKorean ? "원" : "₩", symbolLeading: !Fmt.isKorean,
                   firstYear: 1995,  // ~2025
                   values: [51.99, 54.56, 56.98, 61.26, 61.76, 63.15, 65.72, 67.53, 69.91, 72.42, 74.41, 76.08, 78.01, 81.66, 83.91, 86.37, 89.85, 91.82, 93.01, 94.2, 94.86, 95.78, 97.64, 99.09, 99.47, 100, 102.5, 107.71, 111.59, 114.18, 116.6]),
        CPICountry(code: "US", name: String(localized: "미국"), flag: "🇺🇸",
                   symbol: "$", symbolLeading: true,
                   firstYear: 1995,  // ~2024
                   values: [58.88, 60.6, 62.02, 62.98, 64.36, 66.53, 68.42, 69.5, 71.08, 72.98, 75.46, 77.89, 80.11, 83.19, 82.89, 84.25, 86.91, 88.71, 90.01, 91.47, 91.58, 92.73, 94.71, 97.02, 98.78, 100, 104.7, 113.08, 117.73, 121.2]),
        CPICountry(code: "JP", name: String(localized: "일본"), flag: "🇯🇵",
                   symbol: "¥", symbolLeading: true,
                   firstYear: 1995,  // ~2025
                   values: [95.9, 96.03, 97.71, 98.35, 98.02, 97.35, 96.63, 95.74, 95.5, 95.49, 95.22, 95.45, 95.51, 96.83, 95.52, 94.82, 94.57, 94.52, 94.84, 97.46, 98.23, 98.11, 98.58, 99.56, 100.03, 100, 99.77, 102.26, 105.6, 108.49, 111.93]),
        CPICountry(code: "CN", name: String(localized: "중국"), flag: "🇨🇳",
                   symbol: "元", symbolLeading: false,
                   firstYear: 1995,  // ~2025
                   values: [57.83, 62.63, 64.38, 63.88, 62.98, 63.2, 63.66, 63.19, 63.9, 66.35, 67.53, 68.64, 71.95, 76.21, 75.66, 78.06, 82.39, 84.55, 86.77, 88.44, 89.71, 91.5, 92.96, 94.89, 97.64, 100, 100.98, 102.97, 103.22, 103.44, 103.5]),
        CPICountry(code: "HK", name: String(localized: "홍콩"), flag: "🇭🇰",
                   symbol: "HK$", symbolLeading: true,
                   firstYear: 1995,  // ~2025
                   values: [66.42, 70.59, 74.67, 76.84, 73.76, 71.04, 69.86, 67.78, 65.97, 65.79, 66.33, 67.66, 69.03, 72, 72.42, 74.08, 78.01, 81.17, 84.7, 88.44, 91.09, 93.28, 94.68, 96.95, 99.75, 100, 101.57, 103.48, 105.65, 107.48, 109.02]),
        CPICountry(code: "SG", name: String(localized: "싱가포르"), flag: "🇸🇬",
                   symbol: "S$", symbolLeading: true,
                   firstYear: 1995,  // ~2025
                   values: [71.32, 72.3, 73.75, 73.56, 73.57, 74.57, 75.31, 75.02, 75.4, 76.65, 76.98, 77.72, 79.36, 84.63, 85.13, 87.53, 92.13, 96.35, 98.63, 99.65, 99.13, 98.6, 99.17, 99.61, 100.17, 100, 102.32, 108.59, 113.84, 116.56, 117.61]),
        CPICountry(code: "VN", name: String(localized: "베트남"), flag: "🇻🇳",
                   symbol: "₫", symbolLeading: false,
                   firstYear: 1995,  // ~2025
                   values: [23.8, 25.15, 25.95, 27.84, 28.99, 28.49, 28.37, 29.45, 30.41, 32.77, 35.48, 38.11, 41.29, 50.84, 54.25, 59.25, 70.31, 76.71, 81.77, 85.11, 85.64, 87.93, 91.02, 94.24, 96.88, 100, 101.83, 105.05, 108.47, 112.39, 116.11]),
        CPICountry(code: "TH", name: String(localized: "태국"), flag: "🇹🇭",
                   symbol: "฿", symbolLeading: true,
                   firstYear: 1995,  // ~2025
                   values: [56.01, 59.27, 62.6, 67.6, 67.8, 68.88, 70, 70.48, 71.76, 73.74, 77.08, 80.66, 82.47, 86.98, 86.24, 89.04, 92.44, 95.22, 97.3, 99.14, 98.25, 98.44, 99.09, 100.15, 100.85, 100, 101.23, 107.38, 108.7, 109.13, 108.99]),
        CPICountry(code: "PH", name: String(localized: "필리핀"), flag: "🇵🇭",
                   symbol: "₱", symbolLeading: true,
                   firstYear: 1995,  // ~2025
                   values: [35.12, 37.75, 39.86, 43.54, 46.12, 47.96, 50.52, 51.9, 53.08, 55.65, 59.28, 62.53, 64.34, 69.65, 72.59, 75.34, 78.9, 81.29, 83.39, 86.39, 86.97, 88.06, 90.57, 95.38, 97.66, 100, 103.93, 109.98, 116.55, 120.3, 122.29]),
        CPICountry(code: "ID", name: String(localized: "인도네시아"), flag: "🇮🇩",
                   symbol: "Rp", symbolLeading: true,
                   firstYear: 1995,  // ~2025
                   values: [12.58, 13.59, 14.43, 22.87, 27.55, 28.57, 31.85, 35.64, 38.05, 40.36, 44.58, 50.42, 53.65, 59.14, 61.73, 64.9, 68.38, 71.3, 75.88, 80.73, 85.87, 88.89, 92.28, 95.23, 98.12, 100, 101.56, 105.84, 109.72, 112.11, 114.26]),
        CPICountry(code: "MY", name: String(localized: "말레이시아"), flag: "🇲🇾",
                   symbol: "RM", symbolLeading: true,
                   firstYear: 1995,  // ~2025
                   values: [57.47, 59.48, 61.06, 64.28, 66.04, 67.05, 68, 69.23, 69.99, 70.98, 73.1, 75.73, 77.27, 81.47, 81.95, 83.28, 85.92, 87.35, 89.19, 91.99, 93.93, 95.89, 99.6, 100.49, 101.15, 100, 102.48, 105.94, 108.58, 110.57, 112.09]),
        CPICountry(code: "IN", name: String(localized: "인도"), flag: "🇮🇳",
                   symbol: "₹", symbolLeading: true,
                   firstYear: 1995,  // ~2025
                   values: [20.63, 22.48, 24.09, 27.28, 28.55, 29.69, 30.82, 32.14, 33.36, 34.62, 36.09, 38.18, 40.62, 44.01, 48.8, 54.65, 59.52, 65.16, 71.69, 76.47, 80.22, 84.19, 86.99, 90.42, 93.79, 100, 105.13, 112.17, 118.51, 124.38, 127.36]),
        CPICountry(code: "AU", name: String(localized: "호주"), flag: "🇦🇺",
                   symbol: "A$", symbolLeading: true,
                   firstYear: 1995,  // ~2025
                   values: [55.99, 57.45, 57.58, 58.07, 58.94, 61.56, 64.28, 66.19, 68, 69.6, 71.47, 74.01, 75.73, 79.03, 80.43, 82.77, 85.51, 87.02, 89.15, 91.37, 92.74, 93.93, 95.76, 97.59, 99.16, 100, 102.86, 109.65, 115.78, 119.45, 122.88]),
        CPICountry(code: "NZ", name: String(localized: "뉴질랜드"), flag: "🇳🇿",
                   symbol: "NZ$", symbolLeading: true,
                   firstYear: 1995,  // ~2025
                   values: [61.68, 63.09, 63.84, 64.65, 64.57, 66.26, 68, 69.82, 71.05, 72.68, 74.88, 77.4, 79.24, 82.38, 84.12, 86.06, 89.53, 90.47, 91.5, 92.62, 92.89, 93.5, 95.23, 96.75, 98.31, 100, 103.94, 111.4, 117.78, 121.23, 124.67]),
        CPICountry(code: "CA", name: String(localized: "캐나다"), flag: "🇨🇦",
                   symbol: "C$", symbolLeading: true,
                   firstYear: 1995,  // ~2025
                   values: [63.92, 64.93, 65.98, 66.64, 67.79, 69.64, 71.4, 73.01, 75.02, 76.42, 78.11, 79.67, 81.38, 83.3, 83.55, 85.04, 87.51, 88.84, 89.67, 91.38, 92.41, 93.73, 95.23, 97.39, 99.29, 100, 103.4, 110.43, 114.71, 117.44, 119.88]),
        CPICountry(code: "GB", name: String(localized: "영국"), flag: "🇬🇧",
                   symbol: "£", symbolLeading: true,
                   firstYear: 1995,  // ~2025
                   values: [61.2, 62.94, 64.33, 65.5, 66.65, 67.44, 68.47, 69.51, 70.47, 71.45, 72.94, 74.73, 76.52, 79.21, 80.76, 82.78, 85.97, 88.18, 90.2, 91.51, 91.85, 92.77, 95.15, 97.33, 99.02, 100, 102.52, 110.64, 118.16, 122.02, 126.76]),
        CPICountry(code: "DE", name: String(localized: "독일"), flag: "🇩🇪",
                   symbol: "€", symbolLeading: true,
                   firstYear: 1995,  // ~2025
                   values: [71.21, 72.24, 73.64, 74.32, 74.75, 75.83, 77.33, 78.43, 79.24, 80.56, 81.81, 83.1, 85.01, 87.24, 87.52, 88.48, 90.32, 92.13, 93.52, 94.37, 94.85, 95.32, 96.76, 98.43, 99.86, 100, 103.07, 110.15, 116.7, 119.33, 121.93]),
        CPICountry(code: "FR", name: String(localized: "프랑스"), flag: "🇫🇷",
                   symbol: "€", symbolLeading: true,
                   firstYear: 1995,  // ~2025
                   values: [71.87, 73.3, 74.18, 74.66, 75.06, 76.32, 77.57, 79.06, 80.72, 82.45, 83.89, 85.29, 86.56, 89, 89.07, 90.44, 92.35, 94.15, 94.97, 95.45, 95.48, 95.66, 96.65, 98.43, 99.53, 100, 101.64, 106.95, 112.17, 114.41, 115.49]),
        CPICountry(code: "CH", name: String(localized: "스위스"), flag: "🇨🇭",
                   symbol: "CHF ", symbolLeading: true,
                   firstYear: 1995,  // ~2025
                   values: [89.47, 90.2, 90.67, 90.68, 91.42, 92.84, 93.76, 94.36, 94.96, 95.73, 96.85, 97.87, 98.59, 100.98, 100.5, 101.19, 101.42, 100.72, 100.5, 100.49, 99.34, 98.91, 99.44, 100.37, 100.73, 100, 100.58, 103.43, 105.64, 106.76, 106.93]),
    ]

    // 코드로 찾기 — 없으면 한국(첫 항목)으로 되돌린다.
    static func country(_ code: String) -> CPICountry {
        all.first { $0.code == code } ?? all[0]
    }
}
