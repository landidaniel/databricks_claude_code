-- Silver: customers, typed and conformed.
-- Country is standardized: the source uses 'USA' here but 'US' in franchises.
CREATE OR REFRESH MATERIALIZED VIEW ${medallion_catalog}.${silver_schema}.customers (
  CONSTRAINT valid_customer_id  EXPECT (customer_id IS NOT NULL)  ON VIOLATION DROP ROW,
  CONSTRAINT valid_country      EXPECT (country IS NOT NULL)      ON VIOLATION DROP ROW,
  CONSTRAINT valid_email        EXPECT (email_address RLIKE '^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$'),
  CONSTRAINT known_country_code EXPECT (country_code IS NOT NULL)
)
COMMENT "Bakehouse customers with standardized country names and ISO-2 codes."
TBLPROPERTIES ('quality' = 'silver')
AS
WITH src AS (
  SELECT
    CAST(customerID AS BIGINT)          AS customer_id,
    trim(first_name)                    AS first_name,
    trim(last_name)                     AS last_name,
    concat_ws(' ', trim(first_name), trim(last_name)) AS full_name,
    lower(trim(email_address))          AS email_address,
    trim(phone_number)                  AS phone_number,
    trim(address)                       AS address,
    trim(city)                          AS city,
    trim(state)                         AS state,
    CASE upper(trim(country))
      WHEN 'US'  THEN 'United States'
      WHEN 'USA' THEN 'United States'
      ELSE initcap(trim(country))
    END                                 AS country,
    trim(continent)                     AS continent,
    CAST(postal_zip_code AS STRING)     AS postal_zip_code,
    lower(trim(gender))                 AS gender,
    _ingested_at
  FROM ${medallion_catalog}.${bronze_schema}.customers
)
SELECT
  *,
  CASE country
    WHEN 'United States' THEN 'US' WHEN 'Japan'       THEN 'JP'
    WHEN 'Australia'     THEN 'AU' WHEN 'Canada'      THEN 'CA'
    WHEN 'Netherlands'   THEN 'NL' WHEN 'France'      THEN 'FR'
    WHEN 'Germany'       THEN 'DE' WHEN 'Italy'       THEN 'IT'
    WHEN 'Sweden'        THEN 'SE'
  END AS country_code
FROM src;
