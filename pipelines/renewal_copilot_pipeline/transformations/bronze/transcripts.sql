-- Bronze: raw discovery-call transcripts (transcripts/*.txt), one row per file, via Auto Loader.
CREATE OR REFRESH STREAMING TABLE bronze.transcripts (
  raw_text STRING COMMENT 'Full transcript file content: KEY: value header lines, a --- separator, then speaker-labeled lines.',
  _source_file STRING COMMENT 'Landing file path the row came from (_metadata.file_path); file name is {transcript_id}_{account_id}_{call_date}.txt.',
  _ingested_at TIMESTAMP COMMENT 'Time the row was ingested by the pipeline.'
)
COMMENT 'Bronze: raw call transcripts from transcripts/*.txt (wholetext, one row per file) ingested with Auto Loader. Source of silver.transcripts.'
AS SELECT
  value AS raw_text,
  _metadata.file_path AS _source_file,
  current_timestamp() AS _ingested_at
FROM STREAM read_files(
  :landing_path || '/transcripts',
  format => 'text',
  wholeText => true,
  pathGlobFilter => '*.txt'
);
