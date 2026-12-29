-- Silver quarantine: transcripts that failed silver.transcripts validation, with the reason.
CREATE OR REFRESH MATERIALIZED VIEW silver.quarantine_transcripts (
  transcript_id COMMENT 'Transcript identifier parsed from the header (may be null).',
  account_id COMMENT 'Account identifier exactly as parsed (may be unknown).',
  call_date COMMENT 'Call date parsed from the header (may be null).',
  _quarantine_reason COMMENT 'Semicolon-separated list of failed validation rules.',
  _source_file COMMENT 'Landing file path the row came from.',
  _ingested_at COMMENT 'Time the row was ingested by the pipeline.'
)
COMMENT 'Silver quarantine: invalid rows from bronze.transcripts (failed transcript_id_not_null, valid_account_id, call_date_not_null or non_empty_body).'
AS SELECT transcript_id, raw_account_id AS account_id, call_date,
  _quarantine_reason, _source_file, _ingested_at
FROM transcripts_validated
WHERE _quarantine_reason IS NOT NULL;
