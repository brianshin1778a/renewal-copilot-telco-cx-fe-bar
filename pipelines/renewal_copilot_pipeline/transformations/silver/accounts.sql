-- Silver: typed, validated accounts. Invalid rows are dropped here and routed to silver.quarantine_accounts.
-- Validation pattern used by every silver table: the *_validated temporary view types the columns, nulls out
-- account/seller ids that fail the check, and records _quarantine_reason; the published table enforces
-- the same rules as DROP ROW expectations so violations appear in the pipeline event log.
CREATE TEMPORARY VIEW accounts_validated AS
SELECT
  CASE WHEN trim(b.account_id) RLIKE '^ACC-[0-9]{3}$' THEN trim(b.account_id) END AS account_id,
  trim(b.account_id) AS raw_account_id,
  trim(b.account_name) AS account_name,
  trim(b.country) AS country,
  lower(trim(b.industry_segment)) AS industry_segment,
  trim(b.region) AS region,
  s.seller_id AS owner_seller_id,
  lower(trim(b.designed_risk_profile)) AS designed_risk_profile,
  try_cast(b.agent_assist_adoption_pct AS DOUBLE) AS agent_assist_adoption_pct,
  try_cast(b.ivr_containment_pct AS DOUBLE) AS ivr_containment_pct,
  lower(trim(b.ivr_containment_trend)) AS ivr_containment_trend,
  b._source_file,
  b._ingested_at,
  nullif(concat_ws('; ',
    CASE WHEN NOT coalesce(trim(b.account_id) RLIKE '^ACC-[0-9]{3}$', false) THEN 'invalid account_id' END,
    CASE WHEN s.seller_id IS NULL THEN 'unknown owner_seller_id' END
  ), '') AS _quarantine_reason
FROM bronze.accounts b
LEFT JOIN silver.sellers s ON trim(b.owner_seller_id) = s.seller_id;

CREATE OR REFRESH MATERIALIZED VIEW silver.accounts (
  account_id COMMENT 'Account identifier (ACC-nnn). Primary key.',
  account_name COMMENT 'Fictional telecom customer name.',
  country COMMENT 'Customer country.',
  industry_segment COMMENT 'Telecom segment, lower case.',
  region COMMENT 'Sales region.',
  owner_seller_id COMMENT 'Owning seller id; validated against silver.sellers.',
  designed_risk_profile COMMENT 'Synthetic design label (high/medium/low/insufficient). Ground truth for evaluation only; do not use as a risk-score input.',
  agent_assist_adoption_pct COMMENT 'Agent Assist adoption percent (0-100). Product usage KPI.',
  ivr_containment_pct COMMENT 'IVR containment percent (0-100). Product usage KPI.',
  ivr_containment_trend COMMENT 'IVR containment trend label (improving/flat/declining).',
  _source_file COMMENT 'Landing file path the row came from.',
  _ingested_at COMMENT 'Time the row was ingested by the pipeline.',
  CONSTRAINT valid_account_id EXPECT (account_id IS NOT NULL) ON VIOLATION DROP ROW,
  CONSTRAINT valid_owner_seller_id EXPECT (owner_seller_id IS NOT NULL) ON VIOLATION DROP ROW
)
COMMENT 'Silver: one row per valid customer account with typed product-usage KPIs. Rows failing validation are in silver.quarantine_accounts.'
AS SELECT * EXCEPT (raw_account_id, _quarantine_reason)
FROM accounts_validated;
