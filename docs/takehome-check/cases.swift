
// 대조: (나라, 세전, 기대 세후, 출처)
func check(_ c: TakeHome.Country, _ gross: Double, _ expect: Double) {
    let b = c.breakdown(gross)
    let diff = (b.net - expect) / expect * 100
    let parts = b.lines.map { "\($0.name)=\(Int($0.amount.rounded()))" }.joined(separator: ", ")
    print(String(format: "%@ %12.0f  net %12.0f  expect %12.0f  %+.2f%%  %@", c.region, gross, b.net, expect, diff, abs(diff) > 2 ? "<<<<<< OVER" : ""), " [\(parts)]")
}
check(TakeHome.germany, 40_000, 26_893.00); check(TakeHome.germany, 70_000, 42_582.87); check(TakeHome.germany, 120_000, 68_543.56)
check(TakeHome.france, 30_000, 22_959.93); check(TakeHome.france, 50_000, 35_369.96); check(TakeHome.france, 100_000, 64_262.84)
check(TakeHome.netherlands, 40_000, 33_714.47); check(TakeHome.netherlands, 70_000, 49_047.16); check(TakeHome.netherlands, 120_000, 71_509.13)
check(TakeHome.spain, 25_000, 19_851.50); check(TakeHome.spain, 40_000, 29_655.00); check(TakeHome.spain, 60_000, 41_436); check(TakeHome.spain, 80_000, 52_843.56)
check(TakeHome.italy, 25_000, 20_875.85); check(TakeHome.italy, 40_000, 28_783.91); check(TakeHome.italy, 80_000, 49_209)
check(TakeHome.singapore, 60_000, 46_960); check(TakeHome.singapore, 100_000, 77_464); check(TakeHome.singapore, 200_000, 163_286)
check(TakeHome.hongKong, 300_000, 277_000); check(TakeHome.hongKong, 600_000, 525_710); check(TakeHome.hongKong, 1_500_000, 1_272_710)

print("KR — 규칙 그대로 계산한 값(비과세 0)과 대조")
check(TakeHome.korea, 30_000_000, 26_554_630); check(TakeHome.korea, 50_000_000, 42_074_270); check(TakeHome.korea, 80_000_000, 64_148_850); check(TakeHome.korea, 120_000_000, 91_806_870); check(TakeHome.korea, 200_000_000, 138_250_950)
print("KR — 급여 계산기(간이세액표 · 식대 비과세 20만)와 대조")
check(TakeHome.korea, 30_000_000, 26_933_088); check(TakeHome.korea, 50_000_000, 42_858_720); check(TakeHome.korea, 80_000_000, 64_404_648); check(TakeHome.korea, 120_000_000, 91_360_128); check(TakeHome.korea, 200_000_000, 135_964_740)
print("KR — 예전 어림")
for (g, r) in [(30_000_000.0, 0.86), (50_000_000, 0.82), (80_000_000, 0.76), (120_000_000, 0.70), (200_000_000, 0.62)] { check(TakeHome.korea, g, g * r) }
check(TakeHome.japan, 4_000_000, 3_168_248); check(TakeHome.japan, 6_000_000, 4_661_928); check(TakeHome.japan, 10_000_000, 7_274_228)
check(TakeHome.norway, 500_000, 389_418); check(TakeHome.norway, 750_000, 552_997); check(TakeHome.norway, 1_200_000, 801_331)
check(TakeHome.poland, 72_000, 53_045.16); check(TakeHome.poland, 120_000, 85_768.68); check(TakeHome.poland, 240_000, 150_744.36)
check(TakeHome.czechia, 480_000, 31_930 * 12); check(TakeHome.czechia, 720_000, 46_610 * 12); check(TakeHome.czechia, 1_800_000, 1_349_064)
check(TakeHome.unitedStates, 60_000, 50_390); check(TakeHome.unitedStates, 100_000, 79_180); check(TakeHome.unitedStates, 200_000, 148_927)
check(TakeHome.canada, 60_000, 50_321.95); check(TakeHome.canada, 100_000, 80_928.88); check(TakeHome.canada, 180_000, 141_128.34)
check(TakeHome.unitedKingdom, 30_000, 25_121.40); check(TakeHome.unitedKingdom, 60_000, 45_361.00); check(TakeHome.unitedKingdom, 120_000, 76_161.00)
check(TakeHome.australia, 60_000, 50_280); check(TakeHome.australia, 100_000, 77_480); check(TakeHome.australia, 200_000, 140_130)
print("all:", TakeHome.all.map(\.region))
// 속도 — 계산기가 한 번 그릴 때 부르는 횟수쯤.
let t0 = Date(); var acc = 0.0
for c in TakeHome.all { for i in 0..<25_000 { acc += c.breakdown(Double(30_000 + i * 7)).net } }
print("25k calls per country, total ms:", Int(Date().timeIntervalSince(t0) * 1000), acc > 0)
// 낮은 · 0 · 아주 높은 연봉에서 세후가 0~세전 사이, 단조 증가인지.
for c in TakeHome.all {
    var prev = -1.0; var ok = true
    for i in 0...4000 { let g = Double(i) * (c.currency == "KRW" ? 250_000 : c.currency == "JPY" ? 25_000 : ["NOK","CZK","HKD","PLN"].contains(c.currency) ? 2_500 : 250)
        let n = c.breakdown(g).net
        if n < prev - 1 || n > g + (c.region == "IT" ? 2_500 : 0.5) || n < 0 { ok = false; print("  !!", c.region, g, n, prev); break }
        prev = n }
    print(c.region, ok ? "monotone ok" : "FAIL")
}
