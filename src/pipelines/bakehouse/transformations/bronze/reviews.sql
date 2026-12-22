-- Bronze: raw ingestion of samples.bakehouse.media_customer_reviews (read-only source).
-- Source columns are kept as-is; only ingestion metadata is appended.
CREATE OR REFRESH MATERIALIZED VIEW ${medallion_catalog}.${bronze_schema}.reviews
COMMENT "Raw customer reviews (free text), ingested 1:1 from samples.bakehouse.media_customer_reviews."
TBLPROPERTIES ('quality' = 'bronze')
AS SELECT
  *,
  current_timestamp() AS _ingested_at,
  'samples.bakehouse.media_customer_reviews' AS _source_table
FROM samples.bakehouse.media_customer_reviews;
