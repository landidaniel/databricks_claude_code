-- Silver: sales transactions, typed, with derived date columns and enriched
-- with franchise and customer attributes. cardNumber (PII) is intentionally
-- not carried into silver.
CREATE OR REFRESH MATERIALIZED VIEW ${medallion_catalog}.${silver_schema}.transactions (
  CONSTRAINT valid_transaction_id EXPECT (transaction_id IS NOT NULL)          ON VIOLATION DROP ROW,
  CONSTRAINT valid_timestamp      EXPECT (transaction_ts IS NOT NULL)          ON VIOLATION DROP ROW,
  CONSTRAINT positive_quantity    EXPECT (quantity > 0)                        ON VIOLATION DROP ROW,
  CONSTRAINT non_negative_price   EXPECT (unit_price >= 0 AND total_price >= 0) ON VIOLATION DROP ROW,
  CONSTRAINT consistent_total     EXPECT (total_price = quantity * unit_price),
  CONSTRAINT known_franchise      EXPECT (franchise_name IS NOT NULL),
  CONSTRAINT known_customer       EXPECT (customer_name IS NOT NULL),
  CONSTRAINT known_payment_method EXPECT (payment_method IN ('visa', 'mastercard', 'amex'))
)
COMMENT "Sales transactions enriched with franchise and customer; one row per transaction."
TBLPROPERTIES ('quality' = 'silver')
AS SELECT
  CAST(t.transactionID AS BIGINT)                   AS transaction_id,
  CAST(t.dateTime AS TIMESTAMP)                     AS transaction_ts,
  CAST(t.dateTime AS DATE)                          AS transaction_date,
  CAST(date_trunc('MONTH', t.dateTime) AS DATE)     AS transaction_month,
  day(t.dateTime)                                   AS day_of_month,
  date_format(t.dateTime, 'EEEE')                   AS day_of_week,
  hour(t.dateTime)                                  AS hour_of_day,
  trim(t.product)                                   AS product,
  CAST(t.quantity AS INT)                           AS quantity,
  CAST(t.unitPrice AS DECIMAL(10, 2))               AS unit_price,
  CAST(t.totalPrice AS DECIMAL(10, 2))              AS total_price,
  lower(trim(t.paymentMethod))                      AS payment_method,
  CAST(t.franchiseID AS BIGINT)                     AS franchise_id,
  f.franchise_name,
  f.franchise_label,
  f.city                                            AS franchise_city,
  f.country                                         AS franchise_country,
  f.country_code                                    AS franchise_country_code,
  f.size                                            AS franchise_size,
  CAST(t.customerID AS BIGINT)                      AS customer_id,
  c.full_name                                       AS customer_name,
  c.city                                            AS customer_city,
  c.country                                         AS customer_country,
  c.country_code                                    AS customer_country_code,
  t._ingested_at
FROM ${medallion_catalog}.${bronze_schema}.transactions t
LEFT JOIN ${medallion_catalog}.${silver_schema}.franchises f
  ON CAST(t.franchiseID AS BIGINT) = f.franchise_id
LEFT JOIN ${medallion_catalog}.${silver_schema}.customers c
  ON CAST(t.customerID AS BIGINT) = c.customer_id;
