-- Silver quarantine: seller rows that failed silver.sellers validation, with the reason.
CREATE OR REFRESH MATERIALIZED VIEW silver.quarantine_sellers (
  seller_id COMMENT 'Seller identifier exactly as landed (may be invalid).',
  seller_name COMMENT 'Seller name as landed.',
  role COMMENT 'Seller role as landed, upper case.',
  _quarantine_reason COMMENT 'Semicolon-separated list of failed validation rules.',
  _source_file COMMENT 'Landing file path the row came from.',
  _ingested_at COMMENT 'Time the row was ingested by the pipeline.'
)
COMMENT 'Silver quarantine: invalid rows from bronze.sellers (failed valid_seller_id or valid_email). Email column intentionally omitted.'
AS SELECT raw_seller_id AS seller_id, seller_name, role, _quarantine_reason, _source_file, _ingested_at
FROM sellers_validated
WHERE _quarantine_reason IS NOT NULL;
