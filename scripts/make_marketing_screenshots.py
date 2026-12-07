#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""App Store 마케팅 스크린샷: 원본 캡처 + 헤드라인 → HTML → 헤드리스 Chrome (appstore-assets 스킬).

사용법: python3 scripts/make_marketing_screenshots.py [--pad] [언어 ...]   (없으면 전부)
        --only=05 면 아이폰 그림 중 이름이 05 로 시작하는 장만 다시 만든다(다른 장의 바이트를 건드리지 않는다).
        --pad 면 iPad 13" 제출본(2064x2752, ipad-NN-….png)을 만든다. 원본은 capture_ipad_screenshots.sh.
        --mac 이면 맥 제출본(2880x1800, mac-NN-….png)을 만든다. 원본은 capture_mac_screenshots.sh.

자리
  docs/screenshots/raw/<언어>/NN-….png          원본 캡처 (1320x2868, 스토어에 안 올라감)
  docs/screenshots/marketing/<로케일>/NN-….png   제출본 1242x2688 — DeployBar 가 이 폴더를 그대로 올린다
슬라이드마다 배치(layout)를 달리한다: hero-bleed · left-text · text-bottom · flat-rotate · dark
"""
import subprocess, sys, pathlib, tempfile, time

ROOT = pathlib.Path(__file__).resolve().parent.parent
RAW = ROOT / "docs" / "screenshots" / "raw"
OUT = ROOT / "docs" / "screenshots" / "marketing"
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
W, H = 1242, 2688   # 이 계정의 아이폰 제출 규격

# 앱 언어 → App Store 로케일
STORE = {"ko": "ko", "en": "en", "en-GB": "en-GB", "ja": "ja", "zh-Hans": "zh-Hans", "zh-Hant": "zh-Hant", "es": "es", "de": "de", "fr": "fr", "it": "it", "pt-BR": "pt-BR", "ru": "ru", "th": "th", "vi": "vi", "cs": "cs", "da": "da", "el": "el", "fi": "fi", "id": "id", "nb": "nb", "nl": "nl", "pl": "pl", "sv": "sv", "tr": "tr", "ar": "ar"}

# 파일 · 배치 · 언어별 (헤드라인, 보조 문장)
# 원본은 데모 데이터(설정 ▸ 데모)로 찍고, 맨 위 '데모 데이터로 보는 중' 띠를 잘라 냈다(1320x2702).
# iPad · 맥 그림(PAD_SHOTS · MAC_SHOTS)은 이 목록의 번호로 제목을 가져간다 — 앞 네 장의 순서를 바꾸지 않는다.
SHOTS = [
    ("01-dashboard.png", "hero-bleed",  {"ko": ("퇴사까지 남은 거리,<br>숫자로 확인하세요", "목표 달성률과 지난주 대비 변화를 한눈에"), "en": ("See how far you are<br>from quitting, in numbers", "Goal progress and weekly change at a glance"), "en-GB": ("See how far you are<br>from quitting, in numbers", "Goal progress and weekly change at a glance"), "ja": ("退職までの距離を、<br>数字で確かめよう", "目標達成率と先週からの変化がひと目で"), "zh-Hans": ("距离辞职还有多远，<br>用数字确认", "目标达成率与周变化一目了然"), "zh-Hant": ("距離離職還有多遠，<br>用數字確認", "目標達成率與週變化一目瞭然"), "es": ("Mide con números<br>cuánto falta para dejarlo", "Progreso del objetivo y cambio semanal de un vistazo"), "de": ("Wie weit ist dein Ausstieg?<br>Prüf es mit Zahlen", "Zielfortschritt und Wochenänderung auf einen Blick"), "fr": ("Mesurez en chiffres<br>la distance jusqu’au départ", "Avancement et variation hebdomadaire d’un coup d’œil"), "it": ("Misura con i numeri<br>quanto manca all’uscita", "Avanzamento e variazione settimanale a colpo d’occhio"), "pt-BR": ("Meça em números<br>a distância até a saída", "Progresso da meta e variação semanal num relance"), "ru": ("Расстояние до ухода<br>— в цифрах", "Прогресс цели и изменения за неделю с первого взгляда"), "th": ("ระยะทางสู่วันออกจากงาน<br>ดูด้วยตัวเลข", "ความคืบหน้าเป้าหมายและการเปลี่ยนแปลงรายสัปดาห์"), "vi": ("Khoảng cách đến ngày nghỉ việc,<br>xem bằng con số", "Tiến độ mục tiêu và thay đổi theo tuần trong tầm mắt"), "cs": ("Vzdálenost k odchodu<br>změřte čísly", "Plnění cíle a týdenní změna na první pohled"), "da": ("Mål afstanden til dit stop<br>med tal", "Målfremdrift og ugens ændring med ét blik"), "el": ("Μετρήστε με αριθμούς<br>την απόσταση ως την αποχώρηση", "Πρόοδος στόχου και εβδομαδιαία αλλαγή με μια ματιά"), "fi": ("Mittaa lopetukseen<br>jäävä matka luvuilla", "Tavoitteen eteneminen ja viikon muutos yhdellä silmäyksellä"), "id": ("Ukur jarak menuju<br>tanggal berhenti dengan angka", "Progres target dan perubahan mingguan sekilas"), "nb": ("Mål avstanden til sluttdatoen<br>med tall", "Målfremdrift og ukens endring med ett blikk"), "nl": ("Meet met cijfers<br>hoe ver je stopdatum is", "Doelvoortgang en weekverschil in één oogopslag"), "pl": ("Zmierz liczbami<br>dystans do odejścia", "Postęp celu i zmiana tygodniowa jednym spojrzeniem"), "sv": ("Mät avståndet till slutdatumet<br>med siffror", "Målframsteg och veckans förändring med en blick"), "tr": ("Bırakmaya kalan mesafeyi<br>rakamlarla görün", "Hedef ilerlemesi ve haftalık değişim tek bakışta")}),
    ("02-assets.png",    "left-text",   {"ko": ("흩어진 자산을<br>한 곳에", "부동산, 주식, 연금, 대출까지 모아 봐요"), "en": ("All your assets<br>in one place", "Property, stocks, pensions and loans together"), "en-GB": ("All your assets<br>in one place", "Property, stocks, pensions and loans together"), "ja": ("散らばった資産を<br>1か所に", "不動産、株式、年金、ローンまでまとめて確認"), "zh-Hans": ("把分散的资产<br>放在一处", "房产、股票、养老金、贷款一并查看"), "zh-Hant": ("把分散的資產<br>放在一處", "房產、股票、退休金、貸款一併檢視"), "es": ("Tus activos dispersos,<br>en un solo lugar", "Inmuebles, acciones, pensiones y préstamos juntos"), "de": ("Dein verstreutes Vermögen<br>an einem Ort", "Immobilien, Aktien, Renten und Kredite zusammen"), "fr": ("Vos actifs dispersés,<br>au même endroit", "Immobilier, actions, retraites et prêts réunis"), "it": ("Il tuo patrimonio sparso,<br>in un posto solo", "Immobili, azioni, pensioni e prestiti insieme"), "pt-BR": ("Seus ativos espalhados,<br>num só lugar", "Imóveis, ações, previdência e empréstimos juntos"), "ru": ("Рассеянные активы<br>в одном месте", "Недвижимость, акции, пенсии и кредиты вместе"), "th": ("สินทรัพย์ที่กระจัดกระจาย<br>รวมไว้ที่เดียว", "อสังหาริมทรัพย์ หุ้น บำนาญ และเงินกู้"), "vi": ("Tài sản rải rác,<br>gom về một nơi", "Bất động sản, cổ phiếu, hưu trí và khoản vay"), "cs": ("Rozptýlený majetek<br>na jednom místě", "Nemovitosti, akcie, důchody i úvěry pohromadě"), "da": ("Dine spredte aktiver<br>samlet ét sted", "Ejendom, aktier, pension og lån sammen"), "el": ("Τα διάσπαρτα περιουσιακά<br>σε ένα σημείο", "Ακίνητα, μετοχές, συντάξεις και δάνεια μαζί"), "fi": ("Hajallaan olevat varat<br>yhteen paikkaan", "Kiinteistöt, osakkeet, eläkkeet ja lainat yhdessä"), "id": ("Aset yang tersebar,<br>dikumpulkan di satu tempat", "Properti, saham, pensiun, dan pinjaman bersama"), "nb": ("Spredte eiendeler<br>samlet på ett sted", "Eiendom, aksjer, pensjon og lån sammen"), "nl": ("Je verspreide bezittingen<br>op één plek", "Vastgoed, aandelen, pensioenen en leningen samen"), "pl": ("Rozproszone aktywa<br>w jednym miejscu", "Nieruchomości, akcje, emerytury i kredyty razem"), "sv": ("Dina utspridda tillgångar<br>på ett ställe", "Fastigheter, aktier, pension och lån samlat"), "tr": ("Dağınık varlıklarınız<br>tek yerde", "Gayrimenkul, hisse, emeklilik ve krediler birlikte")}),
    ("03-journey.png",   "text-bottom", {"ko": ("목표까지 가는 길이<br>그려져요", "기간별 목표와 필요한 저축을 알려줘요"), "en": ("See the road<br>to your goal", "Goals by period and the savings you need"), "en-GB": ("See the road<br>to your goal", "Goals by period and the savings you need"), "ja": ("目標までの道のりが<br>見えてきます", "期間別の目標と必要な貯蓄がわかります"), "zh-Hans": ("通往目标的路，<br>清晰可见", "告诉你分期目标和所需储蓄"), "zh-Hant": ("通往目標的路，<br>清晰可見", "告訴你分期目標和所需儲蓄"), "es": ("El camino a tu objetivo,<br>dibujado", "Objetivos por periodo y el ahorro que necesitas"), "de": ("Der Weg zum Ziel<br>wird sichtbar", "Ziele nach Zeitraum und nötige Sparrate"), "fr": ("Le chemin vers l’objectif<br>se dessine", "Objectifs par période et épargne nécessaire"), "it": ("La strada verso l’obiettivo<br>prende forma", "Obiettivi per periodo e risparmio necessario"), "pt-BR": ("O caminho até a meta<br>ganha forma", "Metas por período e poupança necessária"), "ru": ("Путь к цели<br>становится видимым", "Цели по периодам и нужные накопления"), "th": ("เส้นทางสู่เป้าหมาย<br>เห็นชัดขึ้น", "เป้าหมายตามช่วงเวลาและเงินออมที่ต้องใช้"), "vi": ("Con đường đến mục tiêu<br>hiện rõ", "Mục tiêu theo kỳ và khoản tiết kiệm cần thiết"), "cs": ("Cesta k cíli<br>se vykreslí", "Cíle podle období a potřebné spoření"), "da": ("Vejen mod målet<br>bliver tydelig", "Mål pr. periode og den opsparing, du skal bruge"), "el": ("Ο δρόμος προς τον στόχο<br>γίνεται ορατός", "Στόχοι ανά περίοδο και η αποταμίευση που χρειάζεστε"), "fi": ("Matka tavoitteeseen<br>piirtyy näkyviin", "Jaksokohtaiset tavoitteet ja tarvittava säästö"), "id": ("Jalan menuju target<br>terlihat jelas", "Target per periode dan tabungan yang dibutuhkan"), "nb": ("Veien mot målet<br>blir tydelig", "Mål per periode og sparingen du trenger"), "nl": ("De weg naar je doel<br>wordt zichtbaar", "Doelen per periode en het spaargeld dat je nodig hebt"), "pl": ("Droga do celu<br>staje się widoczna", "Cele według okresów i potrzebne oszczędności"), "sv": ("Vägen mot målet<br>blir synlig", "Mål per period och sparandet du behöver"), "tr": ("Hedefe giden yol<br>görünür oluyor", "Döneme göre hedefler ve gereken birikim")}),
    ("04-loan.png",      "dark",        {"ko": ("대출, 저축, 은퇴까지<br>계산해 봐요", "계산한 결과는 저장해 두고 다시 불러와요"), "en": ("From loans to savings<br>to retirement", "Save results and pick them up later"), "en-GB": ("From loans to savings<br>to retirement", "Save results and pick them up later"), "ja": ("ローンも貯蓄も<br>退職後も計算", "計算結果は保存して、いつでも呼び出せます"), "zh-Hans": ("贷款、储蓄、退休，<br>都能计算", "计算结果可保存，随时再次调出"), "zh-Hant": ("貸款、儲蓄、退休，<br>都能計算", "計算結果可儲存，隨時再次叫出"), "es": ("Préstamos, ahorro<br>y retiro, calculados", "Guarda los resultados y vuélvelos a cargar"), "de": ("Kredite, Sparen und<br>Ruhestand berechnen", "Speichere Ergebnisse und lade sie später wieder"), "fr": ("Prêts, épargne et<br>retraite calculés", "Enregistrez les résultats et rechargez-les plus tard"), "it": ("Prestiti, risparmio e<br>pensione calcolati", "Salva i risultati e ricaricali più tardi"), "pt-BR": ("Empréstimos, poupança<br>e aposentadoria", "Salve os resultados e recarregue depois"), "ru": ("Кредиты, накопления<br>и пенсия — в расчёт", "Сохраняйте результаты и загружайте позже"), "th": ("เงินกู้ เงินออม<br>และเกษียณ คำนวณได้", "บันทึกผลลัพธ์แล้วเรียกกลับมาใช้ภายหลัง"), "vi": ("Khoản vay, tiết kiệm<br>và nghỉ hưu", "Lưu kết quả để tải lại khi cần"), "cs": ("Úvěry, spoření<br>i odchod spočítáte", "Výsledky uložte a později znovu načtěte"), "da": ("Lån, opsparing og<br>pension beregnes", "Gem resultater og indlæs dem senere"), "el": ("Δάνεια, αποταμίευση<br>και σύνταξη υπολογισμένα", "Αποθηκεύστε τα αποτελέσματα και φορτώστε τα αργότερα"), "fi": ("Lainat, säästäminen<br>ja eläke laskettuna", "Tallenna tulokset ja lataa ne myöhemmin"), "id": ("Pinjaman, tabungan,<br>dan pensiun terhitung", "Simpan hasil dan muat kembali nanti"), "nb": ("Lån, sparing og<br>pensjon beregnes", "Lagre resultater og last dem inn senere"), "nl": ("Leningen, sparen<br>en pensioen berekend", "Bewaar resultaten en laad ze later weer"), "pl": ("Kredyty, oszczędzanie<br>i emerytura policzone", "Zapisz wyniki i wczytaj je później"), "sv": ("Lån, sparande och<br>pension uträknat", "Spara resultat och läs in dem senare"), "tr": ("Kredi, birikim ve<br>emeklilik hesaplanır", "Sonuçları kaydedin, sonra yeniden yükleyin")}),
]

# 다섯째 장 — 세후 계산 근거. 언어마다 그 언어권의 통화 · 나라로 찍는다(scripts/capture_takehome_screenshots.sh).
# 표가 가득한 화면이라 기울이지 않는다 — 기울이면 이름과 금액이 한 줄씩 어긋나 보인다.
SHOTS.append(("05-takehome.png", "hero-bleed", {
    "ko": ("내 통화로 보고<br>내 나라 세금으로 계산", "세후 연봉과 계산 근거를 한눈에 보여 줘요"),
    "en": ("Your currency,<br>your country's taxes", "See your take-home pay and how it's worked out"),
    "en-GB": ("Your currency,<br>your country's taxes", "See your take-home pay and how it's worked out"),
    "ja": ("自分の通貨と<br>自国の税制で手取り計算", "手取り年収と計算の根拠がひと目でわかります"),
    "zh-Hans": ("用你的货币，<br>按本国税制算税后", "税后年薪和计算依据一目了然"),
    "zh-Hant": ("用你的貨幣，<br>依本國稅制算稅後", "稅後年薪和計算依據一目了然"),
    "es": ("Tu moneda,<br>los impuestos de tu país", "Tu sueldo neto y cómo se calcula, de un vistazo"),
    "de": ("Deine Währung,<br>Steuern deines Landes", "Dein Nettogehalt und wie es berechnet wird"),
    "fr": ("Votre devise,<br>les impôts de votre pays", "Votre salaire net et le détail du calcul"),
    "it": ("La tua valuta,<br>le tasse del tuo Paese", "Lo stipendio netto e come viene calcolato"),
    "pt-BR": ("Sua moeda,<br>os impostos do seu país", "Seu salário líquido e como ele é calculado"),
    "ru": ("Ваша валюта,<br>налоги вашей страны", "Зарплата после налогов и как она посчитана"),
    "th": ("สกุลเงินของคุณ<br>ภาษีของประเทศคุณ", "ดูรายได้หลังหักภาษีพร้อมที่มาของตัวเลข"),
    "vi": ("Tiền tệ của bạn,<br>thuế của nước bạn", "Xem lương sau thuế và cách tính"),
    "cs": ("Vaše měna,<br>daně vaší země", "Čistá mzda i způsob výpočtu na první pohled"),
    "da": ("Din valuta,<br>dit lands skat", "Se din løn efter skat, og hvordan den er beregnet"),
    "el": ("Το νόμισμά σας,<br>οι φόροι της χώρας σας", "Ο καθαρός μισθός και πώς υπολογίζεται"),
    "fi": ("Oma valuuttasi,<br>oman maasi verot", "Näet nettopalkkasi ja miten se on laskettu"),
    "id": ("Mata uang Anda,<br>pajak negara Anda", "Lihat gaji bersih dan cara menghitungnya"),
    "nb": ("Din valuta,<br>ditt lands skatt", "Se lønnen etter skatt og hvordan den er beregnet"),
    "nl": ("Jouw valuta,<br>belasting van je land", "Je nettosalaris en hoe het is berekend"),
    "pl": ("Twoja waluta,<br>podatki twojego kraju", "Pensja netto i sposób jej wyliczenia"),
    "sv": ("Din valuta,<br>ditt lands skatter", "Se lönen efter skatt och hur den räknats ut"),
    "tr": ("Kendi para biriminiz,<br>ülkenizin vergileri", "Net maaşınızı ve nasıl hesaplandığını görün"),
}))

# 아랍어 (한 줄이 너무 길어지면 파이썬 3.9 가 줄을 읽다 글자를 끊는다 — 따로 더한다)
AR = [("كم بقي على استقالتك؟<br>اعرفه بالأرقام", "نسبة إنجاز الهدف وتغيّر الأسبوع في لمحة"),
      ("أصولك المتفرقة<br>في مكان واحد", "العقارات والأسهم والمعاشات والقروض معًا"),
      ("طريقك إلى الهدف<br>واضح أمامك", "أهداف كل فترة والادخار الذي تحتاجه"),
      ("احسب القروض<br>والادخار والتقاعد", "احفظ النتائج وارجع إليها متى شئت"),
      ("عملتك<br>وأنظمة بلدك", "راتبك الصافي وطريقة حسابه أمامك")]
for (_, _, texts), ar in zip(SHOTS, AR):
    texts["ar"] = ar

# 색은 헤더·검색 결과 그림(make_creative_assets.py)과 맞춘다.
THEME = dict(bg="#FAF6F0", ink="#1F1B17", sub="#6E675C", dark_bg="#1F1B17", dark_ink="#FAF6F0",
             dark_sub="#B9AE9C", frame="#1F1B17", rim="#d9cfbf", glow="rgba(209,138,34,.30)")

BASE_CSS = """
* { margin:0; padding:0; box-sizing:border-box; }
html,body { width:%(W)dpx; height:%(H)dpx; overflow:hidden; }
body { background:%(bg)s; font-family:-apple-system, "SF Pro Display", "Helvetica Neue", "Apple SD Gothic Neo", sans-serif; position:relative; }
:lang(ja) body { font-family:-apple-system, "Hiragino Sans", "Hiragino Kaku Gothic ProN", sans-serif; }
:lang(zh-Hans) body { font-family:-apple-system, "PingFang SC", sans-serif; }
:lang(zh-Hant) body { font-family:-apple-system, "PingFang TC", sans-serif; }

.headline { font-size:96px; font-weight:800; color:%(ink)s; letter-spacing:-2px; line-height:1.22; text-wrap:balance; }
.sub { font-size:50px; font-weight:500; color:%(sub)s; letter-spacing:-1px; line-height:1.35; text-wrap:balance; }
:lang(ko) .headline, :lang(ko) .sub { word-break:keep-all; }
.phone { background:%(frame)s; border-radius:112px; border:3px solid %(rim)s; padding:24px;
  box-shadow: 60px 90px 120px rgba(0,0,0,.24), 20px 30px 50px rgba(0,0,0,.14); }
.phone img { width:100%%; display:block; border-radius:89px; }
"""

LAYOUTS = {
    "hero-bleed": """
.headline { text-align:center; margin-top:270px; padding:0 70px; }
.sub { text-align:center; margin-top:46px; padding:0 80px; }
.wrap { display:flex; justify-content:center; margin-top:130px; }
.phone { width:970px; }
""",
    "left-text": """
.headline { text-align:left; margin:280px 90px 0 105px; }
.sub { text-align:left; margin:44px 90px 0 109px; }
.wrap { perspective:2600px; perspective-origin:30% 30%; position:absolute; left:290px; top:960px; }
.phone { width:815px; transform:rotateY(16deg) rotateX(2deg); }
""",
    "text-bottom": """
.wrap { perspective:2800px; perspective-origin:50% 40%; display:flex; justify-content:center; margin-top:160px; }
.phone { width:850px; transform:rotateY(-10deg) rotateX(2deg); }
.headline { text-align:center; margin-top:110px; padding:0 70px; }
.sub { text-align:center; margin-top:44px; padding:0 80px; }
""",
    "flat-rotate": """
.headline { text-align:center; margin-top:250px; padding:0 70px; }
.sub { text-align:center; margin-top:46px; padding:0 80px; }
.wrap { position:absolute; left:115px; top:980px; }
.phone { width:980px; transform:rotate(-6deg); }
""",
    "dark": """
body { background:%(dark_bg)s; }
.headline { color:%(dark_ink)s; text-align:center; margin-top:270px; padding:0 70px; }
.sub { color:%(dark_sub)s; text-align:center; margin-top:46px; padding:0 80px; }
.wrap { display:flex; justify-content:center; margin-top:130px; }
.phone { width:900px; border-color:#48484e; box-shadow: 0 0 160px %(glow)s, 40px 70px 110px rgba(0,0,0,.55); }
""",
}

# 오른쪽에서 왼쪽으로 쓰는 언어(아랍어): 글은 오른쪽에서 시작하고, 기울인 기기는 거울처럼 뒤집는다.
# 가운데 맞춘 장면(hero-bleed · dark · iPad)은 dir=rtl 만으로 맞는다.
RTL = {"ar"}
# 아랍 글자는 이어 쓰여서 글자 사이를 좁히면 끊어진다. Helvetica Neue 에는 아랍 글자가 없다.
RTL_CSS = """
body { font-family:"SF Arabic","Geeza Pro",-apple-system,sans-serif; }
.headline, .sub { letter-spacing:0; }
.headline { line-height:1.3; }
"""
RTL_LAYOUTS = {
    "left-text": """
.headline { text-align:right; margin:280px 105px 0 90px; }
.sub { text-align:right; margin:44px 109px 0 90px; }
.wrap { left:auto; right:290px; perspective-origin:70% 30%; }
.phone { transform:rotateY(-16deg) rotateX(2deg); }
""",
    "text-bottom": ".phone { transform:rotateY(10deg) rotateX(2deg); }",
    "flat-rotate": ".wrap { left:auto; right:115px; } .phone { transform:rotate(6deg); }",
}

# iPad: 아이폰과 같은 제목을 쓰고, 넓은 창의 '탭 | 대시보드' 두 판이 다 보이게 판을 크게 둔다.
PAD_W, PAD_H = 2064, 2752
PAD_SHOTS = [("ipad-01-assets.png", 1, "light"), ("ipad-02-dashboard.png", 0, "light"),
             ("ipad-03-journey.png", 2, "light"), ("ipad-04-calc.png", 3, "dark")]
PAD_CSS = """
* { margin:0; padding:0; box-sizing:border-box; }
html,body { width:%(W)dpx; height:%(H)dpx; overflow:hidden; }
body { background:%(bg)s; font-family:-apple-system, "SF Pro Display", "Helvetica Neue", "Apple SD Gothic Neo", sans-serif; }
:lang(ja) body { font-family:-apple-system, "Hiragino Sans", sans-serif; }
:lang(zh-Hans) body { font-family:-apple-system, "PingFang SC", sans-serif; }
:lang(zh-Hant) body { font-family:-apple-system, "PingFang TC", sans-serif; }
.headline { font-size:112px; font-weight:800; color:%(ink)s; letter-spacing:-2px; line-height:1.18; text-align:center;
  text-wrap:balance; margin-top:190px; padding:0 140px; }
.sub { font-size:56px; font-weight:500; color:%(sub)s; line-height:1.35; text-align:center; text-wrap:balance;
  margin-top:40px; padding:0 160px; }
:lang(ko) .headline, :lang(ko) .sub { word-break:keep-all; }
.wrap { display:flex; justify-content:center; margin-top:110px; }
.pad { width:1720px; background:%(frame)s; border-radius:96px; border:3px solid %(rim)s; padding:34px;
  box-shadow: 50px 80px 120px rgba(0,0,0,.22), 16px 26px 46px rgba(0,0,0,.12); }
.pad img { width:100%%; display:block; border-radius:64px; }
body.dark { background:%(dark_bg)s; }
body.dark .headline { color:%(dark_ink)s; } body.dark .sub { color:%(dark_sub)s; }
body.dark .pad { border-color:#48484e; box-shadow: 0 0 160px %(glow)s, 40px 70px 110px rgba(0,0,0,.55); }
"""
PAD_BODY = '<div class="headline">{h}</div><div class="sub">{s}</div><div class="wrap"><div class="pad"><img src="{img}"></div></div>'

# 맥: 같은 제목을 한 줄로 위에 두고, 창(왼쪽 탭 | 오른쪽 대시보드)을 아래 끝까지 크게 세운다.
MAC_W, MAC_H = 2880, 1800
MAC_SHOTS = [("mac-01-assets.png", 1, "light"), ("mac-02-dashboard.png", 0, "light"),
             ("mac-03-journey.png", 2, "light"), ("mac-04-calc.png", 3, "dark")]
MAC_CSS = """
* { margin:0; padding:0; box-sizing:border-box; }
html,body { width:%(W)dpx; height:%(H)dpx; overflow:hidden; }
body { background:%(bg)s; font-family:-apple-system, "SF Pro Display", "Helvetica Neue", "Apple SD Gothic Neo", sans-serif; }
:lang(ja) body { font-family:-apple-system, "Hiragino Sans", sans-serif; }
:lang(zh-Hans) body { font-family:-apple-system, "PingFang SC", sans-serif; }
:lang(zh-Hant) body { font-family:-apple-system, "PingFang TC", sans-serif; }
.top { height:400px; display:flex; flex-direction:column; justify-content:center; align-items:center; padding:0 160px; }
.headline { font-size:100px; font-weight:800; color:%(ink)s; letter-spacing:-2px; line-height:1.12; text-align:center; text-wrap:balance; }
.sub { font-size:48px; font-weight:500; color:%(sub)s; line-height:1.3; text-align:center; text-wrap:balance; margin-top:26px; }
:lang(ko) .headline, :lang(ko) .sub { word-break:keep-all; }
.win { position:absolute; left:320px; top:400px; width:2240px; border-radius:30px 30px 0 0; overflow:hidden;
  border:2px solid %(rim)s; border-bottom:0; box-shadow: 0 30px 120px rgba(0,0,0,.22), 0 8px 30px rgba(0,0,0,.10); }
.win img { width:100%%; display:block; }
body.dark { background:%(dark_bg)s; }
body.dark .headline { color:%(dark_ink)s; } body.dark .sub { color:%(dark_sub)s; }
body.dark .win { border-color:#48484e; box-shadow: 0 0 180px %(glow)s, 0 30px 120px rgba(0,0,0,.55); }
"""
MAC_BODY = '<div class="top"><div class="headline">{h}</div><div class="sub">{s}</div></div><div class="win"><img src="{img}"></div>'

TEXT_FIRST = '<div class="headline">{h}</div><div class="sub">{s}</div><div class="wrap"><div class="phone"><img src="{img}"></div></div>'
PHONE_FIRST = '<div class="wrap"><div class="phone"><img src="{img}"></div></div><div class="headline">{h}</div><div class="sub">{s}</div>'
HTML = '<!doctype html><html lang="{lang}"{dir}><head><meta charset="utf-8"><style>{css}</style></head><body>{body}</body></html>'


def dir_attr(lang):
    return ' dir="rtl"' if lang in RTL else ""


def raw_for(lang, fname):
    p = RAW / lang / fname
    return p if p.exists() else RAW / fname


def main(langs, only=None):
    tmp = pathlib.Path(tempfile.mkdtemp())
    vals = dict(THEME, W=W, H=H)
    for lang in langs:
        out_dir = OUT / STORE[lang]
        out_dir.mkdir(parents=True, exist_ok=True)
        for fname, layout, texts in SHOTS:
            if only and not fname.startswith(only):
                continue
            h, s = texts[lang]
            src = raw_for(lang, fname)
            assert src.exists(), f"원본 없음: {src}"
            tpl = PHONE_FIRST if layout == "text-bottom" else TEXT_FIRST
            css = BASE_CSS % vals + LAYOUTS[layout] % vals if "%(" in LAYOUTS[layout] else BASE_CSS % vals + LAYOUTS[layout]
            if lang in RTL:
                css += RTL_CSS + RTL_LAYOUTS.get(layout, "")
            html = tmp / f"{lang}-{fname}.html"
            html.write_text(HTML.format(lang=lang, dir=dir_attr(lang), css=css, body=tpl.format(h=h, s=s, img=src.as_uri())), encoding="utf-8")
            out = out_dir / fname
            render(html, out, W, H, tmp)


def render(html, out, w, h, tmp):
    # Chrome 은 그림을 다 쓰고도 안 끝나거나, 아무것도 안 그리고 끝날 때가 있다.
    # 파일이 생기고 크기가 멈추면 다 된 것으로 보고 닫는다. 세 번까지 한다.
    for _ in range(3):
        out.unlink(missing_ok=True)
        proc = subprocess.Popen([CHROME, "--headless=new", f"--screenshot={out}", f"--window-size={w},{h}",
                                 "--force-device-scale-factor=1", "--hide-scrollbars", "--disable-gpu",
                                 "--no-first-run", "--disable-extensions", "--disable-background-networking",
                                 "--virtual-time-budget=3000", "--allow-file-access-from-files",
                                 f"--user-data-dir={tmp / 'chrome'}", html.as_uri()],
                                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        size, deadline = -1, time.time() + 90
        while time.time() < deadline:
            time.sleep(1)
            now = out.stat().st_size if out.exists() else -1
            if now > 0 and now == size:
                break
            if proc.poll() is not None and now <= 0:
                break
            size = now
        proc.kill(); proc.wait()
        if out.exists() and out.stat().st_size > 0:
            break
    else:
        raise SystemExit(f"Chrome 이 그리지 못했다: {out}")
    print("rendered", out.relative_to(ROOT))


def main_pad(langs):
    tmp = pathlib.Path(tempfile.mkdtemp())
    css = PAD_CSS % dict(THEME, W=PAD_W, H=PAD_H)
    for lang in langs:
        out_dir = OUT / STORE[lang]
        out_dir.mkdir(parents=True, exist_ok=True)
        for fname, idx, tone in PAD_SHOTS:
            h, s = SHOTS[idx][2][lang]
            src = RAW / lang / fname
            assert src.exists(), f"원본 없음: {src}"
            html = tmp / f"{lang}-{fname}.html"
            body = PAD_BODY.format(h=h, s=s, img=src.as_uri())
            html.write_text(HTML.format(lang=lang, dir=dir_attr(lang), css=css + (RTL_CSS if lang in RTL else ""),
                                        body=body).replace("<body>", f'<body class="{tone}">'),
                            encoding="utf-8")
            render(html, out_dir / fname, PAD_W, PAD_H, tmp)


def main_mac(langs):
    tmp = pathlib.Path(tempfile.mkdtemp())
    css = MAC_CSS % dict(THEME, W=MAC_W, H=MAC_H)
    for lang in langs:
        out_dir = OUT / STORE[lang]
        out_dir.mkdir(parents=True, exist_ok=True)
        for fname, idx, tone in MAC_SHOTS:
            h, s = SHOTS[idx][2][lang]
            src = RAW / lang / fname
            assert src.exists(), f"원본 없음: {src}"
            html = tmp / f"{lang}-{fname}.html"
            # 한 줄로 — 중국어 · 일본어는 띄어 쓰지 않으므로 그냥 붙인다.
            one_line = h.replace("<br>", "" if lang in ("ja", "zh-Hans", "zh-Hant") else " ")
            body = MAC_BODY.format(h=one_line, s=s, img=src.as_uri())
            html.write_text(HTML.format(lang=lang, dir=dir_attr(lang), css=css + (RTL_CSS if lang in RTL else ""),
                                        body=body).replace("<body>", f'<body class="{tone}">'),
                            encoding="utf-8")
            render(html, out_dir / fname, MAC_W, MAC_H, tmp)


if __name__ == "__main__":
    args = sys.argv[1:]
    if "--mac" in args:
        args.remove("--mac")
        main_mac(args or list(STORE))
    elif "--pad" in args:
        args.remove("--pad")
        main_pad(args or list(STORE))
    else:
        only = next((a.split("=", 1)[1] for a in args if a.startswith("--only=")), None)
        args = [a for a in args if not a.startswith("--only=")]
        main(args or list(STORE), only)
