-- Bronze: raw ingestion of samples.bakehouse.sales_transactions (read-only source).
-- Source columns are kept as-is; only ingestion metadata is appended.
CREATE OR REFRESH MATERIALIZED VIEW ${medallion_catalog}.${bronze_schema}.transactions
COMMENT "Raw sales transactions, ingested 1:1 from samples.bakehouse.sales_transactions."
TBLPROPERTIES ('quality' = 'bronze')
AS SELECT
  *,
  current_timestamp() AS _ingested_at,
  'samples.bakehouse.sales_transactions' AS _source_table
FROM samples.bakehouse.sales_transactions;
