# =============================================================================
# 17_vyroba_ctvrtleti.R – změna objemu výroby za poslední čtvrtletí proti stejnému čtvrtletí před dvěma lety (S8, varianta)
# Eurostat sts_inpr_m (objem, sezónně a kalendářně očištěno, 2021 = 100) → čtvrtletní průměr tří měsíců
# Potraviny, textil, nábytek a ostatní = vážený průměr podoborů jako v 08_production_annual.R (váhy HPH 2021)
# Bere poslední čtvrtletí, které má za Česko všechny tři měsíce zpracovatelského průmyslu.
# Výstup: out/production_change_quarter.csv
# =============================================================================
source("R/00_setup.R")
options(fok.no_download = TRUE); source("R/01_download_eurostat.R", encoding = "UTF-8"); options(fok.no_download = FALSE)

f <- file.path(DIR_ES, "sts_inpr_m_cz.csv")
if (stahnout(f)) {
  es_save(es_get("sts_inpr_m", list(geo = "CZ", nace_r2 = c("C", paste0("C", 10:33), "C13-C15"), indic_bt = "PRD",
                                    s_adj = "SCA", unit = "I21", sinceTimePeriod = "2022-01")), "sts_inpr_m_cz")
}
m <- read_csv(f, show_col_types = FALSE, col_types = cols(time = "c")) %>%
  filter(!is.na(values)) %>%
  mutate(ctvrtleti = paste0(substr(time, 1, 4), "Q", (as.integer(substr(time, 6, 7)) - 1) %/% 3 + 1))
q <- m %>% group_by(geo, nace_r2, ctvrtleti) %>% filter(n() == 3) %>%
  summarise(values = mean(values), .groups = "drop")

posledni <- max(q$ctvrtleti[q$nace_r2 == "C"])                                    # např. "2026Q3"
predtim  <- paste0(as.integer(substr(posledni, 1, 4)) - 2, substr(posledni, 5, 6)) # např. "2024Q3"
q2 <- q %>% filter(ctvrtleti %in% c(predtim, posledni)) %>% rename(time = ctvrtleti) %>% select(geo, nace_r2, time, values)

w <- es_read("sbs_weights_2021") %>% transmute(geo, nace_r2, w = values)
agg1315 <- q2 %>% filter(nace_r2 == "C13-C15")
q2 <- sts_composite(q2 %>% filter(nace_r2 != "C13-C15"), w)
if (nrow(agg1315)) q2 <- bind_rows(q2 %>% filter(nace_r2 != "C13-C15"), agg1315)

zm <- q2 %>% mutate(nace = from_es(nace_r2)) %>%
  filter(nace %in% c("C", "C10-12", "C13-15", "C16", "C17", "C18", "C20", "C21", "C22", "C23", "C24", "C25",
                     "C26", "C27", "C28", "C29", "C30", "C31_32", "C33")) %>%
  select(nace, time, values) %>% pivot_wider(names_from = time, values_from = values) %>%
  transmute(nace, od = predtim, do = posledni, index_od = .data[[predtim]], index_do = .data[[posledni]],
            zmena_pct = 100 * (index_do / index_od - 1))
write_csv(zm, file.path(DIR_OUT, "production_change_quarter.csv"))
cat("Změna objemu výroby ", predtim, " → ", posledni, " (Česko, %)\n", sep = "")
print(zm %>% arrange(desc(zmena_pct)) %>% mutate(zmena_pct = round(zmena_pct, 1)), n = 30)
