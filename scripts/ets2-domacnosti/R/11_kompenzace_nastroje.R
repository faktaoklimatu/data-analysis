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
#   davky_bydleni      průměrný dopad ETS2 na zranitelnou domácnost příjemcům dávek na bydlení (SILC 2024: příspěvek
#                      na bydlení PBYDL nebo dávky hmotné nouze HM_NOUZE > 0) – přiblížení dnešní superdávky (podhlášeno)
#   pal_vlastni_teplo  náš návrh: nárok podle vlastního fosilního vytápění (RD na tuhá paliva, RD plyn, byt plyn,
#                      byty na teple ze zdroje v ETS2), částka podle skupiny, se snižováním podle příjmu (taper)
#   paq_balik          návrh PAQ a CVF, jen nové výdaje: sleva na poplatníka + paušál k dávkám na bydlení.
#                      Valorizace důchodů není nový výdaj a přijde až 2029 -> jen v průběhu (sekce 12).
#   cil_sleva_duchod   alternativa v textu II: stejná částka domácnostem s pracujícím nebo důchodcem, se snižováním,
#                      rozpočet jako náš návrh
#
# Populace: všechny domácnosti; byty na teple rozdělené na část v ETS2 (podíl f_teplo_ets2 z 09, s nákladem na vytápění)
# a část mimo ETS2 (zbytek váhy, jen PHM, nezranitelné) – stejně jako počty v R/09.
#
# Vstupy: datový rámec `s` a pomocné funkce z 09_silc_archetypy.R (není-li v prostředí, skript si 09 spustí sám);
#   SILC soubory H a J (dávky, důchody, pracující, DOM_EA, ZIVMIN, NAKLADY, DDUCH); ERÚ eru_teplo_<ERU_ROK_TEPLO>.csv (z 09);
#   parametry p$... z 02_parametry.R. ZAK_KOTLE_TIS lze nastavit před source() (citlivost v R/16).
# Výstupy (OUT_DIR): 11_kompenzace_nastroje, 11_kompenzace_parametry, 11_prubeh_platby, 11_prubeh_platby_teplo_vse,
#   11_prubeh_paq, 11_rezerva_dom_ea, 11_superdavka_narok, 11_superdavka_narok_duchodce, 11_prijemci_starobni,
#   11_rd_zdroj_prijem, 11_castky_podle_roku, 11_teplo_pasma, 11_rd_uhli_plna, 11_platba_p40,
#   11_cerpani (vše .csv).
# Spuštění: ze složky R/ po 09_silc_archetypy.R (v run_all.R ve stejném prostředí); jinak si 09 spustí sám.
#
# OBSAH
#   1. Nastavení
#   2. Dávky, důchody a pracující ze SILC
#   3. Populace (byty na teple v ETS2 / mimo)
#   4. RD na dřevo a biomasu
#   5. Zakázané kotle (bez platby)
#   6. Byty na teple: pásma podle emisí lokality
#   7. Pomocné parametry: paušál, postupné snižování (taper)
#   8. Vyhodnocení pravidel kompenzace (scénáře A, B)
#   9. Kontrolní výpis
#  10. Parametry citované v textu (B7)
#  11. Průběh platby 2028–2032 s odečtem valorizace důchodů
#  12. Průběh návrhu PAQ a CVF 2028–2032
#  13. Zakázané kotle a cílená sleva: ukazatele, zápis parametrů
#  14. Rezerva zranitelných podle pracovní aktivity
#  15. Nárok na superdávku a příjemci se starobním důchodcem
#  16. Doplňkové tabulky do textu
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

# ==== 4. RD na dřevo a biomasu ====
# Úřad nepozná, co se v kotli pálí (i automatické a zplyňovací kotle pálí uhlí) -> RD s hlavním zdrojem dřevo
# a biomasa (ZDROJ_ENER 4) mají nárok na stejnou částku jako RD na uhlí (jednotná částka pro tuhá paliva).
pop$drevo_narok <- pop$typ == "RD" & pop$ZDROJ_ENER %in% 4
cat("RD na dřevo a biomasu s nárokem:", round(sum(pop$w_pop[pop$drevo_narok]) / 1000), "tis.\n")

# ==== 5. Zakázané kotle (bez platby) ====
# Řádky RD na uhlí a na dřevo se dále rozdělí na podíl se zakázaným kotlem (zakazany = TRUE, bez platby) a zbytek.
# (Zavedeno 7. 12. 2026, v hlavním výpočtu od 9. 12. 2026.) Od 1. 9. 2024 nesmí topit kotle 1. a 2. emisní třídy.
# Dům s takovým kotlem platbu nedostane (neprojde kontrolou kotle); stát u něj má přednostně zajistit výměnu zdroje.
# Odhad podílu: v roce 2022 316 tis. kotlů tř. 1–2 (prohořívací 196, odhořívací 120 tis.; Lyčka, TZB-info 2023),
# k zákazu asi 150 tis. (MŽP, 20. 5. 2024) -> ubylo stejně u obou typů (150/316). Rozdělení na uhlí a biomasu podle
# podílu paliva u daného typu kotle. Předpoklad: zakázané kotle mají chudší domácnosti stejně často jako ostatní
# (stejný podíl pro všechny; při vyšším podílu u chudších by zranitelných bylo víc). Odhad pro rok 2028: 60–200 tis.
# Počet zakázaných kotlů (tis.): hlavní výpočet 150 (MŽP), citlivost 60, 100, 150 a 200,
# spouští R/16_citlivost_zakazane_kotle.R nastavením ZAK_KOTLE_TIS před source().
if (!exists("ZAK_KOTLE_TIS")) ZAK_KOTLE_TIS <- 150
ZK <- ZAK_KOTLE_TIS / 316
zak_uhli  <- ZK * (196 * 38 / 197 + 120 * 154 / 220)            # tis. zakázaných kotlů na uhlí
zak_bio   <- ZK * (196 * 159 / 197 + 120 * 66 / 220)            # tis. zakázaných kotlů na biomasu
ZAKAZ_UHLI  <- zak_uhli / 313                                   # podíl ze všech kotlů na uhlí
ZAKAZ_DREVO <- zak_bio / 354                                    # podíl ze všech kotlů na biomasu
pop$zakazany <- FALSE
f_z <- ifelse(pop$drevo_narok, ZAKAZ_DREVO, ifelse(pop$archetyp == "RD uhlí", ZAKAZ_UHLI, 0))
tz <- f_z > 0
pop <- bind_rows(pop[!tz, ],
                 pop[tz, ] %>% mutate(w_pop = w_pop * (1 - f_z[tz])),
                 pop[tz, ] %>% mutate(w_pop = w_pop * f_z[tz], zakazany = TRUE))
cat("Zakázané kotle (bez platby):", round(sum(pop$w_pop[pop$zakazany]) / 1000), "tis. domácností\n")

# ==== 6. Byty na teple: pásma podle emisí lokality ====
# Byty na teple ze zdroje v ETS2 ve dvou pásmech podle emisí lokality: ERÚ, výsledné ceny tepla (rok jako v 09),
# podíl paliv za cenovou lokalitu. Malé zdroje (do 20 MWt, dodávka nejvýš výkon × 3 000 h) s uhlím + plynem >= 50 %:
# pásmo uhlí (uhlí >= 50 %) a pásmo plyn a smíšené. Emisní faktor tepla jako v 09. Částka pásma = průměrné zdražení
# tepla zranitelných × EF pásma / EF celého výběru. Byt z SILC nejde přiřadit k lokalitě -> řádky bytů na teple v ETS2
# rozdělené vahami podle podílu tepla pásem (předpoklad stejné spotřeby na byt). Výtopny hlavně na biomase (uhlí + plyn
# < 50 %) zůstávají mimo: ETS2 by jejich teplo zdražilo asi o 20 Kč měsíčně (11_teplo_pasma.csv).
zaokr10 <- function(x) floor(x / 10 + 0.5) * 10
e_t <- read_csv(file.path(ERU_DIR, paste0("eru_teplo_", ERU_ROK_TEPLO, ".csv")), show_col_types = FALSE)   # rok jako v 09
gj_t <- gj_konecna(e_t)   # bez dvojího započtení (02_parametry.R)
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

# ==== 7. Pomocné parametry: paušál, postupné snižování (taper) ====
pausal <- function(n) c(2300, 2800, 3300, 3800, 4300)[pmin(pmax(n, 1), 5)]   # Kč/měsíc, zákon 151/2025 Sb.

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
  # částky pro náš návrh: průměrný dopad na zranitelné ve skupině, Kč/rok (zaokrouhleno na 10 Kč měsíčně)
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
    davky_bydleni     = ifelse(pop$davka_bydleni, prum_z, 0),
    pal_vlastni_teplo = taper * pl_pal,
    # PAQ a CVF (s. 24–28), nové výdaje: sleva na poplatníka +1 200 Kč/rok každé pracující osobě (n_prac)
    # a paušál +20 % příjemcům dávek na bydlení. Valorizace důchodů jen v průběhu (sekce 12).
    paq_balik         = pop$n_prac * 1200 + ifelse(pop$davka_bydleni, 0.2 * pausal(pop$osoby) * 12, 0),
    # cílená sleva na poplatníka + příplatek k důchodu: stejná částka na domácnost s pracujícím nebo důchodcem,
    # stejné snižování podle příjmu, bez ohledu na palivo, rozpočet jako náš návrh
    cil_sleva_duchod  = taper * ((pop$n_prac + pop$n_duch) > 0) *
      KC_OSOBA_CIL(sum(taper * pl_pal * wt), sum(taper * ((pop$n_prac + pop$n_duch) > 0) * wt)))
  # ukazatele pro každé pravidlo (castka_kc_mesic = NA u pravidel s proměnnou částkou)
  bind_rows(lapply(names(pravidla), function(nm) {
    pl <- pravidla[[nm]]
    tibble(scenar = sc, pravidlo = nm,
           castka_kc_mesic = round(ifelse(nm %in% c("paq_balik", "pal_vlastni_teplo"), NA, prum_z / 12)),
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
  # osoby ve zranitelných domácnostech: celkem, důchodci (příjemci důchodu, PRDUCH + NPDUCH),
  # domácnosti s důchodcem a lidé v rodinných domech na uhlí nebo plyn (text shrnutí)
  tibble(ukazatel = c("zranitelne_osoby_tis", "zranitelne_duchodci_osoby_tis", "zranitelne_s_duchodcem_tis",
                      "zranitelne_RD_uhli_plyn_osoby_tis", "zranitelne_RD_uhli_plyn_duchodci_osoby_tis"),
         hodnota = {
           rdup <- zr & pop$archetyp %in% c("RD uhlí", "RD plyn")
           c(sum((wz * pop$osoby)[zr]), sum((wz * pop$n_duch)[zr]), sum(wz[zr & pop$n_duch > 0]),
             sum((wz * pop$osoby)[rdup]), sum((wz * pop$n_duch)[rdup])) / 1000 }),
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
# varianta „teplo z ETS2 i ETS1“ (čte 13_data_web.R): stejná částka všem bytům na dálkovém teple
nas_vse <- ifelse(pop$archetyp %in% c(TEPLO, TEPLO_ETS1), taper * CASTKY$A["teplo"] * 12, nas_p)
prub_vse <- prubeh(nas_vse)
cat("\nPrůběh – varianta teplo z ETS2 i ETS1:\n"); print(prub_vse |> mutate(across(where(is.numeric), ~ round(.x, 2))))
write_csv(prub_vse, file.path(OUT_DIR, "11_prubeh_platby_teplo_vse.csv"))
k_d <- nas_p > 0 & pop$n_duch > 0
cat("\nPrůběh platby s odečtem valorizace:\n"); print(prub |> mutate(across(where(is.numeric), ~ round(.x, 2))))
param <- bind_rows(param,
  tibble(ukazatel = c("valorizace_prum_kc_mesic_opravneni_s_duchodcem", "opravneni_s_duchodcem_tis",
                      paste0("naklad_", prub$rok, "_mld"), "naklad_2028_2032_mld", "naklad_2028_2032_bez_odectu_mld",
                      "rd_drevo_s_narokem_tis",
                      paste0("vyrovnano_zranit_", prub$rok, "_pct"), "vyrovnano_zranit_prumer_2028_2032_pct"),
         hodnota = c(sum((val * wz)[k_d]) / sum(wz[k_d]) / 12, sum(wz[k_d]) / 1000,
                     prub$naklad_mld, sum(prub$naklad_mld), sum(prub$naklad_bez_odectu_mld),
                     sum(wz[pop$drevo_narok & taper > 0]) / 1000,
                     prub$vyrovnano_zranit_pct, mean(prub$vyrovnano_zranit_pct))) |> mutate(hodnota = round(hodnota, 2)))
write_csv(prub, file.path(OUT_DIR, "11_prubeh_platby.csv"))

# --- Citlivost na čerpání (11. 12. 2026) ---
# Výsledky výše předpokládají, že o platbu požádají všichni oprávnění. Platba ale není automatická: oprávnění musí
# doložit hlavní zdroj vytápění. Horní mez = požádají všichni (hlavní čísla). Dolní mez = rozumně optimistické
# čerpání podle kanálu výplaty (PŘEDPOKLAD):
#   dávky   příjemci dávky na bydlení / hmotné nouze (úřad práce už údaje o bydlení a topení často má)  100 %
#   ČSSZ    domácnosti s důchodcem bez dávky (příplatek k důchodu, nutné doložit topení)              85 %
#   ÚP      ostatní oprávnění, samostatná žádost na úřadu práce                                        60 %
# Očekávané hodnoty: platba × pravděpodobnost čerpání; valorizaci důchodů dostanou všichni.
CERPANI <- list(dolni = c(davky = 1.00, cssz = 0.85, up = 0.60))
kanal <- ifelse(pop$davka_bydleni, "davky", ifelse(pop$n_duch > 0, "cssz", "up"))
cerpani <- bind_rows(lapply(names(CERPANI), function(v) {
  u <- CERPANI[[v]][kanal]
  r <- bind_rows(lapply(names(PRUBEH_P), function(rr) {
    od <- as.numeric(rr) >= 2029
    pl <- u * pmax(0, PRUBEH_P[[rr]] * nas_p - val * od); komp <- pl + val * od
    tibble(rok = as.integer(rr), naklad_mld = sum(pl * wz) / 1e9,
           vyrovnano_zranit_pct = 100 * sum((pmin(komp, dop) * wz)[zz]) / sum((dop * wz)[zz]),
           pokryti_prum_pct = 100 * sum((komp * wz)[zz]) / sum((dop * wz)[zz]))
  }))
  tibble(varianta = v, naklad_2028_mld = r$naklad_mld[1], naklad_2028_2032_mld = sum(r$naklad_mld),
         dosah_zranit_pct = 100 * sum((u * wz)[zz & nas_p > 0]) / sum(wz[zz]),
         prum_zranit_kc_mesic = sum((u * nas_p * wz)[zz]) / sum(wz[zz]) / 12,
         prum_zranit_rd_uhli_kc_mesic = sum((u * nas_p * wz)[uhl]) / sum(wz[uhl]) / 12,
         vyrovnano_zranit_prumer_pct = mean(r$vyrovnano_zranit_pct), pokryti_prum_2028_pct = r$pokryti_prum_pct[1],
         podil_opravnenych_davky_pct = 100 * sum(wz[nas_p > 0 & kanal == "davky"]) / sum(wz[nas_p > 0]),
         podil_opravnenych_cssz_pct = 100 * sum(wz[nas_p > 0 & kanal == "cssz"]) / sum(wz[nas_p > 0]),
         podil_opravnenych_up_pct = 100 * sum(wz[nas_p > 0 & kanal == "up"]) / sum(wz[nas_p > 0]))
}))
plne <- tibble(varianta = "plne", naklad_2028_mld = prub$naklad_mld[1], naklad_2028_2032_mld = sum(prub$naklad_mld),
               dosah_zranit_pct = 100 * sum(wz[zz & nas_p > 0]) / sum(wz[zz]),
               prum_zranit_kc_mesic = sum((nas_p * wz)[zz]) / sum(wz[zz]) / 12,
               prum_zranit_rd_uhli_kc_mesic = sum((nas_p * wz)[uhl]) / sum(wz[uhl]) / 12,
               vyrovnano_zranit_prumer_pct = mean(prub$vyrovnano_zranit_pct), pokryti_prum_2028_pct = prub$pokryti_prum_pct[1])
cerpani <- bind_rows(plne, cerpani) |> mutate(across(where(is.double), ~ round(.x, 2)))
cat("\nCitlivost na čerpání:\n"); print(cerpani, width = 250)
write_csv(cerpani, file.path(OUT_DIR, "11_cerpani.csv"))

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
              prub_paq$dosah_zranit_pct[prub_paq$rok == 2029])) |> mutate(hodnota = round(hodnota, 2)))   # PAQ od 2029 i s valorizací
# průměrné zdražení hlavního zdroje u RD na tuhá paliva v plném nároku (taper = 1), do textu II vedle zranitelných
tuha_pl <- pop$typ == "RD" & pop$ZDROJ_ENER %in% c(3, 4) & taper == 1
param <- bind_rows(param, tibble(ukazatel = "zdrazeni_A_RD_tuha_plny_narok_kc_mesic",
  hodnota = round(sum((ifelse(pop$ZDROJ_ENER %in% 3, pop$A_uhli, 0) * wz)[tuha_pl]) / sum(wz[tuha_pl]) / 12, -1)))
write_csv(param, file.path(OUT_DIR, "11_kompenzace_parametry.csv")); print(param, n = 60)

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

# ==== 16. Doplňkové tabulky do textu ====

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
# Totéž pro domácnosti s důchodcem (16. 12. 2026, do tabulky částek): od roku 2029 platba minus jejich skutečná
# valorizace (val, sekce 11), nejméně 0. Jen domácnosti s plnou částkou (taper 1, bez zakázaného kotle), vážený průměr
# Kč/měsíc a podíl, kterým platba po odečtu klesne na nulu. Valorizaci samotnou (val_kc_mesic) dostanou všechny.
sk_tab <- ifelse(pop$drevo_narok | skup_p %in% "RD uhlí", "RD tuhá paliva",
                 c(`RD plyn` = "RD plyn", `byt plyn` = "byt plyn", teplo = "teplo plyn", `teplo uhlí` = "teplo uhlí")[skup_p])
k_dp <- pop$n_duch > 0 & taper == 1 & !pop$zakazany & !is.na(sk_tab) & nas_p > 0
castky_duch <- bind_rows(lapply(names(PRUBEH_P), function(r) {
  pl <- pmax(0, PRUBEH_P[[r]] * nas_p - val * (as.numeric(r) >= 2029))
  tibble(skupina = sk_tab[k_dp], w = wz[k_dp], pl = pl[k_dp], v = val[k_dp]) |>
    group_by(skupina) |>
    summarise(rok = as.integer(r), kc_mesic = zaokr10(sum(pl * w) / sum(w) / 12),
              nula_pct = round(100 * sum(w[pl < 1]) / sum(w), 1), val_kc_mesic = zaokr10(sum(v * w) / sum(w) / 12),
              domacnosti_tis = round(sum(w) / 1000, 1), n = n(), .groups = "drop")   # n = ve vzorku (malé buňky v x2)
}))
print(castky_duch); write_csv(castky_duch, file.path(OUT_DIR, "11_castky_podle_roku_duchodci.csv"))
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
