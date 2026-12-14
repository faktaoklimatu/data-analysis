# x1_kontrola_vstupu.R – kontrola vstupů před výpočtem (spouští držitel mikrodat)
#
# Ověří, že existují soubory SILC a SRÚ a mají sloupce, které model čte, a že jsou přibalené veřejné vstupy.
# Čte jen hlavičky a počty řádků. Žádné hodnoty za domácnosti nevypisuje ani neukládá.
#
# Spuštění:  Rscript x1_kontrola_vstupu.R   (samostatně, nebo ho spustí x2_beh_externi.R)
# Výstup:    <ETS2_EXPORT>/00_kontrola_vstupu.txt – smí se poslat zpět i samostatně, nejsou v něm data
# Nastavení: proměnné prostředí, viz EXTERNI_BEH.md

# české znaky ve skriptech: bez UTF-8 lokality je R nepřečte (Windows od R 4.2 má UTF-8 vždy)
if (!isTRUE(l10n_info()$`UTF-8`)) invisible(Sys.setlocale("LC_CTYPE", "en_US.UTF-8"))

local({

  # ==== 1. Nastavení ====
  `%||%` <- function(a, b) if (nzchar(a)) a else b
  CSU_DIR  <- path.expand(Sys.getenv("ETS2_CSU_DIR", "~/Documents/ČSÚ"))
  SILC_ROK <- as.integer(Sys.getenv("ETS2_SILC_ROK", "2024"))
  SRU_ROK  <- as.integer(Sys.getenv("ETS2_SRU_ROK", "2023"))
  SILC_DIR <- path.expand(Sys.getenv("ETS2_SILC_DIR") %||% CSU_DIR)
  if (!dir.exists(SILC_DIR)) stop("Nastavte prosím ETS2_SILC_DIR (složka se soubory SILC), viz EXTERNI_BEH.md")
  if (!dir.exists(path.expand(Sys.getenv("ETS2_SRU_DIR", file.path(CSU_DIR, "SRU")))))
    stop("Nastavte prosím ETS2_SRU_DIR (složka se soubory SRÚ), viz EXTERNI_BEH.md")
  SRU_DIR  <- path.expand(Sys.getenv("ETS2_SRU_DIR", file.path(CSU_DIR, "SRU")))
  CENY_DIR <- path.expand(Sys.getenv("ETS2_CENY_DIR",                   # v balíčku přibalené ceny ČSÚ
                 if (dir.exists(file.path(CSU_DIR, "ceny"))) file.path(CSU_DIR, "ceny") else "../vstupy_verejne/ceny"))
  # chybějící ceny ČSÚ stáhne 00_stahni_csu.R (veřejná data, stačí internet)
  ceny_vzory <- c("^CEN0101I_.*\\.csv$", "^CEN0101K_.*\\.csv$", "^ceny_phm_tydenni_[0-9-]+\\.csv$")
  if (!all(sapply(ceny_vzory, function(v) length(list.files(CENY_DIR, pattern = v)) > 0))) {
    message("Ceny ČSÚ ve ", CENY_DIR, " chybí – stahuji aktuální (00_stahni_csu.R) …")
    dir.create(CENY_DIR, showWarnings = FALSE, recursive = TRUE)
    Sys.setenv(ETS2_CENY_DIR = normalizePath(CENY_DIR))
    tryCatch(source("00_stahni_csu.R", local = new.env()),
             error = function(e) message("Stažení cen selhalo: ", conditionMessage(e)))
  }
  CENY_DIR <- normalizePath(CENY_DIR, mustWork = FALSE)
  Sys.setenv(ETS2_CENY_DIR = CENY_DIR)                                   # 08 a 09 pak čtou stejnou složku
  EXPORT   <- Sys.getenv("ETS2_EXPORT", "export")
  dir.create(EXPORT, showWarnings = FALSE, recursive = TRUE)

  # Sloupce, které skripty 09 a 11 opravdu čtou. Při změně skriptů aktualizovat.
  SILC_H <- c("DOMAC_ID", "PKOEF", "OSOB", "SJ", "DUM", "KRAJ",          # domácnost, váha, velikost, typ domu, kraj
              "VYTAPENI", "ZDROJ_ENER", "AUTO", "NEOCEK_VYD", "CP_PRIJ",   # vytápění, auto, rezerva, čistý příjem
              "ELEKTR", "PLYN", "UT", "PALIVA",                            # výdaje na energie (09)
              "DUCH_C", "HM_NOUZE", "NPDUCH", "PBYDL", "PRDUCH", "DOM_EA",          # důchody a dávky (11)
              "ZIVMIN", "NAKLADY", "PRIDAV")                                # nárok na superdávku (11)
  SILC_J <- c("DOMAC_ID", "HP_HZAM", "HP_PODN", "DDUCH")                 # osoby: kdo pracuje, starobní důchod (11)
  SRU_E  <- c("DOMACID", "PMES", "PKOEFP", "DUM", "AUTO", "KVINTIL", "ZDROJ_ENER", "VEL", "EA")
  SRU_D  <- c("DOMACID", "CENACELK")                                     # + sloupec COICOP (v některých letech „COOICOP“)

  # ==== 2. Pomocné funkce ====
  out <- character()
  log <- function(...) { x <- paste0(...); out <<- c(out, x); cat(x, "\n") }
  stav <- TRUE
  chyba <- function(...) { stav <<- FALSE; log("CHYBA: ", ...) }

  hlavicka <- function(f) {                       # názvy sloupců z prvního řádku CSV (středník, uvozovky, BOM)
    h <- readLines(f, n = 1, warn = FALSE)
    h <- sub("^\xef\xbb\xbf", "", h, useBytes = TRUE)     # UTF-8 BOM
    toupper(gsub('^"|"$', "", strsplit(h, ";", fixed = TRUE)[[1]]))
  }
  radku <- function(f) {                          # počet řádků bez načtení dat do paměti
    n <- 0L; con <- file(f, "r"); on.exit(close(con))
    while (length(x <- readLines(con, n = 50000L, warn = FALSE))) n <- n + length(x)
    n - 1L
  }
  over <- function(nazev, f, potreba) {           # soubor existuje a má potřebné sloupce
    if (is.na(f) || !file.exists(f)) return(chyba(nazev, ": soubor nenalezen"))
    h <- hlavicka(f)
    log(nazev, ": ", basename(f), " | řádků ", radku(f), " | sloupců ", length(h))
    chybi <- setdiff(potreba, h)
    if (length(chybi)) chyba(nazev, ": chybí sloupce ", paste(chybi, collapse = ", "),
                             " (pošlete prosím seznam sloupců nebo číselník, název se mohl změnit)")
    h
  }

  log("ETS2 – kontrola vstupů | ", format(Sys.time(), "%Y-%m-%d %H:%M"), " | R ", getRversion())
  log("SILC_ROK = ", SILC_ROK, ", SRU_ROK = ", SRU_ROK)

  # ==== 3. SILC: domácnosti Hextzp<yy>.csv a osoby Jextzp<yy>.csv, rozbalené nebo v ZIPu ====
  yy <- sprintf("%02d", SILC_ROK %% 100)
  for (sb in list(list("H", "domácnosti", SILC_H), list("J", "osoby", SILC_J))) {
    vzor <- paste0("^", sb[[1]], "extzp", yy, "\\.csv$")
    f <- list.files(SILC_DIR, pattern = vzor, ignore.case = TRUE, full.names = TRUE, recursive = TRUE)[1]
    if (is.na(f)) {
      # Projít všechny ZIPy s rokem v názvu; první nemusí být ten správný (např. souhrnný archiv za více let).
      zipy <- list.files(SILC_DIR, pattern = paste0(SILC_ROK, ".*\\.zip$"), ignore.case = TRUE,
                         full.names = TRUE, recursive = TRUE)
      for (z in zipy) {
        obsah <- unzip(z, list = TRUE)$Name
        csv <- grep(vzor, basename(obsah), ignore.case = TRUE, value = TRUE)[1]
        if (!is.na(csv)) {
          cesta <- grep(csv, obsah, fixed = TRUE, value = TRUE)[1]
          unzip(z, files = cesta, exdir = tempdir(), junkpaths = TRUE)
          f <- file.path(tempdir(), csv)
          break
        }
      }
    }
    if (is.na(f)) chyba("SILC ", SILC_ROK, ": nenalezen ", sb[[1]], "extzp", yy, ".csv ani ZIP s ním ve složce ", SILC_DIR,
                        " (jiný název souboru? nastavte ETS2_SILC_DIR nebo soubor přejmenujte)")
    else {
      h <- over(paste("SILC", SILC_ROK, sb[[2]]), f, sb[[3]])
      if (sb[[1]] == "H" && all(c("DUM", "KRAJ", "ZDROJ_ENER", "VYTAPENI", "AUTO", "NEOCEK_VYD") %in% h)) {
        # kódy, na kterých stojí skupiny domácností; změněný číselník by jinak tiše změnil výsledky
        d <- utils::read.csv2(f, colClasses = "character", fileEncoding = "windows-1250")
        names(d) <- toupper(sub("^\\W+", "", names(d)))
        cis <- function(v) sort(unique(suppressWarnings(as.numeric(d[[v]]))))
        ocek <- list(DUM = 1:4, ZDROJ_ENER = 1:3, VYTAPENI = 1:3, AUTO = 1, NEOCEK_VYD = 2,
                     KRAJ = c(11, 21, 31, 32, 41, 42, 51, 52, 53, 61, 62, 71, 72, 81))
        for (v in names(ocek)) {
          log("  kódy ", v, ": ", paste(cis(v), collapse = " "))
          if (!all(ocek[[v]] %in% cis(v))) chyba("SILC ", v, ": chybí očekávané kódy ",
                                                 paste(setdiff(ocek[[v]], cis(v)), collapse = ", "), " – změnil se číselník?")
        }
      }
    }
  }

  # ==== 4. SRÚ: <SRU_DIR>/<rok>/ru<rok>e.csv (domácnosti) a ru<rok>d.csv (výdaje podle COICOP) ====
  najdi_sru <- function(typ) list.files(SRU_DIR, pattern = paste0("^ru", SRU_ROK, typ, "\\.csv$"),   # i v podsložkách
                                        ignore.case = TRUE, full.names = TRUE, recursive = TRUE)[1]
  over(paste("SRÚ", SRU_ROK, "domácnosti (e)"), najdi_sru("e"), SRU_E)
  hd <- over(paste("SRÚ", SRU_ROK, "výdaje (d)"), najdi_sru("d"), SRU_D)
  if (!is.null(hd) && !any(c("COICOP", "COOICOP") %in% hd)) chyba("SRÚ výdaje: chybí sloupec COICOP")
  if (!is.null(hd) && any(c("COICOP", "COOICOP") %in% hd)) {     # kódy COICOP, které model čte (PHM, tuhá paliva)
    d <- utils::read.csv2(najdi_sru("d"), colClasses = "character", fileEncoding = "windows-1250")
    names(d) <- toupper(sub("^\\W+", "", names(d)))
    k <- suppressWarnings(as.numeric(gsub(",", ".", d[[intersect(c("COICOP", "COOICOP"), names(d))[1]]])))
    potreba <- c(7221, 7222, 7223, 4530, 4541, 4542, 4543, 4549)
    pocty <- sapply(potreba, function(x) sum(k == x, na.rm = TRUE))
    log("SRÚ COICOP (počet řádků): ", paste0(potreba, "=", pocty, collapse = ", "))
    if (any(pocty[1:3] == 0) || pocty[potreba == 4541] == 0)
      chyba("SRÚ výdaje: chybí kódy COICOP pro pohonné hmoty (7221–7223) nebo uhlí (4541) – změnil se číselník?")
  }

  # ==== 5. Veřejné vstupy z balíčku ====
  for (vzor in c("^CEN0101I_.*\\.csv$", "^CEN0101K_.*\\.csv$", "^ceny_phm_tydenni_.*\\.csv$"))
    if (!length(list.files(CENY_DIR, pattern = vzor))) chyba("ceny ČSÚ: ve ", CENY_DIR, " chybí ", vzor)

  phm <- list.files(CENY_DIR, pattern = "^ceny_phm_tydenni_.*\\.csv$", full.names = TRUE)
  if (length(phm)) {                              # ceny PHM musí pokrýt rok SRÚ (převod Kč -> litry)
    obdobi <- readr::read_csv(tail(sort(phm), 1), show_col_types = FALSE)$obdobi
    if (!any(grepl(paste0("^", SRU_ROK), obdobi))) chyba("ceny PHM ČSÚ neobsahují rok ", SRU_ROK)
  }
  el <- list.files(CENY_DIR, pattern = "^CEN0101K_.*\\.csv$", full.names = TRUE)
  if (length(el) && !any(grepl(SILC_ROK, readr::read_csv(tail(sort(el), 1), show_col_types = FALSE)[["Pololetí"]])))
    chyba("ceny elektřiny ČSÚ neobsahují rok ", SILC_ROK)

  eru <- file.path("..", "data", "eru", paste0("eru_teplo_", c(SILC_ROK, SILC_ROK - 1), ".csv"))
  if (!file.exists(eru[1])) log("POZOR: chybí ceny tepla ERÚ ", SILC_ROK, ", použije se ", SILC_ROK - 1,
                                if (!file.exists(eru[2])) " – ani ten není!" else "")

  balicky <- c("dplyr", "tidyr", "readr", "readxl")
  chybi_bal <- balicky[!balicky %in% rownames(installed.packages())]
  if (length(chybi_bal)) log("POZOR: chybí balíčky R ", paste(chybi_bal, collapse = ", "), " (00_setup.R je zkusí nainstalovat)")

  # ==== 6. Výsledek ====
  log(if (stav) "VÝSLEDEK: vstupy v pořádku, lze spustit x2_beh_externi.R"
      else      "VÝSLEDEK: CHYBY – plný běh by selhal, pošlete tento soubor zpět")
  writeLines(out, file.path(EXPORT, "00_kontrola_vstupu.txt"))
  assign("KONTROLA_OK", stav, envir = globalenv())
})
