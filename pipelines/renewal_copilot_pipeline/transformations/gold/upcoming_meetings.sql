-- Gold: upcoming customer meetings (meeting_date >= as_of_date) joined to the unfiltered account_360_base view.
-- Governance (Phase 3): published table carries WITH ROW FILTER gold.fn_account_row_filter ON (account_id).
-- Privacy: no attendee or organizer emails, and no vendor-side attendee names; only customer-side names and roles.
-- All date logic uses the pipeline parameter as_of_date (never current_date()).
CREATE OR REFRESH MATERIALIZED VIEW gold.upcoming_meetings (
  invite_id STRING COMMENT 'Invite identifier (INV-nnnn). Primary key.',
  account_id STRING COMMENT 'Account identifier; join key to gold.account_360.',
  account_name STRING COMMENT 'Fictional telecom customer name.',
  owner_seller_id STRING COMMENT 'Owning seller id (join key for gold.seller_account_access).',
  owner_seller_name STRING COMMENT 'Owning seller display name (fictional).',
  title STRING COMMENT 'Meeting title.',
  meeting_start_local STRING COMMENT 'Meeting start as local wall-clock time with UTC offset (ISO 8601 text).',
  meeting_start_ts TIMESTAMP COMMENT 'Meeting start as an absolute timestamp.',
  meeting_date DATE COMMENT 'Meeting date in the customer local time zone.',
  duration_min INT COMMENT 'Meeting duration in minutes.',
  location STRING COMMENT 'Meeting location or conferencing label.',
  agenda STRING COMMENT 'Meeting agenda text.',
  organizer_role STRING COMMENT 'Organizer role (e.g. Director of Customer Retention). Name and email omitted.',
  customer_attendees ARRAY<STRUCT<name: STRING, role: STRING, optional: BOOLEAN>> COMMENT 'Customer-side attendees: name, role and optional flag. No emails.',
  customer_attendee_count INT COMMENT 'Number of customer-side attendees.',
  vendor_attendee_count INT COMMENT 'Number of vendor-side attendees (names and emails omitted).',
  as_of_date DATE COMMENT 'Fixed as-of date from pipeline parameter as_of_date.',
  days_to_meeting INT COMMENT 'Days from as_of_date to meeting_date.',
  days_to_renewal INT COMMENT 'Days from as_of_date to the account renewal_end_date.',
  renewal_end_date DATE COMMENT 'Account contract end (renewal) date.',
  arr_usd DECIMAL(14,2) COMMENT 'Account current ARR in USD.',
  proposed_renewal_arr_usd DECIMAL(14,2) COMMENT 'Account ARR after the proposed uplift.',
  competitor_name STRING COMMENT 'Competitor in play, if any.',
  data_sufficiency STRING COMMENT 'Account data sufficiency from gold.account_360 (insufficient = agent abstains).',
  meeting_seq_for_account INT COMMENT '1 = next upcoming meeting for the account, 2 = the one after, etc.'
)
COMMENT 'Gold: upcoming renewal meetings on or after as_of_date (one row per invite) with account renewal context and days_to_meeting / days_to_renewal. No attendee emails. Row filter: gold.fn_account_row_filter.'
WITH ROW FILTER gold.fn_account_row_filter ON (account_id)
AS SELECT
  i.invite_id,
  i.account_id,
  a.account_name,
  a.owner_seller_id,
  a.owner_seller_name,
  i.title,
  i.meeting_start_local,
  i.meeting_start_ts,
  i.meeting_date,
  i.duration_min,
  i.location,
  i.agenda,
  i.organizer_role,
  transform(filter(i.attendees, x -> lower(x.side) = 'customer'),
            x -> named_struct('name', x.name, 'role', x.role, 'optional', x.optional)) AS customer_attendees,
  size(filter(i.attendees, x -> lower(x.side) = 'customer')) AS customer_attendee_count,
  size(filter(i.attendees, x -> lower(x.side) <> 'customer')) AS vendor_attendee_count,
  a.as_of_date,
  datediff(i.meeting_date, a.as_of_date) AS days_to_meeting,
  a.days_to_renewal,
  a.renewal_end_date,
  a.arr_usd,
  a.proposed_renewal_arr_usd,
  a.competitor_name,
  a.data_sufficiency,
  row_number() OVER (PARTITION BY i.account_id ORDER BY i.meeting_start_ts) AS meeting_seq_for_account
FROM silver.invites i
JOIN account_360_base a ON i.account_id = a.account_id
WHERE i.meeting_date >= a.as_of_date;
