# 00_setup.R – balíčky, cesty a společné funkce pro dopadovou analýzu ETS2
# Spouštěj z kořene složky ETS2/R (Positron: otevři složku jako workspace), nejlépe přes run_all.R.

pkgs <- c("dplyr", "tidyr", "readr", "readxl")
miss <- pkgs[!pkgs %in% rownames(installed.packages())]
if (length(miss)) install.packages(miss)
invisible(lapply(pkgs, library, character.only = TRUE))
# UTF-8 i při spuštění z terminálu bez LANG (jinak české řetězce v CSV nesedí na filtry a 13_data_web.R spadne)
if (!isTRUE(l10n_info()$`UTF-8`)) invisible(Sys.setlocale("LC_CTYPE", "en_US.UTF-8"))

# Mikrodata (lokálně, nikdy v repozitáři). Cestu lze změnit proměnnou prostředí ETS2_CSU_DIR.
CSU_DIR    <- path.expand(Sys.getenv("ETS2_CSU_DIR", "~/Documents/ČSÚ"))
OUT_DIR    <- Sys.getenv("ETS2_OUT", "output")   # mimo git (.gitignore); citlivostní běhy píší jinam (např. output/c1_bilance)

# Repozitář webu (publikovaný výstup). Skripty sem smějí ukládat jen agregovaná data pro grafy a mapu
# do file.path(WEB_DIR, "_data", "ets2"); mikrodata ani data za jednotlivé domácnosti nikdy.
# ETS2 se dělá ve vlastním worktree (hlavní web-cz bývá na jiné větvi); zápis jen na správné větvi.
WEB_DIR    <- path.expand(Sys.getenv("ETS2_WEB_DIR", "~/GitHub/web-cz-ets2"))
WEB_BRANCH <- "preview-socialni-klimaticka-politika"
# Externí běh bez webu (x2_beh_externi.R, ETS2_BEZ_WEBU=1): kontrola větve se přeskočí, do webu se nic nezapisuje.
if (Sys.getenv("ETS2_BEZ_WEBU") != "1") {
  web_vetev <- tryCatch(system2("git", c("-C", shQuote(WEB_DIR), "branch", "--show-current"), stdout = TRUE), error = function(e) NA)
  if (!identical(web_vetev, WEB_BRANCH))
    stop("WEB_DIR (", WEB_DIR, ") není na větvi ", WEB_BRANCH, " (je na: ", paste(web_vetev, collapse = " "), "). Do webu nic nezapisuji.")
}
dir.create(OUT_DIR, showWarnings = FALSE, recursive = TRUE)


# Vážený kvantil: první hodnota, kde kumulativní podíl vah dosáhne q (NA a nuly vynechány)
wq <- function(x, w, q = 0.5) {
  ok <- !is.na(x) & x > 0 & !is.na(w)
  if (!any(ok)) return(NA_real_)
  x <- x[ok]; w <- w[ok]
  o <- order(x); x <- x[o]; w <- w[o]
  cw <- cumsum(w) / sum(w)
  x[which(cw >= q)[1]]
}
wmean <- function(x, w) { ok <- !is.na(x) & !is.na(w); sum(x[ok] * w[ok]) / sum(w[ok]) }
is1 <- function(v) !is.na(v) & v == 1
pos <- function(v) ifelse(!is.na(v) & v > 0, v, NA_real_)
f0  <- function(v) ifelse(is.na(v), 0, v)

options(width = 160, dplyr.summarise.inform = FALSE)
