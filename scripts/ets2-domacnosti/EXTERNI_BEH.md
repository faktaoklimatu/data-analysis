# ETS2 a domácnosti – výpočet u držitele mikrodat SILC a SRÚ (HBS)

Fakta o klimatu nemají přístup k mikrodatům EU-SILC ani Statistiky rodinných účtů (SRÚ, HBS).
Tento balíček obsahuje skripty v R a veřejné vstupy (ceny ČSÚ, ceny tepla ERÚ, energetická bilance Eurostatu).
Mikrodata zůstávají u vás. Ven odchází jen ZIP se souhrnnými tabulkami. Ty mají maximálně desítky řádků,
nemají žádné identifikátory a hodnoty v malých buňkách (pod 30 domácností ve vzorku) jsou nahrazené prázdnými.
Ven jdou jen tabulky, které opravdu použijeme; pomocné a kontrolní výpisy zůstávají u vás.

## Co je potřeba

- R ≥ 4.1 s balíčky `dplyr`, `tidyr`, `readr` a `readxl` (chybějící se doinstalují).
- Internet je volitelný. Bez něj se použije přibalená bilance Eurostatu.
- Soubory SILC od ČSÚ: domácnosti `Hextzp<rok>.csv` a osoby `Jextzp<rok>.csv` (např. `Hextzp25.csv`, `Jextzp25.csv`), rozbalené nebo v ZIPu.
- Soubory SRÚ: `<SRU_DIR>/<rok>/ru<rok>e.csv` (domácnosti) a `ru<rok>d.csv` (výdaje podle COICOP).

Oba soubory se čtou jako CSV se středníkem v kódování windows-1250, stejně jako soubory distribuované ČSÚ.

## Postup

Rozbalte balíček a v terminálu přejděte do složky `ets2-domacnosti/R`. Nastavte cesty a ročníky:

```sh
export ETS2_SILC_DIR="/cesta/ke/SILC"      # složka s Hextzp25.csv (hledá se i v podsložkách a ZIPech)
export ETS2_SRU_DIR="/cesta/k/SRU"         # složka s podsložkou 2025/ (ru2025e.csv, ru2025d.csv)
export ETS2_SILC_ROK=2025
export ETS2_SRU_ROK=2025
```

Další proměnné prosím nenastavujte, pokud vás o to nepožádáme. Roky kalibrace na energetickou bilanci Eurostatu se odvodí z `ETS2_SILC_ROK` (pro SILC 2025 uhlí 2024–2025, plyn 2025; s internetem se bilance stáhne čerstvá, bez něj se použije přibalená).

### 1. Kontrola vstupů (asi minuta)

```sh
Rscript x1_kontrola_vstupu.R
```

Skript ověří, že existují soubory a potřebné sloupce. Čte jen hlavičky a počty řádků.
Pokud nahlásí chybu, pošlete nám prosím soubor `export/00_kontrola_vstupu.txt`. Nejsou v něm žádná data.

### 2. Výpočet (asi 5–15 minut)

```sh
Rscript x2_beh_externi.R
```

Vznikne soubor `ets2_agregace_silc2025_sru2025.zip`, který obsahuje:

| soubor | obsah |
|---|---|
| `00_manifest.txt` | ročníky, verze skriptů, nastavení |
| `00_kontrola_vstupu.txt` | protokol kontroly vstupů (bez dat) |
| `02_male_bunky.csv` | seznam potlačených buněk (méně než 30 domácností ve vzorku) |
| `09_*.csv`, `11_*.csv`, `16_*.csv` | 24 souhrnných tabulek (vážené odhady, percentily, počty domácností ve vzorku `n_*`); seznam je v `x2_beh_externi.R` (`EXPORT_SOUBORY`) |

Úplný výpis běhu se uloží do `x2_beh.log` vedle skriptu a do ZIPu nejde.

### 3. Kontrola před odesláním

Projděte prosím obsah složky `export/` podle pravidel vaší instituce pro zveřejňování výstupů.

- Hodnoty v buňkách pod 30 domácností ve vzorku jsou už nahrazené prázdnými; jejich seznam je v `02_male_bunky.csv`.
- Pokud vaše pravidla vyžadují vyšší práh, spusťte výpočet znovu např. s `ETS2_MIN_N=50`.
- Každá tabulka se navíc automaticky kontroluje: nesmí obsahovat identifikátor domácnosti a nesmí mít víc než 200 řádků.

Pak nám ZIP pošlete.

## Když něco selže

Skript se při chybějícím vstupu zastaví a vypíše, co chybí. Nic nedopočítává potichu.
Pošlete nám prosím `export/00_kontrola_vstupu.txt` a konec souboru `x2_beh.log` (chybovou hlášku). Celý log obsahuje i pomocné tabulky, proto ho prosím před odesláním projděte. Opravíme skript a pošleme novou verzi.
Typické příčiny jsou změněný název sloupce v novém ročníku nebo jiný název souboru.

## U nás (Fakta o klimatu)

1. `Rscript x0_priprav_balicek.R` sbalí skripty a veřejné vstupy do `../ets2_balicek_<datum>.zip`.
2. Po návratu výsledků: `ETS2_ZIP=… Rscript x3_import_externi.R` nahraje tabulky 09, 11 a 16 do `output/`
   a přepočítá 12 a 13, tedy data pro web.
