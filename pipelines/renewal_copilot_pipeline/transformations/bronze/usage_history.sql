-- Bronze: raw usage_history.csv (synthetic seller usage events) via Auto Loader.
CREATE OR REFRESH STREAMING TABLE bronze.usage_history (
  event_id STRING COMMENT 'Usage event identifier (EVT-nnnnnn).',
  event_ts STRING COMMENT 'Event timestamp, as text.',
  seller_id STRING COMMENT 'Seller who generated the event.',
  user_email STRING COMMENT 'Seller email; sensitive, never export unredacted.',
  persona STRING COMMENT 'Seller persona (AE or SC).',
  event_type STRING COMMENT 'Event type (brief_generated, nba_accepted, nba_edited, nba_rejected, genie_question).',
  account_id STRING COMMENT 'Account the event relates to; empty for genie_question events.',
  play_id STRING COMMENT 'Solution play referenced by the event, if any.',
  question_text STRING COMMENT 'Genie question text for genie_question events.',
  latency_ms STRING COMMENT 'Response latency in milliseconds, as text.',
  is_synthetic STRING COMMENT 'Always True: marks the row as synthetic demo data.',
  _rescued_data STRING COMMENT 'Auto Loader rescued data (values that did not fit the inferred schema).',
  _source_file STRING COMMENT 'Landing file path the row came from (_metadata.file_path).',
  _ingested_at TIMESTAMP COMMENT 'Time the row was ingested by the pipeline.'
)
COMMENT 'Bronze: raw usage_history.csv rows (90 days of synthetic seller usage events) ingested with Auto Loader. Contains emails; source of silver.usage_history.'
AS SELECT
  event_id, event_ts, seller_id, user_email, persona, event_type, account_id,
  play_id, question_text, latency_ms, is_synthetic,
  _rescued_data,
  _metadata.file_path AS _source_file,
  current_timestamp() AS _ingested_at
FROM STREAM read_files(
  :landing_path,
  format => 'csv',
  header => true,
  multiLine => true,
  inferColumnTypes => false,
  pathGlobFilter => 'usage_history.csv'
);
