-- Gold: daily sales per franchise.
-- Grain: transaction_date x franchise_id x payment_method. revenue, orders and
-- units are additive across any of these dimensions; recompute ticket as
-- SUM(revenue) / SUM(orders) when aggregating.
CREATE OR REFRESH MATERIALIZED VIEW ${medallion_catalog}.${gold_schema}.daily_sales_by_franchise
COMMENT "Daily revenue, orders and units by franchise and payment method."
TBLPROPERTIES ('quality' = 'gold')
AS SELECT
  transaction_date,
  franchise_id,
  franchise_name,
  franchise_label,
  franchise_city,
  franchise_country,
  franchise_country_code,
  payment_method,
  COUNT(DISTINCT transaction_id)                              AS orders,
  SUM(quantity)                                               AS units,
  SUM(total_price)                                            AS revenue,
  CAST(SUM(total_price) / COUNT(DISTINCT transaction_id) AS DECIMAL(10, 2)) AS avg_ticket
FROM ${medallion_catalog}.${silver_schema}.transactions
GROUP BY ALL;
