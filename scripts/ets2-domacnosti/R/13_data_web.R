# 13_data_web.R – agregovaná data pro grafy na webu (série ETS2 a domácnosti, repozitář web-cz)
# Výstup: WEB_DIR/_data/ets2/*.csv – jen agregáty (archetypy, pravidla, roky), nikdy data za domácnosti.
# Vstupy: výstupy 03, 09 a 11 (output/), Eurostat API (nrg_bal_c, nrg_bal_peh, nrg_pc_202) – potřebuje internet.
#
#   spotreba_domacnosti.csv  graf spotřeby energie domácností podle přímých toků (text I)
#   soky.csv                 graf „Fosilní šoky stály domácnosti víc, než by stálo ETS2“ (text I)
#   zranitelne.csv           graf „Nejvíc zranitelných je v domech na plyn…“ (text I)
#   kompenzace.csv           graf srovnání pravidel přímé platby (text II, podle ETS2_kompenzace_navrh_v3.md, tab. 5.1)
#   skupiny.csv              čtverečkový graf velikosti skupin a podílu zranitelných (text I)
#   tc_ceny.csv              prodej tepelných čerpadel a ceny plynu a elektřiny (text I)
#   energie_kaskada.csv      primární, konečná a užitečná energie domácností (prototyp, text I)
#   emise_domacnosti.csv     emise CO2 ze spotřeby energie domácností podle zdroje (prototyp, text I)
#   financovani.csv          kolik by přišlo z fondu a kolik by stála pomoc (text II)
#   cerpani.csv              citlivost na čerpání platby (text II)
#   prubeh_platby.csv        náklad cílené platby po letech 2028–2032 (text II)
#   podil_cz_emise.csv       podíl Česka na emisích ETS2 v EU podle sektorů (poznámka u grafu toku, text II)

if (!exists("WEB_DIR")) source("00_setup.R")
web <- file.path(WEB_DIR, "_data", "ets2")
zaokr <- function(x, d = 0) floor(x * 10^d + 0.5) / 10^d   # běžné zaokrouhlení (R round() zaokrouhluje 0,5 k sudé)
dir.create(web, showWarnings = FALSE, recursive = TRUE)
# Eurostat se stahuje živě; každá úspěšně stažená tabulka se uloží do ../data/eurostat/ a při výpadku API
# (např. HTTP 500, 16. 12. 2026) se použije uložená kopie, aby výpadek nezablokoval přepočet ostatních grafů.
EUROSTAT_CACHE <- "../data/eurostat"
eurostat <- function(tab, klic, od = 2005) {
  url <- sprintf("https://ec.europa.eu/eurostat/api/dissemination/sdmx/2.1/data/%s/%s?format=SDMX-CSV&startPeriod=%s", tab, klic, od)
  k <- gsub("[^A-Za-z0-9_-]", "_", klic); if (nchar(k) > 60) k <- paste0(substr(k, 1, 30), "_", rlang::hash(klic))
  soubor <- file.path(EUROSTAT_CACHE, paste0(tab, "_", k, "_", od, ".csv"))
  d <- NULL
  for (pokus in 1:6) {   # API občas vrací HTTP 500 nahodile; po několika pokusech uložená kopie
    d <- tryCatch(read_csv(url, show_col_types = FALSE, col_types = cols(.default = "c")), error = function(e) NULL)
    if (!is.null(d)) break
    Sys.sleep(5)
  }
  if (!is.null(d)) {
    dir.create(EUROSTAT_CACHE, showWarnings = FALSE, recursive = TRUE); write_csv(d, soubor)
  } else {
    if (!file.exists(soubor)) stop("Eurostat nedostupný a chybí uložená kopie: ", soubor)
    cat("Eurostat nedostupný, beru uloženou kopii", soubor, "\n")
    d <- read_csv(soubor, show_col_types = FALSE, col_types = cols(.default = "c"))
  }
  d |> mutate(rok = TIME_PERIOD, hodnota = as.numeric(OBS_VALUE))
}

# ---------------------------------------------------------------------------------------------
# 1. Spotřeba energie domácností podle toho, co do domácnosti přiteklo, PJ (2005–2024)
#    Eurostat nrg_bal_c, konečná spotřeba domácností FC_OTH_HH_E. Graf ukazuje přímé toky: paliva
#    spálená v domácnosti, okolní teplo tepelných čerpadel, elektřinu (E7000) a teplo ze sítě (H8000).
#    Rozpočet elektřiny a tepla podle skladby hrubé výroby (nrg_bal_peh, GEP a GHP; bez dovozu
#    a vývozu, přiblížení) se počítá jen pro kontrolu podílu fosilních paliv v textu.
#    Sloupec tc = okolní teplo tepelných čerpadel + solární teplo z kolektorů (obojí bez povolenek);
#    elektřina pro tepelná čerpadla je v elektřině (Eurostat ji nevykazuje zvlášť).
#    Teplo ze sítě je rozdělené na zdroje v ETS1 a v ETS2 podle podílu bytů na teple ze zdroje v ETS2
#    (asi 380 tis. z SILC, 09_silc_teplo_ets1.csv); podíl je stejný pro všechny roky a předpokládá
#    stejnou spotřebu tepla na byt (přiblížení).
# ---------------------------------------------------------------------------------------------
hh <- eurostat("nrg_bal_c", "A.FC_OTH_HH_E..TJ.CZ") |> select(rok, siec, hodnota)
F_TEPLO_ETS2 <- with(read_csv(file.path(OUT_DIR, "09_silc_teplo_ets1.csv"), show_col_types = FALSE),
                     domacnosti_teplo_ets2_tis / domacnosti_teplo_celkem_tis)
el <- eurostat("nrg_bal_peh", "A.GEP..GWH.CZ")      |> select(rok, siec, hodnota)
ht <- eurostat("nrg_bal_peh", "A.GHP..TJ.CZ")       |> select(rok, siec, hodnota)

UHLI  <- c("C0000X0350-0370", "C0350-0370", "P1000", "S2000")
FOSIL <- c("G3000", "O4000XBIO", "W6100_6220")          # plyn, ropné produkty, neobnovitelný odpad
OZE_E <- c("RA100", "RA200", "RA300", "RA410", "RA420", "RA500")   # voda, geotermální, vítr, slunce, příliv
v <- function(d, kody) d |> filter(siec %in% kody) |> group_by(rok) |> summarise(x = sum(hodnota, na.rm = TRUE))
podily <- function(d) {
  tot <- d |> filter(siec == "TOTAL") |> select(rok, tot = hodnota)
  tot |> left_join(v(d, UHLI) |> rename(u = x), by = "rok") |>
    left_join(v(d, FOSIL) |> rename(f = x), by = "rok") |>
    left_join(v(d, OZE_E) |> rename(o = x), by = "rok") |>
    transmute(rok, p_uhli = u / tot, p_fosil = f / tot, p_oze = o / tot)
}
pe <- podily(el); ph <- podily(ht)
spotreba <- v(hh, "TOTAL") |> rename(total = x) |>
  left_join(v(hh, UHLI) |> rename(uhli_d = x), by = "rok") |>
  left_join(v(hh, FOSIL) |> rename(fosil_d = x), by = "rok") |>
  left_join(v(hh, "R5110-5150_W6000RI") |> rename(drevo = x), by = "rok") |>
  left_join(v(hh, "RA600") |> rename(tc = x), by = "rok") |>
  left_join(v(hh, "RA410") |> rename(solar = x), by = "rok") |>
  left_join(v(hh, "E7000") |> rename(elektrina = x), by = "rok") |>
  left_join(v(hh, "H8000") |> rename(teplo = x), by = "rok") |>
  left_join(pe |> rename_with(~ paste0(.x, "_e"), -rok), by = "rok") |>
  left_join(ph |> rename_with(~ paste0(.x, "_h"), -rok), by = "rok") |>
  mutate(across(everything(), ~ ifelse(is.na(.x), 0, .x))) |>
  mutate(fosil_rozp = uhli_d + fosil_d + elektrina * (p_uhli_e + p_fosil_e) + teplo * (p_uhli_h + p_fosil_h)) |>
  transmute(rok,
            uhli   = uhli_d,
            plyn   = fosil_d,                      # plyn, ropné produkty, neobnovitelný odpad
            teplo_ets1 = teplo * (1 - F_TEPLO_ETS2),
            teplo_ets2 = teplo * F_TEPLO_ETS2,
            elektrina,
            tc     = tc + solar,                   # okolní teplo tepelných čerpadel (RA600) a solární kolektory (RA410)
            # dřevo a zbytek: bioplyn, biopaliva, obnovitelný odpad
            drevo  = total - uhli_d - fosil_d - teplo - elektrina - tc,
            celkem = total,
            fosil_rozp) |>
  mutate(across(-rok, ~ .x / 1000)) |>             # TJ -> PJ
  filter(rok >= 2005) |> arrange(rok)
stopifnot(all(spotreba$drevo >= 0))
pr <- function(x) round(100 * x)
with(spotreba, {
  i <- c(1, length(rok))
  cat("Přímo spálená fosilní paliva (PJ):", round(uhli + plyn, 1)[i], "| změna", pr((uhli + plyn)[i[2]] / (uhli + plyn)[1] - 1), "%\n")
  cat("Podíl fosilních paliv vč. rozpočtené elektřiny a tepla:", pr(fosil_rozp / celkem)[i], "% (", rok[i], ")\n")
})
spotreba <- spotreba |> select(-fosil_rozp) |> mutate(across(-rok, ~ zaokr(.x, 1)))
cat("Podíl tepla ze sítě ze zdrojů v ETS2:", round(100 * F_TEPLO_ETS2, 1), "%\n")
cat("Spotřeba domácností (PJ):\n"); print(as.data.frame(spotreba[c(1, nrow(spotreba)), ]))
write_csv(spotreba, file.path(web, "spotreba_domacnosti.csv"))

# ---------------------------------------------------------------------------------------------
# 2. Fosilní šoky vs. ETS2 pro typovou domácnost (RD na plyn s autem na benzín), Kč měsíčně
# ---------------------------------------------------------------------------------------------
typ <- read_csv(file.path(OUT_DIR, "03_typove_domacnosti.csv"), show_col_types = FALSE) |>
  filter(typ == "RD plyn", grepl("^A_", scenar))
plyn_kwh <- typ$spotreba * 10.6                     # m3 -> kWh (spalné teplo, jako ve vyúčtování)
# Realizovaná cena plynu pro domácnosti v pásmu D2 (20–199 GJ) vč. daní, průměr pololetí
cena <- eurostat("nrg_pc_202", "S.G3000.GJ20-199.KWH.I_TAX.NAC.CZ", "2021-S1") |>
  mutate(r = substr(rok, 1, 4)) |> group_by(r) |> summarise(kc_kwh = mean(hodnota, na.rm = TRUE))
c21 <- cena$kc_kwh[cena$r == "2021"]; c23 <- cena$kc_kwh[cena$r == "2023"]
BENZIN_ZDRAZENI_KC_L <- 10    # zdražení benzínu 2025 -> 2026 po uzavření Hormuzského průlivu, Kč/l
# Auto: typická domácnost s autem z mikrosimulace (medián zdražení PHM, 09_phm_rozptyl.csv), litry dopočtené
# zdražením benzínu ve scénáři A (09_phm_zdrazeni.csv), aby graf seděl s textem o dopravě (25. 11. 2026)
auto_ets2 <- read_csv(file.path(OUT_DIR, "09_phm_rozptyl.csv"), show_col_types = FALSE) |>
  filter(skupina == "všechny domácnosti") |> pull(P50)
auto_l <- auto_ets2 * 12 / (read_csv(file.path(OUT_DIR, "09_phm_zdrazeni.csv"), show_col_types = FALSE) |>
  filter(scenar == "A", palivo == "benzín") |> pull(kc_na_litr))
soky <- tibble(
  polozka = c("RD na plyn: zdražení 2021→23", "RD na plyn: ETS2", "Auto: zdražení 2025→26", "Auto: ETS2"),
  druh    = c("sok", "ets2", "sok", "ets2"),
  kc_mesic = round(c(plyn_kwh * (c23 - c21) / 12, typ$vytapeni_kc_mesic,
                     auto_l * BENZIN_ZDRAZENI_KC_L / 12, auto_ets2)))
cat("Ceny plynu D2 (Kč/kWh): 2021", round(c21, 2), "| 2023", round(c23, 2), "\n"); print(soky)
write_csv(soky, file.path(web, "soky.csv"))

# ---------------------------------------------------------------------------------------------
# 3. Zranitelné domácnosti podle archetypu (scénář A); počty zaokrouhlené na 5 tis., náklad na 10 Kč
# ---------------------------------------------------------------------------------------------
zr <- read_csv(file.path(OUT_DIR, "09_silc_zranitelne_archetyp.csv"), show_col_types = FALSE) |>
  filter(archetyp != "celkem") |>
  left_join(read_csv(file.path(OUT_DIR, "09_silc_archetypy.csv"), show_col_types = FALSE) |>
              select(archetyp, zranitelne_tis_ci95), by = "archetyp") |>
  transmute(archetyp, n_vzorek,
            popisek = recode(archetyp, "RD plyn" = "RD na plyn", "RD uhlí" = "RD na uhlí", "byt plyn" = "Byt na plyn",
                             "byt teplo (zdroj v ETS2)" = "Byt na teple (ETS2)", "ostatní" = "Ostatní"),
            zranitelne_tis = zaokr(zranitelne_tis / 5) * 5,
            interval_tis = zranitelne_tis_ci95,
            ets2_kc_mesic = zaokr(A_ets2_kc_mesic / 10) * 10,
            ets2_pct_prijmu = zaokr(A_ets2_pct_prijmu, 1),
            # méně než 30 zranitelných domácností ve vzorku: čísla se nezveřejňují (graf napíše „méně než 30 domácností ve vzorku“)
            maly_vzorek = is.na(n_vzorek) | n_vzorek < 30) |>
  mutate(across(c(zranitelne_tis, interval_tis, ets2_kc_mesic, ets2_pct_prijmu), ~ if (is.character(.x)) ifelse(maly_vzorek, NA, .x) else ifelse(maly_vzorek, NA_real_, .x)))
print(zr); write_csv(zr, file.path(web, "zranitelne.csv"))

# ---------------------------------------------------------------------------------------------
# 4. Pravidla přímé platby (scénář A), tabulka 5.1 v ETS2_kompenzace_navrh_v3.md
# ---------------------------------------------------------------------------------------------
PRAVIDLA <- c(davky_bydleni = "Jen příjemcům dávek na bydlení",
              paq_balik = "Návrh PAQ a CVF",
              pal_vlastni_teplo = "Náš návrh")   # varianta teplo i z ETS1 vyřazena 4. 12. 2026 (SKF ji nesmí platit, čl. 8 odst. 2 nař. 2023/955)
# náklad za celé období 2028–2032: naše pravidla klesají v čase (100, 100, 75, 50, 25 %), ostatní plných pět let
LET_PLNE <- c(pal_vlastni_teplo = 3.5, pal_vlastni_teplo_vse = 3.5)
komp <- read_csv(file.path(OUT_DIR, "11_kompenzace_nastroje.csv"), show_col_types = FALSE) |>
  filter(scenar == "A", pravidlo %in% names(PRAVIDLA)) |>
  transmute(pravidlo, popisek = PRAVIDLA[pravidlo],
            naklad_mld = zaokr(naklad_mld, 1),
            naklad_obdobi_mld = zaokr(naklad_mld * ifelse(pravidlo %in% names(LET_PLNE), LET_PLNE[pravidlo], 5), 1),
            k_zranitelnym_pct = zaokr(podil_k_zranit),
            nedostalo_pct = zaokr(100 - pokryti_zranit),
            vyrovnano_pct = zaokr(vyrovnano_zranit),
            # průměr za 2028–2032 (stejné zdražení každý rok; naše pravidla v čase klesají)
            vyrovnano_obdobi_pct = zaokr(vyrovnano_zranit * ifelse(pravidlo %in% names(LET_PLNE), LET_PLNE[pravidlo], 5) / 5),
            # poslední rok 2032: naše pravidla na 25 % plné výše
            vyrovnano_2032_pct = zaokr(vyrovnano_zranit * ifelse(pravidlo %in% names(LET_PLNE), 0.25, 1)),
            # hlavní ukazatel: zranitelné s čistou zátěží aspoň 1 % příjmu po platbě (tis.), doplňkový: průměrné pokrytí
            zatez_tis = zaokr(zatez1_tis), zatez_obdobi_tis = zaokr(zatez1_tis), zatez_2032_tis = zaokr(zatez1_tis),
            pokryti_pct = zaokr(pokryti_prum_pct),
            pokryti_obdobi_pct = zaokr(pokryti_prum_pct * ifelse(pravidlo %in% names(LET_PLNE), LET_PLNE[pravidlo], 5) / 5),
            # hlavní ukazatel (8. 12. 2026): pokrytí zdražení vytápění typické zranitelné domácnosti (vážený medián, i nulové)
            typ_pct = zaokr(pokryti_typ_pct), typ_obdobi_pct = zaokr(pokryti_typ_pct), typ_2032_pct = zaokr(pokryti_typ_pct),
            typ_duch_obdobi_pct = zaokr(pokryti_typ_duch_pct)) |>
  arrange(match(pravidlo, names(PRAVIDLA)))
# náš návrh: od roku 2029 platba domácnostem s důchodcem snížená o valorizaci (11_prubeh_platby.csv, 30. 11. 2026);
# vyrovnání za období a v roce 2032 počítá platbu i valorizaci
prub <- read_csv(file.path(OUT_DIR, "11_prubeh_platby.csv"), show_col_types = FALSE)
komp <- komp |> mutate(
  naklad_obdobi_mld = ifelse(pravidlo == "pal_vlastni_teplo", zaokr(sum(prub$naklad_mld), 1), naklad_obdobi_mld),
  vyrovnano_obdobi_pct = ifelse(pravidlo == "pal_vlastni_teplo", zaokr(mean(prub$vyrovnano_zranit_pct)), vyrovnano_obdobi_pct),
  pokryti_obdobi_pct = ifelse(pravidlo == "pal_vlastni_teplo", zaokr(mean(prub$pokryti_prum_pct)), pokryti_obdobi_pct),  # průměr 2028–2032 (7. 12. 2026)
  vyrovnano_2032_pct = ifelse(pravidlo == "pal_vlastni_teplo", zaokr(prub$vyrovnano_zranit_pct[prub$rok == 2032]), vyrovnano_2032_pct),
  zatez_obdobi_tis = ifelse(pravidlo == "pal_vlastni_teplo", zaokr(mean(prub$zatez1_tis)), zatez_obdobi_tis),
  zatez_2032_tis = ifelse(pravidlo == "pal_vlastni_teplo", zaokr(prub$zatez1_tis[prub$rok == 2032]), zatez_2032_tis),
  typ_pct = ifelse(pravidlo == "pal_vlastni_teplo", zaokr(prub$pokryti_typ_pct[prub$rok == 2028]), typ_pct),
  typ_obdobi_pct = ifelse(pravidlo == "pal_vlastni_teplo", zaokr(mean(prub$pokryti_typ_pct)), typ_obdobi_pct),
  typ_2032_pct = ifelse(pravidlo == "pal_vlastni_teplo", zaokr(prub$pokryti_typ_pct[prub$rok == 2032]), typ_2032_pct),
  typ_duch_obdobi_pct = ifelse(pravidlo == "pal_vlastni_teplo", zaokr(mean(prub$pokryti_typ_duch_pct)), typ_duch_obdobi_pct))
# návrh PAQ a CVF (7. 12. 2026): automatická valorizace důchodů není nový výdaj a přijde až od 2029 (11_prubeh_paq.csv);
# roční ukazatele = rok 2028 jako u našeho návrhu (bez valorizace), 2032 = s valorizací, období = součet a průměr 2028–2032
pq <- read_csv(file.path(OUT_DIR, "11_prubeh_paq.csv"), show_col_types = FALSE)
p29 <- pq[pq$rok == 2028, ]; p32 <- pq[pq$rok == 2032, ]
komp <- komp |> mutate(
  naklad_mld = ifelse(pravidlo == "paq_balik", zaokr(p29$naklad_mld, 1), naklad_mld),
  naklad_obdobi_mld = ifelse(pravidlo == "paq_balik", zaokr(sum(pq$naklad_mld), 1), naklad_obdobi_mld),
  vyrovnano_pct = ifelse(pravidlo == "paq_balik", zaokr(p29$vyrovnano_zranit_pct), vyrovnano_pct),
  vyrovnano_obdobi_pct = ifelse(pravidlo == "paq_balik", zaokr(mean(pq$vyrovnano_zranit_pct)), vyrovnano_obdobi_pct),
  vyrovnano_2032_pct = ifelse(pravidlo == "paq_balik", zaokr(p32$vyrovnano_zranit_pct), vyrovnano_2032_pct),
  zatez_tis = ifelse(pravidlo == "paq_balik", zaokr(p29$zatez1_tis), zatez_tis),
  zatez_obdobi_tis = ifelse(pravidlo == "paq_balik", zaokr(mean(pq$zatez1_tis)), zatez_obdobi_tis),
  zatez_2032_tis = ifelse(pravidlo == "paq_balik", zaokr(p32$zatez1_tis), zatez_2032_tis),
  pokryti_pct = ifelse(pravidlo == "paq_balik", zaokr(p29$pokryti_prum_pct), pokryti_pct),
  pokryti_obdobi_pct = ifelse(pravidlo == "paq_balik", zaokr(mean(pq$pokryti_prum_pct)), pokryti_obdobi_pct),
  nedostalo_pct = ifelse(pravidlo == "paq_balik", zaokr(100 - p29$dosah_zranit_pct), nedostalo_pct),
  typ_pct = ifelse(pravidlo == "paq_balik", zaokr(p29$pokryti_typ_pct), typ_pct),
  typ_obdobi_pct = ifelse(pravidlo == "paq_balik", zaokr(mean(pq$pokryti_typ_pct)), typ_obdobi_pct),
  typ_2032_pct = ifelse(pravidlo == "paq_balik", zaokr(p32$pokryti_typ_pct), typ_2032_pct),
  typ_duch_obdobi_pct = ifelse(pravidlo == "paq_balik", zaokr(mean(pq$pokryti_typ_duch_pct)), typ_duch_obdobi_pct))
# náklad v roce 2032 pro pohled grafu „2032“ (7. 12. 2026): naše platba z průběhu, PAQ a dávky beze změny
komp <- komp |> mutate(naklad_2032_mld = ifelse(pravidlo == "pal_vlastni_teplo", zaokr(prub$naklad_mld[prub$rok == 2032], 1),
                                         ifelse(pravidlo == "paq_balik", zaokr(p32$naklad_mld, 1), naklad_mld)))
# varianta „teplo z ETS2 i ETS1“: průběh v čase z 11_prubeh_platby_teplo_vse.csv (1. 12. 2026)
pv <- read_csv(file.path(OUT_DIR, "11_prubeh_platby_teplo_vse.csv"), show_col_types = FALSE)
komp <- komp |> mutate(
  naklad_obdobi_mld = ifelse(pravidlo == "pal_vlastni_teplo_vse", zaokr(sum(pv$naklad_mld), 1), naklad_obdobi_mld),
  vyrovnano_obdobi_pct = ifelse(pravidlo == "pal_vlastni_teplo_vse", zaokr(mean(pv$vyrovnano_zranit_pct)), vyrovnano_obdobi_pct),
  vyrovnano_2032_pct = ifelse(pravidlo == "pal_vlastni_teplo_vse", zaokr(pv$vyrovnano_zranit_pct[pv$rok == 2032]), vyrovnano_2032_pct),
  zatez_obdobi_tis = ifelse(pravidlo == "pal_vlastni_teplo_vse", zaokr(mean(pv$zatez1_tis)), zatez_obdobi_tis),
  zatez_2032_tis = ifelse(pravidlo == "pal_vlastni_teplo_vse", zaokr(pv$zatez1_tis[pv$rok == 2032]), zatez_2032_tis))
print(komp); write_csv(komp, file.path(web, "kompenzace.csv"))

# ---------------------------------------------------------------------------------------------
# 5. Velikost skupin domácností a kolik z nich je zranitelných (čtverečkový graf, text I)
#    Byty na teple jen v rozsahu domácností napojených na zdroj v ETS2 (asi 380 tis.).
# ---------------------------------------------------------------------------------------------
skup <- read_csv(file.path(OUT_DIR, "09_silc_archetypy.csv"), show_col_types = FALSE) |>
  transmute(archetyp,
            popisek = recode(archetyp, "RD plyn" = "Rodinné domy na plyn", "RD uhlí" = "Rodinné domy na uhlí",
                             "byt plyn" = "Byty s plynovým kotlem", "byt teplo (zdroj v ETS2)" = "Byty na teple ze zdroje v ETS2",
                             "byt teplo (zdroj v ETS1)" = "Byty na teple ze zdroje v ETS1",
                             "ostatní" = "Ostatní (elektřina, tepelné čerpadlo, dřevo aj.)"),
            domacnosti_tis = zaokr(domacnosti_v_ets2_tis),
            zranitelne_tis = zaokr(zranitelne_tis_ets2),
            podil_zranitelnych_pct = zaokr(100 * zranitelne_tis_ets2 / domacnosti_v_ets2_tis)) |>
  arrange(match(archetyp, c("RD uhlí", "RD plyn", "byt plyn", "byt teplo (zdroj v ETS2)", "ostatní")))
# „ostatní“ rozložené podle paliva (09_silc_ostatni.csv); archetypy se tím nemění
ost <- read_csv(file.path(OUT_DIR, "09_silc_ostatni.csv"), show_col_types = FALSE) |>
  transmute(archetyp = paste0("ostatní: ", ostatni_detail),
            popisek = recode(ostatni_detail,
                             "RD dřevo a biomasa" = "Rodinné domy na dřevo",
                             "RD tepelné čerpadlo" = "Rodinné domy na TČ",
                             "RD elektřina" = "Rodinné domy na elektřinu",
                             "byt elektřina" = "Byty na elektřinu",
                             "ostatní (solární a FVE, byty na dřevo nebo uhlí, dálkové teplo v RD, jiné)" = "Ostatní"),
            domacnosti_tis = zaokr(domacnosti_tis), zranitelne_tis = zaokr(zranitelne_tis),
            podil_zranitelnych_pct = zaokr(pct_zranitelne)) |>
  arrange(popisek)
# B9 (25. 11. 2026): malé buňky – počet zranitelných se nezveřejňuje, pokud za ním je méně než 30 domácností ve vzorku
N_MIN <- 30
n_zr <- read_csv(file.path(OUT_DIR, "09_e4_ostatni_zranitelne.csv"), show_col_types = FALSE) |>
  transmute(archetyp = paste0("ostatní: ", ostatni_detail), n_zr = n_vzorek)
ost <- ost |> left_join(n_zr, by = "archetyp") |>
  mutate(potlaceno = is.na(n_zr) | n_zr < N_MIN, maly_vzorek = potlaceno,
         zranitelne_tis = ifelse(potlaceno, NA_real_, zranitelne_tis),
         podil_zranitelnych_pct = ifelse(potlaceno, NA_real_, podil_zranitelnych_pct)) |>
  select(-n_zr, -potlaceno)
cat("B9: skupiny „ostatní“ s potlačeným počtem zranitelných (n < ", N_MIN, "):", sum(is.na(ost$zranitelne_tis)), "\n")
ets1 <- read_csv(file.path(OUT_DIR, "09_silc_teplo_ets1.csv"), show_col_types = FALSE) |>
  transmute(archetyp = "byt teplo (zdroj v ETS1)", popisek = "Byty na teple ze zdroje v ETS1",
            domacnosti_tis = zaokr(domacnosti_teplo_ets1_tis), zranitelne_tis = NA_real_, podil_zranitelnych_pct = NA_real_)
# pořadí v grafu: od největší skupiny po nejmenší, „Jiné“ na konci
# od B3 (25. 11. 2026) jsou byty na teple z ETS1 samostatný archetyp v 09 (i se zranitelnými kvůli plynu) -> ets1 se nepřidává
# souhrn „ostatní“ (30. 11. 2026): podskupiny pod N_MIN se nezveřejňují, celek „ostatní“ ano (n je velké);
# graf ho použije pro sloučenou skupinu „Ostatní“, aby součet zranitelných seděl s celkem
souhrn_ost <- skup |> filter(archetyp == "ostatní") |> mutate(archetyp = "ostatní (souhrn)", popisek = "Ostatní celkem", domacnosti_tis = NA_real_, podil_zranitelnych_pct = NA_real_)
male_arch <- zr$archetyp[zr$maly_vzorek]                    # archetypy pod 30 zranitelnými ve vzorku
skup <- skup |> mutate(maly_vzorek = archetyp %in% male_arch,
                       zranitelne_tis = ifelse(maly_vzorek, NA_real_, zranitelne_tis),
                       podil_zranitelnych_pct = ifelse(maly_vzorek, NA_real_, podil_zranitelnych_pct))
skup <- bind_rows(skup |> filter(archetyp != "ostatní"), ost) |>
  arrange(popisek == "Ostatní", desc(domacnosti_tis)) |> bind_rows(souhrn_ost)
cat("Domácností v grafu celkem:", sum(skup$domacnosti_tis), "tis.\n")
print(skup); write_csv(skup, file.path(web, "skupiny.csv"))
# ---------------------------------------------------------------------------------------------
# 6. Dodávky tepelných čerpadel na český trh a ceny plynu a elektřiny pro domácnosti (2010–2025)
#    Tepelná čerpadla: MPO, Dodávka tepelných čerpadel na trh v ČR v roce 2025 (duben 2026), tabulka
#    „Odhad dodávky tepelných čerpadel určených především k vytápění“, přepsáno do
#    ../data/mpo/tepelna_cerpadla_dodavky.csv (MPO nevydává strojově čitelný soubor):
#    https://mpo.gov.cz/assets/cz/energetika/statistika/obnovitelne-zdroje-energie/2026/4/Tepelna-cerpadla-2010-2025.pdf
#    Bez TČ vzduch-vzduch; MPO nerozlišuje domácnosti a firmy. V roce 2022 dává součet typů o 1 ks víc
#    než sloupec Celkem (zaokrouhlení v odhadu MPO), používá se Celkem.
#    Ceny: Eurostat nrg_pc_202 (plyn, 20–199 GJ) a nrg_pc_204 (elektřina, 2 500–4 999 kWh),
#    Kč/kWh vč. daní, roční průměr dvou pololetí.
# ---------------------------------------------------------------------------------------------
tc <- read_csv(file.path("..", "data", "mpo", "tepelna_cerpadla_dodavky.csv"), show_col_types = FALSE) |>
  select(rok, tc_ks = celkem)
rocne <- function(d, nazev) d |> mutate(rok = as.integer(substr(rok, 1, 4))) |> group_by(rok) |>
  summarise(n = n(), x = mean(hodnota)) |> filter(n == 2) |> select(rok, !!nazev := x)
plyn_c <- rocne(eurostat("nrg_pc_202", "S.G3000.GJ20-199.KWH.I_TAX.NAC.CZ", "2007-S1"), "plyn_kc_kwh")
elek_c <- rocne(eurostat("nrg_pc_204", "S.E7000.KWH2500-4999.KWH.I_TAX.NAC.CZ", "2007-S1"), "elektrina_kc_kwh")
tc_ceny <- tc |> left_join(plyn_c, by = "rok") |> left_join(elek_c, by = "rok") |>
  mutate(across(c(plyn_kc_kwh, elektrina_kc_kwh), ~ zaokr(.x, 2)))
stopifnot(!anyNA(tc_ceny))
print(as.data.frame(tc_ceny)); write_csv(tc_ceny, file.path(web, "tc_ceny.csv"))

# Roční náklad na teplo pro rodinný dům (graf v dílu I a ve shrnutí): 12_cena_tepla.csv × potřeba užitečného tepla.
# Dům: rodinný dům třídy E (120 m², 1980) z Analýzy opatření pro dekarbonizaci domácností v ČR (Fakta o klimatu,
# 7/2026, dataset verze 2026-07-02, list „Budovy: kontexty budov“): 25 MWh tepla ročně; po renovaci se zateplením
# (list „Budovy: opatření kompletně“) spotřeba plynu 12 MWh × účinnost 1,05 = 12,6 MWh tepla (u uhlí 15 × 0,85 ≈ 12,75).
# Rozpětí: TČ pásmo DE SCOP 3,0 až DD SCOP 2,5 (sazba pro TČ), uhlí kotel 65 % až 55 %, plyn kondenzační kotel 105 % až starší 85 %.
DUM_RD_MWH <- c("Nezateplený dům" = 25, "Po zateplení" = 12.6)
ct <- read_csv(file.path(OUT_DIR, "12_cena_tepla.csv"), show_col_types = FALSE)
ZDROJE <- c("Tepelné čerpadlo" = "čerpadlo, pásmo D[DE] .*SCOP (2,5|3,0)", "Plynový kotel" = "plynový", "Kotel na uhlí" = "uhlí")
cena_tepla <- tidyr::expand_grid(zdroj = names(ZDROJE), dum = names(DUM_RD_MWH)) |>
  rowwise() |>
  mutate(k = list(grepl(ZDROJE[[zdroj]], ct$zdroj)), mwh = DUM_RD_MWH[[dum]],
         dnes_od = min(ct$dnes_kc_kwh_tepla[k]) * mwh * 1000, dnes_do = max(ct$dnes_kc_kwh_tepla[k]) * mwh * 1000,
         ets2_od = min(ct$ets2_kc_kwh_tepla[k]) * mwh * 1000, ets2_do = max(ct$ets2_kc_kwh_tepla[k]) * mwh * 1000) |>
  ungroup() |> select(zdroj, dum, mwh, dnes_od:ets2_do) |>
  mutate(across(dnes_od:ets2_do, ~ round(.x / 100) * 100))   # Kč/rok, zaokrouhleno na stovky
print(cena_tepla); write_csv(cena_tepla, file.path(web, "cena_tepla_rd.csv"))

# Měsíční částky platby podle roku (tabulka ve shrnutí a v dílu II): bez důchodce = plná částka × průběh (11_castky_podle_roku),
# s důchodcem = průměrná platba po odečtu valorizace + průměrná valorizace, od roku 2029 (11_castky_podle_roku_duchodci,
# domácnosti s plnou částkou). Valorizace jim zůstává i po skončení platby.
NAZVY_SK <- c("RD tuhá paliva" = "Rodinný dům s kotlem na tuhá paliva", "RD plyn" = "Rodinný dům na plyn",
              "byt plyn" = "Byt s plynovým kotlem", "teplo plyn" = "Byt na teple z menší výtopny",
              "teplo uhlí" = "Byt na teple z menší uhelné výtopny")
bez_d <- read_csv(file.path(OUT_DIR, "11_castky_podle_roku.csv"), show_col_types = FALSE) |>
  tidyr::pivot_longer(-skupina, names_to = "rok", values_to = "bez_duchodce") |> mutate(rok = as.integer(rok))
s_d <- read_csv(file.path(OUT_DIR, "11_castky_podle_roku_duchodci.csv"), show_col_types = FALSE) |>
  transmute(skupina, rok, platba_duchodce = kc_mesic, valorizace = ifelse(rok >= 2029, val_kc_mesic, 0),
            s_duchodcem = platba_duchodce + valorizace)
castky_roky <- bez_d |> left_join(s_d, by = c("skupina", "rok")) |>
  mutate(poradi = match(skupina, names(NAZVY_SK)), nazev = NAZVY_SK[skupina]) |> arrange(poradi, rok) |> select(-poradi)
stopifnot(!anyNA(castky_roky))
print(as.data.frame(castky_roky)); write_csv(castky_roky, file.path(web, "castky_roky.csv"))
# ---------------------------------------------------------------------------------------------
# 7. Primární, konečná a užitečná energie domácností podle zdroje, PJ (prototyp)
#    Konečná = sekce 1. Primární: elektřina a teplo ze sítě × kolik primární energie stojí 1 PJ dodaný
#    spotřebitelům v daném roce (nrg_bal_c: vstupy do elektráren a tepláren, výstupy, vlastní spotřeba
#    energetiky NRG_E a ztráty v sítích DL). Metoda Eurostatu (fyzikální energetický obsah): jádro jako
#    teplo z reaktoru (účinnost ~33 %), voda, vítr a slunce se 100 %. Vstupy do kogenerace rozdělené na
#    elektřinu a teplo podle podílu výstupů. Dovoz a vývoz elektřiny se nezohledňuje (domácí průměr).
#    Paliva spálená v domácnosti, dřevo, okolní a solární teplo: primární = konečná (těžba a doprava
#    paliv nejsou v bilanci ČR).
#    Užitečná: konečná × účinnost spotřebiče. Uhlí a plyn podle 12_cena_tepla.R (starý kotel na uhlí
#    55–65 %, starší plynový kotel 85 %); dřevo a teplo ze sítě jsou předpoklady prototypu. Elektřina 100 %:
#    její užitek ve spotřebičích se neodlišuje; okolní teplo TČ se počítá celé (elektřina, která TČ pohání,
#    je ve vrstvě elektřina). Účinnosti jsou stejné pro všechny roky.
# ---------------------------------------------------------------------------------------------
UCINNOST <- c(uhli = 0.60, plyn = 0.85, drevo = 0.65, teplo = 0.95, elektrina = 1, tc = 1)
bal <- eurostat("nrg_bal_c", "A..TOTAL+E7000+H8000.TJ.CZ") |> select(rok, nrg_bal, siec, hodnota) |>
  mutate(rok = as.integer(rok), hodnota = coalesce(hodnota, 0))
b <- function(kody, s = "TOTAL") bal |> filter(nrg_bal %in% kody, siec == s) |> group_by(rok) |> summarise(x = sum(hodnota))
fak <- b(c("TI_EHG_MAPE_E", "TI_EHG_APE_E")) |> rename(ti_e = x) |>
  left_join(b(c("TI_EHG_MAPCHP_E", "TI_EHG_APCHP_E")) |> rename(ti_chp = x), by = "rok") |>
  left_join(b(c("TI_EHG_MAPH_E", "TI_EHG_APH_E")) |> rename(ti_h = x), by = "rok") |>
  left_join(b(c("TO_EHG_MAPE", "TO_EHG_APE"), "E7000") |> rename(to_e = x), by = "rok") |>
  left_join(b(c("TO_EHG_MAPCHP", "TO_EHG_APCHP"), "E7000") |> rename(to_chp_e = x), by = "rok") |>
  left_join(b(c("TO_EHG_MAPCHP", "TO_EHG_APCHP"), "H8000") |> rename(to_chp_h = x), by = "rok") |>
  left_join(b(c("TO_EHG_MAPH", "TO_EHG_APH"), "H8000") |> rename(to_h = x), by = "rok") |>
  left_join(b(c("NRG_E", "DL"), "E7000") |> rename(ztr_e = x), by = "rok") |>
  left_join(b(c("NRG_E", "DL"), "H8000") |> rename(ztr_h = x), by = "rok") |>
  mutate(chp_e = to_chp_e / (to_chp_e + to_chp_h),
         f_elektrina = (ti_e + ti_chp * chp_e) / (to_e + to_chp_e - ztr_e),
         f_teplo     = (ti_h + ti_chp * (1 - chp_e)) / (to_h + to_chp_h - ztr_h)) |>
  select(rok, f_elektrina, f_teplo)
stopifnot(all(fak$f_elektrina > 1), all(fak$f_teplo > 1))
cat("Primární energie na 1 PJ dodaný (elektřina, teplo):\n"); print(as.data.frame(fak |> filter(rok %in% c(2005, 2024)) |> mutate(across(-rok, ~ round(.x, 2)))))
kaskada <- read_csv(file.path(web, "spotreba_domacnosti.csv"), show_col_types = FALSE) |>
  mutate(teplo = teplo_ets1 + teplo_ets2) |> select(rok, all_of(names(UCINNOST))) |>
  pivot_longer(-rok, names_to = "zdroj", values_to = "konecna_pj") |>
  left_join(fak, by = "rok") |>
  mutate(primarni_pj = konecna_pj * case_when(zdroj == "elektrina" ~ f_elektrina, zdroj == "teplo" ~ f_teplo, TRUE ~ 1),
         uzitecna_pj = konecna_pj * UCINNOST[zdroj]) |>
  select(rok, zdroj, primarni_pj, konecna_pj, uzitecna_pj) |>
  mutate(across(ends_with("_pj"), ~ zaokr(.x, 1)))
stopifnot(!anyNA(kaskada))
print(as.data.frame(kaskada |> filter(rok %in% c(2005, 2024)) |> group_by(rok) |> summarise(across(ends_with("_pj"), sum))))
write_csv(kaskada, file.path(web, "energie_kaskada.csv"))
# ---------------------------------------------------------------------------------------------
# 8. Emise CO2 ze spotřeby energie domácností podle zdroje, Mt CO2 (prototyp)
#    Paliva spálená v domácnosti: spotřeba (nrg_bal_c FC_OTH_HH_E) × emisní faktor paliva.
#    Elektřina a teplo ze sítě: emise z fosilních paliv vstupujících do elektráren, kogenerace a výtopen
#    (TI_EHG_*), kogenerace rozdělená podle podílu výstupů, děleno energií dodanou spotřebitelům
#    (jako v sekci 7), × spotřeba domácností. Dovoz a vývoz elektřiny se nezohledňuje.
#    Dřevo, bioplyn, okolní a solární teplo: 0 (CO2 z biomasy se podle pravidel IPCC do emisí nezapočítává).
#    Emisní faktory t CO2/TJ: hnědé a černé uhlí, plyn, brikety, koks a topný olej ČHMÚ (R/02_parametry.R);
#    ostatní IPCC 2006 Guidelines, sv. 2, tab. 1.4 (výchozí hodnoty).
# ---------------------------------------------------------------------------------------------
EF <- c(C0110 = 98.3, C0121 = 94.6, C0129 = 94.04, C0210 = 96.1, C0220 = 99.05, C0311 = 107.0, C0312 = 107.0,
        C0320 = 97.5, C0330 = 97.5, C0340 = 80.7, C0350 = 44.4, C0360 = 44.4, C0371 = 260, C0379 = 182,
        P1100 = 106, P1200 = 106, S2000 = 107, G3000 = 55.61, O4000XBIO = 74.1, W6100 = 143, W6220 = 91.7)
TI_E <- c("TI_EHG_MAPE_E", "TI_EHG_APE_E"); TI_C <- c("TI_EHG_MAPCHP_E", "TI_EHG_APCHP_E"); TI_H <- c("TI_EHG_MAPH_E", "TI_EHG_APH_E")
pal <- eurostat("nrg_bal_c", paste0("A.", paste(c(TI_E, TI_C, TI_H, "FC_OTH_HH_E"), collapse = "+"), ".",
                                   paste(c(names(EF), "C0000X0350-0370", "C0350-0370"), collapse = "+"), ".TJ.CZ")) |>
  mutate(rok = as.integer(rok), hodnota = coalesce(hodnota, 0))
# kontrola: listové kódy uhlí a vyrobených plynů dávají dohromady souhrnné kódy
kontrola <- pal |> group_by(rok, nrg_bal) |>
  summarise(listy = sum(hodnota[grepl("^C0", siec) & siec %in% names(EF)]),
            souhrn = sum(hodnota[siec %in% c("C0000X0350-0370", "C0350-0370")]), .groups = "drop")
stopifnot(all(abs(kontrola$listy - kontrola$souhrn) <= pmax(1, 0.01 * kontrola$souhrn)))
em <- function(kody) pal |> filter(nrg_bal %in% kody, siec %in% names(EF)) |>
  group_by(rok) |> summarise(x = sum(hodnota * EF[siec]) / 1e6)          # TJ × t/TJ -> Mt
vystup <- function(kody, s) b(kody, s) |> select(rok, x)
emise <- em(TI_E) |> rename(em_e = x) |>
  left_join(em(TI_C) |> rename(em_c = x), by = "rok") |> left_join(em(TI_H) |> rename(em_h = x), by = "rok") |>
  left_join(vystup(c("TO_EHG_MAPE", "TO_EHG_APE"), "E7000") |> rename(to_e = x), by = "rok") |>
  left_join(vystup(c("TO_EHG_MAPCHP", "TO_EHG_APCHP"), "E7000") |> rename(to_chp_e = x), by = "rok") |>
  left_join(vystup(c("TO_EHG_MAPCHP", "TO_EHG_APCHP"), "H8000") |> rename(to_chp_h = x), by = "rok") |>
  left_join(vystup(c("TO_EHG_MAPH", "TO_EHG_APH"), "H8000") |> rename(to_h = x), by = "rok") |>
  left_join(vystup(c("NRG_E", "DL"), "E7000") |> rename(ztr_e = x), by = "rok") |>
  left_join(vystup(c("NRG_E", "DL"), "H8000") |> rename(ztr_h = x), by = "rok") |>
  mutate(chp_e = to_chp_e / (to_chp_e + to_chp_h),
         i_el    = (em_e + em_c * chp_e) / (to_e + to_chp_e - ztr_e),          # Mt CO2 na TJ dodané elektřiny
         i_teplo = (em_h + em_c * (1 - chp_e)) / (to_h + to_chp_h - ztr_h)) |>
  select(rok, i_el, i_teplo) |>
  left_join(em("FC_OTH_HH_E") |> rename(prime = x), by = "rok") |>
  left_join(pal |> filter(nrg_bal == "FC_OTH_HH_E", siec %in% setdiff(names(EF), c("G3000", "O4000XBIO"))) |>
              group_by(rok) |> summarise(uhli = sum(hodnota * EF[siec]) / 1e6), by = "rok") |>
  left_join(hh |> filter(siec %in% c("E7000", "H8000")) |> mutate(rok = as.integer(rok)) |>
              select(rok, siec, hodnota) |> pivot_wider(names_from = siec, values_from = hodnota), by = "rok") |>
  transmute(rok, uhli, plyn = prime - uhli, teplo = H8000 * i_teplo, elektrina = E7000 * i_el,
            g_kwh_el = 3.6e6 * i_el, g_kwh_teplo = 3.6e6 * i_teplo) |>      # Mt/TJ -> g/kWh (kontrola)
  mutate(celkem = uhli + plyn + teplo + elektrina) |>
  filter(rok >= 2005) |> arrange(rok)
stopifnot(!anyNA(emise))
cat("Emise CO2 domácností (Mt) a intenzita dodané elektřiny a tepla (g CO2/kWh):\n")
print(as.data.frame(emise[c(1, nrow(emise)), ] |> mutate(across(-rok, ~ round(.x, 2)))))
emise <- emise |> select(-starts_with("g_kwh")) |> mutate(across(-rok, ~ zaokr(.x, 2)))
write_csv(emise, file.path(web, "emise_domacnosti.csv"))

# ---------------------------------------------------------------------------------------------
# 9. Financování pomoci, mld. Kč ročně (graf v textu II, odstavec „Peníze by byly“)
#    Sociální klimatický fond: SKF_MLD (asi 50 mld. Kč) za roky 2026–2032 včetně národního podílu (¼), tedy průměr za 7 let;
#    přímá podpora nejvýš 37,5 % (nařízení (EU) 2023/955, čl. 8). Jiné období než náklady (ty jsou za rok 2028).
#    Cílená platba: pravidlo pal_vlastni_teplo, scénář A (11_kompenzace_nastroje.csv).
#    Výměna zdrojů: zranitelné RD na uhlí × 300–400 tis. Kč, rozloženo do let 2028–2032; průvodci: 300 × 0,8 mil. Kč.
#    Cena výměny a průvodců jsou předpoklady studie (pdf/ets2_studie_v2.html, tabulka nástrojů).
# ---------------------------------------------------------------------------------------------
# Sociální klimatický fond pro Česko: maximální alokace z EU podle přílohy II nařízení 2023/955 (plný fond 65 mld. €;
# snížení na 54,6 mld. € platí jen při odkladu podle čl. 30k směrnice, ETS2 se ale odložilo nařízením 2026/667, které
# z čl. 30k přebírá jen body a)–e) odst. 2). K evropským penězům povinná národní čtvrtina (EU = 75 % plánu). Změna 23. 11. 2026.
if (!exists("p")) source("02_parametry.R")
SKF_EU_EUR <- 1562617717
SKF_PODIL_CZ <- SKF_EU_EUR / 65e9            # 2,40 % (příloha II nařízení 2023/955)
SKF_2026_EUR <- 4.0e9; SKF_2027_EUR <- 10.9e9   # roční stropy fondu, čl. 30d odst. 4 směrnice 2003/87/ES
# průběh přímé platby 2028–2032: dva roky plná, pak pokles o čtvrtinu ročně, po roce 2032 konec (rozhodnutí 23. 11. 2026)
PRUBEH <- c(1, 1, 0.75, 0.5, 0.25)
SKF_MLD <- SKF_EU_EUR * p$FX / 0.75 / 1e9; SKF_LET <- 7; SKF_PRIME <- 0.375
VYMENA_KC <- c(300e3, 400e3); VYMENA_LET <- 5; PRUVODCI <- 300; PRUVODCE_KC <- 0.8e6
rd_uhli_zr <- read_csv(file.path(OUT_DIR, "09_silc_archetypy.csv"), show_col_types = FALSE) |>
  filter(archetyp == "RD uhlí") |> pull(zranitelne_tis)
cilena <- read_csv(file.path(OUT_DIR, "11_kompenzace_nastroje.csv"), show_col_types = FALSE) |>
  filter(scenar == "A", pravidlo == "pal_vlastni_teplo") |> pull(naklad_mld)
# platba po letech 2028–2032 s odečtem valorizace u domácností s důchodcem (11_prubeh_platby.csv)
plat_rok <- read_csv(file.path(OUT_DIR, "11_prubeh_platby.csv"), show_col_types = FALSE) |> arrange(rok) |> pull(naklad_mld)
stopifnot(length(plat_rok) == 5)
vymena <- rd_uhli_zr * 1e3 * VYMENA_KC / VYMENA_LET / 1e9
skf <- SKF_MLD / SKF_LET
pruvodci <- PRUVODCI * PRUVODCE_KC / 1e9
# pohled „obdobi“: fond za celé období 2026–2032, opatření za léta ETS2 v období fondu (2028–2032, VYMENA_LET);
# platba s postupným snižováním (PRUBEH), stejně v řádcích pomoc/cilena i platba/celkem
# DPH z ETS2 placená domácnostmi (příjem státního rozpočtu mimo fond): rozdíl plateb domácností s DPH a bez DPH
# z mikrosimulace pro rok 2028 (09_b4_platby_domacnosti.csv, scénář A; vytápění 21 % a teplo 12 %, PHM 21 %),
# na 2028–2032 stejným vývojem emisí jako tok peněz níže (budovy p$EM_TREND, doprava beze změny, reakce na cenu).
# Firmy a OSVČ plátci si DPH odečtou, proto jen domácnosti.
b4 <- read_csv(file.path(OUT_DIR, "09_b4_platby_domacnosti.csv"), show_col_types = FALSE) |> filter(scenar == "A")
dph_phm <- b4$phm_mld * (1 - 1 / p$VAT[["std"]])
dph_vyt <- b4$celkem_mld - b4$celkem_bez_dph_mld - dph_phm
roky_dph <- 2028:2032
dph_rok <- dph_vyt + dph_phm
dph_vyt_obdobi <- dph_vyt * sum((1 + p$EM_TREND[["budovy"]])^(roky_dph - 2028)) * (1 + p$EM_REAKCE_ETS2)
dph_phm_obdobi <- dph_phm * sum((1 + p$EM_TREND[["doprava"]])^(roky_dph - 2028)) * (1 + p$EM_REAKCE_ETS2)
dph_obdobi <- dph_vyt_obdobi + dph_phm_obdobi
cat("DPH z ETS2 od domácností: 2028", round(dph_rok, 1), "mld. Kč, 2028–2032", round(dph_obdobi, 1), "mld. Kč\n")
financovani <- tribble(
  ~pohled,  ~radek,     ~segment,     ~mld,                      ~mld_max,
  "rok",    "dph",      "domacnosti", dph_rok,                   NA,
  "obdobi", "dph",      "domacnosti", dph_obdobi,                NA,
  "rok",    "fond",     "prime",      skf * SKF_PRIME,           NA,
  "rok",    "fond",     "investice",  skf * (1 - SKF_PRIME),     NA,
  "rok",    "pomoc",    "cilena",     cilena,                    NA,
  "rok",    "pomoc",    "pruvodci",   pruvodci,                  NA,
  "rok",    "pomoc",    "vymena",     vymena[1],                 vymena[2],
  "obdobi", "fond",     "celkem",     SKF_MLD,                   NA,
  "obdobi", "fond",     "prime",      SKF_MLD * SKF_PRIME,       NA,
  "obdobi", "fond",     "investice",  SKF_MLD * (1 - SKF_PRIME), NA,
  "obdobi", "pomoc",    "cilena",     sum(plat_rok),      NA,   # s postupným poklesem (B8, 25. 11. 2026), stejně jako „platba celkem“
  "obdobi", "pomoc",    "vymena",     vymena[1] * VYMENA_LET,    vymena[2] * VYMENA_LET,
  "obdobi", "pomoc",    "pruvodci",   pruvodci * VYMENA_LET,     NA,
  # návrh Sociálního klimatického plánu MŽP podle PwC pro MŽP (říjen 2025, s. 2): fond 52,0 mld. Kč (jejich kurz), bez přímých plateb;
  # přepočteno poměrem na náš fond (stejná eura, kurz ČNB)
  "obdobi", "skp_mzp",  "budovy",     SKF_MLD * 40.8 / 52.0,     NA,
  "obdobi", "skp_mzp",  "doprava",    SKF_MLD * 10.0 / 52.0,     NA,
  "obdobi", "skp_mzp",  "technicka",  SKF_MLD * 1.2 / 52.0,      NA,
  # náš návrh: plán rozšířený o přímé platby (investice jako MŽP), navýšení platí stát z výnosů z povolenek
  "obdobi", "platba",   "celkem",     sum(plat_rok),      NA,
  "obdobi", "plan",     "celkem",     SKF_MLD + sum(plat_rok), NA,
  "obdobi", "plan",     "eu",         SKF_MLD * 0.75,            NA,
  "obdobi", "plan",     "stat",       SKF_MLD * 0.25 + sum(plat_rok), NA,
  "obdobi", "plan",     "podil_prime_pct", 100 * sum(plat_rok) / (SKF_MLD + sum(plat_rok)), NA,
  "2028",   "platba",   "rok",        plat_rok[1],        NA,
  "2029",   "platba",   "rok",        plat_rok[2],        NA,
  "2030",   "platba",   "rok",        plat_rok[3],        NA,
  "2031",   "platba",   "rok",        plat_rok[4],        NA,
  "2032",   "platba",   "rok",        plat_rok[5],        NA) |>
  mutate(across(c(mld, mld_max), ~ zaokr(.x, 2)))
stopifnot(length(cilena) == 1, length(rd_uhli_zr) == 1)
print(financovani); write_csv(financovani, file.path(web, "financovani.csv"))
# citlivost na čerpání platby (11_cerpani.csv): horní mez = požádají všichni, dolní = rozumně optimistické čerpání podle kanálu výplaty (dávky, ČSSZ, úřad práce)
cerp <- read_csv(file.path(OUT_DIR, "11_cerpani.csv"), show_col_types = FALSE) |>
  transmute(varianta, naklad_2028_mld = zaokr(naklad_2028_mld, 1), naklad_2028_2032_mld = zaokr(naklad_2028_2032_mld, 1),
            dosah_zranit_pct = zaokr(dosah_zranit_pct),
            prum_zranit_kc_mesic = zaokr(prum_zranit_kc_mesic / 10) * 10, prum_zranit_rd_uhli_kc_mesic = zaokr(prum_zranit_rd_uhli_kc_mesic / 10) * 10,
            pokryti_prum_2028_pct = zaokr(pokryti_prum_2028_pct),
            podil_opravnenych_davky_pct = zaokr(podil_opravnenych_davky_pct),
            podil_opravnenych_cssz_pct = zaokr(podil_opravnenych_cssz_pct), podil_opravnenych_up_pct = zaokr(podil_opravnenych_up_pct))
print(cerp); write_csv(cerp, file.path(web, "cerpani.csv"))
# Průběh cílené platby po letech (text II, graf-prubeh, 7. 12. 2026): náklad z 11 (vč. snížení o valorizaci od 2029) a výše proti plné
prubeh <- tibble(rok = 2028:2032, vyse_pct = 100 * PRUBEH, naklad_mld = zaokr(plat_rok, 1))
print(prubeh); write_csv(prubeh, file.path(web, "prubeh_platby.csv"))

# ---------------------------------------------------------------------------------------------
# 6. Tok peněz z povolenek ETS2 (Sankeyho diagram, text II), souhrn 2028–2032, mld. Kč; platby i výnos ze stropu dražeb (B2, 25. 11. 2026)
#    Platby = emise v sektorech ETS2 (inventura ČHMÚ přes Eurostat env_air_gge, poslední rok, drženo stejně)
#    × cena povolenky ve scénáři A × kurz, bez DPH. Chybí menší průmyslové provozy (horní odhad jen za budovy a silnice).
#    Do fondu EU Česko přispívá podle podílu na emisích ETS2 v EU (2016–2018, čl. 30d odst. 5 směrnice),
#    zpět dostane 2,40 % fondu (příloha II nařízení 2023/955). Zbytek výnosu dostane Česko podle stejného podílu.
#    Zjednodušení: platby za 2028–2032 vs. fond za 2026–2032, rezerva tržní stability a přesun dražeb v čase pominuty.
# ---------------------------------------------------------------------------------------------
gge <- function(kod, geo, od, do) eurostat("env_air_gge", sprintf("A.THS_T.GHG.%s.%s", kod, geo), od) |>
  filter(as.integer(rok) <= do) |> mutate(kt = hodnota)
EM_KODY <- c(auta = "CRF1A3B1", lehka_uzitkova = "CRF1A3B2", tezka_nakladni = "CRF1A3B3", motocykly = "CRF1A3B4",
             sluzby = "CRF1A4A", domacnosti = "CRF1A4B")
em_cz <- bind_rows(lapply(names(EM_KODY), function(k) gge(EM_KODY[[k]], "CZ", 2015, 2100) |> mutate(sektor = k)))
EM_ROK <- max(as.integer(em_cz$rok))
em <- em_cz |> filter(as.integer(rok) == EM_ROK) |> select(sektor, kt)
podil_ref <- sapply(c("CZ", "EU27_2020"), function(g) sum(sapply(c("CRF1A3B", "CRF1A4A", "CRF1A4B"),
  function(k) mean(gge(k, g, 2016, 2018)$kt))))
PODIL_CZ_ETS2 <- podil_ref[["CZ"]] / podil_ref[["EU27_2020"]]
# 11. 12. 2026: podíl Česka na emisích EU v posledním roce inventury. Strop platí pro celou EU: kdyby emise převyšovaly strop,
# povolenky by zdražily a emise v EU by se se stropem srovnaly. Čeští plátci by pak zaplatili strop × cena × podíl Česka
# na emisích EU; stát dostane podíl podle referenčních emisí 2016–2018 (PODIL_CZ_ETS2). PŘEDPOKLAD: Česko si udrží
# dnešní podíl na emisích EU (2005–2024 rostl z 2,2 na 2,55 %, od roku 2017 klesají emise v Česku a EU podobně rychle).
# podíl Česka na emisích EU podle sektorů: průměr 2016–2018 (základ pro výnos) a roky 2014..EM_ROK (poznámka u grafu toku)
podil_cz <- bind_rows(lapply(list(doprava = "CRF1A3B", sluzby = "CRF1A4A", domacnosti = "CRF1A4B",
                                  celkem = c("CRF1A3B", "CRF1A4A", "CRF1A4B")), function(kody) {
  r <- lapply(c("CZ", "EU27_2020"), function(g) bind_rows(lapply(kody, function(k) gge(k, g, 2014, EM_ROK))) |>
    group_by(rok) |> summarise(kt = sum(kt), .groups = "drop"))
  inner_join(r[[1]], r[[2]], by = "rok", suffix = c("_cz", "_eu")) |> mutate(podil_pct = 100 * kt_cz / kt_eu)
}), .id = "sektor")
podil_cz <- bind_rows(podil_cz |> transmute(sektor, rok = as.character(rok), podil_pct, kt_cz),
                      podil_cz |> filter(as.integer(rok) %in% 2016:2018) |> group_by(sektor) |>
                        summarise(rok = "2016-2018", podil_pct = 100 * sum(kt_cz) / sum(kt_eu), kt_cz = mean(kt_cz), .groups = "drop")) |>
  mutate(podil_pct = zaokr(podil_pct, 2), kt_cz = zaokr(kt_cz))
write_csv(podil_cz, file.path(web, "podil_cz_emise.csv"))
podil_akt <- sapply(c("CZ", "EU27_2020"), function(g) sum(sapply(c("CRF1A3B", "CRF1A4A", "CRF1A4B"),
  function(k) gge(k, g, EM_ROK, EM_ROK)$kt)))
PODIL_CZ_EM <- podil_akt[["CZ"]] / podil_akt[["EU27_2020"]]
KC_T <- p$SCEN[["A_hranice_45EUR2020"]] * p$FX
ROKY <- 2028:2032
faktor <- function(trend) sum((1 + trend)^(ROKY - EM_ROK)) * (1 + p$EM_REAKCE_ETS2)   # součet za 5 let, v násobcích roku EM_ROK
TREND_SEKTOR <- c(auta = "doprava", lehka_uzitkova = "doprava", tezka_nakladni = "doprava", motocykly = "doprava",
                  sluzby = "budovy", domacnosti = "budovy")
pl <- setNames(em$kt * 1e3 * KC_T / 1e9 * sapply(em$sektor, function(k) faktor(p$EM_TREND[[TREND_SEKTOR[[k]]]])), em$sektor)
cat("Emise ETS2 v ČR: ", EM_ROK, round(sum(em$kt) / 1e3, 1), "Mt, průměr 2028–2032",
    round(sum(pl) / 5 * 1e9 / KC_T / 1e6, 1), "Mt\n")
platby <- c(domacnosti_vytapeni = pl[["domacnosti"]], auta = pl[["auta"]] + pl[["motocykly"]],
            nakladni = pl[["lehka_uzitkova"]] + pl[["tezka_nakladni"]], sluzby = pl[["sluzby"]])
celkem <- sum(platby)
fond_eu <- SKF_MLD * 0.75                                   # z EU pro Česko
# B2 (25. 11. 2026, ověřeno ve směrnici 2003/87/ES, konsolidace 1. 3. 2024, a nařízení 2026/667): výnos státu ze STROPU dražeb.
# Strop od 2028 (čl. 30c odst. 2): lineárně od roku 2025 z průměru vykázaných emisí 2024–2026, pokles 5,38 % ročně.
# Vykázané emise 2024–2026 zatím nejsou -> hodnotu 2025 bereme z trajektorie čl. 30c odst. 1 (výchozí 2024, pokles 5,10 %,
# strop 2027 = 1 036 288 784, rozhodnutí 2024/2951). Kdyby emise byly o víc než 2 % vyšší, faktor se upraví (příloha IIIa).
# Vše se draží (čl. 30d odst. 1). Front-loading 130 % v prvním roce se po odkladu odečte v letech 2030–2032 (čl. 30k odst. 2 c),
# nařízení 2026/667 čl. 2) -> za 2028–2032 nula. 600 mil. povolenek v rezervě je navíc ke stropu (čl. 30d odst. 2) -> pominuto.
# Sociální klimatický fond z dražeb ETS2 dostane nejvýš roční stropy čl. 30d odst. 4 (2028–2032: 10,5 + 10,3 + 10,1 + 9,8 + 9,4 mld. €).
# Zbytek se rozdělí státům podle podílu na referenčních emisích 2016–2018 (čl. 30d odst. 5; Česko PODIL_CZ_ETS2).
STROP_2027 <- 1036288784; LRF_1 <- 0.0510; LRF_2 <- 0.0538
STROP_VYCHOZI_2024 <- STROP_2027 / (1 - 3 * LRF_1)
HODNOTA_2025 <- STROP_VYCHOZI_2024 * (1 - LRF_1)
strop <- HODNOTA_2025 * (1 - LRF_2 * (ROKY - 2025))
# fond z povolenek ETS2 včetně tranše 2027: dřívější prodej v roce 2027 je objem prvního roku dražeb (2028) v rámci stropu
# (nař. 2026/787 čl. 8 odst. 5 a čl. 13 odst. 5), povolenky pro fond se odečítají před rozdělením státům (čl. 30d odst. 3–5)
SKF_Z_ETS2_EUR <- SKF_2027_EUR + sum(c(10.5, 10.3, 10.1, 9.8, 9.4)) * 1e9
vynos_eu <- sum(strop) * KC_T / 1e9                          # mld. Kč za 2028–2032
skf_z_ets2 <- SKF_Z_ETS2_EUR * p$FX / 1e9
do_fondu <- skf_z_ets2 * PODIL_CZ_ETS2                      # podíl povolenek „připadajících“ na Česko, které jdou do fondu
rozpocet <- (vynos_eu - skf_z_ets2) * PODIL_CZ_ETS2        # výnos českého státního rozpočtu z dražeb
nad_strop <- celkem - do_fondu - rozpocet                   # platby z emisí nad český podíl stropu (jen kontrola)
# Rozhodnutí 25. 11. 2026: platby odběratelů počítat ze stropu („podle lístků“), aby seděly s výnosem. Emise podle našeho
# odhadu jsou nad podílem stropu -> v reálném trhu by vzrostla cena nebo by emise klesly rychleji; zaplaceno je tolik, kolik
# se vydraží. Platby = český podíl stropu × cena, rozdělené mezi sektory podle odhadu emisí.
celkem_emise <- celkem
platby <- platby * vynos_eu * PODIL_CZ_EM / celkem
jinym_statum <- sum(platby) - do_fondu - rozpocet            # čeští plátci nad podíl Česka na výnosu -> rozpočty jiných států
celkem <- sum(platby)
cat("B2: strop ETS2 2028–2032", round(sum(strop) / 1e6), "mil. povolenek (", paste(round(strop / 1e6), collapse = ", "),
    ") | výnos EU", round(vynos_eu), "mld. Kč | do fondu (CZ podíl)", round(do_fondu), "| rozpočet ČR", round(rozpocet),
    "| platby odběratelů", round(celkem), "| rozdíl nad stropem", round(nad_strop), "(platby z emisí", round(celkem_emise), ")\n")
plan_stat <- SKF_MLD * 0.25 + sum(plat_rok)
# citlivost: tempo podle projekcí ČHMÚ (WEM)
pl_wem <- setNames(em$kt * 1e3 * KC_T / 1e9 * sapply(em$sektor, function(k) faktor(p$EM_TREND_WEM[[TREND_SEKTOR[[k]]]])), em$sektor)
cat("Citlivost WEM: platby", round(sum(pl_wem)), "mld. Kč vs. hlavní", round(sum(pl)), "\n")
# 7. 12. 2026: evropská část fondu je pro Česko pevná -> přímé platby (v plánu i mimo něj) fakticky platí stát z výnosů ETS2;
# fond jde celý na investice plánu MŽP, stát doplácí národní podíl investic a celé přímé platby (volba cesty je politická, text II)
inv <- SKF_MLD; pp <- sum(plat_rok)
# DPH za 2028–2032 ze stejného základu jako toky (11. 12. 2026): 21 % z plateb za vytápění domácností (CRF 1A4B, bez tepla)
# a z podílu domácností na platbách za osobní auta; podíl = PHM domácností (09_b4, bez DPH) / platby za auta a motocykly
# v roce 2028 podle emisí bez přepočtu na strop. Nahrazuje mikrosimulační odhad v pohledu „obdobi“ i „rok“ (průměr).
auta_2028 <- sum(em$kt[em$sektor %in% c("auta", "motocykly")]) * 1e3 * KC_T / 1e9 *
  (1 + p$EM_TREND[["doprava"]])^(2028 - EM_ROK) * (1 + p$EM_REAKCE_ETS2)
podil_dom_auta <- min(1, b4$phm_mld / p$VAT[["std"]] / auta_2028)
dph_vyt_tok <- platby[["domacnosti_vytapeni"]] * (p$VAT[["std"]] - 1)
dph_phm_tok <- platby[["auta"]] * podil_dom_auta * (p$VAT[["std"]] - 1)
cat("DPH v toku: vytápění", round(dph_vyt_tok, 1), "| auta", round(dph_phm_tok, 1), "(podíl domácností na autech",
    round(100 * podil_dom_auta), "%) | podíl ČR na emisích EU", round(100 * PODIL_CZ_EM, 2), "% vs. na výnosu",
    round(100 * PODIL_CZ_ETS2, 2), "% | jiným státům", round(jinym_statum, 1), "mld.\n")
financovani <- financovani |> mutate(mld = case_when(
  radek == "dph" & pohled == "obdobi" ~ zaokr(dph_vyt_tok + dph_phm_tok, 2),
  radek == "dph" & pohled == "rok" ~ zaokr((dph_vyt_tok + dph_phm_tok) / length(ROKY), 2), TRUE ~ mld))
write_csv(financovani, file.path(web, "financovani.csv"))
stopifnot(abs(sum(p$RUD_DPH) - 1) < 1e-9)
dph_tok <- dph_vyt_tok + dph_phm_tok
# Sankey (16. 12. 2026): plátci -> povolenky ETS2 a DPH -> kam jdou peníze -> na co.
# DPH bez účelové vazby se dělí mezi stát, kraje a obce podle zákona o rozpočtovém určení daní (p$RUD_DPH);
# státní rozpočet = výnos z povolenek (účelově vázaný na klima a sociální, směrnice o ETS čl. 30d odst. 6) + státní podíl DPH.
# Do 4. sloupce jde jen vázaná část; podíl DPH ve státním rozpočtu žádný tok dál nemá.
UZ_STAT <- "Státní rozpočet"
tok <- tribble(
  ~zdroj,                         ~cil,                         ~mld,
  # ETS1 2026 jako první řádek, aby uzel stál v grafu úplně nahoře
  "Povolenky ETS1 (2026)",        "Sociální klimatický fond",   SKF_2026_EUR * SKF_PODIL_CZ * p$FX / 1e9,
  "Vytápění domácností",          "Povolenky ETS2",             platby[["domacnosti_vytapeni"]],
  "Osobní auta",                  "Povolenky ETS2",             platby[["auta"]],
  "Nákladní doprava",             "Povolenky ETS2",             platby[["nakladni"]],
  "Vytápění služeb a úřadů",      "Povolenky ETS2",             platby[["sluzby"]],
  # DPH z vyšších cen paliv u domácností (oddíl DPH výše), u aut jen PHM domácností (SRÚ); firmy si DPH odečtou
  "Vytápění domácností",          "DPH",                        dph_vyt_tok,
  "Osobní auta",                  "DPH",                        dph_phm_tok,
  # Fond pro Česko (1. 12. 2026, přesně podle zdrojů): Česko dostává 2,40 % fondu (příloha II nař. 2023/955) z každého zdroje:
  # 2026 výnos z 50 mil. povolenek ETS1 (čl. 10a odst. 8b směrnice, pro rok 2026 podle čl. 2 nař. 2026/667; strop 4,0 mld. €),
  # 2027 strop 10,9 mld. € (čl. 30d odst. 4) – pokryje dřívější prodej: dražby ETS2 pro fond od roku 2027, 450 mil. povolenek
  # v letech 2027–2028 (nařízení v přenesené pravomoci 2026/787, čl. 1 bod 2, nový čl. 13 odst. 5 nařízení 2023/2830; ověřeno 1. 12. 2026),
  # 2028–2032 dražby ETS2 (stropy 10,5 + 10,3 + 10,1 + 9,8 + 9,4 mld. €).
  # Z dražeb 2028–2032 přispějí čeští odběratelé podle podílu na referenčních emisích (PODIL_CZ_ETS2, 2,5 %), Česko dostane 2,40 %;
  # rozdíl jde fondům ostatních států.
  "Povolenky ETS2",               "Sociální klimatický fond",   skf_z_ets2 * SKF_PODIL_CZ,
  "Povolenky ETS2",               UZ_STAT,                      rozpocet,
  "DPH",                          UZ_STAT,                      dph_tok * p$RUD_DPH[["stat"]],
  # fondům ostatních států (rozdíl 2,48 % vs. 2,40 % fondu) a jejich rozpočtům (čeští plátci nad podíl Česka na výnosu)
  "Povolenky ETS2",               "Ostatní státy EU",           do_fondu - skf_z_ets2 * SKF_PODIL_CZ + jinym_statum,
  "DPH",                          "Kraje",                      dph_tok * p$RUD_DPH[["kraje"]],
  "DPH",                          "Obce",                       dph_tok * p$RUD_DPH[["obce"]],
  "Sociální klimatický fond",     "Investice do dekarbonizace (SKP)", fond_eu,
  UZ_STAT,                        "Investice do dekarbonizace (SKP)", inv - fond_eu,
  # zbytek výnosu (rozpocet - plan_stat) a státní podíl DPH zůstávají ve státním rozpočtu bez dalšího toku (17. 12. 2026):
  # směrnice nevyžaduje doplňkovost, stát může započítat i dnešní výdaje; graf je kreslí jako bílou část uzlu
  UZ_STAT,                        "Přímé platby",               pp) |>
  mutate(mld = zaokr(mld, 1),
         # přímé platby: dolní mez při rozumně optimistickém čerpání (cerpani.csv), horní = požádají všichni
         mld_min = ifelse(cil == "Přímé platby", zaokr(cerp$naklad_2028_2032_mld[cerp$varianta == "dolni"], 1), NA))
cat("Tok peněz: emise", EM_ROK, "| podíl ČR na emisích ETS2 v EU", round(100 * PODIL_CZ_ETS2, 2), "% | platby celkem",
    round(celkem), "mld. Kč za 5 let\n")
stopifnot(abs(sum(tok$mld[tok$cil == "Sociální klimatický fond"]) - fond_eu) < 0.2)   # přítoky fondu = alokace pro Česko
print(tok); write_csv(tok, file.path(web, "tok_penez.csv"))
cat("Uloženo do", web, "\n")

# ---------------------------------------------------------------------------------------------
# Grafy, jejichž data byla dřív psaná ručně v textu (1. 12. 2026): castky (II), opravneni (II), rezerva (I)
# ---------------------------------------------------------------------------------------------
kn <- read_csv(file.path(OUT_DIR, "11_kompenzace_nastroje.csv"), show_col_types = FALSE) |> filter(scenar == "A")
k1 <- function(pr, col) kn[[col]][kn$pravidlo == pr]
zr_all <- read_csv(file.path(OUT_DIR, "09_silc_zranitelne_archetyp.csv"), show_col_types = FALSE)
zdr <- function(a) zr_all$A_vytapeni_kc_mesic[zr_all$archetyp == a]
castky <- tibble(skupina = c("Všechny zranitelné domácnosti", "Zranitelné rodinné domy na uhlí"),
                 zdrazeni = zaokr(c(zdr("celkem"), zdr("RD uhlí")) / 10) * 10,
                 # PAQ v roce 2028 bez valorizace (ta přijde až 2029), 11_prubeh_paq.csv (7. 12. 2026)
                 paq = zaokr(c(pq$prum_zranit_kc_mesic[pq$rok == 2028], pq$prum_zranit_rd_uhli_kc_mesic[pq$rok == 2028]) / 10) * 10,
                 cil = zaokr(c(k1("cil_sleva_duchod", "prum_zranit_kc_mesic"), k1("cil_sleva_duchod", "prum_zranit_rd_uhli_kc_mesic")) / 10) * 10,
                 nas = zaokr(c(k1("pal_vlastni_teplo", "prum_zranit_kc_mesic"), k1("pal_vlastni_teplo", "prum_zranit_rd_uhli_kc_mesic")) / 10) * 10)
print(castky); write_csv(castky, file.path(web, "castky.csv"))
zr_celk <- zr_all$zranitelne_tis[zr_all$archetyp == "celkem"]
opr <- k1("pal_vlastni_teplo", "prijemci_tis"); opr_z <- k1("pal_vlastni_teplo", "prijemci_zranit_tis")
opravneni <- tibble(archetyp = c("opravnene", "bez_naroku"),
                    popisek = c("Domácnosti s nárokem na platbu", "Zranitelné domácnosti bez nároku"),
                    pozn = c(NA, "(topí hlavně elektřinou nebo teplem z velké teplárny, nebo zakázaným kotlem)"),
                    domacnosti_tis = c(zaokr(opr / 10) * 10, zaokr(zr_celk - opr_z)),
                    zranitelne_tis = c(zaokr(opr_z / 10) * 10, zaokr(zr_celk - opr_z))) |>
  mutate(podil_zranitelnych_pct = zaokr(100 * zranitelne_tis / domacnosti_tis))
print(opravneni); write_csv(opravneni, file.path(web, "opravneni.csv"), na = "")
rz <- read_csv(file.path(OUT_DIR, "11_rezerva_dom_ea.csv"), show_col_types = FALSE) |> filter(skupina != "ostatni_neaktivni")
rezerva <- tibble(archetyp = rz$skupina,
                  popisek = c(duchodci = "Domácnosti důchodců", pracujici = "Domácnosti pracujících", nezamestnani = "Domácnosti nezaměstnaných")[rz$skupina],
                  pozn = c(duchodci = "(nikdo nepracuje, aspoň jeden člen pobírá důchod)", pracujici = "(aspoň jeden člen pracuje)",
                           nezamestnani = "(nikdo nepracuje, aspoň jeden člen je nezaměstnaný)")[rz$skupina],
                  domacnosti_tis = zaokr(rz$zranitelne_tis), zranitelne_tis = zaokr(rz$bez_rezervy_tis)) |>
  mutate(podil_zranitelnych_pct = zaokr(100 * zranitelne_tis / domacnosti_tis))
print(rezerva); write_csv(rezerva, file.path(web, "rezerva.csv"))
