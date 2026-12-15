# 17_doplnky_texty.R – drobné ukazatele, které texty na webu citují a jinde se neukládají
#
# Běží po 09 a 11 ve stejném sezení (potřebuje `s` z 09 a `pop`, `wz`, `prubeh`, `nas_p` z 11).
# Výstup: output/17_doplnky_texty.csv (ukazatel, hodnota, n_vzorek = počet domácností ve vzorku, z nichž se počítá).
# Jde i do exportu od držitele mikrodat (x2), malé buňky (n_vzorek < 30) se tam potlačí.

suppressPackageStartupMessages({ library(dplyr); library(readr) })
if (!exists("pop") || !exists("prubeh")) source("11_kompenzace_nastroje.R", echo = FALSE)
OUT_DIR <- if (exists("OUT_DIR")) OUT_DIR else "output"

zr   <- s %>% filter(zranitelne)
rdu  <- s %>% filter(archetyp == "RD uhlí")
zrdu <- zr %>% filter(archetyp == "RD uhlí")
pz   <- pop %>% filter(zranitelne)
pzt  <- pz %>% filter(archetyp == "RD uhlí" | drevo_narok)
bez_dreva <- prubeh(nas_p * !pop$drevo_narok)     # varianta: domy na dřevo a biomasu platbu nedostanou

dopl <- tribble(
  ~ukazatel, ~hodnota, ~n_vzorek,
  # Díl I a shrnutí: kolik lidí žije ve zranitelných domácnostech
  "osoby_v_zranitelnych_tis", sum(zr$w * zr$osoby) / 1000, nrow(zr),
  # Díl I: zranitelné domácnosti s autem (SILC, otázka na auto)
  "zranitelne_s_autem_pct", 100 * sum(zr$w[zr$auto %in% TRUE]) / sum(zr$w), nrow(zr),
  # Díl I: rodinné domy na uhlí, které topí jen lokálními topidly (kamna; SILC VYTAPENI = 3)
  "rd_uhli_jen_kamna_pct", 100 * sum(rdu$w[rdu$VYTAPENI %in% 3]) / sum(rdu$w), nrow(rdu),
  # Díl I: zranitelné domy na uhlí – zdražení vytápění jako podíl čistého příjmu (vážený průměr podílů)
  "zranit_rd_uhli_vytapeni_pct_prijmu", weighted.mean(100 * zrdu$A_vytapeni / zrdu$prijem_rok, zrdu$w), nrow(zrdu),
  # Díl II: zranitelné domácnosti, kde nikdo nepracuje (sleva na poplatníka je mine)
  "zranitelne_bez_pracujiciho_pct", 100 * sum(pz$w_pop[pz$n_prac == 0]) / sum(pz$w_pop), nrow(pz),
  # Díl II: zranitelné domy s kotlem na tuhá paliva – průměrné zdražení hlavního zdroje, Kč měsíčně
  "zranit_rd_tuha_hlavni_kc_mesic", weighted.mean(pzt$A_hlavni, pzt$w_pop) / 12, nrow(pzt),
  # Díl II: náklad návrhu, kdyby domy na dřevo platbu nedostaly
  "naklad_bez_dreva_2028_mld", bez_dreva$naklad_mld[bez_dreva$rok == 2028], nrow(pop),
  "naklad_bez_dreva_2028_2032_mld", sum(bez_dreva$naklad_mld), nrow(pop)
) %>% mutate(hodnota = round(hodnota, 2))

print(dopl, n = Inf)
write_csv(dopl, file.path(OUT_DIR, "17_doplnky_texty.csv"))
