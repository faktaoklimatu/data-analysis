# 16_citlivost_zakazane_kotle.R – rozpětí výsledků podle počtu zakázaných kotlů
#
# Kotle 1. a 2. emisní třídy jsou zakázané od 1. 9. 2024 a domácnost s nimi platbu nedostane.
# Kolik jich ještě topí, nikdo přesně neví: MŽP uvádělo 150 tis. těsně před zákazem, odhady z roku 2026 100–150 tis.
# Náš odhad z kotlů 2022 (Lyčka) a prodejů 2023–2025 (MPO, Kotle na tuhá paliva 2025): v roce 2028 asi 60–200 tis.
# Hlavní výpočet (11) počítá se 150 tis. Tento skript spustí 11 ještě jednou pro 60, 100, 150 a 200 tis. (ZAK_KOTLE_TIS)
# a vytáhne čísla, která text uvádí jako rozpětí: domácnosti bez platby, z toho zranitelné, náklad platby.
#
# Hlavní výstupy 11 v OUT_DIR se nepřepisují (běhy jdou do podsložek c_kotle_60 až c_kotle_200).
# Výstup: 16_citlivost_zakazane_kotle.csv

# ==== 1. Data domácností z 09 (pokud ještě nejsou v paměti) ====
OUT_HLAVNI <- if (exists("OUT_DIR")) OUT_DIR else "output"
if (!exists("s") || !is.data.frame(s) || !"f_teplo_ets2" %in% names(s)) source("09_silc_archetypy.R", echo = FALSE)
OUT_HLAVNI <- if (exists("OUT_DIR")) OUT_DIR else OUT_HLAVNI

# ==== 2. Skript 11 pro každý počet kotlů ====
citl <- lapply(c(60, 100, 150, 200), function(k) {
  ZAK_KOTLE_TIS <<- k                                         # čte 11_kompenzace_nastroje.R
  OUT_DIR <<- file.path(OUT_HLAVNI, paste0("c_kotle_", k))
  dir.create(OUT_DIR, showWarnings = FALSE, recursive = TRUE)
  source("11_kompenzace_nastroje.R", echo = FALSE)

  par  <- read_csv(file.path(OUT_DIR, "11_kompenzace_parametry.csv"), show_col_types = FALSE)
  komp <- read_csv(file.path(OUT_DIR, "11_kompenzace_nastroje.csv"), show_col_types = FALSE)
  prub <- read_csv(file.path(OUT_DIR, "11_prubeh_platby.csv"), show_col_types = FALSE)
  g <- function(u) par$hodnota[par$ukazatel == u]
  nas <- komp[komp$scenar == "A" & komp$pravidlo == "pal_vlastni_teplo", ]   # náš návrh, základní scénář

  tibble(zakazane_kotle_tis              = k,
         zakaz_bez_platby_tis            = round(g("zakaz_bez_platby_tis")),
         zakaz_zranitelne_bez_platby_tis = round(g("zakaz_zranitelne_bez_platby_tis"), 1),
         naklad_bez_zakazu_2028_mld      = round(g("naklad_2028_vcetne_zakazanych_mld"), 2),
         naklad_2028_mld                 = round(nas$naklad_mld, 2),
         prijemci_zranit_tis             = nas$prijemci_zranit_tis,
         naklad_2028_2032_mld            = round(sum(prub$naklad_mld, na.rm = TRUE), 1))
}) |> bind_rows()

# ==== 3. Úklid a zápis ====
rm(ZAK_KOTLE_TIS, envir = globalenv())
OUT_DIR <- OUT_HLAVNI
print(citl, width = 200)
write_csv(citl, file.path(OUT_DIR, "16_citlivost_zakazane_kotle.csv"))
