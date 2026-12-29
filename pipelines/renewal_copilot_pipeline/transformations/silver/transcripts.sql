-- Silver: parsed, validated call transcripts (header fields split from the speaker-labeled body).
-- Invalid rows go to silver.quarantine_transcripts.
CREATE TEMPORARY VIEW transcripts_parsed AS
SELECT
  nullif(regexp_extract(raw_text, '(?m)^TRANSCRIPT_ID: *(.+?) *$', 1), '') AS transcript_id,
  nullif(regexp_extract(raw_text, '(?m)^ACCOUNT_ID: *(.+?) *$', 1), '') AS raw_account_id,
  nullif(regexp_extract(raw_text, '(?m)^ACCOUNT_NAME: *(.+?) *$', 1), '') AS account_name,
  try_cast(nullif(regexp_extract(raw_text, '(?m)^CALL_DATE: *(.+?) *$', 1), '') AS DATE) AS call_date,
  nullif(regexp_extract(raw_text, '(?m)^CALL_TYPE: *(.+?) *$', 1), '') AS call_type,
  nullif(regexp_extract(raw_text, '(?m)^PARTICIPANTS: *(.+?) *$', 1), '') AS participants,
  CASE WHEN instr(raw_text, '\n---\n') > 0 THEN trim(substr(raw_text, instr(raw_text, '\n---\n') + 5)) END AS transcript_text,
  _source_file,
  _ingested_at
FROM bronze.transcripts;

CREATE TEMPORARY VIEW transcripts_validated AS
SELECT
  t.transcript_id,
  a.account_id AS account_id,
  t.raw_account_id,
  t.account_name,
  t.call_date,
  t.call_type,
  t.participants,
  t.transcript_text,
  size(filter(split(t.transcript_text, '\n'), x -> x LIKE '[%')) AS speaker_turns,
  size(split(trim(t.transcript_text), '[ \n]+')) AS word_count,
  t._source_file,
  t._ingested_at,
  nullif(concat_ws('; ',
    CASE WHEN t.transcript_id IS NULL THEN 'transcript_id is null' END,
    CASE WHEN a.account_id IS NULL THEN 'invalid or unknown account_id' END,
    CASE WHEN t.call_date IS NULL THEN 'call_date is null' END,
    CASE WHEN t.transcript_text IS NULL OR t.transcript_text = '' THEN 'empty transcript body' END
  ), '') AS _quarantine_reason
FROM transcripts_parsed t
LEFT JOIN silver.accounts a ON t.raw_account_id = a.account_id;

CREATE OR REFRESH MATERIALIZED VIEW silver.transcripts (
  transcript_id COMMENT 'Transcript identifier (TR-nnnn). Primary key.',
  account_id COMMENT 'Account identifier; exists in silver.accounts.',
  account_name COMMENT 'Account name from the transcript header.',
  call_date COMMENT 'Date of the call.',
  call_type COMMENT 'Call type (e.g. QBR, Discovery call, Pricing review).',
  participants COMMENT 'Participants with role and company, semicolon separated (fictional people).',
  transcript_text COMMENT 'Speaker-labeled transcript body ([mm:ss] Speaker: text), header removed.',
  speaker_turns COMMENT 'Number of speaker-labeled lines in the body.',
  word_count COMMENT 'Approximate word count of the body.',
  _source_file COMMENT 'Landing file path the row came from.',
  _ingested_at COMMENT 'Time the row was ingested by the pipeline.',
  CONSTRAINT transcript_id_not_null EXPECT (transcript_id IS NOT NULL) ON VIOLATION DROP ROW,
  CONSTRAINT valid_account_id EXPECT (account_id IS NOT NULL) ON VIOLATION DROP ROW,
  CONSTRAINT call_date_not_null EXPECT (call_date IS NOT NULL) ON VIOLATION DROP ROW,
  CONSTRAINT non_empty_body EXPECT (transcript_text IS NOT NULL AND transcript_text <> '') ON VIOLATION DROP ROW
)
COMMENT 'Silver: one row per valid discovery/QBR call transcript with parsed header. Input for ai_query extraction in Phase 4. Rows failing validation are in silver.quarantine_transcripts. Row filter: gold.fn_account_row_filter.'
WITH ROW FILTER gold.fn_account_row_filter ON (account_id)
AS SELECT * EXCEPT (raw_account_id, _quarantine_reason)
FROM transcripts_validated;
