-- Gold: review sentiment per franchise.
-- net_sentiment_score = (positive - negative) / reviews, in [-1, 1].
CREATE OR REFRESH MATERIALIZED VIEW ${medallion_catalog}.${gold_schema}.sentiment_by_franchise
COMMENT "Review counts by sentiment and net sentiment score per franchise."
TBLPROPERTIES ('quality' = 'gold')
AS
WITH r AS (
  SELECT
    franchise_id,
    COUNT(*)                                          AS reviews,
    COUNT_IF(sentiment = 'positive')                  AS positive_reviews,
    COUNT_IF(sentiment = 'negative')                  AS negative_reviews,
    COUNT_IF(sentiment = 'neutral')                   AS neutral_reviews,
    COUNT_IF(sentiment = 'mixed')                     AS mixed_reviews,
    MAX(review_date)                                  AS last_review_date
  FROM ${medallion_catalog}.${silver_schema}.reviews_sentiment
  GROUP BY franchise_id
)
SELECT
  f.franchise_id,
  f.franchise_name,
  f.franchise_label,
  f.city,
  f.country,
  f.latitude,
  f.longitude,
  COALESCE(r.reviews, 0)           AS reviews,
  COALESCE(r.positive_reviews, 0)  AS positive_reviews,
  COALESCE(r.negative_reviews, 0)  AS negative_reviews,
  COALESCE(r.neutral_reviews, 0)   AS neutral_reviews,
  COALESCE(r.mixed_reviews, 0)     AS mixed_reviews,
  CAST(r.positive_reviews / NULLIF(r.reviews, 0) AS DECIMAL(5, 4)) AS pct_positive,
  CAST(r.negative_reviews / NULLIF(r.reviews, 0) AS DECIMAL(5, 4)) AS pct_negative,
  CAST((r.positive_reviews - r.negative_reviews) / NULLIF(r.reviews, 0) AS DECIMAL(5, 4)) AS net_sentiment_score,
  r.last_review_date
FROM ${medallion_catalog}.${silver_schema}.franchises f
LEFT JOIN r ON f.franchise_id = r.franchise_id;
