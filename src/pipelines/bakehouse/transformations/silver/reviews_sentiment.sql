-- Silver: customer reviews scored with ai_analyze_sentiment
-- (returns positive / negative / neutral / mixed).
CREATE OR REFRESH MATERIALIZED VIEW ${medallion_catalog}.${silver_schema}.reviews_sentiment (
  CONSTRAINT valid_review_id   EXPECT (review_id IS NOT NULL)                        ON VIOLATION DROP ROW,
  CONSTRAINT non_empty_review  EXPECT (review_text IS NOT NULL AND review_text <> '') ON VIOLATION DROP ROW,
  CONSTRAINT known_franchise   EXPECT (franchise_name IS NOT NULL),
  CONSTRAINT scored_sentiment  EXPECT (sentiment IN ('positive', 'negative', 'neutral', 'mixed'))
)
COMMENT "Customer reviews with AI sentiment (ai_analyze_sentiment), linked to franchise."
TBLPROPERTIES ('quality' = 'silver')
AS
WITH reviews AS (
  SELECT
    CAST(new_id AS BIGINT)        AS review_id,
    CAST(franchiseID AS BIGINT)   AS franchise_id,
    CAST(review_date AS TIMESTAMP) AS review_ts,
    CAST(review_date AS DATE)     AS review_date,
    trim(review)                  AS review_text,
    _ingested_at
  FROM ${medallion_catalog}.${bronze_schema}.reviews
)
SELECT
  r.review_id,
  r.franchise_id,
  f.franchise_name,
  f.franchise_label,
  f.city                              AS franchise_city,
  f.country                           AS franchise_country,
  r.review_ts,
  r.review_date,
  r.review_text,
  length(r.review_text)               AS review_length,
  ai_analyze_sentiment(r.review_text) AS sentiment,
  r._ingested_at
FROM reviews r
LEFT JOIN ${medallion_catalog}.${silver_schema}.franchises f
  ON r.franchise_id = f.franchise_id;
