# ETS2 a domácnosti – výpočet u držitele mikrodat SILC a SRÚ (HBS)

Fakta o klimatu nemají přístup k mikrodatům EU-SILC ani Statistiky rodinných účtů (SRÚ, HBS) za rok 2025.
Tento balíček obsahuje skripty v R a veřejné vstupy (ceny tepla ERÚ, energetická bilance Eurostatu); aktuální ceny ČSÚ si stáhne sám.
Mikrodata zůstávají u vás. Ven odchází jen ZIP se souhrnnými tabulkami. Ty mají nejvýš desítky řádků,
nemají žádné identifikátory a hodnoty v malých buňkách (pod 30 domácností ve vzorku) jsou nahrazené prázdnými.
Ven jdou jen tabulky, které opravdu použijeme; pomocné a kontrolní výpisy zůstávají u vás.

## Co je potřeba

- **R 4.2 nebo novější** s balíčky `dplyr`, `tidyr`, `readr` a `readxl`. Chybějící se při prvním spuštění
  doinstalují z CRAN. Internet je potřeba i pro ceny energií a pohonných hmot: kontrola vstupů si je
  při prvním spuštění sama stáhne z veřejných dat ČSÚ (skript `00_stahni_csu.R`) do `vstupy_verejne/ceny`.
  Bez internetu se místo čerstvé energetické bilance Eurostatu použije přibalená.
- Soubory SILC od ČSÚ: domácnosti `Hextzp<rok>.csv` a osoby `Jextzp<rok>.csv` (např. `Hextzp25.csv`, `Jextzp25.csv`),
  rozbalené nebo v ZIPu, i v podsložkách.
- Soubory SRÚ: `ru<rok>e.csv` (domácnosti) a `ru<rok>d.csv` (výdaje podle COICOP), např. `ru2025e.csv`.
  Mohou být přímo ve složce nebo v podsložce `2025/`; na velikosti písmen nezáleží.

Všechny soubory se čtou jako CSV se středníkem v kódování windows-1250, stejně jako soubory distribuované ČSÚ.

## Postup v konzoli R (RStudio, VS Code, Positron i samotné R; Windows, Mac, Linux)

Rozbalte balíček. V konzoli R spusťte (cesty upravte; ve Windows pište lomítka `/`, ne `\`):

```r
setwd("C:/cesta/k/ets2-domacnosti/R")          # složka R/ z rozbaleného balíčku
Sys.setenv(ETS2_SILC_DIR = "C:/cesta/ke/SILC",  # složka se soubory SILC
           ETS2_SRU_DIR  = "C:/cesta/k/SRU",    # složka se soubory SRÚ
           ETS2_SILC_ROK = "2025",
           ETS2_SRU_ROK  = "2025")

source("x1_kontrola_vstupu.R")   # 1. kontrola vstupů, asi minuta
source("x2_beh_externi.R")       # 2. výpočet, do 15 minut
```

Další proměnné prosím nenastavujte, pokud vás o to nepožádáme.

## Postup v terminálu (Mac, Linux)

```sh
cd ets2-domacnosti/R
export ETS2_SILC_DIR="/cesta/ke/SILC" ETS2_SRU_DIR="/cesta/k/SRU" ETS2_SILC_ROK=2025 ETS2_SRU_ROK=2025
Rscript x1_kontrola_vstupu.R
Rscript x2_beh_externi.R
```

## Co se stane

**1. Kontrola vstupů** ověří, že existují soubory, potřebné sloupce, kódy COICOP a číselníky (typ domu,
zdroj energie, kraj) a že ceny ČSÚ (případně je stáhne) pokrývají zvolené roky. Do protokolu zapíše jen názvy souborů,
počty řádků a seznam kódů, žádná data za domácnosti. Výsledek je v `export/00_kontrola_vstupu.txt`.
Pokud nahlásí chybu, pošlete nám prosím tento soubor.

**2. Výpočet** vytvoří ve složce `R/` soubor `ets2_agregace_silc2025_sru2025.zip`, který obsahuje:

| soubor | obsah |
|---|---|
| `00_manifest.txt` | ročníky, verze skriptů, nastavení |
| `00_kontrola_vstupu.txt` | protokol kontroly vstupů (bez dat) |
| `02_male_bunky.csv` | seznam potlačených buněk (méně než 30 domácností ve vzorku) |
| `09_*.csv`, `11_*.csv`, `16_*.csv` | 25 souhrnných tabulek (vážené odhady, percentily, počty domácností ve vzorku `n_*`) |

Kdyby se ZIP nepodařilo vytvořit (ve Windows někdy chybí program zip), skript to napíše. Pak prosím zabalte
složku `R/export` ručně (pravé tlačítko > Odeslat do > Komprimovaná složka).

Úplný výpis běhu se uloží do `R/x2_beh.log` a do ZIPu nejde. Nový běh složku `export/` přepíše.

## Kontrola před odesláním

Projděte prosím obsah složky `export/` podle pravidel vaší instituce pro zveřejňování výstupů.

- Hodnoty v buňkách pod 30 domácností ve vzorku jsou už nahrazené prázdnými; jejich seznam je v `02_male_bunky.csv`.
- Pokud vaše pravidla vyžadují vyšší práh, nastavte před výpočtem např. `Sys.setenv(ETS2_MIN_N = "50")`.
- Každá tabulka se navíc automaticky kontroluje: nesmí obsahovat identifikátor domácnosti a nesmí mít víc než 200 řádků.

Pak nám ZIP pošlete.

## Když něco selže

Skript se při chybějícím vstupu zastaví a napíše, co chybí. Nic nedopočítává potichu.
Pošlete nám prosím `export/00_kontrola_vstupu.txt` a konec souboru `x2_beh.log` (chybovou hlášku).
Celý log obsahuje i pomocné tabulky, proto ho prosím celý neposílejte. Opravíme skript a pošleme novou verzi.
Typické příčiny jsou změněný název sloupce nebo kód v novém ročníku nebo jiný název souboru.
