-- Silver: validated solution plays (reference data). Invalid rows go to silver.quarantine_plays.
CREATE TEMPORARY VIEW plays_validated AS
SELECT
  nullif(trim(play_id), '') AS play_id,
  trim(name) AS play_name,
  trim(persona) AS persona,
  trim(customer_outcome) AS customer_outcome,
  trim(value_hypothesis) AS value_hypothesis,
  upper(trim(trigger_logic)) AS trigger_logic,
  trigger_signals,
  discovery_questions,
  proof_kpis,
  trim(competitive_counter) AS competitive_counter,
  trim(recommended_next_action) AS recommended_next_action,
  _source_file,
  _ingested_at,
  nullif(concat_ws('; ',
    CASE WHEN nullif(trim(play_id), '') IS NULL THEN 'play_id is null' END,
    CASE WHEN coalesce(size(trigger_signals), 0) = 0 THEN 'no trigger_signals' END
  ), '') AS _quarantine_reason
FROM bronze.plays;

CREATE OR REFRESH MATERIALIZED VIEW silver.plays (
  play_id COMMENT 'Solution play identifier. Primary key.',
  play_name COMMENT 'Solution play name.',
  persona COMMENT 'Customer persona the play is aimed at.',
  customer_outcome COMMENT 'Customer outcome the play targets (resolution or cost to serve).',
  value_hypothesis COMMENT 'Value hypothesis of the play.',
  trigger_logic COMMENT 'How trigger_signals combine (e.g. ANY / ALL), upper case.',
  trigger_signals COMMENT 'Signals that trigger the play: signal name, operator, threshold value and source table.',
  discovery_questions COMMENT 'Suggested discovery questions for the meeting.',
  proof_kpis COMMENT 'KPIs that prove the value of the play.',
  competitive_counter COMMENT 'Talk track to counter a competitor.',
  recommended_next_action COMMENT 'Recommended next best action text.',
  _source_file COMMENT 'Landing file path the row came from.',
  _ingested_at COMMENT 'Time the row was ingested by the pipeline.',
  CONSTRAINT play_id_not_null EXPECT (play_id IS NOT NULL) ON VIOLATION DROP ROW,
  CONSTRAINT has_trigger_signals EXPECT (coalesce(size(trigger_signals), 0) > 0) ON VIOLATION DROP ROW
)
COMMENT 'Silver: one row per solution play (5 plays) with trigger signals used by the rules-based play matcher. Rows failing validation are in silver.quarantine_plays.'
AS SELECT * EXCEPT (_quarantine_reason)
FROM plays_validated;
