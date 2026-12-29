-- Bronze: raw meeting invites (invites/*.json, one JSON document per file) via Auto Loader.
CREATE OR REFRESH STREAMING TABLE bronze.invites (
  account_id STRING COMMENT 'Account identifier as landed.',
  agenda STRING COMMENT 'Meeting agenda text.',
  attendees ARRAY<STRUCT<email: STRING, name: STRING, optional: BOOLEAN, role: STRING, side: STRING>> COMMENT 'Attendees with email, name, optional flag, role and side (customer/vendor). Contains emails.',
  created_at STRING COMMENT 'Invite creation timestamp with UTC offset, as text.',
  duration_min BIGINT COMMENT 'Meeting duration in minutes.',
  invite_id STRING COMMENT 'Invite identifier (INV-nnnn).',
  location STRING COMMENT 'Meeting location or conferencing label.',
  organizer STRUCT<email: STRING, name: STRING, role: STRING> COMMENT 'Organizer email, name and role.',
  start_time STRING COMMENT 'Meeting start as local time with UTC offset (ISO 8601), as text.',
  title STRING COMMENT 'Meeting title.',
  _rescued_data STRING COMMENT 'Auto Loader rescued data (values that did not fit the inferred schema).',
  _source_file STRING COMMENT 'Landing file path the row came from (_metadata.file_path).',
  _ingested_at TIMESTAMP COMMENT 'Time the row was ingested by the pipeline.'
)
COMMENT 'Bronze: raw meeting invites from invites/*.json ingested with Auto Loader. Includes an intentionally invalid invite; source of silver.invites and silver.quarantine_invites.'
AS SELECT
  account_id, agenda, attendees, created_at, duration_min, invite_id, location,
  organizer, start_time, title,
  _rescued_data,
  _metadata.file_path AS _source_file,
  current_timestamp() AS _ingested_at
FROM STREAM read_files(
  :landing_path || '/invites',
  format => 'json',
  multiLine => true,
  pathGlobFilter => '*.json'
);
