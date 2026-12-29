-- Silver: typed, validated complaints. Invalid rows (e.g. blank account_id) go to silver.quarantine_complaints.
CREATE TEMPORARY VIEW complaints_validated AS
SELECT
  trim(c.complaint_id) AS complaint_id,
  a.account_id AS account_id,
  nullif(trim(c.account_id), '') AS raw_account_id,
  try_cast(c.created_at AS TIMESTAMP) AS created_at,
  lower(trim(c.category)) AS category,
  lower(trim(c.channel)) AS channel,
  coalesce(lower(trim(c.repeat_contact_flag)) = 'true', false) AS repeat_contact_flag,
  coalesce(lower(trim(c.transferred_flag)) = 'true', false) AS transferred_flag,
  coalesce(lower(trim(c.resolved_flag)) = 'true', false) AS resolved_flag,
  lower(trim(c.resolution_status)) AS resolution_status,
  try_cast(c.handle_time_sec AS INT) AS handle_time_sec,
  c._source_file,
  c._ingested_at,
  nullif(concat_ws('; ',
    CASE WHEN a.account_id IS NULL THEN 'invalid or unknown account_id' END,
    CASE WHEN try_cast(c.created_at AS TIMESTAMP) IS NULL THEN 'created_at is null' END,
    CASE WHEN NOT coalesce(lower(trim(c.category)) IN ('billing_dispute', 'port_out_threat', 'outage_callback', 'transfer_loop', 'long_hold'), false) THEN 'invalid category' END
  ), '') AS _quarantine_reason
FROM bronze.complaints c
LEFT JOIN silver.accounts a ON trim(c.account_id) = a.account_id;

CREATE OR REFRESH MATERIALIZED VIEW silver.complaints (
  complaint_id COMMENT 'Complaint identifier (CMP-nnnnn). Primary key.',
  account_id COMMENT 'Account identifier; exists in silver.accounts.',
  created_at COMMENT 'Complaint creation timestamp.',
  category COMMENT 'Complaint category: billing_dispute, port_out_threat, outage_callback, transfer_loop or long_hold.',
  channel COMMENT 'Contact channel, lower case.',
  repeat_contact_flag COMMENT 'True when the customer contacted again about the same issue.',
  transferred_flag COMMENT 'True when the contact was transferred between queues.',
  resolved_flag COMMENT 'True when the complaint was resolved.',
  resolution_status COMMENT 'Resolution status: resolved, open or escalated.',
  handle_time_sec COMMENT 'Handle time in seconds.',
  _source_file COMMENT 'Landing file path the row came from.',
  _ingested_at COMMENT 'Time the row was ingested by the pipeline.',
  CONSTRAINT valid_account_id EXPECT (account_id IS NOT NULL) ON VIOLATION DROP ROW,
  CONSTRAINT created_at_not_null EXPECT (created_at IS NOT NULL) ON VIOLATION DROP ROW,
  CONSTRAINT valid_category EXPECT (category IN ('billing_dispute', 'port_out_threat', 'outage_callback', 'transfer_loop', 'long_hold')) ON VIOLATION DROP ROW
)
COMMENT 'Silver: one row per valid customer complaint (contact-center cases, 12 months). Rows failing validation are in silver.quarantine_complaints. Row filter: gold.fn_account_row_filter.'
WITH ROW FILTER gold.fn_account_row_filter ON (account_id)
AS SELECT * EXCEPT (raw_account_id, _quarantine_reason)
FROM complaints_validated;
