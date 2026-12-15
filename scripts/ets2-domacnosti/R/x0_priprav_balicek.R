# x0_priprav_balicek.R – sbalí balíček pro držitele mikrodat (spouštíme MY, ne držitel dat)
#
# Do balíčku jdou jen skripty a veřejné vstupy: ceny tepla ERÚ, bilance Eurostatu a návod.
# Žádná mikrodata: na konci je pojistka, která sbalení zastaví, když najde soubor, který jim podobá.
#
# Použití (ze složky R/):   Rscript x0_priprav_balicek.R
# Výsledek:                 ../ets2_balicek_<datum>.zip
# Předtím zkontrolovat:     ceny tepla ERÚ v ../data/eru/ (ceny ČSÚ si držitel stáhne sám)

# ---- Co se balí ----
SKRIPTY <- c(
  "00_setup.R", "00_stahni_csu.R",                  # společné nastavení, stažení aktuálních cen ČSÚ
  "02_parametry.R", "08_ceny_csu.R",                # předpoklady a ceny
  "09_silc_archetypy.R",                            # model domácností (SILC + SRÚ)
  "11_kompenzace_nastroje.R",                       # pravidla kompenzací
  "16_citlivost_zakazane_kotle.R",                  # rozpětí pro zakázané kotle
  "17_doplnky_texty.R",                             # drobné ukazatele citované v textech
  "x1_kontrola_vstupu.R", "x2_beh_externi.R")       # běh u držitele dat

# ---- Složka balíčku v dočasném adresáři ----
cil <- file.path(tempdir(), "ets2-domacnosti")
unlink(cil, recursive = TRUE)
dir.create(file.path(cil, "R"), recursive = TRUE)
dir.create(file.path(cil, "data", "eru"), recursive = TRUE)

# ---- Kopírování ----
stopifnot(all(file.copy(SKRIPTY, file.path(cil, "R"))))
file.copy(list.files("../data/eru", pattern = "^eru_teplo_.*\\.csv$", full.names = TRUE),
          file.path(cil, "data", "eru"))
file.copy("../data/eurostat_kalibrace.csv", file.path(cil, "data"))   # záloha, když Eurostat není dostupný
file.copy("../EXTERNI_BEH.md", cil)

# ceny ČSÚ se nebalí: x1 si u držitele dat stáhne aktuální (00_stahni_csu.R)

# ---- Pojistka: v balíčku nesmí být nic, co vypadá jako mikrodata ----
vse <- list.files(cil, recursive = TRUE)
podezrele <- vse[grepl("(hextzp|silc|^ru[0-9]{4}|energo)", tolower(basename(vse))) &
                 !grepl("^R/|EXTERNI_BEH", vse)]                              # skripty a návod mají „silc“ v názvu legitimně
if (length(podezrele)) stop("V balíčku jsou podezřelé soubory: ", paste(podezrele, collapse = ", "))

# ---- ZIP ----
out <- file.path(normalizePath(".."), paste0("ets2_balicek_", format(Sys.Date(), "%Y%m%d"), ".zip"))
unlink(out)
puvodni <- setwd(tempdir())
utils::zip(out, "ets2-domacnosti", flags = "-r9q")
setwd(puvodni)

cat("Balíček:", out, "\n")
print(utils::unzip(out, list = TRUE)[, c("Name", "Length")])
