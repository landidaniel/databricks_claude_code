-- Gold: sales aggregated by franchise country (where the sale happened).
CREATE OR REFRESH MATERIALIZED VIEW ${medallion_catalog}.${gold_schema}.sales_by_country
COMMENT "Revenue, orders, ticket and franchise count per franchise country."
TBLPROPERTIES ('quality' = 'gold')
AS
WITH franchises AS (
  SELECT country, country_code, COUNT(*) AS franchises
  FROM ${medallion_catalog}.${silver_schema}.franchises
  GROUP BY ALL
),
sales AS (
  SELECT
    franchise_country              AS country,
    COUNT(DISTINCT transaction_id) AS orders,
    SUM(quantity)                  AS units,
    SUM(total_price)               AS revenue,
    COUNT(DISTINCT customer_id)    AS unique_customers
  FROM ${medallion_catalog}.${silver_schema}.transactions
  GROUP BY franchise_country
)
SELECT
  f.country,
  f.country_code,
  f.franchises,
  COALESCE(s.orders, 0)                                       AS orders,
  COALESCE(s.units, 0)                                        AS units,
  COALESCE(s.revenue, CAST(0 AS DECIMAL(10, 2)))              AS revenue,
  CAST(s.revenue / NULLIF(s.orders, 0) AS DECIMAL(10, 2))     AS avg_ticket,
  CAST(s.revenue / f.franchises AS DECIMAL(10, 2))            AS revenue_per_franchise,
  COALESCE(s.unique_customers, 0)                             AS unique_customers,
  CAST(COALESCE(s.revenue, 0) / SUM(COALESCE(s.revenue, 0)) OVER () AS DECIMAL(7, 4)) AS revenue_share
FROM franchises f
LEFT JOIN sales s ON f.country = s.country;
