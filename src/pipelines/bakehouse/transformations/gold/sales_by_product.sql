-- Gold: product mix.
CREATE OR REFRESH MATERIALIZED VIEW ${medallion_catalog}.${gold_schema}.sales_by_product
COMMENT "Revenue, orders, units and revenue share per product."
TBLPROPERTIES ('quality' = 'gold')
AS SELECT
  product,
  COUNT(DISTINCT transaction_id)                                    AS orders,
  SUM(quantity)                                                     AS units,
  SUM(total_price)                                                  AS revenue,
  CAST(SUM(total_price) / SUM(quantity) AS DECIMAL(10, 2))          AS avg_unit_price,
  CAST(SUM(total_price) / COUNT(DISTINCT transaction_id) AS DECIMAL(10, 2)) AS avg_ticket,
  COUNT(DISTINCT franchise_id)                                      AS franchises_selling,
  CAST(SUM(total_price) / SUM(SUM(total_price)) OVER () AS DECIMAL(7, 4)) AS revenue_share,
  RANK() OVER (ORDER BY SUM(total_price) DESC)                      AS revenue_rank
FROM ${medallion_catalog}.${silver_schema}.transactions
GROUP BY product;
