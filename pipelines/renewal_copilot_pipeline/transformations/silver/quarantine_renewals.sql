-- Silver quarantine: renewal rows that failed silver.renewals validation, with the reason.
CREATE OR REFRESH MATERIALIZED VIEW silver.quarantine_renewals (
  account_id COMMENT 'Account identifier exactly as landed (may be unknown).',
  contract_start_date COMMENT 'Contract start date, typed (null if unparseable).',
  renewal_end_date COMMENT 'Contract end date, typed (null if missing or unparseable).',
  arr_usd COMMENT 'ARR in USD, typed (null if unparseable).',
  seats COMMENT 'Seats, typed.',
  _quarantine_reason COMMENT 'Semicolon-separated list of failed validation rules.',
  _source_file COMMENT 'Landing file path the row came from.',
  _ingested_at COMMENT 'Time the row was ingested by the pipeline.'
)
COMMENT 'Silver quarantine: invalid rows from bronze.renewals (failed valid_account_id, renewal_end_date_not_null or arr_usd_positive).'
AS SELECT raw_account_id AS account_id, contract_start_date, renewal_end_date, arr_usd, seats,
  _quarantine_reason, _source_file, _ingested_at
FROM renewals_validated
WHERE _quarantine_reason IS NOT NULL;
