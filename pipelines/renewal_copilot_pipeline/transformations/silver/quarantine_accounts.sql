-- Silver quarantine: account rows that failed silver.accounts validation, with the reason.
CREATE OR REFRESH MATERIALIZED VIEW silver.quarantine_accounts (
  account_id COMMENT 'Account identifier exactly as landed (may be invalid).',
  account_name COMMENT 'Customer name as landed.',
  owner_seller_id COMMENT 'Owner seller id if it matched silver.sellers, else null.',
  _quarantine_reason COMMENT 'Semicolon-separated list of failed validation rules.',
  _source_file COMMENT 'Landing file path the row came from.',
  _ingested_at COMMENT 'Time the row was ingested by the pipeline.'
)
COMMENT 'Silver quarantine: invalid rows from bronze.accounts (failed valid_account_id or valid_owner_seller_id).'
AS SELECT raw_account_id AS account_id, account_name, owner_seller_id, _quarantine_reason, _source_file, _ingested_at
FROM accounts_validated
WHERE _quarantine_reason IS NOT NULL;
