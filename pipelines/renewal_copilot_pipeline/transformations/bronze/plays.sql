-- Bronze: raw plays.json (a JSON array of the 5 solution plays) via Auto Loader.
CREATE OR REFRESH STREAMING TABLE bronze.plays (
  competitive_counter STRING COMMENT 'Talk track to counter a competitor.',
  customer_outcome STRING COMMENT 'Customer outcome the play targets.',
  discovery_questions ARRAY<STRING> COMMENT 'Suggested discovery questions.',
  name STRING COMMENT 'Play name.',
  persona STRING COMMENT 'Customer persona the play is aimed at.',
  play_id STRING COMMENT 'Play identifier.',
  proof_kpis ARRAY<STRING> COMMENT 'KPIs that prove the play value.',
  recommended_next_action STRING COMMENT 'Recommended next best action text.',
  trigger_logic STRING COMMENT 'How trigger_signals combine (e.g. ANY / ALL).',
  trigger_signals ARRAY<STRUCT<op: STRING, signal: STRING, source: STRING, value: STRING>> COMMENT 'Signals that trigger the play (signal, operator, threshold, source).',
  value_hypothesis STRING COMMENT 'Value hypothesis of the play.',
  _rescued_data STRING COMMENT 'Auto Loader rescued data (values that did not fit the inferred schema).',
  _source_file STRING COMMENT 'Landing file path the row came from (_metadata.file_path).',
  _ingested_at TIMESTAMP COMMENT 'Time the row was ingested by the pipeline.'
)
COMMENT 'Bronze: raw solution plays from plays.json (one row per play) ingested with Auto Loader. Source of silver.plays.'
AS SELECT
  competitive_counter, customer_outcome, discovery_questions, name, persona, play_id,
  proof_kpis, recommended_next_action, trigger_logic, trigger_signals, value_hypothesis,
  _rescued_data,
  _metadata.file_path AS _source_file,
  current_timestamp() AS _ingested_at
FROM STREAM read_files(
  :landing_path,
  format => 'json',
  multiLine => true,
  pathGlobFilter => 'plays.json'
);
