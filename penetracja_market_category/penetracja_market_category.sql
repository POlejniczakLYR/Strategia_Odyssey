-- =====================================================================
-- penetracja_market_category.sql
-- % penetracji MARKET_CATEGORY: aktywni klienci w kategorii / aktywni klienci ogolem
-- Okres 01.01.2026 - 31.10.2026. Uruchamiac w DBeaver (Alt+X) - kazde zapytanie osobno.
-- K0  - kontrola listy kategorii
-- K1  - kontrola NBS (Business Coffee Solutions): typy produktu i ich MARKET_CATEGORY
-- P1  - klient = TOP_LEVEL
-- P2  - klient = SOLDTO
-- MARKET_CATEGORY: SHARED.T_PRODUCT_HIERARCHY po T_PRODUCT.SUBCATEGORY_CODE
-- NBS: osobna kategoria = T_PRODUCT.PRODUCT_TYPE_CODE z grupy 05 (SHARED.T_PRODUCT_TYPE), wyjeta z MARKET_CATEGORY
-- Departament: T_SOLDTO.SALES_FORCE_TYPE (P1: SOLDTO lidera grupy, P2: samo SOLDTO)
-- =====================================================================

-- === K0 Kontrola: lista MARKET_CATEGORY w sprzedazy 01.01-31.10.2026 (czy siatka ma wszystkie kategorie)
WITH mc AS (
    SELECT ph.SUBCATEGORY_CODE,
           MAX(ph.MARKET_CATEGORY) KEEP (DENSE_RANK FIRST ORDER BY
               CASE ph.LANGUAGE_CODE WHEN 'ENGLISH' THEN 1 WHEN 'POLISH' THEN 2 ELSE 3 END) AS MARKET_CATEGORY
    FROM   SHARED.T_PRODUCT_HIERARCHY ph
    WHERE  ph.COUNTRY_CODE = 'PL'
      AND  NVL(ph.DL_DELETION_FLAG, 'N') <> 'Y'
    GROUP  BY ph.SUBCATEGORY_CODE
)
SELECT NVL(mc.MARKET_CATEGORY, 'BRAK KATEGORII')                            AS MARKET_CATEGORY,
       COUNT(DISTINCT til.SOLDTO_NUMBER)                                    AS SOLDTO,
       ROUND(SUM(til.SALES_AMOUNT))                                         AS SPRZEDAZ
FROM   POLAND.T_INVOICE_LINE til
LEFT JOIN POLAND.T_PRODUCT tpr
       ON  tpr.PRODUCT_REFERENCE = til.PRODUCT_REFERENCE
       AND tpr.COUNTRY_CODE      = 'PL'
LEFT JOIN mc ON mc.SUBCATEGORY_CODE = tpr.SUBCATEGORY_CODE
WHERE  til.COUNTRY_CODE        = 'PL'
  AND  til.BUSINESS_SCOPE_FLAG = 'Y'
  AND  NVL(til.CANCELLED_FLAG, 'N')   <> 'Y'
  AND  NVL(til.DL_DELETION_FLAG, 'N') <> 'Y'
  AND  til.INVOICE_DATE >= DATE '2026-01-01'
  AND  til.INVOICE_DATE <  DATE '2026-11-01'
GROUP  BY NVL(mc.MARKET_CATEGORY, 'BRAK KATEGORII')
ORDER  BY 3 DESC;


-- === K1 Kontrola NBS: sprzedaz 01.01-31.10.2026 produktow z grupy typow 05 wg typu i MARKET_CATEGORY
WITH mc AS (
    SELECT ph.SUBCATEGORY_CODE,
           MAX(ph.MARKET_CATEGORY) KEEP (DENSE_RANK FIRST ORDER BY
               CASE ph.LANGUAGE_CODE WHEN 'ENGLISH' THEN 1 WHEN 'POLISH' THEN 2 ELSE 3 END) AS MARKET_CATEGORY
    FROM   SHARED.T_PRODUCT_HIERARCHY ph
    WHERE  ph.COUNTRY_CODE = 'PL'
      AND  NVL(ph.DL_DELETION_FLAG, 'N') <> 'Y'
    GROUP  BY ph.SUBCATEGORY_CODE
),
pt AS (
    SELECT t.PRODUCT_TYPE_CODE,
           MAX(t.PRODUCT_TYPE_GROUP_CODE)                                   AS GRUPA_KOD,
           MAX(t.PRODUCT_TYPE_GROUP) KEEP (DENSE_RANK FIRST ORDER BY
               CASE t.LANGUAGE_CODE WHEN 'POLISH' THEN 1 WHEN 'ENGLISH' THEN 2 ELSE 3 END) AS GRUPA,
           MAX(t.PRODUCT_TYPE) KEEP (DENSE_RANK FIRST ORDER BY
               CASE t.LANGUAGE_CODE WHEN 'POLISH' THEN 1 WHEN 'ENGLISH' THEN 2 ELSE 3 END) AS TYP
    FROM   SHARED.T_PRODUCT_TYPE t
    WHERE  t.COUNTRY_CODE = 'PL'
      AND  NVL(t.DL_DELETION_FLAG, 'N') <> 'Y'
    GROUP  BY t.PRODUCT_TYPE_CODE
)
SELECT pt.GRUPA_KOD,
       pt.GRUPA,
       tpr.PRODUCT_TYPE_CODE,
       pt.TYP,
       NVL(mc.MARKET_CATEGORY, 'BRAK KATEGORII')                            AS MARKET_CATEGORY,
       COUNT(DISTINCT til.SOLDTO_NUMBER)                                    AS SOLDTO,
       ROUND(SUM(til.SALES_AMOUNT))                                         AS SPRZEDAZ
FROM   POLAND.T_INVOICE_LINE til
JOIN   POLAND.T_PRODUCT tpr
       ON  tpr.PRODUCT_REFERENCE = til.PRODUCT_REFERENCE
       AND tpr.COUNTRY_CODE      = 'PL'
LEFT JOIN pt ON pt.PRODUCT_TYPE_CODE = tpr.PRODUCT_TYPE_CODE
LEFT JOIN mc ON mc.SUBCATEGORY_CODE  = tpr.SUBCATEGORY_CODE
WHERE  til.COUNTRY_CODE        = 'PL'
  AND  til.BUSINESS_SCOPE_FLAG = 'Y'
  AND  NVL(til.CANCELLED_FLAG, 'N')   <> 'Y'
  AND  NVL(til.DL_DELETION_FLAG, 'N') <> 'Y'
  AND  til.INVOICE_DATE >= DATE '2026-01-01'
  AND  til.INVOICE_DATE <  DATE '2026-11-01'
  AND  (pt.GRUPA_KOD = '05' OR NVL(mc.MARKET_CATEGORY, 'X') = 'Catering')
GROUP  BY pt.GRUPA_KOD, pt.GRUPA, tpr.PRODUCT_TYPE_CODE, pt.TYP, NVL(mc.MARKET_CATEGORY, 'BRAK KATEGORII')
ORDER  BY 7 DESC;


-- === P1 Penetracja MARKET_CATEGORY - klient = TOP_LEVEL (lider grupy; region i departament z SOLDTO lidera)
--   Okres: faktury 01.01.2026 - 31.10.2026. Aktywny klient = sprzedaz netto > 0 w okresie;
--   aktywny w kategorii = sprzedaz netto > 0 w tej kategorii. % = aktywni w kategorii / aktywni ogolem.
--   Wiersze: Departament (T_SOLDTO.SALES_FORCE_TYPE) x Region, sumy departamentow i RAZEM (liczba unikatowych klientow).
WITH linie AS (
    SELECT til.SOLDTO_NUMBER,
           til.PRODUCT_REFERENCE,
           til.SALES_AMOUNT
    FROM   POLAND.T_INVOICE_LINE til
    WHERE  til.COUNTRY_CODE        = 'PL'
      AND  til.BUSINESS_SCOPE_FLAG = 'Y'
      AND  NVL(til.CANCELLED_FLAG, 'N')   <> 'Y'
      AND  NVL(til.DL_DELETION_FLAG, 'N') <> 'Y'
      AND  til.INVOICE_DATE >= DATE '2026-01-01'
      AND  til.INVOICE_DATE <  DATE '2026-11-01'
),
mc AS (                                         -- MARKET_CATEGORY podkategorii (jedna na kod)
    SELECT ph.SUBCATEGORY_CODE,
           MAX(ph.MARKET_CATEGORY) KEEP (DENSE_RANK FIRST ORDER BY
               CASE ph.LANGUAGE_CODE WHEN 'ENGLISH' THEN 1 WHEN 'POLISH' THEN 2 ELSE 3 END) AS MARKET_CATEGORY
    FROM   SHARED.T_PRODUCT_HIERARCHY ph
    WHERE  ph.COUNTRY_CODE = 'PL'
      AND  NVL(ph.DL_DELETION_FLAG, 'N') <> 'Y'
    GROUP  BY ph.SUBCATEGORY_CODE
),
nbs AS (                                        -- NBS = typy produktu z grupy 05 Business Coffee Solutions
    SELECT DISTINCT pt.PRODUCT_TYPE_CODE
    FROM   SHARED.T_PRODUCT_TYPE pt
    WHERE  pt.COUNTRY_CODE            = 'PL'
      AND  pt.PRODUCT_TYPE_GROUP_CODE = '05'
      AND  NVL(pt.DL_DELETION_FLAG, 'N') <> 'Y'
),
region AS (
    SELECT sfr.SALES_FORCE_REGION_CODE, sfr.SALES_FORCE_REGION
    FROM   SHARED.T_SALES_FORCE_REGION sfr
    WHERE  sfr.COUNTRY_CODE  = 'PL'
      AND  sfr.LANGUAGE_CODE = 'POLISH'
),
f AS (
    SELECT COALESCE(ts.NATIONAL_LEADER_NUMBER, l.SOLDTO_NUMBER)                                                          AS KLIENT,
           CASE WHEN nbs.PRODUCT_TYPE_CODE IS NOT NULL THEN 'NBS'
                ELSE NVL(mc.MARKET_CATEGORY, 'BRAK KATEGORII') END          AS MC,
           l.SALES_AMOUNT
    FROM   linie l
    LEFT JOIN POLAND.T_SOLDTO ts
           ON  ts.SOLDTO_NUMBER = l.SOLDTO_NUMBER
           AND ts.COUNTRY_CODE  = 'PL'
    LEFT JOIN POLAND.T_PRODUCT tpr
           ON  tpr.PRODUCT_REFERENCE = l.PRODUCT_REFERENCE
           AND tpr.COUNTRY_CODE      = 'PL'
    LEFT JOIN mc  ON mc.SUBCATEGORY_CODE   = tpr.SUBCATEGORY_CODE
    LEFT JOIN nbs ON nbs.PRODUCT_TYPE_CODE = tpr.PRODUCT_TYPE_CODE
),
klient AS (                                     -- aktywni ogolem
    SELECT KLIENT FROM f GROUP BY KLIENT HAVING SUM(SALES_AMOUNT) > 0
),
klient_mc AS (                                  -- aktywni w kategorii
    SELECT KLIENT, MC FROM f GROUP BY KLIENT, MC HAVING SUM(SALES_AMOUNT) > 0
),
przypis AS (                                    -- region i departament klienta
    SELECT k.KLIENT,
           NVL(r.SALES_FORCE_REGION, 'BRAK REGIONU')                        AS REGION,
           NVL(tk.SALES_FORCE_TYPE, 'BRAK DEPARTAMENTU')                    AS DEPARTAMENT
    FROM   klient k
    LEFT JOIN POLAND.T_SOLDTO tk
           ON  tk.SOLDTO_NUMBER = k.KLIENT
           AND tk.COUNTRY_CODE  = 'PL'
    LEFT JOIN region r ON r.SALES_FORCE_REGION_CODE = tk.SALES_FORCE_REGION_CODE
),
b AS (
    SELECT p.KLIENT, p.REGION, p.DEPARTAMENT, km.MC
    FROM   przypis p
    LEFT JOIN klient_mc km ON km.KLIENT = p.KLIENT
)
SELECT CASE WHEN GROUPING(b.DEPARTAMENT) = 1 THEN 'RAZEM' ELSE b.DEPARTAMENT END AS DEPARTAMENT_W,
       CASE WHEN GROUPING(b.DEPARTAMENT) = 1 THEN '-'
            WHEN GROUPING(b.REGION) = 1      THEN 'RAZEM DEPARTAMENT'
            ELSE b.REGION END                                               AS REGION_W,
       COUNT(DISTINCT b.KLIENT)                                                AS AKTYWNI_TOTAL,
       COUNT(DISTINCT CASE WHEN b.MC = 'Office' THEN b.KLIENT END)             AS N_OFFICE,
       ROUND(100 * COUNT(DISTINCT CASE WHEN b.MC = 'Office' THEN b.KLIENT END)
             / NULLIF(COUNT(DISTINCT b.KLIENT), 0), 1) AS PCT_OFFICE,
       COUNT(DISTINCT CASE WHEN b.MC = 'Paper' THEN b.KLIENT END)              AS N_PAPER,
       ROUND(100 * COUNT(DISTINCT CASE WHEN b.MC = 'Paper' THEN b.KLIENT END)
             / NULLIF(COUNT(DISTINCT b.KLIENT), 0), 1) AS PCT_PAPER,
       COUNT(DISTINCT CASE WHEN b.MC = 'Print Supplies' THEN b.KLIENT END)     AS N_PRINT_SUPPLIES,
       ROUND(100 * COUNT(DISTINCT CASE WHEN b.MC = 'Print Supplies' THEN b.KLIENT END)
             / NULLIF(COUNT(DISTINCT b.KLIENT), 0), 1) AS PCT_PRINT_SUPPLIES,
       COUNT(DISTINCT CASE WHEN b.MC = 'Tech' THEN b.KLIENT END)               AS N_TECH,
       ROUND(100 * COUNT(DISTINCT CASE WHEN b.MC = 'Tech' THEN b.KLIENT END)
             / NULLIF(COUNT(DISTINCT b.KLIENT), 0), 1) AS PCT_TECH,
       COUNT(DISTINCT CASE WHEN b.MC = 'Furniture' THEN b.KLIENT END)          AS N_FURNITURE,
       ROUND(100 * COUNT(DISTINCT CASE WHEN b.MC = 'Furniture' THEN b.KLIENT END)
             / NULLIF(COUNT(DISTINCT b.KLIENT), 0), 1) AS PCT_FURNITURE,
       COUNT(DISTINCT CASE WHEN b.MC = 'Hygiene' THEN b.KLIENT END)            AS N_HYGIENE,
       ROUND(100 * COUNT(DISTINCT CASE WHEN b.MC = 'Hygiene' THEN b.KLIENT END)
             / NULLIF(COUNT(DISTINCT b.KLIENT), 0), 1) AS PCT_HYGIENE,
       COUNT(DISTINCT CASE WHEN b.MC = 'Catering' THEN b.KLIENT END)           AS N_CATERING,
       ROUND(100 * COUNT(DISTINCT CASE WHEN b.MC = 'Catering' THEN b.KLIENT END)
             / NULLIF(COUNT(DISTINCT b.KLIENT), 0), 1) AS PCT_CATERING,
       COUNT(DISTINCT CASE WHEN b.MC = 'NBS' THEN b.KLIENT END)                AS N_NBS,
       ROUND(100 * COUNT(DISTINCT CASE WHEN b.MC = 'NBS' THEN b.KLIENT END)
             / NULLIF(COUNT(DISTINCT b.KLIENT), 0), 1) AS PCT_NBS,
       COUNT(DISTINCT CASE WHEN b.MC = 'Safety' THEN b.KLIENT END)             AS N_SAFETY,
       ROUND(100 * COUNT(DISTINCT CASE WHEN b.MC = 'Safety' THEN b.KLIENT END)
             / NULLIF(COUNT(DISTINCT b.KLIENT), 0), 1) AS PCT_SAFETY,
       COUNT(DISTINCT CASE WHEN b.MC = 'Packaging' THEN b.KLIENT END)          AS N_PACKAGING,
       ROUND(100 * COUNT(DISTINCT CASE WHEN b.MC = 'Packaging' THEN b.KLIENT END)
             / NULLIF(COUNT(DISTINCT b.KLIENT), 0), 1) AS PCT_PACKAGING,
       COUNT(DISTINCT CASE WHEN b.MC = 'Others' THEN b.KLIENT END)             AS N_OTHERS,
       ROUND(100 * COUNT(DISTINCT CASE WHEN b.MC = 'Others' THEN b.KLIENT END)
             / NULLIF(COUNT(DISTINCT b.KLIENT), 0), 1) AS PCT_OTHERS,
       COUNT(DISTINCT CASE WHEN b.MC = 'BRAK KATEGORII' THEN b.KLIENT END)     AS N_BRAK_KATEGORII,
       ROUND(100 * COUNT(DISTINCT CASE WHEN b.MC = 'BRAK KATEGORII' THEN b.KLIENT END)
             / NULLIF(COUNT(DISTINCT b.KLIENT), 0), 1) AS PCT_BRAK_KATEGORII
FROM   b
GROUP  BY ROLLUP(b.DEPARTAMENT, b.REGION)
ORDER  BY GROUPING(b.DEPARTAMENT), b.DEPARTAMENT, GROUPING(b.REGION), b.REGION;


-- === P2 Penetracja MARKET_CATEGORY - klient = SOLDTO (region i departament z tego SOLDTO)
--   Okres: faktury 01.01.2026 - 31.10.2026. Aktywny klient = sprzedaz netto > 0 w okresie;
--   aktywny w kategorii = sprzedaz netto > 0 w tej kategorii. % = aktywni w kategorii / aktywni ogolem.
--   Wiersze: Departament (T_SOLDTO.SALES_FORCE_TYPE) x Region, sumy departamentow i RAZEM (liczba unikatowych klientow).
WITH linie AS (
    SELECT til.SOLDTO_NUMBER,
           til.PRODUCT_REFERENCE,
           til.SALES_AMOUNT
    FROM   POLAND.T_INVOICE_LINE til
    WHERE  til.COUNTRY_CODE        = 'PL'
      AND  til.BUSINESS_SCOPE_FLAG = 'Y'
      AND  NVL(til.CANCELLED_FLAG, 'N')   <> 'Y'
      AND  NVL(til.DL_DELETION_FLAG, 'N') <> 'Y'
      AND  til.INVOICE_DATE >= DATE '2026-01-01'
      AND  til.INVOICE_DATE <  DATE '2026-11-01'
),
mc AS (                                         -- MARKET_CATEGORY podkategorii (jedna na kod)
    SELECT ph.SUBCATEGORY_CODE,
           MAX(ph.MARKET_CATEGORY) KEEP (DENSE_RANK FIRST ORDER BY
               CASE ph.LANGUAGE_CODE WHEN 'ENGLISH' THEN 1 WHEN 'POLISH' THEN 2 ELSE 3 END) AS MARKET_CATEGORY
    FROM   SHARED.T_PRODUCT_HIERARCHY ph
    WHERE  ph.COUNTRY_CODE = 'PL'
      AND  NVL(ph.DL_DELETION_FLAG, 'N') <> 'Y'
    GROUP  BY ph.SUBCATEGORY_CODE
),
nbs AS (                                        -- NBS = typy produktu z grupy 05 Business Coffee Solutions
    SELECT DISTINCT pt.PRODUCT_TYPE_CODE
    FROM   SHARED.T_PRODUCT_TYPE pt
    WHERE  pt.COUNTRY_CODE            = 'PL'
      AND  pt.PRODUCT_TYPE_GROUP_CODE = '05'
      AND  NVL(pt.DL_DELETION_FLAG, 'N') <> 'Y'
),
region AS (
    SELECT sfr.SALES_FORCE_REGION_CODE, sfr.SALES_FORCE_REGION
    FROM   SHARED.T_SALES_FORCE_REGION sfr
    WHERE  sfr.COUNTRY_CODE  = 'PL'
      AND  sfr.LANGUAGE_CODE = 'POLISH'
),
f AS (
    SELECT l.SOLDTO_NUMBER                                                          AS KLIENT,
           CASE WHEN nbs.PRODUCT_TYPE_CODE IS NOT NULL THEN 'NBS'
                ELSE NVL(mc.MARKET_CATEGORY, 'BRAK KATEGORII') END          AS MC,
           l.SALES_AMOUNT
    FROM   linie l
    LEFT JOIN POLAND.T_SOLDTO ts
           ON  ts.SOLDTO_NUMBER = l.SOLDTO_NUMBER
           AND ts.COUNTRY_CODE  = 'PL'
    LEFT JOIN POLAND.T_PRODUCT tpr
           ON  tpr.PRODUCT_REFERENCE = l.PRODUCT_REFERENCE
           AND tpr.COUNTRY_CODE      = 'PL'
    LEFT JOIN mc  ON mc.SUBCATEGORY_CODE   = tpr.SUBCATEGORY_CODE
    LEFT JOIN nbs ON nbs.PRODUCT_TYPE_CODE = tpr.PRODUCT_TYPE_CODE
),
klient AS (                                     -- aktywni ogolem
    SELECT KLIENT FROM f GROUP BY KLIENT HAVING SUM(SALES_AMOUNT) > 0
),
klient_mc AS (                                  -- aktywni w kategorii
    SELECT KLIENT, MC FROM f GROUP BY KLIENT, MC HAVING SUM(SALES_AMOUNT) > 0
),
przypis AS (                                    -- region i departament klienta
    SELECT k.KLIENT,
           NVL(r.SALES_FORCE_REGION, 'BRAK REGIONU')                        AS REGION,
           NVL(tk.SALES_FORCE_TYPE, 'BRAK DEPARTAMENTU')                    AS DEPARTAMENT
    FROM   klient k
    LEFT JOIN POLAND.T_SOLDTO tk
           ON  tk.SOLDTO_NUMBER = k.KLIENT
           AND tk.COUNTRY_CODE  = 'PL'
    LEFT JOIN region r ON r.SALES_FORCE_REGION_CODE = tk.SALES_FORCE_REGION_CODE
),
b AS (
    SELECT p.KLIENT, p.REGION, p.DEPARTAMENT, km.MC
    FROM   przypis p
    LEFT JOIN klient_mc km ON km.KLIENT = p.KLIENT
)
SELECT CASE WHEN GROUPING(b.DEPARTAMENT) = 1 THEN 'RAZEM' ELSE b.DEPARTAMENT END AS DEPARTAMENT_W,
       CASE WHEN GROUPING(b.DEPARTAMENT) = 1 THEN '-'
            WHEN GROUPING(b.REGION) = 1      THEN 'RAZEM DEPARTAMENT'
            ELSE b.REGION END                                               AS REGION_W,
       COUNT(DISTINCT b.KLIENT)                                                AS AKTYWNI_TOTAL,
       COUNT(DISTINCT CASE WHEN b.MC = 'Office' THEN b.KLIENT END)             AS N_OFFICE,
       ROUND(100 * COUNT(DISTINCT CASE WHEN b.MC = 'Office' THEN b.KLIENT END)
             / NULLIF(COUNT(DISTINCT b.KLIENT), 0), 1) AS PCT_OFFICE,
       COUNT(DISTINCT CASE WHEN b.MC = 'Paper' THEN b.KLIENT END)              AS N_PAPER,
       ROUND(100 * COUNT(DISTINCT CASE WHEN b.MC = 'Paper' THEN b.KLIENT END)
             / NULLIF(COUNT(DISTINCT b.KLIENT), 0), 1) AS PCT_PAPER,
       COUNT(DISTINCT CASE WHEN b.MC = 'Print Supplies' THEN b.KLIENT END)     AS N_PRINT_SUPPLIES,
       ROUND(100 * COUNT(DISTINCT CASE WHEN b.MC = 'Print Supplies' THEN b.KLIENT END)
             / NULLIF(COUNT(DISTINCT b.KLIENT), 0), 1) AS PCT_PRINT_SUPPLIES,
       COUNT(DISTINCT CASE WHEN b.MC = 'Tech' THEN b.KLIENT END)               AS N_TECH,
       ROUND(100 * COUNT(DISTINCT CASE WHEN b.MC = 'Tech' THEN b.KLIENT END)
             / NULLIF(COUNT(DISTINCT b.KLIENT), 0), 1) AS PCT_TECH,
       COUNT(DISTINCT CASE WHEN b.MC = 'Furniture' THEN b.KLIENT END)          AS N_FURNITURE,
       ROUND(100 * COUNT(DISTINCT CASE WHEN b.MC = 'Furniture' THEN b.KLIENT END)
             / NULLIF(COUNT(DISTINCT b.KLIENT), 0), 1) AS PCT_FURNITURE,
       COUNT(DISTINCT CASE WHEN b.MC = 'Hygiene' THEN b.KLIENT END)            AS N_HYGIENE,
       ROUND(100 * COUNT(DISTINCT CASE WHEN b.MC = 'Hygiene' THEN b.KLIENT END)
             / NULLIF(COUNT(DISTINCT b.KLIENT), 0), 1) AS PCT_HYGIENE,
       COUNT(DISTINCT CASE WHEN b.MC = 'Catering' THEN b.KLIENT END)           AS N_CATERING,
       ROUND(100 * COUNT(DISTINCT CASE WHEN b.MC = 'Catering' THEN b.KLIENT END)
             / NULLIF(COUNT(DISTINCT b.KLIENT), 0), 1) AS PCT_CATERING,
       COUNT(DISTINCT CASE WHEN b.MC = 'NBS' THEN b.KLIENT END)                AS N_NBS,
       ROUND(100 * COUNT(DISTINCT CASE WHEN b.MC = 'NBS' THEN b.KLIENT END)
             / NULLIF(COUNT(DISTINCT b.KLIENT), 0), 1) AS PCT_NBS,
       COUNT(DISTINCT CASE WHEN b.MC = 'Safety' THEN b.KLIENT END)             AS N_SAFETY,
       ROUND(100 * COUNT(DISTINCT CASE WHEN b.MC = 'Safety' THEN b.KLIENT END)
             / NULLIF(COUNT(DISTINCT b.KLIENT), 0), 1) AS PCT_SAFETY,
       COUNT(DISTINCT CASE WHEN b.MC = 'Packaging' THEN b.KLIENT END)          AS N_PACKAGING,
       ROUND(100 * COUNT(DISTINCT CASE WHEN b.MC = 'Packaging' THEN b.KLIENT END)
             / NULLIF(COUNT(DISTINCT b.KLIENT), 0), 1) AS PCT_PACKAGING,
       COUNT(DISTINCT CASE WHEN b.MC = 'Others' THEN b.KLIENT END)             AS N_OTHERS,
       ROUND(100 * COUNT(DISTINCT CASE WHEN b.MC = 'Others' THEN b.KLIENT END)
             / NULLIF(COUNT(DISTINCT b.KLIENT), 0), 1) AS PCT_OTHERS,
       COUNT(DISTINCT CASE WHEN b.MC = 'BRAK KATEGORII' THEN b.KLIENT END)     AS N_BRAK_KATEGORII,
       ROUND(100 * COUNT(DISTINCT CASE WHEN b.MC = 'BRAK KATEGORII' THEN b.KLIENT END)
             / NULLIF(COUNT(DISTINCT b.KLIENT), 0), 1) AS PCT_BRAK_KATEGORII
FROM   b
GROUP  BY ROLLUP(b.DEPARTAMENT, b.REGION)
ORDER  BY GROUPING(b.DEPARTAMENT), b.DEPARTAMENT, GROUPING(b.REGION), b.REGION;
