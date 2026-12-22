-- Gold: one row per franchise with location (for maps) and KPIs.
-- Starts from silver.franchises so franchises without sales still appear.
CREATE OR REFRESH MATERIALIZED VIEW ${medallion_catalog}.${gold_schema}.franchise_performance
COMMENT "Franchise KPIs with city, country, latitude and longitude."
TBLPROPERTIES ('quality' = 'gold')
AS
WITH sales AS (
  SELECT
    franchise_id,
    COUNT(DISTINCT transaction_id) AS orders,
    SUM(quantity)                  AS units,
    SUM(total_price)               AS revenue,
    COUNT(DISTINCT customer_id)    AS unique_customers,
    COUNT(DISTINCT transaction_date) AS active_days,
    MIN(transaction_ts)            AS first_sale_ts,
    MAX(transaction_ts)            AS last_sale_ts
  FROM ${medallion_catalog}.${silver_schema}.transactions
  GROUP BY franchise_id
)
SELECT
  f.franchise_id,
  f.franchise_name,
  f.franchise_label,
  f.city,
  f.district,
  f.country,
  f.country_code,
  f.size,
  f.latitude,
  f.longitude,
  COALESCE(s.orders, 0)                                            AS orders,
  COALESCE(s.units, 0)                                             AS units,
  COALESCE(s.revenue, CAST(0 AS DECIMAL(10, 2)))                   AS revenue,
  CAST(s.revenue / NULLIF(s.orders, 0) AS DECIMAL(10, 2))          AS avg_ticket,
  COALESCE(s.unique_customers, 0)                                  AS unique_customers,
  COALESCE(s.active_days, 0)                                       AS active_days,
  s.first_sale_ts,
  s.last_sale_ts,
  RANK() OVER (ORDER BY COALESCE(s.revenue, 0) DESC)               AS revenue_rank,
  RANK() OVER (PARTITION BY f.country ORDER BY COALESCE(s.revenue, 0) DESC) AS revenue_rank_in_country
FROM ${medallion_catalog}.${silver_schema}.franchises f
LEFT JOIN sales s ON f.franchise_id = s.franchise_id;
