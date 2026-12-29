-- Silver: typed, validated seller usage events (synthetic). Invalid rows go to silver.quarantine_usage_history.
-- account_id is legitimately null for genie_question events; a non-null account_id must exist in silver.accounts.
-- seller_id is legitimately null for persona ENABLEMENT_LEADER (enablement leaders asking Genie); otherwise it must exist in silver.sellers.
CREATE TEMPORARY VIEW usage_history_validated AS
SELECT
  trim(u.event_id) AS event_id,
  try_cast(u.event_ts AS TIMESTAMP) AS event_ts,
  s.seller_id AS seller_id,
  lower(trim(u.user_email)) AS user_email,
  upper(trim(u.persona)) AS persona,
  lower(trim(u.event_type)) AS event_type,
  CASE
    WHEN nullif(trim(u.account_id), '') IS NULL THEN NULL
    WHEN a.account_id IS NOT NULL THEN a.account_id
    ELSE concat('UNKNOWN:', trim(u.account_id))
  END AS account_id,
  nullif(trim(u.play_id), '') AS play_id,
  nullif(trim(u.question_text), '') AS question_text,
  try_cast(u.latency_ms AS INT) AS latency_ms,
  coalesce(lower(trim(u.is_synthetic)) = 'true', false) AS is_synthetic,
  u._source_file,
  u._ingested_at,
  trim(u.seller_id) AS raw_seller_id,
  nullif(concat_ws('; ',
    CASE WHEN s.seller_id IS NULL AND NOT (nullif(trim(u.seller_id), '') IS NULL AND upper(trim(u.persona)) = 'ENABLEMENT_LEADER') THEN 'invalid or unknown seller_id' END,
    CASE WHEN nullif(trim(u.account_id), '') IS NOT NULL AND a.account_id IS NULL THEN 'unknown account_id' END,
    CASE WHEN try_cast(u.event_ts AS TIMESTAMP) IS NULL THEN 'event_ts is null' END,
    CASE WHEN NOT coalesce(lower(trim(u.event_type)) IN ('brief_generated', 'nba_accepted', 'nba_edited', 'nba_rejected', 'genie_question'), false) THEN 'invalid event_type' END
  ), '') AS _quarantine_reason
FROM bronze.usage_history u
LEFT JOIN silver.sellers s ON trim(u.seller_id) = s.seller_id
LEFT JOIN silver.accounts a ON trim(u.account_id) = a.account_id;

CREATE OR REFRESH MATERIALIZED VIEW silver.usage_history (
  event_id COMMENT 'Usage event identifier (EVT-nnnnnn). Primary key.',
  event_ts COMMENT 'Event timestamp.',
  seller_id COMMENT 'Seller who generated the event; exists in silver.sellers. Null for ENABLEMENT_LEADER events.',
  user_email COMMENT 'Seller email, lower case. Sensitive: export only as sha2 hash or <seller_email>.',
  persona COMMENT 'User persona: AE, SC or ENABLEMENT_LEADER.',
  event_type COMMENT 'brief_generated, nba_accepted, nba_edited, nba_rejected or genie_question.',
  account_id COMMENT 'Related account (exists in silver.accounts); null for genie_question events.',
  play_id COMMENT 'Solution play referenced by the event, if any.',
  question_text COMMENT 'Genie question text for genie_question events.',
  latency_ms COMMENT 'Response latency in milliseconds.',
  is_synthetic COMMENT 'Always true: synthetic demo data, never real usage.',
  _source_file COMMENT 'Landing file path the row came from.',
  _ingested_at COMMENT 'Time the row was ingested by the pipeline.',
  CONSTRAINT valid_seller_id EXPECT (seller_id IS NOT NULL OR persona = 'ENABLEMENT_LEADER') ON VIOLATION DROP ROW,
  CONSTRAINT valid_account_id EXPECT (account_id IS NULL OR account_id RLIKE '^ACC-[0-9]{3}$') ON VIOLATION DROP ROW,
  CONSTRAINT event_ts_not_null EXPECT (event_ts IS NOT NULL) ON VIOLATION DROP ROW,
  CONSTRAINT valid_event_type EXPECT (event_type IN ('brief_generated', 'nba_accepted', 'nba_edited', 'nba_rejected', 'genie_question')) ON VIOLATION DROP ROW
)
COMMENT 'Silver: one row per valid synthetic seller usage event (90 days). Used for enablement metrics in later phases, not for account_360. Rows failing validation are in silver.quarantine_usage_history.'
AS SELECT * EXCEPT (raw_seller_id, _quarantine_reason)
FROM usage_history_validated;
