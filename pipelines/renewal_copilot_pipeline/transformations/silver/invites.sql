-- Silver: typed, validated meeting invites. Invalid rows (e.g. unknown account) go to silver.quarantine_invites.
CREATE TEMPORARY VIEW invites_validated AS
SELECT
  trim(i.invite_id) AS invite_id,
  a.account_id AS account_id,
  trim(i.account_id) AS raw_account_id,
  trim(i.title) AS title,
  i.start_time AS meeting_start_local,
  try_cast(i.start_time AS TIMESTAMP) AS meeting_start_ts,
  try_cast(substr(i.start_time, 1, 10) AS DATE) AS meeting_date,
  CAST(i.duration_min AS INT) AS duration_min,
  trim(i.location) AS location,
  trim(i.agenda) AS agenda,
  i.organizer.name AS organizer_name,
  i.organizer.role AS organizer_role,
  lower(i.organizer.email) AS organizer_email,
  i.attendees,
  size(i.attendees) AS attendee_count,
  try_cast(i.created_at AS TIMESTAMP) AS invite_created_at,
  i._source_file,
  i._ingested_at,
  nullif(concat_ws('; ',
    CASE WHEN a.account_id IS NULL THEN 'invalid or unknown account_id' END,
    CASE WHEN nullif(trim(i.invite_id), '') IS NULL THEN 'invite_id is null' END,
    CASE WHEN try_cast(i.start_time AS TIMESTAMP) IS NULL THEN 'start_time is null or unparseable' END
  ), '') AS _quarantine_reason
FROM bronze.invites i
LEFT JOIN silver.accounts a ON trim(i.account_id) = a.account_id;

CREATE OR REFRESH MATERIALIZED VIEW silver.invites (
  invite_id COMMENT 'Invite identifier (INV-nnnn). Primary key.',
  account_id COMMENT 'Account identifier; exists in silver.accounts.',
  title COMMENT 'Meeting title.',
  meeting_start_local COMMENT 'Meeting start as local wall-clock time with UTC offset (ISO 8601 text, e.g. 2027-01-12T10:00:00-06:00).',
  meeting_start_ts COMMENT 'Meeting start as an absolute timestamp (offset applied).',
  meeting_date COMMENT 'Meeting date in the customer local time zone; compared with as_of_date for upcoming filters.',
  duration_min COMMENT 'Meeting duration in minutes.',
  location COMMENT 'Meeting location or conferencing label.',
  agenda COMMENT 'Meeting agenda text.',
  organizer_name COMMENT 'Organizer name.',
  organizer_role COMMENT 'Organizer role (e.g. Director of Customer Retention).',
  organizer_email COMMENT 'Organizer email. Sensitive: not propagated to gold.',
  attendees COMMENT 'Attendees: email, name, optional flag, role, side (customer/vendor). Emails are sensitive and are dropped in gold.',
  attendee_count COMMENT 'Number of invited attendees.',
  invite_created_at COMMENT 'When the invite was created.',
  _source_file COMMENT 'Landing file path the row came from.',
  _ingested_at COMMENT 'Time the row was ingested by the pipeline.',
  CONSTRAINT valid_account_id EXPECT (account_id IS NOT NULL) ON VIOLATION DROP ROW,
  CONSTRAINT invite_id_not_null EXPECT (invite_id IS NOT NULL) ON VIOLATION DROP ROW,
  CONSTRAINT meeting_start_not_null EXPECT (meeting_start_ts IS NOT NULL) ON VIOLATION DROP ROW
)
COMMENT 'Silver: one row per valid meeting invite with typed start time and attendee list. Rows failing validation are in silver.quarantine_invites.'
AS SELECT * EXCEPT (raw_account_id, _quarantine_reason)
FROM invites_validated;
