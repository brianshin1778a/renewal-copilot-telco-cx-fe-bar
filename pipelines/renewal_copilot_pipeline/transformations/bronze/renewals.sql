-- Bronze: raw renewals.csv from the landing volume via Auto Loader.
CREATE OR REFRESH STREAMING TABLE bronze.renewals (
  account_id STRING COMMENT 'Account identifier as landed.',
  contract_start_date STRING COMMENT 'Contract start date, as text (yyyy-MM-dd).',
  contract_end_date STRING COMMENT 'Contract end / renewal date, as text (yyyy-MM-dd); may be empty in bad rows.',
  term_years STRING COMMENT 'Contract term in years, as text.',
  arr_usd STRING COMMENT 'Annual recurring revenue in USD, as text.',
  seats STRING COMMENT 'Licensed agent seats, as text.',
  proposed_uplift_pct STRING COMMENT 'Proposed renewal price uplift percent, as text (5.0 = +5%).',
  competitor_in_play STRING COMMENT 'Whether a competitor is in play (True/False), as text.',
  competitor_name STRING COMMENT 'Competitor name when in play.',
  competitor_price_delta_pct STRING COMMENT 'Competitor price vs current ARR in percent, as text (-18.0 = 18% lower).',
  _rescued_data STRING COMMENT 'Auto Loader rescued data (values that did not fit the inferred schema).',
  _source_file STRING COMMENT 'Landing file path the row came from (_metadata.file_path).',
  _ingested_at TIMESTAMP COMMENT 'Time the row was ingested by the pipeline.'
)
COMMENT 'Bronze: raw renewals.csv rows (one per contract) ingested with Auto Loader. Includes intentionally invalid rows; source of silver.renewals and silver.quarantine_renewals.'
AS SELECT
  account_id, contract_start_date, contract_end_date, term_years, arr_usd, seats,
  proposed_uplift_pct, competitor_in_play, competitor_name, competitor_price_delta_pct,
  _rescued_data,
  _metadata.file_path AS _source_file,
  current_timestamp() AS _ingested_at
FROM STREAM read_files(
  :landing_path,
  format => 'csv',
  header => true,
  inferColumnTypes => false,
  pathGlobFilter => 'renewals.csv'
);
