-- Silver quarantine: invites that failed silver.invites validation, with the reason.
CREATE OR REFRESH MATERIALIZED VIEW silver.quarantine_invites (
  invite_id COMMENT 'Invite identifier as landed.',
  account_id COMMENT 'Account identifier exactly as landed (may be unknown).',
  title COMMENT 'Meeting title as landed.',
  meeting_start_local COMMENT 'Meeting start text as landed.',
  _quarantine_reason COMMENT 'Semicolon-separated list of failed validation rules.',
  _source_file COMMENT 'Landing file path the row came from.',
  _ingested_at COMMENT 'Time the row was ingested by the pipeline.'
)
COMMENT 'Silver quarantine: invalid rows from bronze.invites (failed valid_account_id, invite_id_not_null or meeting_start_not_null). Attendee emails intentionally omitted.'
AS SELECT invite_id, raw_account_id AS account_id, title, meeting_start_local,
  _quarantine_reason, _source_file, _ingested_at
FROM invites_validated
WHERE _quarantine_reason IS NOT NULL;
