-- Gold: customer ranking by revenue (all customers, ranked; filter rank in BI).
CREATE OR REFRESH MATERIALIZED VIEW ${medallion_catalog}.${gold_schema}.top_customers
COMMENT "Customers ranked by revenue, with favorite product and most-visited franchise."
TBLPROPERTIES ('quality' = 'gold')
AS
WITH by_customer AS (
  SELECT
    customer_id,
    customer_name,
    customer_city,
    customer_country,
    COUNT(DISTINCT transaction_id) AS orders,
    SUM(quantity)                  AS units,
    SUM(total_price)               AS revenue,
    COUNT(DISTINCT franchise_id)   AS franchises_visited,
    MIN(transaction_ts)            AS first_purchase_ts,
    MAX(transaction_ts)            AS last_purchase_ts
  FROM ${medallion_catalog}.${silver_schema}.transactions
  GROUP BY ALL
),
fav_product AS (
  SELECT customer_id, product AS favorite_product, SUM(quantity) AS product_units
  FROM ${medallion_catalog}.${silver_schema}.transactions
  GROUP BY customer_id, product
  QUALIFY ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY product_units DESC, product) = 1
),
fav_franchise AS (
  SELECT customer_id, franchise_label AS favorite_franchise, COUNT(*) AS franchise_visits
  FROM ${medallion_catalog}.${silver_schema}.transactions
  GROUP BY customer_id, franchise_label
  QUALIFY ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY franchise_visits DESC, franchise_label) = 1
)
SELECT
  RANK() OVER (ORDER BY c.revenue DESC)                     AS revenue_rank,
  c.customer_id,
  c.customer_name,
  c.customer_city,
  c.customer_country,
  c.orders,
  c.units,
  c.revenue,
  CAST(c.revenue / c.orders AS DECIMAL(10, 2))              AS avg_ticket,
  c.franchises_visited,
  p.favorite_product,
  f.favorite_franchise,
  c.first_purchase_ts,
  c.last_purchase_ts
FROM by_customer c
LEFT JOIN fav_product p   ON c.customer_id = p.customer_id
LEFT JOIN fav_franchise f ON c.customer_id = f.customer_id;
