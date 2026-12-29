-- Silver quarantine: complaint rows that failed silver.complaints validation, with the reason.
CREATE OR REFRESH MATERIALIZED VIEW silver.quarantine_complaints (
  complaint_id COMMENT 'Complaint identifier as landed.',
  account_id COMMENT 'Account identifier exactly as landed (null when blank).',
  created_at COMMENT 'Complaint creation timestamp, typed.',
  category COMMENT 'Complaint category as landed, lower case.',
  _quarantine_reason COMMENT 'Semicolon-separated list of failed validation rules.',
  _source_file COMMENT 'Landing file path the row came from.',
  _ingested_at COMMENT 'Time the row was ingested by the pipeline.'
)
COMMENT 'Silver quarantine: invalid rows from bronze.complaints (failed valid_account_id, created_at_not_null or valid_category).'
AS SELECT complaint_id, raw_account_id AS account_id, created_at, category,
  _quarantine_reason, _source_file, _ingested_at
FROM complaints_validated
WHERE _quarantine_reason IS NOT NULL;
