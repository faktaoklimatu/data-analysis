# x0_priprav_balicek.R – sbalí balíček pro držitele mikrodat (spouštíme MY, ne držitel dat)
#
# Do balíčku jdou jen skripty a veřejné vstupy: ceny ČSÚ, ceny tepla ERÚ, bilance Eurostatu a návod.
# Žádná mikrodata: na konci je pojistka, která sbalení zastaví, když najde soubor, který jim podobá.
#
# Použití (ze složky R/):   Rscript x0_priprav_balicek.R
# Výsledek:                 ../ets2_balicek_<datum>.zip
# Předtím zkontrolovat:     aktuální ceny ČSÚ (00_stahni_csu.R), ceny tepla ERÚ v ../data/eru/

# ---- Co se balí ----
SKRIPTY <- c(
  "00_setup.R",                                     # společné nastavení
  "02_parametry.R", "08_ceny_csu.R",                # předpoklady a ceny
  "09_silc_archetypy.R",                            # model domácností (SILC + SRÚ)
  "11_kompenzace_nastroje.R",                       # pravidla kompenzací
  "16_citlivost_zakazane_kotle.R",                  # rozpětí pro zakázané kotle
  "x1_kontrola_vstupu.R", "x2_beh_externi.R")       # běh u držitele dat
CENY <- path.expand(Sys.getenv("ETS2_CENY_DIR",
                               file.path(Sys.getenv("ETS2_CSU_DIR", "~/Documents/ČSÚ"), "ceny")))

# ---- Složka balíčku v dočasném adresáři ----
cil <- file.path(tempdir(), "ets2-domacnosti")
unlink(cil, recursive = TRUE)
dir.create(file.path(cil, "R"), recursive = TRUE)
dir.create(file.path(cil, "data", "eru"), recursive = TRUE)
dir.create(file.path(cil, "vstupy_verejne", "ceny"), recursive = TRUE)

# ---- Kopírování ----
stopifnot(all(file.copy(SKRIPTY, file.path(cil, "R"))))
file.copy(list.files("../data/eru", pattern = "^eru_teplo_.*\\.csv$", full.names = TRUE),
          file.path(cil, "data", "eru"))
file.copy("../data/eurostat_kalibrace.csv", file.path(cil, "data"))   # záloha, když Eurostat není dostupný
file.copy("../EXTERNI_BEH.md", cil)

ceny <- unlist(lapply(c("^CEN0101I_.*\\.csv$", "^CEN0101K_.*\\.csv$", "^ceny_phm_tydenni_[0-9-]+\\.csv$"),   # jen co 08 a 09 čtou
                      function(v) tail(sort(list.files(CENY, pattern = v, full.names = TRUE)), 1)))
if (!length(ceny)) stop("Ve ", CENY, " nejsou ceny ČSÚ – spusť 00_stahni_csu.R")
file.copy(ceny, file.path(cil, "vstupy_verejne", "ceny"))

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
