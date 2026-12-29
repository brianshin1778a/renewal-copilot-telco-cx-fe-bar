-- Silver quarantine: usage events that failed silver.usage_history validation, with the reason.
CREATE OR REFRESH MATERIALIZED VIEW silver.quarantine_usage_history (
  event_id COMMENT 'Usage event identifier as landed.',
  event_ts COMMENT 'Event timestamp, typed.',
  seller_id COMMENT 'Seller identifier exactly as landed.',
  event_type COMMENT 'Event type as landed, lower case.',
  account_id COMMENT 'Account id (UNKNOWN:<id> when it did not match silver.accounts).',
  _quarantine_reason COMMENT 'Semicolon-separated list of failed validation rules.',
  _source_file COMMENT 'Landing file path the row came from.',
  _ingested_at COMMENT 'Time the row was ingested by the pipeline.'
)
COMMENT 'Silver quarantine: invalid rows from bronze.usage_history. Email column intentionally omitted.'
AS SELECT event_id, event_ts, raw_seller_id AS seller_id, event_type, account_id,
  _quarantine_reason, _source_file, _ingested_at
FROM usage_history_validated
WHERE _quarantine_reason IS NOT NULL;
