-- Silver: franchises, typed and conformed.
-- Country is standardized: the source uses 'US' here but 'USA' in customers.
CREATE OR REFRESH MATERIALIZED VIEW ${medallion_catalog}.${silver_schema}.franchises (
  CONSTRAINT valid_franchise_id EXPECT (franchise_id IS NOT NULL)                ON VIOLATION DROP ROW,
  CONSTRAINT valid_country      EXPECT (country IS NOT NULL)                     ON VIOLATION DROP ROW,
  CONSTRAINT valid_latitude     EXPECT (latitude BETWEEN -90 AND 90),
  CONSTRAINT valid_longitude    EXPECT (longitude BETWEEN -180 AND 180),
  CONSTRAINT known_country_code EXPECT (country_code IS NOT NULL),
  CONSTRAINT has_label          EXPECT (franchise_label IS NOT NULL)
)
COMMENT "Bakehouse franchises with standardized country names and ISO-2 codes. franchise_name is NOT unique; use franchise_label for display/grouping."
TBLPROPERTIES ('quality' = 'silver')
AS
WITH src AS (
  SELECT
    CAST(franchiseID AS BIGINT)  AS franchise_id,
    trim(name)                   AS franchise_name,
    trim(city)                   AS city,
    trim(district)               AS district,
    trim(zipcode)                AS zipcode,
    CASE upper(trim(country))
      WHEN 'US'  THEN 'United States'
      WHEN 'USA' THEN 'United States'
      ELSE initcap(trim(country))
    END                          AS country,
    upper(trim(size))            AS size,
    CAST(latitude AS DOUBLE)     AS latitude,
    CAST(longitude AS DOUBLE)    AS longitude,
    CAST(supplierID AS BIGINT)   AS supplier_id,
    _ingested_at
  FROM ${medallion_catalog}.${bronze_schema}.franchises
)
SELECT
  *,
  -- Names repeat across cities (e.g. 'Sugar Rush' in Melbourne and Berlin).
  concat(franchise_name, ' (', city, ')') AS franchise_label,
  CASE country
    WHEN 'United States' THEN 'US' WHEN 'Japan'       THEN 'JP'
    WHEN 'Australia'     THEN 'AU' WHEN 'Canada'      THEN 'CA'
    WHEN 'Netherlands'   THEN 'NL' WHEN 'France'      THEN 'FR'
    WHEN 'Germany'       THEN 'DE' WHEN 'Italy'       THEN 'IT'
    WHEN 'Sweden'        THEN 'SE'
  END AS country_code
FROM src;
