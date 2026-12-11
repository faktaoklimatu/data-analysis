# 11_kompenzace_nastroje.R – kdo by dostal kompenzaci ETS2 podle různých pravidel (SILC 2024)
#
# Otázka: naše „zranitelné domácnosti“ (R/09) úřady identifikovat neumějí (neznají palivo ani dopad ETS2).
# Jak dobře je zasáhnou nástroje, které stojí na údajích, jež stát má?
#
# Pro každé pravidlo: kdo dostane jakou částku -> měříme
#   naklad_mld        roční náklad (mld. Kč, ceny a příjmy 2028)
#   podil_k_zranit    kolik % peněz skončí u zranitelných (zbytek = únik)
#   pokryti_zranit    kolik % zranitelných dostane aspoň něco (zbytek = mezery)
#   vyrovnano_zranit  kolik % souhrnného dopadu ETS2 na zranitelné podpora vyrovná (sum min(platba, dopad) / sum dopad)
#   plne_vyrovnani    kolik % zranitelných dostane aspoň celý svůj dopad
# Vše ve scénáři A a B (cena povolenky).
#
# Pravidla (částka vždy měsíčně):
#   0 ideal          každé zranitelné domácnosti přesně její dopad (srovnávací strop: dokonalé cílení)
#   1 plosne         stejná částka všem domácnostem
#   2 decily_1_4     stejná částka domácnostem v 1.–4. decilu (cílení jen podle příjmu)
#   3 davky_bydleni  stejná částka příjemcům dávek na bydlení (SILC 2024: příspěvek na bydlení PBYDL nebo
#                    dávky hmotné nouze HM_NOUZE > 0) – přiblížení dnešní superdávky (v SILC podhlášeno)
#   4 paq_pausal     příjemci dávek na bydlení: +20 % energetického paušálu (460–860 Kč podle velikosti), návrh PAQ a CVF
#   5 decily_1_4_RD  stejná částka 1.–4. decilu v rodinných domech (příjem + typ bydlení, oboje úřad ověří)
#   9 RD_zaklad_tuha 1.–4. decil v RD 600 Kč + RD na tuhá paliva (uhlí i dřevo) příplatek 850 Kč
#                    (scénář A; B úměrně) – příklad do textu
#  10 RD_tuha_taper  jako 9, ale místo ostré hranice postupné snižování (plně do 3. decilu, nula na hranici 5. decilu)
#  11 RD_byt_plyn    10 + byty s vlastním plynovým kotlem 570 Kč (A)
#  12 RD_byty_vse    11 + byty na teple ze zdroje v ETS2 500 Kč (A)
#  13 pal_vlastni    nárok podle vlastního fosilního vytápění k rozhodnému dni (kap. 5.2 návrhu): RD uhlí/dřevo, RD plyn,
#                    byt plyn; částka = průměrný dopad ETS2 na zranitelné v dané skupině (zaokrouhleno na 10 Kč), se snižováním.
#                    Pozn.: „byt plyn“ v SILC (BD & ZDROJ_ENER 2) zahrnuje i domovní kotelny – nejdou odlišit.
#  14 pal_vlastni_teplo  13 + byty na teple ze zdroje v ETS2 (přes adresy od dodavatele), částka stejně
#  15 duchod_podm    jako 14, ale jen domácnostem s důchodcem (PRDUCH + NPDUCH > 0) – příplatek k důchodu
#                    vyplácený ČSSZ, podmíněný příjmem domácnosti a palivem. Doplněk přes úřad práce pro domácnosti
#                    bez důchodce = rozdíl 14 − 15 (14 a „15 + doplněk“ jsou tedy totéž pravidlo, liší se jen kanálem výplaty).
#   7 paq_balik      celý návrh PAQ a CVF: sleva na poplatníka + valorizace důchodů + paušál
#                    (sleva a důchody nejdou ze SKF)
#   8 paq_bez_slevy  totéž bez slevy na poplatníka
#   6 decily_1_4_pal stejná částka 1.–4. decilu, které topí uhlím/dřevem nebo plynem
#                    (příjem + palivo – vyžaduje údaj o palivu)
#   + varianty pal_vlastni_teplo_drevo, pal_vlastni_teplo_vse a cil_sleva_duchod (popis u definice v sekci 8)
# Jednotná částka u 1, 2, 3, 5, 6 = průměrný dopad ETS2 na zranitelnou domácnost v daném scénáři.
#
# Populace: všechny domácnosti; byty na teple rozdělené na část v ETS2 (podíl f_teplo_ets2 z 09, s nákladem na vytápění)
# a část mimo ETS2 (zbytek váhy, jen PHM, nezranitelné) – stejně jako počty v R/09.
#
# Vstupy: datový rámec `s` a pomocné funkce z 09_silc_archetypy.R (není-li v prostředí, skript si 09 spustí sám);
#   SILC soubory H a J (dávky, důchody, pracující, DOM_EA, ZIVMIN, NAKLADY, DDUCH); ../data/eru/eru_teplo_2024.csv;
#   parametry p$... z 02_parametry.R. ZAK_KOTLE_TIS lze nastavit před source() (citlivost v R/16).
# Výstupy (OUT_DIR): 11_kompenzace_nastroje, 11_kompenzace_parametry, 11_prubeh_platby, 11_prubeh_platby_teplo_vse,
#   11_prubeh_paq, 11_rezerva_dom_ea, 11_superdavka_narok, 11_superdavka_narok_duchodce, 11_prijemci_starobni,
#   11_varianta_tuha_jednotna, 11_rd_zdroj_prijem, 11_castky_podle_roku, 11_teplo_pasma, 11_rd_uhli_plna,
#   11_platba_p40 (vše .csv).
# Spuštění: ze složky R/ po 09_silc_archetypy.R (v run_all.R ve stejném prostředí); jinak si 09 spustí sám.
#
# OBSAH
#   1. Nastavení
#   2. Dávky, důchody a pracující ze SILC
#   3. Populace (byty na teple v ETS2 / mimo)
#   4. RD na dřevo a biomasu: nárok na platbu
#   5. Zakázané kotle (bez platby)
#   6. Byty na teple: pásma podle emisí lokality
#   7. Pomocné parametry: valorizace, paušál, postupné snižování (taper)
#   8. Vyhodnocení pravidel kompenzace (scénáře A, B)
#   9. Kontrolní výpis
#  10. Parametry citované v textu (B7)
#  11. Průběh platby 2028–2032 s odečtem valorizace důchodů
#  12. Průběh návrhu PAQ a CVF 2028–2032
#  13. Zakázané kotle a cílená sleva: ukazatele, zápis parametrů
#  14. Rezerva zranitelných podle pracovní aktivity
#  15. Nárok na superdávku a příjemci se starobním důchodcem
#  16. Varianta: jednotná částka pro RD na tuhá paliva
#  17. Doplňkové tabulky do textu
#
# Historie hlavních změn: 23. 11. 2026 kompenzuje se jen vytápění (bez PHM); 25. 11. platba podle hlavního zdroje;
#   7. 12. zakázané kotle, ČNB inflace pro valorizaci, pracující z osobního souboru; 9. 12. zakázané kotle
#   v hlavním výpočtu; 10. 12. jednotná částka pro RD na tuhá paliva a dvě pásma tepla.

# ==== 1. Nastavení ====
suppressPackageStartupMessages({ library(dplyr); library(readr); library(tidyr) })
if (!exists("s") || !is.data.frame(s) || !"f_teplo_ets2" %in% names(s)) source("09_silc_archetypy.R", echo = FALSE)
OUT_DIR <- if (exists("OUT_DIR")) OUT_DIR else "output"
# Inflace z ETS2 pro valorizaci důchodů: ČNB, ZoMP léto 2025, box 1 – 0,9 p. b. při 57 €/t (7. 12. 2026)
CNB_INFL_PB <- 0.9; CNB_CENA_EUR <- 57

# ==== 2. Dávky, důchody a pracující ze SILC ====
# Údaje, které stát o domácnosti zná (dávky na bydlení, důchody, pracující) – podle nich se cílí pravidla.

# dávky na bydlení ze SILC (ročně, Kč)
dav <-cti_silc_h(SILC_ROK) %>%
  transmute(DOMAC_ID = num(DOMAC_ID), pbydl = coalesce(num(PBYDL), 0), hmn = coalesce(num(HM_NOUZE), 0),
            n_duch = coalesce(num(PRDUCH), 0) + coalesce(num(NPDUCH), 0),
            duch_rok = coalesce(num(DUCH_C), 0))   # důchody domácnosti celkem, Kč/rok (rok před šetřením)
# pracující = osoby s příjmem ze zaměstnání nebo podnikání v roce před šetřením (osobní soubor SILC);
# jen ti slevu na poplatníka skutečně uplatní (do 7. 12. 2026 EA z domácností, tedy i nezaměstnaní)
prac <- cti_silc(SILC_ROK, "J") %>%
  transmute(DOMAC_ID = num(DOMAC_ID), prac = coalesce(num(HP_HZAM), 0) > 0 | coalesce(num(HP_PODN), 0) > 0) %>%
  group_by(DOMAC_ID) %>% summarise(n_prac = sum(prac), .groups = "drop")
dav <- dav %>% left_join(prac, by = "DOMAC_ID") %>% mutate(n_prac = coalesce(n_prac, 0L))
x <- s %>% left_join(dav, by = "DOMAC_ID") %>%
  mutate(davka_bydleni = (pbydl > 0) | (hmn > 0))

# ==== 3. Populace (byty na teple v ETS2 / mimo) ====
# Rozdělení bytů na teple na část v ETS2 a mimo je už v `s` z 09 (B3, sloupec ut_ets2; podíl podle kraje,
# viz TEPLO_VAHA_KRAJ), tady se jen převezme. Dál jen domácnosti s kladným příjmem.
x_in <- x %>% mutate(w_pop = w, teplo_v_ets2 = archetyp == TEPLO & ut_ets2)
pop <- x_in %>% filter(!is.na(prijem_rok), prijem_rok > 0)

# ==== 4. RD na dřevo a biomasu: nárok na platbu ====
# Každá RD domácnost na dřevo se rozdělí na řádek s nárokem (váha w * DREVO_NAROK) a bez nároku (zbytek).
# Dnes DREVO_NAROK = 1: nárok mají všechny (úřad palivo nepozná). Níže historie úvahy.
# Domy na dřevo s ručním kotlem (7. 12. 2026): kontrola kotle odliší jen kotle, které uhlí spálit neumí (automatické
# na pelety, zplyňovací jen na dřevo). Ostatní RD na dřevo a biomasu nejde z platby vyřadit a dostanou částku pro uhlí.
# Podíl nevyřaditelných: ruční prohořívací a odhořívací kotle na biomasu 225 z 354 tis. (Lyčka, TZB-info 2023). Horní mez DREVO_NAROK_MAX: vyřadit jdou jen automatické (320 z 354 tis.). Každá RD domácnost na dřevo
# se rozdělí na dva řádky s vahami w * P (dostane platbu) a w * (1 - P); součty vah se nemění, počty ve vzorku
# počítat přes n_distinct(DOMAC_ID).
# Od 10. 12. 2026 jednotná částka pro všechny RD s kotlem na tuhá paliva (viz CASTKA_TUHA): úřad nepozná palivo ani podle
# typu kotle (automatické i zplyňovací kotle pálí i uhlí) -> nárok mají všechny RD na dřevo a biomasu.
DREVO_NAROK <- as.numeric(Sys.getenv("ETS2_DREVO_NAROK", 1))
DREVO_NAROK_MAX <- 1
pop$drevo_narok <- FALSE
dr <- pop$typ == "RD" & pop$ZDROJ_ENER %in% 4
pop <- bind_rows(pop[!dr, ],
                 pop[dr, ] %>% mutate(w_pop = w_pop * DREVO_NAROK, drevo_narok = TRUE),
                 pop[dr, ] %>% mutate(w_pop = w_pop * (1 - DREVO_NAROK)))
cat("RD na dřevo s nárokem (podíl", round(DREVO_NAROK, 3), "):", round(sum(pop$w_pop[pop$drevo_narok]) / 1000), "tis.\n")

# ==== 5. Zakázané kotle (bez platby) ====
# Řádky RD na uhlí a na dřevo se dále rozdělí na podíl se zakázaným kotlem (zakazany = TRUE, bez platby) a zbytek.
# (Zavedeno 7. 12. 2026, v hlavním výpočtu od 9. 12. 2026.) Od 1. 9. 2024 nesmí topit kotle 1. a 2. emisní třídy.
# Dům s takovým kotlem platbu nedostane (neprojde kontrolou kotle); stát u něj má přednostně zajistit výměnu zdroje.
# Odhad podílu: v roce 2022 316 tis. kotlů tř. 1–2 (prohořívací 196, odhořívací 120 tis.; Lyčka, TZB-info 2023),
# k zákazu asi 150 tis. (MŽP, 20. 5. 2024) -> ubylo stejně u obou typů (150/316). Rozdělení na uhlí a biomasu podle
# podílu paliva u daného typu kotle. Zakázané kotle mají chudší domácnosti zhruba stejně často jako ostatní
# (52 vs. 48 % v horním odhadu), proto stejný podíl pro všechny. Veřejné odhady 2026: 100–150 tis.
# Počet zakázaných kotlů k zákazu (tis.): hlavní výpočet 150 (MŽP), citlivost 100 (dolní veřejný odhad 2026),
# spouští R/16_citlivost_zakazane_kotle.R nastavením ZAK_KOTLE_TIS před source().
if (!exists("ZAK_KOTLE_TIS")) ZAK_KOTLE_TIS <- 150
ZK <- ZAK_KOTLE_TIS / 316
zak_uhli  <- ZK * (196 * 38 / 197 + 120 * 154 / 220)            # tis. zakázaných kotlů na uhlí
zak_bio   <- ZK * (196 * 159 / 197 + 120 * 66 / 220)            # tis. zakázaných kotlů na biomasu
ZAKAZ_UHLI  <- zak_uhli / 313                                   # podíl ze všech kotlů na uhlí
ZAKAZ_DREVO <- zak_bio / 354                                    # podíl ze všech kotlů na biomasu (nárok mají všechny, 10. 12. 2026)
pop$zakazany <- FALSE
f_z <- ifelse(pop$drevo_narok, ZAKAZ_DREVO, ifelse(pop$archetyp == "RD uhlí", ZAKAZ_UHLI, 0))
tz <- f_z > 0
pop <- bind_rows(pop[!tz, ],
                 pop[tz, ] %>% mutate(w_pop = w_pop * (1 - f_z[tz])),
                 pop[tz, ] %>% mutate(w_pop = w_pop * f_z[tz], zakazany = TRUE))
cat("Zakázané kotle (bez platby):", round(sum(pop$w_pop[pop$zakazany]) / 1000), "tis. domácností\n")

# ==== 6. Byty na teple: pásma podle emisí lokality ====
# Byty na teple ze zdroje v ETS2 ve dvou pásmech podle emisí lokality (od 10. 12. 2026): ERÚ, výsledné ceny tepla 2024,
# podíl paliv za cenovou lokalitu. Malé zdroje (do 20 MWt, dodávka nejvýš výkon × 3 000 h) s uhlím + plynem >= 50 %:
# pásmo uhlí (uhlí >= 50 %) a pásmo plyn a smíšené. Emisní faktor tepla jako v 09. Částka pásma = průměrné zdražení
# tepla zranitelných × EF pásma / EF celého výběru. Byt z SILC nejde přiřadit k lokalitě -> řádky bytů na teple v ETS2
# rozdělené vahami podle podílu tepla pásem (předpoklad stejné spotřeby na byt). Výtopny hlavně na biomase (uhlí + plyn
# < 50 %) zůstávají mimo: ETS2 by jejich teplo zdražilo asi o 20 Kč měsíčně (11_teplo_pasma.csv).
zaokr10 <- function(x) floor(x / 10 + 0.5) * 10
e_t <- read_csv(file.path("..", "data", "eru", "eru_teplo_2024.csv"), show_col_types = FALSE)
gj_t <- rowSums(e_t[grep("_mnozstvi_gj$", names(e_t))], na.rm = TRUE)
u_t <- coalesce(e_t$uhli_pct, 0); pl_t <- coalesce(e_t$plyn_pct, 0)
maly <- !is.na(e_t$vykon_mwt) & e_t$vykon_mwt <= 20 & gj_t <= e_t$vykon_mwt * 3.6 * 3000
ef_t <- (pl_t / 100 * p$EF[["plyn"]] / p$DT_EFF_ZDROJ + u_t / 100 * p$EF[["hnede"]] / p$DT_EFF_UHLI) / (1 - p$DT_ZTRATY)
pasmo <- case_when(!maly ~ NA_character_, u_t >= 50 ~ "uhlí", u_t + pl_t >= 50 ~ "plyn a smíšené", TRUE ~ "biomasa")
TEPLO_PASMA <- tibble(pasmo, gj = gj_t, ef = ef_t) |> filter(!is.na(pasmo)) |> group_by(pasmo) |>
  summarise(lokalit = n(), teplo_tis_gj = sum(gj) / 1e3, ef_kg_gj = sum(ef * gj) / sum(gj), .groups = "drop")
vyb <- TEPLO_PASMA$pasmo != "biomasa"
EF_VYBER <- sum(TEPLO_PASMA$ef_kg_gj[vyb] * TEPLO_PASMA$teplo_tis_gj[vyb]) / sum(TEPLO_PASMA$teplo_tis_gj[vyb])
EF_P <- setNames(TEPLO_PASMA$ef_kg_gj, TEPLO_PASMA$pasmo)
PODIL_TEPLO_UHLI <- TEPLO_PASMA$teplo_tis_gj[TEPLO_PASMA$pasmo == "uhlí"] / sum(TEPLO_PASMA$teplo_tis_gj[vyb])
pop$teplo_uhli <- FALSE
tt <- pop$teplo_v_ets2
pop <- bind_rows(pop[!tt, ],
                 pop[tt, ] %>% mutate(w_pop = w_pop * (1 - PODIL_TEPLO_UHLI)),
                 pop[tt, ] %>% mutate(w_pop = w_pop * PODIL_TEPLO_UHLI, teplo_uhli = TRUE))
cat("Byty na teple z uhelné výtopny (podíl", round(PODIL_TEPLO_UHLI, 3), "):",
    round(sum(pop$w_pop[pop$teplo_uhli]) / 1000), "tis.\n")

# ==== 7. Pomocné parametry: valorizace, paušál, postupné snižování (taper) ====

# valorizace: PAQ 5,54 mld. Kč/rok; SILC počítá všechny důchodce (PRDUCH + NPDUCH, 2,7 mil.) -> částka kalibrovaná na stejný úhrn
DUCH_KC <- 5.54e9 / 12 /
  sum((coalesce(num(dav$n_duch), 0))[match(pop$DOMAC_ID, dav$DOMAC_ID)] * pop$w_pop)
pausal <- function(n) c(2300, 2800, 3300, 3800, 4300)[pmin(pmax(n, 1), 5)]   # Kč/měsíc, zákon 151/2025 Sb.
pal_ets2 <- pop$archetyp %in% c("RD uhlí", "RD plyn", "byt plyn") | (pop$ZDROJ_ENER %in% c(2, 3))

# postupné snižování (taper): plná platba do horní hranice 3. decilu ekvivalizovaného příjmu (příjem / SJ;
# před C8 příjem / odmocnina z počtu osob), pak lineárně k nule na horní hranici 5. decilu -> žádný skok na hranici nároku
eq <- pop$prijem_rok / pop$sj   # spotřební jednotky OECD (SJ), stejně jako decily v 09 (C8)
wq <- function(x, w, p) { o <- order(x); cw <- cumsum(w[o]) / sum(w); x[o][which(cw >= p)[1]] }
EQ_P30 <- wq(eq, pop$w_pop, 0.3); EQ_P50 <- wq(eq, pop$w_pop, 0.5)
taper <- pmin(1, pmax(0, (EQ_P50 - eq) / (EQ_P50 - EQ_P30)))
cat("Taper: plná platba do", round(EQ_P30 / 12), "Kč/měs. (ekviv.), nula od", round(EQ_P50 / 12), "Kč/měs.\n")

# ==== 8. Vyhodnocení pravidel kompenzace (scénáře A, B) ====
# vyhodnot(sc): pro každé pravidlo roční platbu na domácnost a ukazatele cílení (náklad, únik, pokrytí, vyrovnání).
# Dopad = zdražení vytápění kvůli ETS2 (PHM se nekompenzují). Vedlejší efekt: plní CASTKY, UHLI_ZDRAZENI, T_PRUM.
CASTKY <- list(); UHLI_ZDRAZENI <- list(); T_PRUM <- list()
CASTKA_TUHA <- 500   # Kč/měs., scénář A
KC_OSOBA_CIL <- function(rozpocet, osoby) rozpocet / osoby   # Kč/rok na domácnost s pracujícím či důchodcem při daném rozpočtu
# vážený medián: pokrytí typické zranitelné domácnosti = medián podílu platby na jejím zdražení vytápění,
# včetně zranitelných, které nedostanou nic (0 %)
wmed <- function(x, w) { o <- order(x); x <- x[o]; cw <- cumsum(w[o]) / sum(w); x[which(cw >= 0.5)[1]] }
pokr_typ <- function(komp, dop, w, sel) { s <- sel & dop > 0; 100 * wmed(komp[s] / dop[s], w[s]) }
vyhodnot <- function(sc) {
  dopad <- pop[[paste0(sc, "_vytapeni")]]   # Kč/rok; jen vytápění, PHM se nekompenzují (od 23. 11. 2026)
  z <- pop$zranitelne; wt <- pop$w_pop
  prum_z <- sum(dopad[z] * wt[z]) / sum(wt[z])               # průměrný dopad na zranitelnou domácnost, Kč/rok
  d14 <- pop$decil %in% 1:4
  # částky pro 13/14: průměrný dopad na zranitelné ve skupině, Kč/rok (zaokrouhleno na 10 Kč měsíčně)
  skup_pal <- ifelse(pop$teplo_uhli, "teplo uhlí",
                     ifelse(pop$teplo_v_ets2, "teplo",
                            ifelse(pop$archetyp %in% c("RD uhlí", "RD plyn", "byt plyn"), pop$archetyp, NA)))
  # výše platby = průměrné zdražení HLAVNÍHO zdroje vytápění u zranitelných ve skupině (platba se řídí
  # jen hlavním zdrojem, vedlejší plyn/uhlí nevyrovnává). Hodnotí se ale proti celému zdražení vytápění (dopad).
  hlavni <- dplyr::case_when(pop$ZDROJ_ENER %in% 2 ~ pop[[paste0(sc, "_plyn")]] +
                               ifelse(pop$ut_ets2, pop[[paste0(sc, "_teplo")]], 0),
                             pop$ZDROJ_ENER %in% 3 ~ pop[[paste0(sc, "_uhli")]],
                             pop$VYTAPENI %in% 1 & pop$ut_ets2 ~ pop[[paste0(sc, "_teplo")]], TRUE ~ 0)
  cast_pal <- sapply(c("RD uhlí", "RD plyn", "byt plyn", "teplo"), function(g) {
    k <- z & skup_pal %in% g; round(sum(hlavni[k] * wt[k]) / sum(wt[k]) / 12, -1) * 12 })
  # Jednotná částka pro RD s legálním kotlem na tuhá paliva (uhlí i biomasa), 10. 12. 2026: 500 Kč (A), mezi průměrným
  # zdražením všech RD na tuhá paliva v plném nároku (260 Kč) a zranitelných (840 Kč); domy na dřevo jsou zhruba stejně
  # chudé jako na uhlí (11_rd_zdroj_prijem.csv). Klíč "RD uhlí" znamená dál RD na tuhá paliva. B úměrně ceně povolenky.
  UHLI_ZDRAZENI[[sc]] <<- cast_pal[["RD uhlí"]] / 12
  cast_pal["RD uhlí"] <- round(CASTKA_TUHA * p$SCEN[[ifelse(sc == "A", "A_hranice_45EUR2020", "B_futures_Dec28")]] /
                                 p$SCEN[["A_hranice_45EUR2020"]], -1) * 12
  cat("Scénář", sc, "– částky pro nárok podle paliva (Kč/měs.):",
      paste(names(cast_pal), cast_pal / 12, collapse = " | "), "\n")
  # teplo ve dvou pásmech podle emisí lokality (viz TEPLO_PASMA)
  t_prum <- cast_pal[["teplo"]] / 12; T_PRUM[[sc]] <<- t_prum
  cast_pal["teplo"] <- zaokr10(t_prum * EF_P[["plyn a smíšené"]] / EF_VYBER) * 12
  cast_pal["teplo uhlí"] <- zaokr10(t_prum * EF_P[["uhlí"]] / EF_VYBER) * 12
  CASTKY[[sc]] <<- cast_pal / 12
  pl_pal <- ifelse(is.na(skup_pal), 0, cast_pal[ifelse(is.na(skup_pal), "teplo", skup_pal)])
  pl_pal <- ifelse(pop$drevo_narok, cast_pal["RD uhlí"], pl_pal)   # RD na dřevo a biomasu: stejná částka jako uhlí
  pl_pal <- ifelse(pop$zakazany, 0, pl_pal)   # zakázaný kotel: bez platby, přednostně výměna
  pravidla <- list(
    ideal          = ifelse(z, dopad, 0),
    plosne         = rep(prum_z, nrow(pop)),
    decily_1_4     = ifelse(d14, prum_z, 0),
    davky_bydleni  = ifelse(pop$davka_bydleni, prum_z, 0),
    paq_pausal     = ifelse(pop$davka_bydleni, 0.2 * pausal(pop$osoby) * 12, 0),
    decily_1_4_RD  = ifelse(d14 & pop$typ == "RD", prum_z, 0),
    decily_1_4_pal = ifelse(d14 & pal_ets2, prum_z, 0),
    # příklad do textu: základ pro 1.–4. decil v RD + příplatek RD na tuhá paliva (uhlí i dřevo, nárok k rozhodnému dni);
    # historická pravidla (říjen 2026): částky 600 + 850 Kč/měsíc odvozené od tehdejšího průměrného dopadu 779 Kč;
    # teď se jen škálují poměrem k aktuálnímu prum_z, slouží ke srovnání, hlavní návrh je pal_vlastni_teplo
    RD_zaklad_tuha = ifelse(d14 & pop$typ == "RD", prum_z * 600 / 779, 0) +
                     ifelse(d14 & pop$archetyp == "RD uhlí", prum_z * 850 / 779, 0),
    # totéž s postupným snižováním místo ostré hranice 4. decilu
    RD_tuha_taper  = taper * (ifelse(pop$typ == "RD", prum_z * 600 / 779, 0) +
                              ifelse(pop$archetyp == "RD uhlí", prum_z * 850 / 779, 0)),
    # + byty s vlastním plynovým kotlem (ověření přes odběrné místo plynu): 570 Kč (A), se snižováním
    RD_byt_plyn    = taper * (ifelse(pop$typ == "RD", prum_z * 600 / 779, 0) +
                              ifelse(pop$archetyp == "RD uhlí", prum_z * 850 / 779, 0) +
                              ifelse(pop$archetyp == "byt plyn", prum_z * 570 / 779, 0)),
    # + byty na teple ze zdroje v ETS2 (ověření přes dodavatele tepla): 500 Kč (A), se snižováním
    RD_byty_vse    = taper * (ifelse(pop$typ == "RD", prum_z * 600 / 779, 0) +
                              ifelse(pop$archetyp == "RD uhlí", prum_z * 850 / 779, 0) +
                              ifelse(pop$archetyp == "byt plyn", prum_z * 570 / 779, 0) +
                              ifelse(pop$teplo_v_ets2, prum_z * 500 / 779, 0)),
    # nárok podle vlastního fosilního vytápění k rozhodnému dni (plyn přes odběrné místo, tuhá paliva přes kontrolu kotle)
    pal_vlastni       = taper * ifelse(skup_pal %in% c("RD uhlí", "RD plyn", "byt plyn"), pl_pal, 0),
    pal_vlastni_teplo = taper * pl_pal,
    # B1: doklad o kontrole kotle na tuhá paliva neodliší uhlí od dřeva -> horní mez: částku pro uhlí
    # dostanou i rodinné domy s hlavním zdrojem dřevo a biomasa (ZDROJ_ENER 4, vč. pelet)
    pal_vlastni_teplo_drevo = taper * (!pop$zakazany) *
      ifelse(pop$typ == "RD" & pop$ZDROJ_ENER %in% 4, cast_pal["RD uhlí"], pl_pal),
    # varianta: stejná částka všem bytům na dálkovém teple (i ze zdroje v ETS1, kde ETS2 topení nezdraží)
    pal_vlastni_teplo_vse = taper * ifelse(pop$archetyp %in% c(TEPLO, TEPLO_ETS1), cast_pal["teplo"], pl_pal),
    duchod_podm       = taper * pl_pal * (pop$n_duch > 0),
    # celý balík PAQ a CVF (s. 24–28): sleva na poplatníka +1 200 Kč/rok každé pracující osobě (n_prac),
    # valorizace důchodů (úhrn 5,54 mld. Kč jako PAQ, rozložený na všechny důchodce v SILC),
    # paušál +20 % příjemcům dávek na bydlení
    paq_balik      = pop$n_prac * 1200 + pop$n_duch * DUCH_KC * 12 +
                     ifelse(pop$davka_bydleni, 0.2 * pausal(pop$osoby) * 12, 0),
    paq_bez_slevy  = pop$n_duch * DUCH_KC * 12 + ifelse(pop$davka_bydleni, 0.2 * pausal(pop$osoby) * 12, 0),
    # alternativa v textu II: cílená sleva na poplatníka + příplatek k důchodu, stejná částka na domácnost
    # s pracujícím nebo důchodcem, stejné snižování podle příjmu (taper), bez ohledu na palivo,
    # rozpočet jako naše platba v plné výši (pal_vlastni_teplo)
    cil_sleva_duchod = taper * ((pop$n_prac + pop$n_duch) > 0) *
      KC_OSOBA_CIL(sum(taper * pl_pal * wt), sum(taper * ((pop$n_prac + pop$n_duch) > 0) * wt)))
  # ukazatele pro každé pravidlo (castka_kc_mesic = NA u pravidel s proměnnou částkou)
  bind_rows(lapply(names(pravidla), function(nm) {
    pl <- pravidla[[nm]]
    tibble(scenar = sc, pravidlo = nm,
           castka_kc_mesic = round(ifelse(nm %in% c("ideal", "paq_pausal", "paq_balik", "paq_bez_slevy",
                                                    "RD_zaklad_tuha", "RD_tuha_taper", "RD_byt_plyn", "RD_byty_vse",
                                                    "pal_vlastni", "pal_vlastni_teplo", "pal_vlastni_teplo_drevo",
                                                    "pal_vlastni_teplo_vse", "duchod_podm"),
                                          NA, prum_z / 12)),
           prijemci_tis = round(sum(wt[pl > 0]) / 1000),
           prijemci_zranit_tis = round(sum(wt[pl > 0 & z]) / 1000),   # překryv oprávněných a zranitelných
           prijemci_osob_tis = round(sum((wt * pop$osoby)[pl > 0]) / 1000),
           prum_zranit_kc_mesic = round(sum((pl * wt)[z]) / sum(wt[z]) / 12),   # průměr na zranitelnou domácnost (i nulové)
           prum_zranit_rd_uhli_kc_mesic = round(sum((pl * wt)[z & pop$archetyp == "RD uhlí"]) /
                                                  sum(wt[z & pop$archetyp == "RD uhlí"]) / 12),
           prum_prijemce_kc_mesic = round(sum(pl * wt) / sum(wt[pl > 0]) / 12),
           naklad_mld = round(sum(pl * wt) / 1e9, 2),
           podil_k_zranit = round(100 * sum((pl * wt)[z]) / sum(pl * wt), 1),
           pokryti_zranit = round(100 * sum(wt[z & pl > 0]) / sum(wt[z]), 1),
           vyrovnano_zranit = round(100 * sum((pmin(pl, dopad) * wt)[z]) / sum((dopad * wt)[z]), 1),
           # hlavní ukazatel: kolik zranitelných i po platbě nese čistou zátěž ETS2 (vytápění) aspoň 1 % příjmu
           zatez1_tis = round(sum(wt[z & (dopad - pl) >= 0.01 * pop$prijem_rok]) / 1000, 1),
           # doplňkový: průměrná platba / průměrné zdražení vytápění zranitelných (bez stropu)
           pokryti_prum_pct = round(100 * sum((pl * wt)[z]) / sum((dopad * wt)[z]), 1),
           pokryti_typ_pct = round(pokr_typ(pl, dopad, wt, z), 1),   # typická zranitelná domácnost (medián)
           pokryti_typ_duch_pct = round(pokr_typ(pl, dopad, wt, z & pop$n_duch > 0), 1),
           pokryti_prum_rd_uhli_pct = round(100 * sum((pl * wt)[z & pop$archetyp == "RD uhlí"]) /
                                              sum((dopad * wt)[z & pop$archetyp == "RD uhlí"]), 1),
           plne_vyrovnani = round(100 * sum(wt[z & pl >= dopad]) / sum(wt[z]), 1),
           vyrovnano_RD_tuha = round(100 * sum((pmin(pl, dopad) * wt)[z & pop$archetyp == "RD uhlí"]) /
                                       sum((dopad * wt)[z & pop$archetyp == "RD uhlí"]), 1),
           vyrovnano_RD_plyn = round(100 * sum((pmin(pl, dopad) * wt)[z & pop$archetyp == "RD plyn"]) /
                                       sum((dopad * wt)[z & pop$archetyp == "RD plyn"]), 1),
           vyrovnano_byty = round(100 * sum((pmin(pl, dopad) * wt)[z & pop$typ != "RD"]) /
                                    sum((dopad * wt)[z & pop$typ != "RD"]), 1))
  }))
}
vysl <- bind_rows(vyhodnot("A"), vyhodnot("B"))
write_csv(vysl, file.path(OUT_DIR, "11_kompenzace_nastroje.csv"))

# ==== 9. Kontrolní výpis ====
# Počet zranitelných musí sedět s R/09 (zranitelne_tis_teplo_jen_ets2).
cat("\nKONTROLA: zranitelné domácnosti (tis.):", round(sum(pop$w_pop[pop$zranitelne]) / 1000, 1),
    "| příjemci dávek na bydlení v SILC (tis.):", round(sum(pop$w_pop[pop$davka_bydleni]) / 1000),
    "| z toho zranitelní (tis.):", round(sum(pop$w_pop[pop$davka_bydleni & pop$zranitelne]) / 1000), "\n")
cat("Zranitelní v RD s důchodcem v domácnosti (%):",
    round(100 * sum(pop$w_pop[pop$zranitelne & pop$typ == "RD" & pop$n_duch > 0]) /
            sum(pop$w_pop[pop$zranitelne & pop$typ == "RD"]), 1), "\n")
cat("Zranitelní s důchodcem v domácnosti (%):",
    round(100 * sum(pop$w_pop[pop$zranitelne & pop$n_duch > 0]) / sum(pop$w_pop[pop$zranitelne]), 1), "\n")
cat("Zranitelní podle archetypu, podíl s dávkou na bydlení (%):\n")
print(pop %>% filter(zranitelne) %>% group_by(archetyp) %>%
        summarise(tis = round(sum(w_pop) / 1000), s_davkou_pct = round(100 * sum(w_pop[davka_bydleni]) / sum(w_pop), 1),
                  n_vzorek = n_distinct(DOMAC_ID)))
print(as.data.frame(vysl))

# ==== 10. Parametry citované v textu (B7) ====
# Částky, hranice taperu a podíly zranitelných; tabulka `param` se dál doplňuje v sekcích 11–13
# a zapisuje do 11_kompenzace_parametry.csv na konci sekce 13.
sj_typ <- c(jednotlivec = 1, par = 1.7, rodina_2_deti_do_13 = 2.7)   # spotřební jednotky OECD (SJ)
zr <- pop$zranitelne; wz <- pop$w_pop
param <- bind_rows(
  tibble(ukazatel = paste0("castka_A_", names(CASTKY$A)), hodnota = unname(CASTKY$A)),
  tibble(ukazatel = paste0("castka_B_", names(CASTKY$B)), hodnota = unname(CASTKY$B)),
  tibble(ukazatel = c("zdrazeni_A_zranit_RD_uhli_kc_mesic", "zdrazeni_B_zranit_RD_uhli_kc_mesic"),
         hodnota = c(UHLI_ZDRAZENI$A, UHLI_ZDRAZENI$B)),
  tibble(ukazatel = c("plna_platba_do_kc_mesic_na_SJ", "nulova_platba_od_kc_mesic_na_SJ"),
         hodnota = c(EQ_P30, EQ_P50) / 12),
  tibble(ukazatel = paste0("plna_platba_do_kc_mesic_", names(sj_typ)), hodnota = EQ_P30 / 12 * sj_typ),
  tibble(ukazatel = paste0("nulova_platba_od_kc_mesic_", names(sj_typ)), hodnota = EQ_P50 / 12 * sj_typ),
  tibble(ukazatel = c("zranitelne_tis", "zranitelne_s_davkou_na_bydleni_pct", "zranitelne_s_davkou_RD_uhli_pct",
                      "zranitelne_RD_s_duchodcem_pct", "zranitelne_s_duchodcem_pct"),
         hodnota = c(sum(wz[zr]) / 1000, 100 * sum(wz[zr & pop$davka_bydleni]) / sum(wz[zr]),
                     100 * sum(wz[zr & pop$davka_bydleni & pop$archetyp == "RD uhlí"]) / sum(wz[zr & pop$archetyp == "RD uhlí"]),
                     100 * sum(wz[zr & pop$typ == "RD" & pop$n_duch > 0]) / sum(wz[zr & pop$typ == "RD"]),
                     100 * sum(wz[zr & pop$n_duch > 0]) / sum(wz[zr]))),
  # valorizace důchodů: o kolik ETS2 zvedne ceny (náklad ETS2 domácností / jejich výdaje, proxy z SILC:
  # podíl na čistém příjmu) a kolik zdražení vytápění by zranitelným s důchodcem vrátila valorizace o tuto inflaci
  tibble(ukazatel = c("ets2_naklad_pct_prijmu_vsech", "zranitelne_s_duchodcem_ets2_vytapeni_pct_prijmu",
                      "valorizace_vrati_zranitelnym_duchodcum_pct"),
         hodnota = {
           infl <- CNB_INFL_PB * p$SCEN[["A_hranice_45EUR2020"]] / CNB_CENA_EUR
           zd <- zr & pop$n_duch > 0
           zatez <- 100 * sum(pop$A_vytapeni[zd] * wz[zd]) / sum(pop$prijem_rok[zd] * wz[zd])
           c(infl, zatez, 100 * infl / zatez) })) |>
  mutate(hodnota = round(hodnota, 2))

# ==== 11. Průběh platby 2028–2032 s odečtem valorizace důchodů ====
# ETS2 zvýší ceny asi o ets2_naklad_pct_prijmu_vsech (scénář A); o tolik se od ledna 2029 zvýší důchody. Domácnostem
# s důchodcem se proto od roku 2029 platba snižuje o tuto valorizaci (z jejich skutečných důchodů, převedených na úroveň 2028).
# Do vyrovnání zdražení se valorizace započítává (dostávají ji všechny domácnosti s důchodem).
PRUBEH_P <- c(`2028` = 1, `2029` = 1, `2030` = 0.75, `2031` = 0.5, `2032` = 0.25)
# Inflace z ETS2 pro valorizaci (CNB_INFL_PB nahoře): odhad ČNB, Zpráva o měnové politice léto 2025, box 1 –
# 0,9 p. b. při 57 €/t, přepočteno lineárně na cenu scénáře A. Do 7. 12. 2026 náklad ETS2 domácností / jejich
# příjmy (0,53 %), což vynechávalo nepřímé dopady.
infl_A <- CNB_INFL_PB / 100 * p$SCEN[["A_hranice_45EUR2020"]] / CNB_CENA_EUR
val <- infl_A * pop$duch_rok * UPRATE_PRIJ                     # Kč/rok
skup_p <- ifelse(pop$teplo_uhli, "teplo uhlí",
                 ifelse(pop$teplo_v_ets2, "teplo",
                        ifelse(pop$archetyp %in% c("RD uhlí", "RD plyn", "byt plyn"), pop$archetyp, NA)))
nas_p0 <- taper * ifelse(pop$drevo_narok, CASTKY$A["RD uhlí"] * 12,
                        ifelse(is.na(skup_p), 0, CASTKY$A[ifelse(is.na(skup_p), "teplo", skup_p)] * 12))
nas_p <- nas_p0 * (!pop$zakazany)   # bez platby pro zakázané kotle
dop <- pop$A_vytapeni; zz <- pop$zranitelne; uhl <- zz & pop$archetyp == "RD uhlí"
prubeh <- function(nas_p) bind_rows(lapply(names(PRUBEH_P), function(r) {
  od <- as.numeric(r) >= 2029
  pl <- pmax(0, PRUBEH_P[[r]] * nas_p - val * od)
  komp <- pl + val * od
  tibble(rok = as.integer(r), naklad_mld = sum(pl * wz) / 1e9, naklad_bez_odectu_mld = sum(PRUBEH_P[[r]] * nas_p * wz) / 1e9,
         vyrovnano_zranit_pct = 100 * sum((pmin(komp, dop) * wz)[zz]) / sum((dop * wz)[zz]),
         vyrovnano_rd_uhli_pct = 100 * sum((pmin(komp, dop) * wz)[uhl]) / sum((dop * wz)[uhl]),
         zatez1_tis = sum(wz[zz & (dop - komp) >= 0.01 * pop$prijem_rok]) / 1000,
         pokryti_prum_pct = 100 * sum((komp * wz)[zz]) / sum((dop * wz)[zz]),
         pokryti_typ_pct = pokr_typ(komp, dop, wz, zz), pokryti_typ_duch_pct = pokr_typ(komp, dop, wz, zz & pop$n_duch > 0),
         pokryti_typ_bez_duch_pct = pokr_typ(komp, dop, wz, zz & pop$n_duch == 0))
}))
prub <- prubeh(nas_p)
# základ grafu kompenzace
param <- bind_rows(param, tibble(ukazatel = "zatez1_bez_platby_tis",
                                 hodnota = round(sum(wz[zz & dop >= 0.01 * pop$prijem_rok]) / 1000, 2)))
# varianty nákladu: jen uhlí (RD na dřevo všechny vyřazené) a horní mez (vyřadit jdou jen automatické kotle)
prub_dr <- function(k) sapply(names(PRUBEH_P), function(r) {
  pl <- pmax(0, PRUBEH_P[[r]] * nas_p - val * (as.numeric(r) >= 2029)); sum((pl * wz)[pop$drevo_narok]) / 1e9 })
drevo_rok <- prub_dr()
prub <- prub %>% mutate(naklad_jen_uhli_mld = naklad_mld - drevo_rok,
                        naklad_horni_mld = naklad_mld + drevo_rok * (DREVO_NAROK_MAX / DREVO_NAROK - 1))
# varianta „teplo z ETS2 i ETS1“: stejná částka všem bytům na dálkovém teple (pro graf v čase)
nas_vse <- ifelse(pop$archetyp %in% c(TEPLO, TEPLO_ETS1), taper * CASTKY$A["teplo"] * 12, nas_p)
prub_vse <- prubeh(nas_vse)
cat("\nPrůběh – varianta teplo z ETS2 i ETS1:\n"); print(prub_vse |> mutate(across(where(is.numeric), ~ round(.x, 2))))
write_csv(prub_vse, file.path(OUT_DIR, "11_prubeh_platby_teplo_vse.csv"))
k_d <- nas_p > 0 & pop$n_duch > 0
cat("\nPrůběh platby s odečtem valorizace:\n"); print(prub |> mutate(across(where(is.numeric), ~ round(.x, 2))))
param <- bind_rows(param,
  tibble(ukazatel = c("valorizace_prum_kc_mesic_opravneni_s_duchodcem", "opravneni_s_duchodcem_tis",
                      paste0("naklad_", prub$rok, "_mld"), "naklad_2028_2032_mld", "naklad_2028_2032_bez_odectu_mld",
                      "naklad_2028_horni_mld", "naklad_2028_2032_horni_mld", "naklad_2028_jen_uhli_mld",
                      "naklad_2028_2032_jen_uhli_mld",
                      "rd_drevo_s_narokem_tis", "rd_drevo_s_narokem_podil",
                      paste0("vyrovnano_zranit_", prub$rok, "_pct"), "vyrovnano_zranit_prumer_2028_2032_pct"),
         hodnota = c(sum((val * wz)[k_d]) / sum(wz[k_d]) / 12, sum(wz[k_d]) / 1000,
                     prub$naklad_mld, sum(prub$naklad_mld), sum(prub$naklad_bez_odectu_mld),
                     prub$naklad_horni_mld[1], sum(prub$naklad_horni_mld), prub$naklad_jen_uhli_mld[1],
                     sum(prub$naklad_jen_uhli_mld),
                     sum(wz[pop$drevo_narok & taper > 0]) / 1000, DREVO_NAROK,
                     prub$vyrovnano_zranit_pct, mean(prub$vyrovnano_zranit_pct))) |> mutate(hodnota = round(hodnota, 2)))
write_csv(prub, file.path(OUT_DIR, "11_prubeh_platby.csv"))

# ==== 12. Průběh návrhu PAQ a CVF 2028–2032 ====
# Valorizace důchodů v návrhu PAQ není nové opatření, ale automatická valorizace o inflaci vyvolanou ETS2 (PAQ-CVF 2026, s. 19).
# Pro férové srovnání s naším návrhem: stejná valorizace (val) jako u nás, až od roku 2029; do nákladu se nepočítá
# (nastane i bez kompenzace), do pokrytí zdražení ano. Nové výdaje PAQ = sleva na poplatníka + paušál, všech pět let.
paq_nove <- pop$n_prac * 1200 + ifelse(pop$davka_bydleni, 0.2 * pausal(pop$osoby) * 12, 0)
prub_paq <- bind_rows(lapply(names(PRUBEH_P), function(r) {
  od <- as.numeric(r) >= 2029
  komp <- paq_nove + val * od
  tibble(rok = as.integer(r), naklad_mld = sum(paq_nove * wz) / 1e9, valorizace_mld = sum(val * od * wz) / 1e9,
         vyrovnano_zranit_pct = 100 * sum((pmin(komp, dop) * wz)[zz]) / sum((dop * wz)[zz]),
         zatez1_tis = sum(wz[zz & (dop - komp) >= 0.01 * pop$prijem_rok]) / 1000,
         pokryti_prum_pct = 100 * sum((komp * wz)[zz]) / sum((dop * wz)[zz]),
         pokryti_typ_pct = pokr_typ(komp, dop, wz, zz), pokryti_typ_duch_pct = pokr_typ(komp, dop, wz, zz & pop$n_duch > 0),
         pokryti_typ_bez_duch_pct = pokr_typ(komp, dop, wz, zz & pop$n_duch == 0),
         prum_zranit_kc_mesic = sum((komp * wz)[zz]) / sum(wz[zz]) / 12,
         prum_zranit_rd_uhli_kc_mesic = sum((komp * wz)[uhl]) / sum(wz[uhl]) / 12,
         dosah_zranit_pct = 100 * sum(wz[zz & komp > 0]) / sum(wz[zz]))
}))
cat("\nPrůběh návrhu PAQ a CVF (bez automatické valorizace v nákladu):\n")
print(prub_paq |> mutate(across(where(is.numeric), ~ round(.x, 2))))
write_csv(prub_paq, file.path(OUT_DIR, "11_prubeh_paq.csv"))

# ==== 13. Zakázané kotle a cílená sleva: ukazatele, zápis parametrů ====
# Zakázané kotle jsou v hlavním výpočtu (sekce 5, ZAKAZ_UHLI, ZAKAZ_DREVO); tady jen jejich počty a náklad.
param <- bind_rows(param, tibble(
  ukazatel = c("zakaz_podil_uhli_pct", "zakaz_podil_drevo_pct", "zakaz_bez_platby_tis", "zakaz_zranitelne_bez_platby_tis",
               "zakaz_zranitelne_rd_uhli_bez_platby_tis", "naklad_2028_vcetne_zakazanych_mld"),
  hodnota = c(100 * ZAKAZ_UHLI, 100 * ZAKAZ_DREVO, sum(wz[pop$zakazany & nas_p0 > 0]) / 1000,
              sum(wz[pop$zakazany & zz & nas_p0 > 0]) / 1000,
              sum(wz[pop$zakazany & zz & pop$archetyp == "RD uhlí" & nas_p0 > 0]) / 1000,
              sum(nas_p0 * wz) / 1e9)) |> mutate(hodnota = round(hodnota, 2)))
# --- Cílená sleva a příplatek k důchodu: podíly do textu II ---
# nasobek = kolikrát větší rozpočet by cílená sleva potřebovala, aby zbylo stejně zranitelných se zátěží >= 1 %
nas_A <- nas_p
osob <- as.numeric((pop$n_prac + pop$n_duch) > 0)   # částka na domácnost s pracujícím nebo důchodcem
kc_os <- sum(nas_A * wz) / sum(taper * osob * wz)
cil <- taper * osob * kc_os
zatez_pri <- function(m) sum(wz[zz & (dop - m * cil) >= 0.01 * pop$prijem_rok]) / 1000
zatez_nas <- sum(wz[zz & (dop - nas_A) >= 0.01 * pop$prijem_rok]) / 1000
nasobek <- uniroot(function(m) zatez_pri(m) - zatez_nas, c(1, 20))$root
bez_pd <- pop$n_prac == 0 & pop$n_duch == 0
param <- bind_rows(param, tibble(
  ukazatel = c("cil_sleva_kc_mesic_na_domacnost_plna", "cil_sleva_prijemci_domacnosti_tis", "cil_sleva_zatez1_tis",
               "cil_sleva_pokryti_prum_pct", "cil_sleva_pokryti_rd_uhli_pct",
               "cil_sleva_podil_penez_bez_fosilniho_hlavniho_zdroje_pct",
               "cil_sleva_nasobek_rozpoctu_pro_stejnou_zatez", "zranitelne_bez_pracujiciho_a_duchodce_pct",
               "zranitelne_opravnene_bez_pracujiciho_a_duchodce_pct", "paq_balik_dosah_zranitelnych_pct"),
  hodnota = c(kc_os / 12, sum(wz[cil > 0]) / 1000, sum(wz[zz & (dop - cil) >= 0.01 * pop$prijem_rok]) / 1000,
              100 * sum((cil * wz)[zz]) / sum((dop * wz)[zz]), 100 * sum((cil * wz)[uhl]) / sum((dop * wz)[uhl]),
              100 * sum((cil * wz)[is.na(skup_p)]) / sum(cil * wz), nasobek,
              100 * sum(wz[zz & bez_pd]) / sum(wz[zz]), 100 * sum(wz[zz & bez_pd & nas_A > 0]) / sum(wz[zz & nas_A > 0]),
              vysl$pokryti_zranit[vysl$scenar == "A" & vysl$pravidlo == "paq_balik"])) |> mutate(hodnota = round(hodnota, 2)))
write_csv(param, file.path(OUT_DIR, "11_kompenzace_parametry.csv")); print(param, n = 40)


# ==== 14. Rezerva zranitelných podle pracovní aktivity ====
# Kolik zranitelných si nemůže dovolit neočekávaný výdaj, podle DOM_EA (graf rezerva v textu I).
h_ea <- cti_silc_h(SILC_ROK); de <- num(h_ea$DOM_EA)[match(pop$DOMAC_ID, num(h_ea$DOMAC_ID))]
rez <- bind_rows(lapply(c(duchodci = 3, pracujici = 1, nezamestnani = 2, ostatni_neaktivni = 4), function(g) {
  k <- zz & de %in% g
  tibble(zranitelne_tis = sum(wz[k]) / 1000, bez_rezervy_tis = sum(wz[k & pop$neocek %in% TRUE]) / 1000,
         n_vzorek = n_distinct(pop$DOMAC_ID[k]))
}), .id = "skupina")
print(rez); write_csv(rez, file.path(OUT_DIR, "11_rezerva_dom_ea.csv"))

# ==== 15. Nárok na superdávku a příjemci se starobním důchodcem ====
# Nárok na superdávku u zranitelných se starobním důchodcem a bez něj (9. 12. 2026).
# Otázka: šlo by vynechat 3. kanál (žádost) a platit jen přes superdávku a důchody?
# Přiblížení nároku: čistý příjem bez dávek na bydlení a přídavku na dítě (Kč/měs.) minus náklady na bydlení (NAKLADY)
# < životní minimum domácnosti (ZIVMIN). Neověřuje majetek, nezapočítává příjem z práce jen zčásti a náklady
# na bydlení nekrátí na normativ -> přibližný odhad (ne horní ani dolní mez).
# Starobní důchodce = osoba s DDUCH 1 nebo 2 (osobní soubor), stejně jako v textu.
sd_h <- cti_silc_h(SILC_ROK) %>%
  transmute(DOMAC_ID = num(DOMAC_ID), zivmin = num(ZIVMIN), naklady = num(NAKLADY), cp_prij = num(CP_PRIJ),
            pridav = coalesce(num(PRIDAV), 0))
sd_st <- cti_silc(SILC_ROK, "J") %>% transmute(DOMAC_ID = num(DOMAC_ID), st = num(DDUCH) %in% c(1, 2)) %>%
  group_by(DOMAC_ID) %>% summarise(starobni = any(st), .groups = "drop")
sd <- pop %>% filter(zranitelne) %>% left_join(sd_h, by = "DOMAC_ID") %>% left_join(sd_st, by = "DOMAC_ID") %>%
  mutate(starobni = coalesce(starobni, FALSE),
         zbyva = (cp_prij - pbydl - hmn - pridav) / 12 - naklady,
         narok_sd = zbyva < zivmin) %>% filter(!is.na(zbyva))
superdavka <- sd %>% group_by(starobni) %>%
  summarise(zranitelne_tis = sum(w_pop) / 1000, n_vzorek = n_distinct(DOMAC_ID),
            narok_tis = sum(w_pop[narok_sd]) / 1000, narok_pct = 100 * sum(w_pop[narok_sd]) / sum(w_pop),
            n_narok = n_distinct(DOMAC_ID[narok_sd]), bez_naroku_tis = sum(w_pop[!narok_sd]) / 1000,
            .groups = "drop") %>% mutate(across(where(is.double), ~ round(.x, 1)))
print(superdavka); write_csv(superdavka, file.path(OUT_DIR, "11_superdavka_narok.csv"))
# rozdělení podle jakéhokoli důchodce (i invalidní, n_duch > 0) – k domácnostem s důchodem se jde dostat přes ČSSZ
superdavka_duch <- sd %>% mutate(duchodce = n_duch > 0) %>% group_by(duchodce) %>%
  summarise(zranitelne_tis = sum(w_pop) / 1000, n_vzorek = n_distinct(DOMAC_ID),
            narok_tis = sum(w_pop[narok_sd]) / 1000, narok_pct = 100 * sum(w_pop[narok_sd]) / sum(w_pop),
            n_narok = n_distinct(DOMAC_ID[narok_sd]), bez_naroku_tis = sum(w_pop[!narok_sd]) / 1000,
            .groups = "drop") %>% mutate(across(where(is.double), ~ round(.x, 1)))
print(superdavka_duch); write_csv(superdavka_duch, file.path(OUT_DIR, "11_superdavka_narok_duchodce.csv"))
# Příjemci platby se starobním důchodcem (do shrnutí), po vyřazení zakázaných kotlů
st_pr <- pop %>% left_join(sd_st, by = "DOMAC_ID") %>% mutate(starobni = coalesce(starobni, FALSE))
prij <- nas_p > 0
write_csv(tibble(ukazatel = c("prijemci_tis", "prijemci_starobni_tis", "prijemci_starobni_pct"),
                 hodnota = round(c(sum(wz[prij]) / 1000, sum(wz[prij & st_pr$starobni]) / 1000,
                                   100 * sum(wz[prij & st_pr$starobni]) / sum(wz[prij])), 1)),
          file.path(OUT_DIR, "11_prijemci_starobni.csv"))

# ==== 16. Varianta: jednotná částka pro RD na tuhá paliva ====
# Úřad nepozná, co se v kotli pálí (třetina domácností s kotlem pálí uhlí i biomasu, automaty i zplyňovací kotle
# pálí i uhlí).
# Všechny RD s hlavním zdrojem uhlí nebo biomasa (ZDROJ_ENER 3, 4) s legálním kotlem dostanou stejnou částku.
# Výše: průměrné zdražení hlavního zdroje (uhlí; u biomasy 0) u RD na tuhá paliva v plném nároku (taper = 1),
# varianta: jen u zranitelných. Ostatní skupiny (plyn, teplo) beze změny.
tuha <- pop$typ == "RD" & pop$ZDROJ_ENER %in% c(3, 4)
hl_A <- ifelse(pop$ZDROJ_ENER %in% 3, pop$A_uhli, 0)
k_pl <- tuha & taper == 1
CASTKA_TUHA   <- round(sum((hl_A * wz)[k_pl]) / sum(wz[k_pl]) / 12, -1)
CASTKA_TUHA_Z <- round(sum((hl_A * wz)[k_pl & zz]) / sum(wz[k_pl & zz]) / 12, -1)
var_tuha <- function(castka) {
  nas <- ifelse(tuha, taper * (!pop$zakazany) * castka * 12, nas_p)
  pr <- prubeh(nas)
  tibble(castka_kc_mesic = castka, naklad_2028_mld = pr$naklad_mld[1], naklad_2028_2032_mld = sum(pr$naklad_mld),
         pokryti_typ_2028_pct = pr$pokryti_typ_pct[1], pokryti_typ_prumer_pct = mean(pr$pokryti_typ_pct),
         vyrovnano_rd_uhli_2028_pct = pr$vyrovnano_rd_uhli_pct[1],
         prijemci_tuha_tis = sum(wz[tuha & nas > 0]) / 1000, prijemci_tuha_zranit_tis = sum(wz[tuha & zz & nas > 0]) / 1000)
}
tuha_var <- bind_rows(
  tibble(varianta = "hlavní: jednotná 500 Kč", castka_kc_mesic = CASTKY$A[["RD uhlí"]],
         naklad_2028_mld = prub$naklad_mld[1], naklad_2028_2032_mld = sum(prub$naklad_mld),
         pokryti_typ_2028_pct = prub$pokryti_typ_pct[1], pokryti_typ_prumer_pct = mean(prub$pokryti_typ_pct),
         vyrovnano_rd_uhli_2028_pct = prub$vyrovnano_rd_uhli_pct[1],
         prijemci_tuha_tis = sum(wz[tuha & nas_p > 0]) / 1000, prijemci_tuha_zranit_tis = sum(wz[tuha & zz & nas_p > 0]) / 1000),
  var_tuha(CASTKA_TUHA) |> mutate(varianta = "jednotná, průměr RD na tuhá paliva v plném nároku", .before = 1),
  var_tuha(CASTKA_TUHA_Z) |> mutate(varianta = "jednotná, průměr zranitelných RD na tuhá paliva", .before = 1)) |>
  mutate(across(where(is.double), ~ round(.x, 2)))
print(tuha_var, width = 250); write_csv(tuha_var, file.path(OUT_DIR, "11_varianta_tuha_jednotna.csv"))


# ==== 17. Doplňkové tabulky do textu ====

# Příjem domácností v RD podle hlavního zdroje vytápění: topí dřevem spíš chudší než plynem či TČ?
# Rozdělení řádků (dřevo, zakázané kotle) nemění součty vah -> vážené podíly platí.
zdroj_prijem <- pop |> filter(typ == "RD", ZDROJ_ENER %in% c(2, 3, 4, 5)) |>
  mutate(zdroj = c(`2` = "plyn", `3` = "uhlí", `4` = "dřevo a biomasa", `5` = "tepelné čerpadlo")[as.character(ZDROJ_ENER)]) |>
  group_by(zdroj) |>
  summarise(domacnosti_tis = sum(w_pop) / 1000, n_vzorek = n_distinct(DOMAC_ID),
            decily_1_3_pct = 100 * sum(w_pop[decil <= 3]) / sum(w_pop),
            decily_8_10_pct = 100 * sum(w_pop[decil >= 8]) / sum(w_pop),
            median_ekv_prijem_kc_mesic = wmed(prijem_rok / sj, w_pop) / 12, .groups = "drop") |>
  mutate(across(where(is.double), ~ round(.x, 1)))
print(zdroj_prijem); write_csv(zdroj_prijem, file.path(OUT_DIR, "11_rd_zdroj_prijem.csv"))

# Tabulka měsíčních částek podle roku (do textu): plná částka × průběh, zaokrouhleno na 10 Kč (půlky nahoru)
castky_roky <- tibble(skupina = c("RD tuhá paliva", "RD plyn", "byt plyn", "teplo plyn", "teplo uhlí"),
                      plna = unname(CASTKY$A[c("RD uhlí", "RD plyn", "byt plyn", "teplo", "teplo uhlí")])) |>
  cross_join(tibble(rok = as.integer(names(PRUBEH_P)), podil = unname(PRUBEH_P))) |>
  mutate(kc_mesic = zaokr10(plna * podil)) |> select(skupina, rok, kc_mesic) |>
  tidyr::pivot_wider(names_from = rok, values_from = kc_mesic)
print(castky_roky); write_csv(castky_roky, file.path(OUT_DIR, "11_castky_podle_roku.csv"))
# částka pro pásma tepla (u biomasy jen orientačně – mimo nárok)
TEPLO_PASMA |>
  mutate(castka_kc_mesic = c(`biomasa` = zaokr10(T_PRUM$A * EF_P[["biomasa"]] / EF_VYBER),
                             `plyn a smíšené` = CASTKY$A[["teplo"]],
                             `uhlí` = CASTKY$A[["teplo uhlí"]])[pasmo]) |>
  mutate(across(where(is.double), ~ round(.x, 3))) |> write_csv(file.path(OUT_DIR, "11_teplo_pasma.csv"))
# Vyrovnání u zranitelných RD na uhlí s plnou platbou (do textu vedle 44 % za všechny): rok 2028
plna_u <- uhl & taper == 1 & !pop$zakazany
write_csv(tibble(ukazatel = c("vyrovnano_rd_uhli_plna_2028_pct", "pokryti_prum_rd_uhli_plna_2028_pct", "zranit_rd_uhli_plna_tis"),
                 hodnota = round(c(100 * sum((pmin(nas_p, dop) * wz)[plna_u]) / sum((dop * wz)[plna_u]),
                                   100 * sum((nas_p * wz)[plna_u]) / sum((dop * wz)[plna_u]), sum(wz[plna_u]) / 1000), 1)),
          file.path(OUT_DIR, "11_rd_uhli_plna.csv"))
# Platba RD na tuhá paliva na hranici 4. decilu (do shrnutí)
EQ_P40 <- wq(eq, pop$w_pop, 0.4)
write_csv(tibble(ukazatel = c("taper_p40", "rd_tuha_kc_mesic_p40"),
                 hodnota = c(round((EQ_P50 - EQ_P40) / (EQ_P50 - EQ_P30), 3),
                             zaokr10(CASTKY$A[["RD uhlí"]] * (EQ_P50 - EQ_P40) / (EQ_P50 - EQ_P30)))),
          file.path(OUT_DIR, "11_platba_p40.csv"))
