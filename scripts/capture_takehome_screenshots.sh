#!/bin/sh
# 아이폰 스토어 스크린샷 다섯째 장(세후 계산 근거)의 원본을 언어마다 찍는다 → docs/screenshots/raw/<언어>/05-takehome.png (1320×2868)
# 언어마다 그 언어권의 통화와 나라로 찍는다(en → USD · 미국, de → EUR · 독일 …). 제목을 얹은 제출본은 make_marketing_screenshots.py.
#
# 사용법:
#   sh scripts/capture_takehome_screenshots.sh <iPhone Pro Max 시뮬레이터 UDID> <앱(.app, Debug, iphonesimulator)> [언어 ...]
#   - 시뮬레이터는 미리 켜 둔다. 앱은 Debug 빌드여야 한다(ShotMode 는 DEBUG 에만 있다).
#   - `-shotSheet takehome` 이 계산 근거 화면을 열고, `-shotCurrency` 가 통화를, `-sim.life.taxRegion` 이 나라를 정한다.
#     연봉은 그 통화 크기의 기본값(원화 5,000만 원 자리).
#   - 뒤에 깔리는 탭은 대시보드(0)다. 계산 탭(3)을 깔면 그 탭의 도움말 풍선이 시트 위로 뜬다.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEV="$1"; APP="$2"; shift 2
LANGS="$*"
[ -n "$LANGS" ] || LANGS="ko en en-GB ja zh-Hans zh-Hant es de fr it pt-BR ru th vi cs da el fi id nb nl pl sv tr ar"
BUNDLE="com.devkoan.FireTracker"
WAIT="${WAIT:-8}"

# 언어 → "로케일 통화 나라"
where_of() {
  case "$1" in
    ko) echo "ko_KR KRW KR" ;; en) echo "en_US USD US" ;; en-GB) echo "en_GB GBP GB" ;; ja) echo "ja_JP JPY JP" ;;
    zh-Hans) echo "zh_CN CNY CN" ;; zh-Hant) echo "zh_TW TWD TW" ;; es) echo "es_ES EUR ES" ;; de) echo "de_DE EUR DE" ;;
    fr) echo "fr_FR EUR FR" ;; it) echo "it_IT EUR IT" ;; pt-BR) echo "pt_BR BRL BR" ;; ru) echo "ru_RU RUB RU" ;;
    th) echo "th_TH@calendar=gregorian THB TH" ;; vi) echo "vi_VN VND VN" ;; cs) echo "cs_CZ CZK CZ" ;; da) echo "da_DK DKK DK" ;;
    el) echo "el_GR EUR GR" ;; fi) echo "fi_FI EUR FI" ;; id) echo "id_ID IDR ID" ;; nb) echo "nb_NO NOK NO" ;;
    nl) echo "nl_NL EUR NL" ;; pl) echo "pl_PL PLN PL" ;; sv) echo "sv_SE SEK SE" ;; tr) echo "tr_TR TRY TR" ;;
    ar) echo "ar_SA@calendar=gregorian SAR SA" ;; *) return 1 ;;
  esac
}
t() { perl -e 'alarm shift; exec @ARGV' "$@"; }

t 30 xcrun simctl status_bar "$DEV" override --time "9:41" --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4 >/dev/null 2>&1 || true
t 120 xcrun simctl install "$DEV" "$APP" || exit 1
FAILED=""
for lang in $LANGS; do
  set -- $(where_of "$lang") || { FAILED="$FAILED $lang"; continue; }
  out="$ROOT/docs/screenshots/raw/$lang/05-takehome.png"
  tmp="${TMPDIR:-/tmp}/takehome-shot-$$.png"; rm -f "$tmp"
  t 30 xcrun simctl terminate "$DEV" "$BUNDLE" >/dev/null 2>&1 || true
  t 60 xcrun simctl launch "$DEV" "$BUNDLE" -shotMode YES -shotTab 0 -shotSheet takehome \
      -shotCurrency "$2" -sim.life.taxRegion "$3" -AppleLanguages "($lang)" -AppleLocale "$1" >/dev/null \
    && sleep "$WAIT" && t 60 xcrun simctl io "$DEV" screenshot "$tmp" >/dev/null 2>&1
  # 못 찍은 것을 찍었다고 적지 않는다 — 옛 그림이 남아 있어도 실패로 센다.
  # 앱이 뜨다 멈추면 흰 화면이 찍힌다(100KB 안쪽) — 그것도 실패다.
  if [ -s "$tmp" ] && [ "$(wc -c < "$tmp")" -gt 300000 ]; then mkdir -p "$(dirname "$out")"; mv -f "$tmp" "$out"; echo "▸ $lang  $2 · $3"
  else FAILED="$FAILED $lang"; echo "✗ $lang"; fi
done
t 30 xcrun simctl terminate "$DEV" "$BUNDLE" >/dev/null 2>&1 || true
[ -z "$FAILED" ] || { echo "못 찍은 언어:$FAILED"; exit 1; }
