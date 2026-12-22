-- Bronze: raw ingestion of samples.bakehouse.sales_franchises (read-only source).
-- Source columns are kept as-is; only ingestion metadata is appended.
CREATE OR REFRESH MATERIALIZED VIEW ${medallion_catalog}.${bronze_schema}.franchises
COMMENT "Raw franchise master data, ingested 1:1 from samples.bakehouse.sales_franchises."
TBLPROPERTIES ('quality' = 'bronze')
AS SELECT
  *,
  current_timestamp() AS _ingested_at,
  'samples.bakehouse.sales_franchises' AS _source_table
FROM samples.bakehouse.sales_franchises;
