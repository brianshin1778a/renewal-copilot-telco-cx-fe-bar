-- Silver: typed, validated renewals (one row per contract).
-- Spec expectations: valid account_id (exists in silver.accounts), renewal_end_date not null, arr_usd > 0.
-- Invalid rows go to silver.quarantine_renewals.
CREATE TEMPORARY VIEW renewals_validated AS
SELECT
  a.account_id AS account_id,
  trim(r.account_id) AS raw_account_id,
  try_cast(r.contract_start_date AS DATE) AS contract_start_date,
  try_cast(r.contract_end_date AS DATE) AS renewal_end_date,
  try_cast(r.term_years AS INT) AS term_years,
  try_cast(r.arr_usd AS DECIMAL(14,2)) AS arr_usd,
  try_cast(r.seats AS INT) AS seats,
  try_cast(r.proposed_uplift_pct AS DECIMAL(6,2)) AS proposed_uplift_pct,
  coalesce(lower(trim(r.competitor_in_play)) = 'true', false) AS competitor_in_play,
  nullif(trim(r.competitor_name), '') AS competitor_name,
  try_cast(r.competitor_price_delta_pct AS DECIMAL(6,2)) AS competitor_price_delta_pct,
  r._source_file,
  r._ingested_at,
  nullif(concat_ws('; ',
    CASE WHEN a.account_id IS NULL THEN 'invalid or unknown account_id' END,
    CASE WHEN try_cast(r.contract_end_date AS DATE) IS NULL THEN 'renewal_end_date is null' END,
    CASE WHEN NOT coalesce(try_cast(r.arr_usd AS DECIMAL(14,2)) > 0, false) THEN 'arr_usd not > 0' END
  ), '') AS _quarantine_reason
FROM bronze.renewals r
LEFT JOIN silver.accounts a ON trim(r.account_id) = a.account_id;

CREATE OR REFRESH MATERIALIZED VIEW silver.renewals (
  account_id COMMENT 'Account identifier; exists in silver.accounts. One contract per account.',
  contract_start_date COMMENT 'Current contract start date.',
  renewal_end_date COMMENT 'Current contract end date, i.e. the renewal date (source column contract_end_date).',
  term_years COMMENT 'Current contract term in years (2-3).',
  arr_usd COMMENT 'Current annual recurring revenue in USD.',
  seats COMMENT 'Licensed agent seats.',
  proposed_uplift_pct COMMENT 'Proposed renewal price uplift in percent (5.00 = +5%).',
  competitor_in_play COMMENT 'True when a competitor is actively quoting.',
  competitor_name COMMENT 'Competitor name when in play, else null.',
  competitor_price_delta_pct COMMENT 'Competitor quote vs current ARR in percent (-18.00 = 18% lower).',
  _source_file COMMENT 'Landing file path the row came from.',
  _ingested_at COMMENT 'Time the row was ingested by the pipeline.',
  CONSTRAINT valid_account_id EXPECT (account_id IS NOT NULL) ON VIOLATION DROP ROW,
  CONSTRAINT renewal_end_date_not_null EXPECT (renewal_end_date IS NOT NULL) ON VIOLATION DROP ROW,
  CONSTRAINT arr_usd_positive EXPECT (arr_usd > 0) ON VIOLATION DROP ROW
)
COMMENT 'Silver: one row per valid renewal contract with typed commercial terms. Rows failing validation are in silver.quarantine_renewals.'
AS SELECT * EXCEPT (raw_account_id, _quarantine_reason)
FROM renewals_validated;
