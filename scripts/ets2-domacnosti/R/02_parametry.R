# 02_parametry.R – všechny vstupní předpoklady modelu na jednom místě (cílový rok 2028)
#
# Výsledek je seznam p, který čtou ostatní skripty. U každé hodnoty je zdroj; „PŘEDPOKLAD“ = vlastní odhad bez
# přímého zdroje, „k ověření“ = zdroj je slabý. Podrobněji: ../METODIKA.md (kap. 5).
#
# OBSAH
#   1. Cena povolenky, inflace a kurz – kolik by ETS2 stálo za tunu CO2
#   2. Vývoj emisí                    – výnos z povolenek 2028–2032
#   3. Emisní faktory a fyzikální konstanty
#   4. Ceny energií a převod na 2028  – aktuální ceny, inflace ČR, PHM podle ropy
#   5. Příjmy na 2028                 – mzdy ČSÚ a prognóza ČNB
#   6. Typové domácnosti a doprava    – skript 03 (typové domácnosti z tabulek ČSÚ)

p <- list()

# ==== 1. Cena povolenky, inflace a kurz ====
# Pravidla ETS2 drží cenu kolem 45 € v cenách roku 2020; na rok 2028 se přepočítává evropskou inflací (HICP EU).
# HICP EU 2021–2028 (%): 2021–2025 Eurostat prc_hicp_aind, EU27_2020 (https://ec.europa.eu/eurostat/databrowser/product/view/tec00118),
# 2026–2028 projekce ECB září 2026 (https://www.ecb.europa.eu/press/projections/html/ecb.projections202609_ecbstaff~8e340fc69d.en.html).
p$HICP <- c(2.89, 9.19, 6.36, 2.60, 2.46, 3.0, 2.5, 2.1)
p$HICP_INDEX <- prod(1 + p$HICP / 100)                       # 2020 -> 2028, asi 1,354

# Inflace ČR (HICP, %), prognóza Evropské komise podzim 2026 (17. 11. 2026,
# https://economy-finance.ec.europa.eu/economic-surveillance-eu-economies/czechia/economic-forecast-czechia_en).
# HICP, ne CPI: CPI obsahuje imputované nájemné a indexy cen do roku 2026 (tuhá paliva, teplo) jsou také HICP ČR.
p$HICP_CR <- c(`2026` = 2.1, `2027` = 2.8, `2028` = 2.5)
p$CENY_2026_NA_2028 <- prod(1 + p$HICP_CR[c("2027", "2028")] / 100)   # ceny energií 2026 -> 2028

# A: 45 €/t v cenách 2020 = hranice mechanismu stability trhu ETS2 (směrnice 2003/87/ES, čl. 30h, ve znění 2023/959)
# B: termínový kontrakt EUA2 prosinec 2028, ICE Endex, 1. 10. 2026 (https://www.barchart.com/futures/quotes/CZEZ28; nízká likvidita)
p$SCEN <- c(A_hranice_45EUR2020 = 45 * p$HICP_INDEX,         # základní scénář, asi 61 €/t
            B_futures_Dec28     = 76.47)                     # citlivost
p$FX  <- 24.2                                                # Kč/€ v roce 2028, prognóza ČNB podzim 2026 (odkaz u příjmů níže)
p$VAT <- c(std = 1.21, teplo = 1.12)                         # DPH: paliva 21 %, teplo 12 % (zákon 235/2004 Sb.)
# podíly na celostátním výnosu DPH od 1. 1. 2026 (zákon 243/2000 Sb., o rozpočtovém určení daní; schéma RUD 2026, Finanční správa)
p$RUD_DPH <- c(stat = 0.6384, kraje = 0.1023, obce = 0.2593)

# ==== 2. Vývoj emisí v sektorech ETS2 (výnos z povolenek 2028–2032, 13_data_web.R) ====
# Od posledního roku inventury: budovy −3 % ročně (trend 2015–2024 −4 %, rok 2024 teplý), doprava 0 %
# (trend +2 %, ale elektroauta a limity CO2), reakce na cenu ETS2 od 2028 −2,5 %
# (krátkodobá elasticita asi −0,2 × zdražení paliv asi 12 %). PŘEDPOKLADY, rozhodnutí 23. 11. 2026;
# trendy z inventury emisí (Eurostat env_air_gge, CRF 1A3b doprava, 1A4 budovy).
p$EM_TREND <- c(doprava = 0, budovy = -0.03)
p$EM_REAKCE_ETS2 <- -0.025
# citlivost: tempo 2025 -> 2030 ve scénáři WEM projekcí ČHMÚ (Projekce emisí 2025, tab. 1a, Mt CO2e),
# přenesené na skutečné emise 2024
p$EM_TREND_WEM <- c(doprava = (13.78 / 15.56)^(1/5) - 1, budovy = ((5.83 + 3.57) / (8.19 + 3.18))^(1/5) - 1)

# ==== 3. Emisní faktory a fyzikální konstanty ====
# Emisní faktory, t CO2/TJ: ČHMÚ, národní hodnoty pro ETS2 (Výpočtové faktory 2025,
# https://mzp.gov.cz/system/files/2026-02/opok-Vypoctove_faktory_2025_ETS2-20260213.pdf)
p$EF  <- c(plyn = 55.61, hnede = 99.05, cerne = 94.04, koks = 107.0, brikety_uhelne = 97.50,
           lpg = 65.86, topny_olej = 74.10)
# Výhřevnost, GJ/t: hnědé uhlí = Bílinské ořech 2 podle prodejce (https://uhlibuta.cz/uhli/bilinske-uhli-orech-2;
# národní průměr 14,02 jen jako citlivost), černé = černý ořech 2 podle prodejce (https://www.uhli-frydek.cz/cerny-orech-2-10-25-mm-polsko);
# koks, brikety, LPG, topný olej: ČHMÚ, výpočtové faktory (tamtéž) – k ověření
p$NCV <- c(hnede = 17.6, cerne = 27.5, koks = 28.12, brikety_uhelne = 23.12, lpg = 45.95,
           topny_olej = 43.11)
p$GAS_KWH_PER_M3_GCV <- 10.6                                 # plyn: kWh/m³ (spalné teplo), běžný přepočet ve vyúčtování
p$GAS_NCV_MJ_M3 <- 34.72                                     # plyn: výhřevnost MJ/m³, ČHMÚ (tamtéž)
p$GAS_NCV_TO_GCV <- p$GAS_NCV_MJ_M3 / (p$GAS_KWH_PER_M3_GCV * 3.6)
p$TOPNY_OLEJ_KG_L <- 0.84                                    # hustota lehkého topného oleje, typická hodnota – k ověření
# Dálkové teplo z menších výtopen (zdroj v ETS2): emisní faktor podle mixu paliv lokalit ERÚ, ne čistě plyn.
# Účinnost zdroje: plyn 90 %, uhlí 75 %; ztráty v rozvodech 15 %; biomasa a ostatní paliva bez emisí ETS2.
# Účinnost: vyhláška 441/2012 Sb., příl. 15 (minimální účinnost palivových kotlů, https://www.zakonyprolidi.cz/cs/2012-441):
#   zemní plyn, kotle 0,5–20 MW: 86–90 % (nové), 85–89 % (rekonstrukce); 90 % = horní hranice minima, odpovídá novějším kotlům;
#   hnědé uhlí, roštové kotle 0,5–20 MW: 68–79 % (nové), 67–77 % (rekonstrukce);
#   75 % = střed pro kotle 3–20 MW (do 11. 12. 2026 80 %, nad zákonným minimem).
# Ztráty: ERÚ, Roční zpráva o provozu teplárenských soustav ČR 2024 (https://eru.gov.cz/rocni-zprava-o-provozu-teplarenskych-soustav-cr-za-rok-2024):
#   ztráty při výrobě a v rozvodech 11 984 TJ = 14 % z tepla, které jde do sítě (dodávky 73 003 TJ + ztráty); 15 % odpovídá.
# Data lokalit: ERÚ, Výsledné ceny
# tepelné energie (https://eru.gov.cz/vysledne-ceny-tepelne-energie-v-cr-2024), převod z PDF ../data/eru/eru_pdf_na_csv.py.
p$DT_EFF_ZDROJ <- 0.90
p$DT_EFF_UHLI  <- 0.75
p$DT_ZTRATY    <- 0.15
# Teplo lokality ERÚ bez dvojího započtení (21. 12. 2026): výkaz uvádí totéž teplo na více úrovních dodávky
# (výroba -> primární rozvod -> sekundární rozvod ...). Bereme jen nejbližší úroveň ke konečné spotřebě:
# domovní kotelna, domovní předávací stanice, sekundární rozvody, bloková kotelna; když chybí, primární rozvod,
# CVS a TUV; když chybí i ty, výroba. Stejné priority jako mikroregionální ceny tepla MF (Tematický report,
# Příloha II, tab. A2.5). Dříve se sčítaly všechny úrovně (teplo celkem 110 PJ místo 53 PJ, ERÚ 2024).
gj_konecna <- function(e0) {
  g <- function(u) rowSums(as.data.frame(e0)[intersect(paste0(u, "_mnozstvi_gj"), names(e0))], na.rm = TRUE)
  vys <- g(c("domovni_kotelna", "domovni_predavaci_stanice", "sekundarni_rozvody", "blokova_kotelna"))
  str <- g(c("primarni_rozvod", "cvs", "tuv_na_cvs", "tuv_na_zdroji"))
  niz <- g(c("vyroba_nad_10MW", "vyroba_do_10MW"))
  ifelse(vys > 0, vys, ifelse(str > 0, str, niz))
}
# Lokalita ERÚ je „zdroj v ETS2“: výkon do 20 MWt, uhlí + plyn aspoň 50 % paliva a dodané teplo nejvýš
# výkon × 3 000 h (větší dodávka = nákup tepla z velkého zdroje, který je v ETS1). Stejný výběr v 09, 10 i 11.
# Kontrola 3 000 h záměrně sčítá všechny úrovně dodávky (přísnější): lokalita, která vede teplo z velkého zdroje
# (např. Žďár nad Sázavou – horkovod Libušín ze ŽĎAS), má velký rozvod i předávací stanice; jen konečná
# spotřeba by ji pustila do ETS2. Objem tepla (podíly, váhy, emisní faktor) se ale bere bez dvojího započtení.
je_ets2 <- function(e0) {
  gj <- rowSums(e0[grep("_mnozstvi_gj$", names(e0))], na.rm = TRUE)
  uhli <- ifelse(is.na(e0$uhli_pct), 0, e0$uhli_pct); plyn <- ifelse(is.na(e0$plyn_pct), 0, e0$plyn_pct)
  !is.na(e0$vykon_mwt) & e0$vykon_mwt <= 20 & uhli + plyn >= 50 & gj <= e0$vykon_mwt * 3.6 * 3000
}
# kg CO2 na GJ dodaného tepla, vážený dodaným teplem lokalit v ETS2 (soubor ../data/eru/eru_teplo_<rok>.csv)
ef_teplo_ets2 <- function(rok) {
  e0 <- utils::read.csv(file.path("..", "data", "eru", paste0("eru_teplo_", rok, ".csv")))
  e0 <- e0[je_ets2(e0), ]
  gj <- gj_konecna(e0)
  uhli <- ifelse(is.na(e0$uhli_pct), 0, e0$uhli_pct); plyn <- ifelse(is.na(e0$plyn_pct), 0, e0$plyn_pct)
  ef <- (plyn / 100 * p$EF[["plyn"]] / p$DT_EFF_ZDROJ + uhli / 100 * p$EF[["hnede"]] / p$DT_EFF_UHLI) / (1 - p$DT_ZTRATY)
  sum(ef * gj) / sum(gj)
}
p$DT_KG_PER_GJ <- ef_teplo_ets2(2024)                        # typové domácnosti (03) a cena tepla (05); 09 bere rok ERÚ podle SILC
# kg CO2 na prodaný litr včetně biosložky (biosložka bez emisí): EF ČHMÚ, prodeje 2025 ČAPPO
# (https://www.petrol.cz/aktuality/vyvoj-spotreby-pohonnych-hmot-v-cr-za-rok-2025-16692), podíl biosložek MPO
p$KG_L <- c(benzin = 2.16, nafta = 2.52)

# ==== 4. Ceny energií a převod na rok 2028 ====
# Aktuální ceny vč. DPH (výpočet a odkazy v 08_ceny_csu.R):
#   plyn       ČSÚ DataStat CEN0101IT01, pásmo Celkem, 1. pololetí 2026
#   hnědé uhlí ceníky uhelných skladů, říjen 2026 (kb-uhli.cz, uhli-janmaria.cz); ČSÚ cenu uhlí nezveřejňuje
#   černé uhlí ceník uhelného skladu Jan Maria (uhli-janmaria.cz), listopad 2026: kostka 1 160, hrášek 1 150 Kč/q
#              (kazašské; polské jen na objednávku) – jen typová domácnost (citlivost)
#   teplo      ERÚ 2024, malé zdroje × HICP ČR teplo 2025/2024
#   PHM        ČSÚ týdenní šetření cen PHM, průměr 52 týdnů (přepíše se z 08 níže)
#   topný olej PŘEDPOKLAD (30 Kč/l, okrajové palivo)
p$CENA <- c(plyn_kc_kwh = 2.433, hnede_kc_q = 680, cerne_kc_q = 1155, teplo_kc_gj = 1130,
            benzin_kc_l = 38.64, nafta_kc_l = 39.35, lpg_kc_kg = 40.06, olej_kc_l = 30)
# PHM: pokud existuje výstup 08_ceny_csu.R, vezmou se ceny z něj (hodnoty výše jsou záloha)
local({
  f08 <- file.path(if (exists("OUT_DIR")) OUT_DIR else "output", "08_ceny.csv")
  if (file.exists(f08)) {
    c08 <- utils::read.csv(f08, stringsAsFactors = FALSE)
    for (k in c("benzin_kc_l", "nafta_kc_l", "lpg_kc_kg"))
      if (k %in% c08$parametr) p$CENA[[k]] <<- round(c08$hodnota[c08$parametr == k], 2)
  }
})

# Ceny 2028: energie rostou s inflací ČR 2027–2028 (reálně zůstávají na úrovni 2026).
# PHM ne s inflací, ale s ropou: složka bez DPH a spotřební daně se hýbe s cenou Brent v Kč podle ČNB
# (podzim 2026: Brent 91,14 / 77,26 USD/barel, 21,02 / 20,45 Kč/USD v letech 2026 / 2028);
# spotřební daň (nominálně pevná) a DPH 21 % zůstávají. Srovnává se s rokem 2026, protože výchozí cena je
# průměr 52 týdnů do prosince 2026 (ze šetření jsou jen litry). Zjednodušení: marže se hýbou s ropou.
p$BRENT_KC_2028_2026 <- (77.26 * 20.45) / (91.14 * 21.02)    # 0,825
p$SPOTR_DAN <- c(benzin_kc_l = 12.84, nafta_kc_l = 9.95, lpg_kc_kg = 4.74)   # spotřební daň, zákon 353/2003 Sb. (LPG 4 740 Kč/t)
p$CENA_2028 <- p$CENA * p$CENY_2026_NA_2028
for (k in names(p$SPOTR_DAN))
  p$CENA_2028[[k]] <- ((p$CENA[[k]] / 1.21 - p$SPOTR_DAN[[k]]) * p$BRENT_KC_2028_2026 + p$SPOTR_DAN[[k]]) * 1.21

# Výdaje na dřevo a pelety 2021 -> 2025 (typové domácnosti, skript 03)
p$INDEX_TUHA      <- 198.9 / 114.3                           # HICP ČR CP0454 tuhá paliva 2025/2021 (Eurostat prc_hicp_aind)

# ==== 5. Příjmy na rok 2028 ====
# Skutečný růst průměrné mzdy do roku 2025 (ČSÚ) × prognóza ČNB nominálního růstu mzdy 2026–2028
# (podzim 2026: 6,21 / 5,90 / 5,29 %, https://www.cnb.cz/cs/menova-politika/prognoza/prognoza-cnb-archiv/Prognoza-CNB-podzim-2026).
# Průměrná hrubá měsíční mzda ČSÚ: 2021 37 839, 2023 43 341 (předběžná, definitivní 43 120),
# 2024 45 899 (definitivní), 2025 49 215 (předběžná, https://csu.gov.cz/rychle-informace/prumerne-mzdy-4-ctvrtleti-2025).
p$MZDA <- c(`2021` = 37839, `2023` = 43341, `2024` = 45899, `2025` = 49215)
p$RUST_PRIJMU_2026_2028 <- as.numeric(Sys.getenv("ETS2_RUST_PRIJMU", 1.06205 * 1.05901 * 1.05288))   # citlivost: ETS2_RUST_PRIJMU
# Příjem z roku `rok` -> rok 2028 (SILC 2024 má příjmy za rok 2023)
prijem_na_2028 <- function(rok) p$MZDA[["2025"]] / p$MZDA[[as.character(rok)]] * p$RUST_PRIJMU_2026_2028
p$HRUBA_NA_CISTOU <- 0.78                                    # PŘEDPOKLAD: přibližný poměr čisté a hrubé mzdy (jen 14, 15)

# ==== 6. Typové domácnosti a doprava (skript 03) ====
# Výdaje na dřevo a pelety (Kč/rok, ceny 2021), aby % zdražení vytápění mělo ve jmenovateli všechna paliva
p$BIOMASA_KC_2021 <- c(`RD plyn` = 699, `RD hnědé uhlí` = 2774, `RD hnědé uhlí + dřevo` = 4308,
                       `RD hnědé uhlí bez dřeva` = 596, `RD černé uhlí (citlivost)` = 3040,
                       `BJ plyn` = 26, `BJ dálkové teplo (zdroj v ETS2)` = 0)
# PHM na DOMÁCNOST s autem (ne na auto): vážený průměr SRÚ, výdaje na PHM / roční průměr cen ČSÚ,
# podíl nafty z litrů benzínu a nafty. Bere se z výstupu 09_sru_phm_typova.csv (ročník SRÚ podle ETS2_SRU_ROK);
# hodnoty níže jsou záloha ze SRÚ 2023.
p$PHM_L_DOMACNOST <- 652.2
p$PODIL_NAFTY_DOMACNOST <- 0.396
local({
  f09 <- file.path(if (exists("OUT_DIR")) OUT_DIR else "output", "09_sru_phm_typova.csv")
  if (file.exists(f09)) {
    t09 <- utils::read.csv(f09)
    p$PHM_L_DOMACNOST       <<- t09$litry_domacnost
    p$PODIL_NAFTY_DOMACNOST <<- t09$podil_nafty
  }
})
str(p)
# Typové domácnosti z publikovaných tabulek ČSÚ ENERGO 2021: spotřeba RD na hnědé uhlí s dřevem a bez dřeva vůči průměru
p$POMER_UHLI_S_DREVEM  <- 0.8616                             # průměr RD hnědé + dřevo / všichni RD na hnědé
p$POMER_UHLI_BEZ_DREVA <- 1.2061                             # průměr RD hnědé bez dřeva / všichni
p$T_CO2_NA_M3_PLYNU <- p$GAS_NCV_MJ_M3 * p$EF[["plyn"]] / 1e6
