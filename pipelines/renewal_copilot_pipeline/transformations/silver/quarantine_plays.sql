-- Silver quarantine: plays that failed silver.plays validation, with the reason.
CREATE OR REFRESH MATERIALIZED VIEW silver.quarantine_plays (
  play_id COMMENT 'Play identifier as landed (may be null).',
  play_name COMMENT 'Play name as landed.',
  _quarantine_reason COMMENT 'Semicolon-separated list of failed validation rules.',
  _source_file COMMENT 'Landing file path the row came from.',
  _ingested_at COMMENT 'Time the row was ingested by the pipeline.'
)
COMMENT 'Silver quarantine: invalid rows from bronze.plays (failed play_id_not_null or has_trigger_signals).'
AS SELECT play_id, play_name, _quarantine_reason, _source_file, _ingested_at
FROM plays_validated
WHERE _quarantine_reason IS NOT NULL;
