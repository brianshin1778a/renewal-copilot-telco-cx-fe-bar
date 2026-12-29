-- Silver: typed, validated sellers (AEs and SCs). Invalid rows go to silver.quarantine_sellers.
CREATE TEMPORARY VIEW sellers_validated AS
SELECT
  CASE WHEN trim(seller_id) RLIKE '^SLR-[0-9]{3}$' THEN trim(seller_id) END AS seller_id,
  trim(seller_id) AS raw_seller_id,
  trim(seller_name) AS seller_name,
  upper(trim(role)) AS role,
  lower(trim(email)) AS email,
  trim(region) AS region,
  _source_file,
  _ingested_at,
  nullif(concat_ws('; ',
    CASE WHEN NOT coalesce(trim(seller_id) RLIKE '^SLR-[0-9]{3}$', false) THEN 'invalid seller_id' END,
    CASE WHEN NOT coalesce(email LIKE '%_@_%', false) THEN 'invalid email' END
  ), '') AS _quarantine_reason
FROM bronze.sellers;

CREATE OR REFRESH MATERIALIZED VIEW silver.sellers (
  seller_id COMMENT 'Seller identifier (SLR-nnn). Primary key.',
  seller_name COMMENT 'Fictional seller display name.',
  role COMMENT 'Seller role: AE (account executive) or SC (solutions consultant).',
  email COMMENT 'Seller login email, lower case. Sensitive: export only as sha2 hash or <seller_email>.',
  region COMMENT 'Seller region.',
  _source_file COMMENT 'Landing file path the row came from.',
  _ingested_at COMMENT 'Time the row was ingested by the pipeline.',
  CONSTRAINT valid_seller_id EXPECT (seller_id IS NOT NULL) ON VIOLATION DROP ROW,
  CONSTRAINT valid_email EXPECT (email LIKE '%_@_%') ON VIOLATION DROP ROW
)
COMMENT 'Silver: one row per valid seller. Contains emails (sensitive). Rows failing validation are in silver.quarantine_sellers.'
AS SELECT * EXCEPT (raw_seller_id, _quarantine_reason)
FROM sellers_validated;
