-- Bronze: raw complaints.csv from the landing volume via Auto Loader.
CREATE OR REFRESH STREAMING TABLE bronze.complaints (
  complaint_id STRING COMMENT 'Complaint identifier (CMP-nnnnn).',
  account_id STRING COMMENT 'Account identifier as landed; may be blank in bad rows.',
  created_at STRING COMMENT 'Complaint creation timestamp, as text.',
  category STRING COMMENT 'Complaint category (billing_dispute, port_out_threat, outage_callback, transfer_loop, long_hold).',
  channel STRING COMMENT 'Contact channel (voice, chat, ...).',
  repeat_contact_flag STRING COMMENT 'Whether this was a repeat contact on the same issue (True/False), as text.',
  transferred_flag STRING COMMENT 'Whether the contact was transferred between queues (True/False), as text.',
  resolved_flag STRING COMMENT 'Whether the complaint was resolved (True/False), as text.',
  resolution_status STRING COMMENT 'Resolution status (resolved, open, escalated).',
  handle_time_sec STRING COMMENT 'Handle time in seconds, as text.',
  _rescued_data STRING COMMENT 'Auto Loader rescued data (values that did not fit the inferred schema).',
  _source_file STRING COMMENT 'Landing file path the row came from (_metadata.file_path).',
  _ingested_at TIMESTAMP COMMENT 'Time the row was ingested by the pipeline.'
)
COMMENT 'Bronze: raw complaints.csv rows (contact-center complaints, 12 months) ingested with Auto Loader. Source of silver.complaints and silver.quarantine_complaints.'
AS SELECT
  complaint_id, account_id, created_at, category, channel, repeat_contact_flag,
  transferred_flag, resolved_flag, resolution_status, handle_time_sec,
  _rescued_data,
  _metadata.file_path AS _source_file,
  current_timestamp() AS _ingested_at
FROM STREAM read_files(
  :landing_path,
  format => 'csv',
  header => true,
  inferColumnTypes => false,
  pathGlobFilter => 'complaints.csv'
);
