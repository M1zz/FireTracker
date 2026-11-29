#!/bin/sh
# 맥 스토어 스크린샷 원본을 언어마다 찍는다 → docs/screenshots/raw/<언어>/mac-NN-*.png (창만, 1280×800pt = 2560×1600)
# 제목을 얹은 제출본(2880×1800)은 scripts/make_marketing_screenshots.py --mac 이 만든다.
#
# 사용법:
#   xcodebuild -scheme FireTracker -destination 'platform=macOS' -configuration Debug -derivedDataPath build/mac build
#   sh scripts/capture_mac_screenshots.sh build/mac/Build/Products/Debug/FireTracker.app [언어 ...]
#   - Debug 빌드여야 한다(ShotMode 는 DEBUG 에만 있다). 화면 속 데이터는 아이폰과 같은 데모 데이터(-shotMode YES -shotTab N).
#   - 레티나 화면에서 찍는다. 터미널에 '화면 기록' · '손쉬운 사용' 권한이 있어야 한다.
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$1"; shift
LANGS="$*"
[ -n "$LANGS" ] || LANGS="ko en en-GB ja zh-Hans zh-Hant es de fr it pt-BR ru th vi cs da el fi id nb nl pl sv tr ar"
WAIT="${WAIT:-7}"

locale_of() {
  case "$1" in
    ko) echo ko_KR ;; en) echo en_US ;; en-GB) echo en_GB ;; zh-Hans) echo zh_CN ;; zh-Hant) echo zh_TW ;;
    ja) echo ja_JP ;; ru) echo ru_RU ;; es) echo es_ES ;; de) echo de_DE ;; fr) echo fr_FR ;; it) echo it_IT ;;
    pt-BR) echo pt_BR ;; th) echo th_TH@calendar=gregorian ;; vi) echo vi_VN ;; cs) echo cs_CZ ;; da) echo da_DK ;;
    el) echo el_GR ;; fi) echo fi_FI ;; id) echo id_ID ;; nb) echo nb_NO ;; nl) echo nl_NL ;; pl) echo pl_PL ;;
    sv) echo sv_SE ;; tr) echo tr_TR ;; ar) echo ar_SA@calendar=gregorian ;; *) echo "$1" ;;
  esac
}

# 그 프로세스의 가장 큰 창 번호
window_of() {
  python3 - "$1" <<'EOF'
import sys, Quartz
pid = int(sys.argv[1]); best = None
for w in Quartz.CGWindowListCopyWindowInfo(Quartz.kCGWindowListOptionOnScreenOnly, Quartz.kCGNullWindowID):
    if w.get('kCGWindowOwnerPID') != pid or w.get('kCGWindowLayer', 0) != 0: continue
    b = w['kCGWindowBounds']; a = b['Width'] * b['Height']
    if best is None or a > best[0]: best = (a, w['kCGWindowNumber'])
print(best[1] if best else "")
EOF
}

shot() { # 언어 출력파일 탭번호
  lang="$1"; out="$2"; tab="$3"
  pkill -x FireTracker 2>/dev/null || true; sleep 1
  # 실행 파일을 바로 부르면 창이 안 뜬다 — open 으로 띄운다.
  # 아랍어: 아랍어 맥처럼 오른쪽에서 왼쪽으로 (실행 인자로 언어만 바꾸면 화면이 뒤집히지 않는다)
  rtl=""; [ "$lang" = ar ] && rtl="-AppleTextDirection YES -NSForceRightToLeftWritingDirection YES"
  open -n "$APP" --args -shotMode YES -shotTab "$tab" -AppleLanguages "($lang)" -AppleLocale "$(locale_of "$lang")" $rtl
  sleep "$WAIT"
  pid=$(pgrep -nx FireTracker)
  osascript -e "tell application \"System Events\" to tell (first process whose unix id is $pid)
    set frontmost to true
    set position of window 1 to {120, 80}
    set size of window 1 to {1280, 800}
  end tell" >/dev/null
  sleep 2
  mkdir -p "$(dirname "$out")"
  screencapture -x -o -l "$(window_of $pid)" "$out"
  kill "$pid" 2>/dev/null || true
  echo "  $out"
}

for lang in $LANGS; do
  echo "── $lang"
  OUT="$ROOT/docs/screenshots/raw/$lang"
  shot "$lang" "$OUT/mac-01-assets.png"    1
  shot "$lang" "$OUT/mac-02-dashboard.png" 0
  shot "$lang" "$OUT/mac-03-journey.png"   2
  shot "$lang" "$OUT/mac-04-calc.png"      3
done
