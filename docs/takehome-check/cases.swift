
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
print("— 새 나라")
check(TakeHome.greece, 12_880, 10_803.40); check(TakeHome.greece, 30_000, 22_029.08); check(TakeHome.greece, 150_000, 85_563.88)
check(TakeHome.turkey, 396_360, 336_906); check(TakeHome.turkey, 600_000, 466_135.63); check(TakeHome.turkey, 900_000, 650_008.63); check(TakeHome.turkey, 1_200_000, 833_881.63); check(TakeHome.turkey, 3_840_000, 2_337_438.10)
check(TakeHome.russia, 1_200_000, 1_044_000); check(TakeHome.russia, 3_000_000, 2_598_000); check(TakeHome.russia, 3_500_000, 3_023_000)
check(TakeHome.brazil, 36_000, 33_016.80); check(TakeHome.brazil, 66_000, 4_738.02 * 12); check(TakeHome.brazil, 78_000, 62_622.84); check(TakeHome.brazil, 120_000, 7_442.36 * 12); check(TakeHome.brazil, 180_000, 132_808.32)
check(TakeHome.mexico, 120_000, 9_554.10 * 12); check(TakeHome.mexico, 180_000, 13_197.37 * 12); check(TakeHome.mexico, 240_000, 17_104 * 12); check(TakeHome.mexico, 480_000, 32_106.71 * 12); check(TakeHome.mexico, 1_200_000, 73_832.64 * 12)
check(TakeHome.thailand, 360_000, 347_525); check(TakeHome.thailand, 960_000, 876_600); check(TakeHome.thailand, 1_200_000, 1_067_125)
check(TakeHome.vietnam, 180_000_000, 161_100_000); check(TakeHome.vietnam, 360_000_000, 314_580_000); check(TakeHome.vietnam, 480_000_000, 411_240_000); check(TakeHome.vietnam, 1_200_000_000, (80_337_800 + 80_085_100) * 6)
check(TakeHome.indonesia, 96_000_000, 7_541_000 * 12); check(TakeHome.indonesia, 240_000_000, 17_714_000 * 12); check(TakeHome.indonesia, 720_000_000, 565_556_422)
// 스웨덴: Skatteverket 월 세액표 33(교회세 포함 33%)의 세후 — 평균 세율 · 교회세 없음과 0.6% 차이가 정상.
check(TakeHome.sweden, 300_000, 244_536); check(TakeHome.sweden, 480_000, 379_176); check(TakeHome.sweden, 720_000, 528_060); check(TakeHome.sweden, 960_000, 640_860)
// 스웨덴: 표를 1크로나 안쪽으로 다시 낸 식에 평균 세율(32.38% + 0.292%)을 넣은 값.
check(TakeHome.sweden, 300_000, 245_947); check(TakeHome.sweden, 480_000, 381_567); check(TakeHome.sweden, 720_000, 531_234); check(TakeHome.sweden, 960_000, 644_821)
// 덴마크: 급여 계산기(평균 지방세 + 교회세 0.87%) 45만, 그리고 PwC 예를 다시 낸 식에 평균 세율을 넣은 값.
check(TakeHome.denmark, 450_000, 292_488); check(TakeHome.denmark, 300_000, 203_492); check(TakeHome.denmark, 720_000, 451_407); check(TakeHome.denmark, 1_000_000, 583_647); check(TakeHome.denmark, 3_000_000, 1_457_451)
// 핀란드: Veronmaksajat 표(교회세 1.38% 포함)를 1유로 안쪽으로 다시 낸 식에서 교회세만 뺀 값.
check(TakeHome.finland, 30_000, 24_678.87); check(TakeHome.finland, 45_000, 33_434.56); check(TakeHome.finland, 60_000, 41_157.80); check(TakeHome.finland, 100_000, 60_736.84)
// 대만: 등급표 보험료 + 공식 식 세금으로 낸 세후(급여 × 요율과 0.25% 안쪽).
check(TakeHome.taiwan, 480_000, 459_712); check(TakeHome.taiwan, 1_200_000, 1_121_824); check(TakeHome.taiwan, 3_000_000, 2_584_832); check(TakeHome.taiwan, 6_000_000, 4_662_700)
// 중국(상하이): 월 1만 · 2만은 급여 계산기 식, 월 5만은 공식 상한으로 계산한 값(견줄 계산기 없음).
check(TakeHome.china, 120_000, 97_620); check(TakeHome.china, 240_000, 186_720); check(TakeHome.china, 600_000, 435_772.03)
// 인도: 공표된 세액(신 세제) — 12.8 lakh 는 환급 한계 구간, 51 lakh 는 surcharge 한계 구간.
check(TakeHome.india, 1_000_000, 1_000_000); check(TakeHome.india, 1_280_000, 1_274_800); check(TakeHome.india, 1_500_000, 1_402_500); check(TakeHome.india, 2_000_000, 1_807_600)
check(TakeHome.india, 4_000_000, 3_212_200); check(TakeHome.india, 5_100_000, 3_950_800); check(TakeHome.india, 6_000_000, 4_447_020)
check(TakeHome.unitedArabEmirates, 240_000, 240_000); check(TakeHome.saudiArabia, 138_000, 138_000)
print("all:", TakeHome.all.map(\.region))
// 속도 — 계산기가 한 번 그릴 때 부르는 횟수쯤.
let t0 = Date(); var acc = 0.0
for c in TakeHome.all { for i in 0..<25_000 { acc += c.breakdown(Double(30_000 + i * 7)).net } }
print("25k calls per country, total ms:", Int(Date().timeIntervalSince(t0) * 1000), acc > 0)
// 낮은 · 0 · 아주 높은 연봉에서 세후가 0~세전 사이, 단조 증가인지.
for c in TakeHome.all {
    var prev = -1.0; var ok = true
    for i in 0...4000 { let g = Double(i) * (["KRW","VND","IDR"].contains(c.currency) ? 250_000 : ["JPY","RUB","INR","TWD","THB","TRY"].contains(c.currency) ? 25_000 : ["NOK","CZK","HKD","PLN","SEK","DKK","MXN","CNY"].contains(c.currency) ? 2_500 : 250)
        let n = c.breakdown(g).net
        if n < prev - 1 || n > g + (c.region == "IT" ? 2_500 : 0.5) || n < 0 { ok = false; print("  !!", c.region, g, n, prev); break }
        prev = n }
    print(c.region, ok ? "monotone ok" : "FAIL")
}
