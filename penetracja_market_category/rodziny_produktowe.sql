-- =====================================================================
-- rodziny_produktowe.sql
-- Ile rodzin produktowych (T_PRODUCT.FAMILY_CODE) kupuja klienci - mediana,
-- wg departamentu (T_SOLDTO.SALES_FORCE_TYPE: SMB / CORPORATE ...), biznes linii (region SOLDTO) i MARKET_CATEGORY.
-- Okres 01.01.2026 - 31.10.2026. Klient = TOP_LEVEL (lider grupy; departament i biznes linia z SOLDTO lidera).
--   Wersja po SOLDTO: w CTE f zamienic KLIENT na l.SOLDTO_NUMBER.
-- Klient aktywny = sprzedaz netto > 0 w okresie; rodzina kupiona = sprzedaz netto > 0 w rodzinie.
-- NBS = EXCLUSION_LIST_CODE KF1-KF3 (jak w penetracji), wyjete z MARKET_CATEGORY.
-- "z ilu": RODZIN_SPRZEDANYCH = rodziny kupione przez dowolnego klienta w okresie,
--          RODZIN_W_KARTOTECE = rodziny w POLAND.T_PRODUCT (PL, nieusuniete) w danej kategorii.
-- =====================================================================

-- === R1 Mediana liczby rodzin produktowych na klienta: departament x biznes linia x MARKET_CATEGORY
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
mc AS (
    SELECT ph.SUBCATEGORY_CODE,
           MAX(ph.MARKET_CATEGORY) KEEP (DENSE_RANK FIRST ORDER BY
               CASE ph.LANGUAGE_CODE WHEN 'ENGLISH' THEN 1 WHEN 'POLISH' THEN 2 ELSE 3 END) AS MARKET_CATEGORY
    FROM   SHARED.T_PRODUCT_HIERARCHY ph
    WHERE  ph.COUNTRY_CODE = 'PL'
      AND  NVL(ph.DL_DELETION_FLAG, 'N') <> 'Y'
    GROUP  BY ph.SUBCATEGORY_CODE
),
f AS (
    SELECT COALESCE(ts.NATIONAL_LEADER_NUMBER, l.SOLDTO_NUMBER)             AS KLIENT,
           CASE WHEN tpr.EXCLUSION_LIST_CODE IN ('KF1', 'KF2', 'KF3') THEN 'NBS'
                ELSE NVL(mc.MARKET_CATEGORY, 'BRAK KATEGORII') END          AS MC,
           tpr.FAMILY_CODE,
           l.SALES_AMOUNT
    FROM   linie l
    LEFT JOIN POLAND.T_SOLDTO ts
           ON  ts.SOLDTO_NUMBER = l.SOLDTO_NUMBER
           AND ts.COUNTRY_CODE  = 'PL'
    LEFT JOIN POLAND.T_PRODUCT tpr
           ON  tpr.PRODUCT_REFERENCE = l.PRODUCT_REFERENCE
           AND tpr.COUNTRY_CODE      = 'PL'
    LEFT JOIN mc ON mc.SUBCATEGORY_CODE = tpr.SUBCATEGORY_CODE
),
region_bl AS (                                  -- biznes linia = region SOLDTO (jak na slajdach)
    SELECT sfr.SALES_FORCE_REGION_CODE,
           CASE
               WHEN UPPER(sfr.SALES_FORCE_REGION) LIKE 'IS %'
                 OR UPPER(sfr.SALES_FORCE_REGION) = 'IS'              THEN 'IS'
               WHEN UPPER(sfr.SALES_FORCE_REGION) LIKE 'FS %'
                 OR UPPER(sfr.SALES_FORCE_REGION) = 'FS'              THEN 'FS'
               WHEN UPPER(sfr.SALES_FORCE_REGION) LIKE '%MID MARKET%'   THEN 'MM'
               WHEN UPPER(sfr.SALES_FORCE_REGION) LIKE '%QUARANT%'      THEN 'KWARANTANNA'
               WHEN UPPER(sfr.SALES_FORCE_REGION) LIKE '%OTHER SMB%'    THEN 'OTHER SMB'
               WHEN UPPER(sfr.SALES_FORCE_REGION) LIKE '%K' || CHR(38) || 'N%' THEN 'KN'
               WHEN UPPER(sfr.SALES_FORCE_REGION) LIKE '%STRATEG%'      THEN 'STRATEGIC'
               WHEN UPPER(sfr.SALES_FORCE_REGION) LIKE '%INTERNAT%'     THEN 'INTERNATIONAL'
               WHEN UPPER(sfr.SALES_FORCE_REGION) LIKE '%PUBLI%'        THEN 'PUBLIC'
               WHEN UPPER(sfr.SALES_FORCE_REGION) LIKE '%OTHER CA%'     THEN 'OTHER CA'
               ELSE                                                          'BRAK'
           END                                                              AS BIZNES_LINIA
    FROM   SHARED.T_SALES_FORCE_REGION sfr
    WHERE  sfr.COUNTRY_CODE  = 'PL'
      AND  sfr.LANGUAGE_CODE = 'POLISH'
),
klient AS (                                     -- aktywni ogolem + departament + biznes linia
    SELECT k.KLIENT,
           NVL(tk.SALES_FORCE_TYPE, 'BRAK DEPARTAMENTU')                    AS DEPARTAMENT,
           NVL(rb.BIZNES_LINIA, 'BRAK')                                     AS BIZNES_LINIA
    FROM  (SELECT KLIENT FROM f GROUP BY KLIENT HAVING SUM(SALES_AMOUNT) > 0) k
    LEFT JOIN POLAND.T_SOLDTO tk
           ON  tk.SOLDTO_NUMBER = k.KLIENT
           AND tk.COUNTRY_CODE  = 'PL'
    LEFT JOIN region_bl rb ON rb.SALES_FORCE_REGION_CODE = tk.SALES_FORCE_REGION_CODE
),
kf AS (                                         -- rodziny kupione przez klienta (saldo > 0)
    SELECT f.KLIENT, f.MC, f.FAMILY_CODE
    FROM   f
    WHERE  f.FAMILY_CODE IS NOT NULL
    GROUP  BY f.KLIENT, f.MC, f.FAMILY_CODE
    HAVING SUM(f.SALES_AMOUNT) > 0
),
per_klient AS (                                 -- liczba rodzin na klienta: w kategorii i ogolem
    SELECT kf.KLIENT, kf.MC, COUNT(*)                                       AS RODZIN
    FROM   kf
    GROUP  BY kf.KLIENT, kf.MC
    UNION ALL
    SELECT kf.KLIENT, '0 WSZYSTKIE KATEGORIE', COUNT(DISTINCT kf.FAMILY_CODE)
    FROM   kf
    GROUP  BY kf.KLIENT
),
sprzedane AS (                                  -- "z ilu": rodziny kupione przez kogokolwiek
    SELECT kf.MC, COUNT(DISTINCT kf.FAMILY_CODE)                            AS RODZIN_SPRZEDANYCH
    FROM   kf
    GROUP  BY kf.MC
    UNION ALL
    SELECT '0 WSZYSTKIE KATEGORIE', COUNT(DISTINCT kf.FAMILY_CODE)
    FROM   kf
),
kartoteka AS (                                  -- "z ilu": rodziny w kartotece produktow PL
    SELECT x.MC, COUNT(DISTINCT x.FAMILY_CODE)                              AS RODZIN_W_KARTOTECE
    FROM  (SELECT CASE WHEN tpr.EXCLUSION_LIST_CODE IN ('KF1', 'KF2', 'KF3') THEN 'NBS'
                       ELSE NVL(mc.MARKET_CATEGORY, 'BRAK KATEGORII') END   AS MC,
                  tpr.FAMILY_CODE
           FROM   POLAND.T_PRODUCT tpr
           LEFT JOIN mc ON mc.SUBCATEGORY_CODE = tpr.SUBCATEGORY_CODE
           WHERE  tpr.COUNTRY_CODE = 'PL'
             AND  NVL(tpr.DL_DELETION_FLAG, 'N') <> 'Y'
             AND  tpr.FAMILY_CODE IS NOT NULL) x
    GROUP  BY x.MC
    UNION ALL
    SELECT '0 WSZYSTKIE KATEGORIE', COUNT(DISTINCT tpr.FAMILY_CODE)
    FROM   POLAND.T_PRODUCT tpr
    WHERE  tpr.COUNTRY_CODE = 'PL'
      AND  NVL(tpr.DL_DELETION_FLAG, 'N') <> 'Y'
      AND  tpr.FAMILY_CODE IS NOT NULL
),
agr AS (
    SELECT CASE WHEN GROUPING(k.DEPARTAMENT) = 1 THEN 'RAZEM' ELSE k.DEPARTAMENT END AS DEPARTAMENT_W,
           CASE WHEN GROUPING(k.DEPARTAMENT) = 1  THEN '-'
                WHEN GROUPING(k.BIZNES_LINIA) = 1 THEN 'RAZEM DEPARTAMENT'
                ELSE k.BIZNES_LINIA END                                     AS BIZNES_LINIA_W,
           p.MC,
           COUNT(*)                                                         AS KLIENCI,
           MEDIAN(p.RODZIN)                                                 AS MEDIANA_RODZIN,
           ROUND(AVG(p.RODZIN), 1)                                          AS SREDNIA_RODZIN,
           PERCENTILE_CONT(0.25) WITHIN GROUP (ORDER BY p.RODZIN)           AS P25_RODZIN,
           PERCENTILE_CONT(0.75) WITHIN GROUP (ORDER BY p.RODZIN)           AS P75_RODZIN,
           MAX(p.RODZIN)                                                    AS MAX_RODZIN
    FROM   per_klient p
    JOIN   klient k ON k.KLIENT = p.KLIENT
    GROUP  BY GROUPING SETS ((k.DEPARTAMENT, k.BIZNES_LINIA, p.MC), (k.DEPARTAMENT, p.MC), (p.MC))
)
SELECT a.DEPARTAMENT_W,
       a.BIZNES_LINIA_W,
       a.MC                                                                 AS MARKET_CATEGORY,
       a.KLIENCI,
       a.MEDIANA_RODZIN,
       s.RODZIN_SPRZEDANYCH,
       ROUND(100 * a.MEDIANA_RODZIN / NULLIF(s.RODZIN_SPRZEDANYCH, 0), 1)   AS MEDIANA_PCT_SPRZEDANYCH,
       kt.RODZIN_W_KARTOTECE,
       a.SREDNIA_RODZIN,
       a.P25_RODZIN,
       a.P75_RODZIN,
       a.MAX_RODZIN
FROM   agr a
LEFT JOIN sprzedane s  ON s.MC  = a.MC
LEFT JOIN kartoteka kt ON kt.MC = a.MC
ORDER  BY CASE WHEN a.DEPARTAMENT_W = 'RAZEM' THEN 1 ELSE 0 END, a.DEPARTAMENT_W,
          CASE WHEN a.BIZNES_LINIA_W = 'RAZEM DEPARTAMENT' THEN 1 ELSE 0 END, a.BIZNES_LINIA_W, a.MC;
