# x2_beh_externi.R – celý výpočet u držitele mikrodat SILC a SRÚ
#
# Mikrodata se čtou jen do paměti, výsledky za jednotlivé domácnosti se nikam neukládají.
# Ven (do ZIPu) jdou jen souhrnné tabulky ze seznamu EXPORT_SOUBORY a hodnoty v malých buňkách se potlačí.
#
# Spuštění (ze složky R/):  Rscript x2_beh_externi.R      Postup a proměnné prostředí: ../EXTERNI_BEH.md
#
# Kroky:
#   1. kontrola vstupů (x1_kontrola_vstupu.R)
#   2. výpočet: ceny (08) -> model domácností (09) -> kompenzace (11) -> ukazatele do textů (17) -> rozpětí pro zakázané kotle (16)
#   3. kontrola souhrnných tabulek: žádné identifikátory, rozumný počet řádků, malé buňky potlačit
#   4. manifest (verze skriptů, nastavení) a ZIP k odeslání

# ==== 0. Nastavení ====
if (!isTRUE(l10n_info()$`UTF-8`)) invisible(Sys.setlocale("LC_CTYPE", "en_US.UTF-8"))   # české znaky ve skriptech
Sys.setenv(ETS2_BEZ_WEBU = "1")                                        # u držitele dat se nic nezapisuje do webu

EXPORT   <- Sys.getenv("ETS2_EXPORT", "export");         Sys.setenv(ETS2_EXPORT = EXPORT)   # co se posílá
OUT      <- Sys.getenv("ETS2_OUT", "output_externi");    Sys.setenv(ETS2_OUT = OUT)         # průběžné výstupy, na konci se smažou
MIN_N    <- as.integer(Sys.getenv("ETS2_MIN_N", "30"))   # nejmenší počet domácností ve vzorku na buňku (stejně jako web)
POTLACIT <- Sys.getenv("ETS2_POTLACIT", "1") == "1"      # 1 = hodnoty v malých buňkách nahradit prázdnými, 0 = jen označit

# Ven jdou jen tyto soubory: data pro web (13_data_web.R) a čísla citovaná v textu.
# Pomocné a kontrolní tabulky zůstávají u držitele dat.
EXPORT_SOUBORY <- c(
  # 09 – domácnosti a zranitelnost
  "09_silc_archetypy.csv", "09_silc_zranitelne_archetyp.csv", "09_silc_prahy.csv", "09_silc_decily.csv",
  "09_silc_ostatni.csv", "09_silc_teplo_ets1.csv", "09_e4_ostatni_zranitelne.csv", "09_e1_rozptyl_vytapeni.csv",
  "09_phm_rozptyl.csv", "09_phm_zdrazeni.csv", "09_sru_phm_typova.csv", "09_b4_platby_domacnosti.csv", "09_e2_phm_obec.csv",
  # 11 – kompenzace
  "11_kompenzace_nastroje.csv", "11_kompenzace_parametry.csv", "11_castky_podle_roku.csv", "11_prubeh_platby.csv",
  "11_prubeh_platby_teplo_vse.csv", "11_prubeh_paq.csv", "11_rezerva_dom_ea.csv", "11_rd_uhli_plna.csv",
  "11_prijemci_starobni.csv", "11_superdavka_narok.csv", "11_superdavka_narok_duchodce.csv",
  "11_rd_zdroj_prijem.csv", "11_cerpani.csv", "11_castky_podle_roku_duchodci.csv",
  # 16 – zakázané kotle
  "16_citlivost_zakazane_kotle.csv",
  # 17 – drobné ukazatele do textů
  "17_doplnky_texty.csv")

unlink(c(EXPORT, OUT), recursive = TRUE); dir.create(EXPORT); dir.create(OUT)

# Úplný výpis běhu obsahuje i pomocné tabulky, proto jde mimo export (x2_beh.log). Posílá se jen konec při chybě.
zaznam <- file("x2_beh.log", open = "wt")
sink(zaznam, split = TRUE); sink(zaznam, type = "message")
uklid <- function() {                                   # vrátit výpis do konzole i po chybě (RStudio)
  while (sink.number() > 0) sink()
  sink(type = "message"); try(close(zaznam), silent = TRUE)
}
tryCatch({

# ==== 1. Kontrola vstupů ====
source("x1_kontrola_vstupu.R")
if (!KONTROLA_OK) stop("Kontrola vstupů selhala – pošlete prosím zpět soubor ", file.path(EXPORT, "00_kontrola_vstupu.txt"))

# ==== 2. Výpočet ====
t0 <- Sys.time()
source("08_ceny_csu.R", echo = FALSE)                  # aktuální ceny PHM (čte je 02_parametry.R)
source("09_silc_archetypy.R", echo = FALSE)            # domácnosti, náklad ETS2, zranitelné domácnosti
source("11_kompenzace_nastroje.R", echo = FALSE)       # pravidla platby, náklady, srovnání s jinými návrhy
source("17_doplnky_texty.R", echo = FALSE)            # drobné ukazatele citované v textech
source("16_citlivost_zakazane_kotle.R", echo = FALSE)  # rozpětí pro 60–200 tis. zakázaných kotlů
cat("\nVýpočet trval", round(difftime(Sys.time(), t0, units = "mins"), 1), "min\n")

# ==== 3. Kontrola souhrnných tabulek ====
chybi <- EXPORT_SOUBORY[!file.exists(file.path(OUT, EXPORT_SOUBORY))]
if (length(chybi)) stop("Výpočet nevytvořil: ", paste(chybi, collapse = ", "))
soubory <- file.path(OUT, EXPORT_SOUBORY)

ID_SLOUPCE <- c("DOMAC_ID", "DOMACID", "ID", "OSOBA_ID")
male <- list()
for (f in soubory) {
  d <- readr::read_csv(f, show_col_types = FALSE)

  # pojistky: identifikátor nebo mnoho řádků = nejde o souhrnnou tabulku
  if (any(toupper(names(d)) %in% ID_SLOUPCE)) stop(basename(f), ": obsahuje identifikátor domácnosti – neodesílat")
  if (nrow(d) > 200) stop(basename(f), ": ", nrow(d), " řádků – nevypadá jako agregace, neodesílat")

  # malé buňky: řádky, kde některý sloupec s počtem domácností ve vzorku (n, n_*) je pod MIN_N
  sloupce_n <- grep("^n_|^n$", names(d), value = TRUE)
  if (length(sloupce_n)) {
    nmin <- do.call(pmin, c(lapply(d[sloupce_n], as.numeric), na.rm = TRUE))
    mal <- which(!is.na(nmin) & nmin < MIN_N)
    if (length(mal)) {
      male[[basename(f)]] <- data.frame(soubor = basename(f), radek = mal, n_min = nmin[mal],
                                        d[mal, 1, drop = FALSE] |> setNames("skupina"))
      if (POTLACIT) {                                   # hodnoty smazat, počty ve vzorku nechat
        hodnoty <- setdiff(names(d)[-1], sloupce_n)     # vše kromě názvu skupiny a počtů ve vzorku
        d[mal, hodnoty] <- NA
      }
    }
  }

  if (POTLACIT && basename(f) %in% names(male)) readr::write_csv(d, file.path(EXPORT, basename(f)))
  else file.copy(f, EXPORT)                             # beze změny, bajt po bajtu
}
male <- if (length(male)) do.call(rbind, male) else
  data.frame(soubor = character(), radek = integer(), n_min = numeric(), skupina = character())
readr::write_csv(male, file.path(EXPORT, "02_male_bunky.csv"))

# ==== 4. Manifest a ZIP ====
writeLines(c(
  paste0("vytvořeno: ", format(Sys.time(), "%Y-%m-%d %H:%M %Z")),
  paste0("SILC_ROK: ", SILC_ROK), paste0("SRU_ROK: ", SRU_ROK),
  paste0("ETS2_KAL_ROKY: ", Sys.getenv("ETS2_KAL_ROKY", "(výchozí podle SILC_ROK)"),
         " | ETS2_KAL_ROKY_PLYN: ", Sys.getenv("ETS2_KAL_ROKY_PLYN", "(výchozí podle SILC_ROK)")),
  paste0("MIN_N: ", MIN_N, " | malých buněk: ", nrow(male), " | potlačeno: ",
         if (POTLACIT) "ano" else "ne (jen označeno v 02_male_bunky.csv)"),
  paste0("souborů: ", length(soubory)),
  paste0("skripty: md5 09 ",                            # podle md5 poznáme, že běžela stejná verze jako u nás
         tools::md5sum("09_silc_archetypy.R"),
         " | md5 11 ", tools::md5sum("11_kompenzace_nastroje.R"),
         " | md5 16 ", tools::md5sum("16_citlivost_zakazane_kotle.R"), " | md5 17 ", tools::md5sum("17_doplnky_texty.R")),
  paste0("R: ", R.version.string)), file.path(EXPORT, "00_manifest.txt"))

zip_soubor <- paste0("ets2_agregace_silc", SILC_ROK, "_sru", SRU_ROK, ".zip")
unlink(zip_soubor)
zip_ok <- tryCatch({ suppressWarnings(utils::zip(zip_soubor, list.files(EXPORT, full.names = TRUE), flags = "-j9q"))
                     file.exists(zip_soubor) }, error = function(e) FALSE)
unlink(OUT, recursive = TRUE)                           # průběžné výstupy smazat, zůstane jen zkontrolovaný export

cat("\nHOTOVO. K odeslání: ",
    if (zip_ok) normalizePath(zip_soubor) else paste0("složka ", normalizePath(EXPORT),
      " (ZIP se nepodařilo vytvořit, na Windows chybí program zip: zabalte prosím složku ručně, pravé tlačítko > Odeslat do > Komprimovaná složka)"),
    "\nMalé buňky (pod ", MIN_N, " domácností): ", nrow(male),
    if (POTLACIT) ", hodnoty nahrazeny NA" else ", jen označeny",
    " – seznam v ", file.path(EXPORT, "02_male_bunky.csv"),
    ". Obsah složky ", EXPORT, " prosím projděte podle pravidel vaší instituce.\n", sep = "")
}, finally = uklid())
