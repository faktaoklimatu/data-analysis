# x3_import_externi.R – načte ZIP od držitele mikrodat a přepočítá data pro web (spouštíme MY)
#
# Tabulky 09_*, 11_* a 16_* ze ZIPu nahradí ty v output/ (staré se přesunou do output/_pred_importem_<čas>/).
# Zbytek (typové domácnosti, ceny, cena tepla, data pro web) počítáme z veřejných dat sami.
#
# Použití (ze složky R/):
#   ETS2_ZIP=~/Downloads/ets2_agregace_silc2025_sru2024.zip Rscript x3_import_externi.R

# ==== 1. Rozbalit a ukázat, co přišlo ====
zip_soubor <- path.expand(Sys.getenv("ETS2_ZIP"))
if (!file.exists(zip_soubor)) stop("Nastav ETS2_ZIP na cestu k balíčku ets2_agregace_*.zip")
source("00_setup.R")

tmp <- file.path(tempdir(), "ets2_import")
unlink(tmp, recursive = TRUE)
unzip(zip_soubor, exdir = tmp, junkpaths = TRUE)
cat(readLines(file.path(tmp, "00_manifest.txt")), sep = "\n")      # ročníky, verze skriptů, nastavení

male <- readr::read_csv(file.path(tmp, "02_male_bunky.csv"), show_col_types = FALSE)
if (nrow(male)) { cat("\nMalé buňky (v textu nepoužívat jako samostatné číslo):\n"); print(male, n = Inf) }

# ==== 2. Nahradit výstupy 09, 11 a 16 (staré zálohovat) ====
zaloha <- file.path(OUT_DIR, paste0("_pred_importem_", format(Sys.time(), "%Y%m%d_%H%M")))
stare <- list.files(OUT_DIR, pattern = "^(09|11|16|17)_", full.names = TRUE)
if (length(stare)) { dir.create(zaloha); file.rename(stare, file.path(zaloha, basename(stare))) }

nove <- list.files(tmp, pattern = "^(09|11|16|17)_", full.names = TRUE)
file.copy(nove, OUT_DIR, overwrite = TRUE)
cat("\nImportováno", length(nove), "souborů do", OUT_DIR, if (length(stare)) paste("| záloha:", zaloha), "\n")

# ==== 3. Dopočítat zbytek z veřejných dat a data pro web ====
for (s in c("08_ceny_csu.R",            # ceny
            "01_csu_typove.R",          # veřejné tabulky ČSÚ
            "03_typove_domacnosti.R",   # typové domácnosti
            "05_citlivost.R",
            "12_cena_tepla.R",
            "13_data_web.R")) {         # -> web-cz-ets2/_data/ets2
  cat("\n######## ", s, " ########\n")
  source(s, echo = FALSE)
}
cat("\nHotovo: _data/ets2 ve webu přepočteno. Zkontroluj změny čísel v textu (git diff ve web-cz-ets2).\n")
