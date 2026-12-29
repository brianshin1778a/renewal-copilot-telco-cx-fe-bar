-- Gold: one row per account combining renewal terms, product usage (adoption) KPIs and complaint KPIs.
-- All date logic uses the pipeline parameter as_of_date (never current_date()) so later phases reuse the same date.
-- 6-month trend window = the 6 full calendar months before the month of as_of_date (as_of 2027-01-05 -> Jul..Dec 2026).
-- Governance (Phase 3): the published table carries WITH ROW FILTER gold.fn_account_row_filter ON (account_id).
-- KPIs are computed in the pipeline-private view account_360_base from the unfiltered validated views
-- (complaints_validated / transcripts_validated with _quarantine_reason IS NULL = exactly the rows in silver),
-- so the numbers never depend on who runs the pipeline; only readers of the published table are filtered.
CREATE OR REFRESH MATERIALIZED VIEW gold.account_360 (
  account_id STRING COMMENT 'Account identifier (ACC-nnn). Primary key.',
  account_name STRING COMMENT 'Fictional telecom customer name.',
  country STRING COMMENT 'Customer country.',
  industry_segment STRING COMMENT 'Telecom segment.',
  region STRING COMMENT 'Sales region.',
  owner_seller_id STRING COMMENT 'Owning seller id (join key for gold.seller_account_access).',
  owner_seller_name STRING COMMENT 'Owning seller display name (fictional).',
  as_of_date DATE COMMENT 'Fixed as-of date from pipeline parameter as_of_date; reference date for every days_to_* and window calculation.',
  contract_start_date DATE COMMENT 'Current contract start date.',
  renewal_end_date DATE COMMENT 'Current contract end (renewal) date.',
  days_to_renewal INT COMMENT 'Days from as_of_date to renewal_end_date.',
  term_years INT COMMENT 'Current contract term in years.',
  arr_usd DECIMAL(14,2) COMMENT 'Current ARR in USD.',
  seats INT COMMENT 'Licensed agent seats.',
  arr_per_seat_usd DECIMAL(15,2) COMMENT 'Current ARR divided by seats.',
  proposed_uplift_pct DECIMAL(6,2) COMMENT 'Proposed renewal uplift in percent.',
  proposed_renewal_arr_usd DECIMAL(14,2) COMMENT 'ARR after the proposed uplift: arr_usd * (1 + proposed_uplift_pct/100).',
  competitor_in_play BOOLEAN COMMENT 'True when a competitor is quoting.',
  competitor_name STRING COMMENT 'Competitor name when in play.',
  competitor_price_delta_pct DECIMAL(6,2) COMMENT 'Competitor quote vs current ARR in percent (negative = cheaper).',
  competitor_quote_arr_usd DECIMAL(14,2) COMMENT 'Estimated competitor ARR: arr_usd * (1 + competitor_price_delta_pct/100).',
  price_gap_vs_proposed_usd DECIMAL(14,2) COMMENT 'proposed_renewal_arr_usd minus competitor_quote_arr_usd (positive = we are more expensive).',
  agent_assist_adoption_pct DOUBLE COMMENT 'Usage KPI: Agent Assist adoption percent.',
  ivr_containment_pct DOUBLE COMMENT 'Usage KPI: IVR containment percent.',
  ivr_containment_trend STRING COMMENT 'Usage KPI: IVR containment trend label.',
  complaints_total BIGINT COMMENT 'Complaints created before as_of_date (all history, 12 months).',
  complaints_last_90d BIGINT COMMENT 'Complaints created in the 90 days before as_of_date.',
  repeat_contact_rate DOUBLE COMMENT 'Share (0-1) of complaints with repeat_contact_flag, all categories.',
  repeat_rate_billing_dispute DOUBLE COMMENT 'Repeat-contact rate (0-1) for category billing_dispute.',
  repeat_rate_port_out_threat DOUBLE COMMENT 'Repeat-contact rate (0-1) for category port_out_threat.',
  repeat_rate_outage_callback DOUBLE COMMENT 'Repeat-contact rate (0-1) for category outage_callback.',
  repeat_rate_transfer_loop DOUBLE COMMENT 'Repeat-contact rate (0-1) for category transfer_loop.',
  repeat_rate_long_hold DOUBLE COMMENT 'Repeat-contact rate (0-1) for category long_hold.',
  repeat_contact_rate_by_category MAP<STRING, DOUBLE> COMMENT 'Map category -> repeat-contact rate (0-1), only categories with complaints.',
  transfer_loop_rate DOUBLE COMMENT 'Share (0-1) of complaints in category transfer_loop.',
  transferred_rate DOUBLE COMMENT 'Share (0-1) of complaints with transferred_flag (any category).',
  resolution_rate DOUBLE COMMENT 'Share (0-1) of complaints with resolved_flag.',
  open_or_escalated_count BIGINT COMMENT 'Complaints with resolution_status open or escalated.',
  avg_handle_time_sec DOUBLE COMMENT 'Average complaint handle time in seconds.',
  complaint_trend_6m ARRAY<STRUCT<month: DATE, complaints: BIGINT>> COMMENT 'Monthly complaint counts for the 6 full months before as_of_date, oldest first (month, complaints).',
  complaints_6m_first_month BIGINT COMMENT 'Complaints in the oldest month of the 6-month window.',
  complaints_6m_last_month BIGINT COMMENT 'Complaints in the most recent full month before as_of_date.',
  complaint_trend_6m_pct_change DECIMAL(26,1) COMMENT 'Percent change last vs first month of the window; null when the first month is 0.',
  complaints_6m_peak_month DATE COMMENT 'Month with the most complaints in the 6-month window.',
  complaints_6m_peak_count BIGINT COMMENT 'Complaint count in complaints_6m_peak_month.',
  transcript_count BIGINT COMMENT 'Number of call transcripts on file.',
  last_call_date DATE COMMENT 'Most recent transcript call date.',
  has_renewal_record BOOLEAN COMMENT 'True when a valid renewal contract exists in silver.renewals.',
  data_sufficiency STRING COMMENT 'sufficient / limited / insufficient; insufficient tells the agent to abstain.'
)
COMMENT 'Gold: account 360 for renewal preparation (12 accounts): renewal terms, adoption KPIs, complaint KPIs (repeat-contact by category, transfer-loop rate, 6-month trend). Dates relative to the as_of_date pipeline parameter. Row filter: gold.fn_account_row_filter (OWNER sees own accounts, ENABLEMENT_LEADER sees all).'
WITH ROW FILTER gold.fn_account_row_filter ON (account_id)
AS SELECT * FROM account_360_base;

-- Pipeline-private, unfiltered account 360 (also used by gold.upcoming_meetings).
CREATE TEMPORARY VIEW account_360_base AS
WITH params AS (
  SELECT CAST(:as_of_date AS DATE) AS as_of_date
),
cmp AS (
  SELECT c.*, p.as_of_date
  FROM complaints_validated c CROSS JOIN params p
  WHERE c._quarantine_reason IS NULL
    AND CAST(c.created_at AS DATE) < p.as_of_date
),
cmp_kpi AS (
  SELECT
    account_id,
    count(*) AS complaints_total,
    count_if(CAST(created_at AS DATE) >= date_sub(as_of_date, 90)) AS complaints_last_90d,
    avg(CAST(repeat_contact_flag AS INT)) AS repeat_contact_rate,
    avg(CASE WHEN category = 'billing_dispute' THEN CAST(repeat_contact_flag AS INT) END) AS repeat_rate_billing_dispute,
    avg(CASE WHEN category = 'port_out_threat' THEN CAST(repeat_contact_flag AS INT) END) AS repeat_rate_port_out_threat,
    avg(CASE WHEN category = 'outage_callback' THEN CAST(repeat_contact_flag AS INT) END) AS repeat_rate_outage_callback,
    avg(CASE WHEN category = 'transfer_loop' THEN CAST(repeat_contact_flag AS INT) END) AS repeat_rate_transfer_loop,
    avg(CASE WHEN category = 'long_hold' THEN CAST(repeat_contact_flag AS INT) END) AS repeat_rate_long_hold,
    avg(CASE WHEN category = 'transfer_loop' THEN 1 ELSE 0 END) AS transfer_loop_rate,
    avg(CAST(transferred_flag AS INT)) AS transferred_rate,
    avg(CAST(resolved_flag AS INT)) AS resolution_rate,
    count_if(resolution_status IN ('open', 'escalated')) AS open_or_escalated_count,
    avg(handle_time_sec) AS avg_handle_time_sec
  FROM cmp
  GROUP BY account_id, as_of_date
),
cmp_cat AS (
  SELECT account_id, map_from_entries(collect_list(struct(category, rate))) AS repeat_contact_rate_by_category
  FROM (
    SELECT account_id, category, round(avg(CAST(repeat_contact_flag AS INT)), 4) AS rate
    FROM cmp GROUP BY account_id, category
  )
  GROUP BY account_id
),
months AS (
  SELECT a.account_id, m.month
  FROM silver.accounts a
  CROSS JOIN params p
  LATERAL VIEW explode(sequence(add_months(trunc(p.as_of_date, 'MM'), -6), add_months(trunc(p.as_of_date, 'MM'), -1), INTERVAL 1 MONTH)) m AS month
),
monthly AS (
  SELECT m.account_id, m.month, count(c.complaint_id) AS complaints
  FROM months m
  LEFT JOIN cmp c ON c.account_id = m.account_id AND trunc(CAST(c.created_at AS DATE), 'MM') = m.month
  GROUP BY m.account_id, m.month
),
trend AS (
  SELECT
    account_id,
    array_sort(collect_list(struct(month, complaints))) AS complaint_trend_6m
  FROM monthly GROUP BY account_id
),
trend2 AS (
  SELECT
    account_id,
    complaint_trend_6m,
    element_at(complaint_trend_6m, 1).complaints AS complaints_6m_first_month,
    element_at(complaint_trend_6m, -1).complaints AS complaints_6m_last_month,
    array_max(transform(complaint_trend_6m, x -> struct(x.complaints AS c, x.month AS m))) AS peak
  FROM trend
),
tr AS (
  SELECT account_id, count(*) AS transcript_count, max(call_date) AS last_call_date
  FROM transcripts_validated WHERE _quarantine_reason IS NULL GROUP BY account_id
)
SELECT
  a.account_id,
  a.account_name,
  a.country,
  a.industry_segment,
  a.region,
  a.owner_seller_id,
  s.seller_name AS owner_seller_name,
  p.as_of_date,
  r.contract_start_date,
  r.renewal_end_date,
  datediff(r.renewal_end_date, p.as_of_date) AS days_to_renewal,
  r.term_years,
  r.arr_usd,
  r.seats,
  round(r.arr_usd / nullif(r.seats, 0), 2) AS arr_per_seat_usd,
  r.proposed_uplift_pct,
  CAST(round(r.arr_usd * (1 + r.proposed_uplift_pct / 100), 2) AS DECIMAL(14,2)) AS proposed_renewal_arr_usd,
  r.competitor_in_play,
  r.competitor_name,
  r.competitor_price_delta_pct,
  CAST(CASE WHEN r.competitor_in_play THEN round(r.arr_usd * (1 + r.competitor_price_delta_pct / 100), 2) END AS DECIMAL(14,2)) AS competitor_quote_arr_usd,
  CAST(CASE WHEN r.competitor_in_play THEN round(r.arr_usd * (1 + r.proposed_uplift_pct / 100) - r.arr_usd * (1 + r.competitor_price_delta_pct / 100), 2) END AS DECIMAL(14,2)) AS price_gap_vs_proposed_usd,
  a.agent_assist_adoption_pct,
  a.ivr_containment_pct,
  a.ivr_containment_trend,
  coalesce(k.complaints_total, 0) AS complaints_total,
  coalesce(k.complaints_last_90d, 0) AS complaints_last_90d,
  round(k.repeat_contact_rate, 4) AS repeat_contact_rate,
  round(k.repeat_rate_billing_dispute, 4) AS repeat_rate_billing_dispute,
  round(k.repeat_rate_port_out_threat, 4) AS repeat_rate_port_out_threat,
  round(k.repeat_rate_outage_callback, 4) AS repeat_rate_outage_callback,
  round(k.repeat_rate_transfer_loop, 4) AS repeat_rate_transfer_loop,
  round(k.repeat_rate_long_hold, 4) AS repeat_rate_long_hold,
  cc.repeat_contact_rate_by_category,
  round(k.transfer_loop_rate, 4) AS transfer_loop_rate,
  round(k.transferred_rate, 4) AS transferred_rate,
  round(k.resolution_rate, 4) AS resolution_rate,
  coalesce(k.open_or_escalated_count, 0) AS open_or_escalated_count,
  round(k.avg_handle_time_sec, 1) AS avg_handle_time_sec,
  t.complaint_trend_6m,
  t.complaints_6m_first_month,
  t.complaints_6m_last_month,
  round(100.0 * (t.complaints_6m_last_month - t.complaints_6m_first_month) / nullif(t.complaints_6m_first_month, 0), 1) AS complaint_trend_6m_pct_change,
  CASE WHEN t.peak.c > 0 THEN t.peak.m END AS complaints_6m_peak_month,
  t.peak.c AS complaints_6m_peak_count,
  coalesce(tr.transcript_count, 0) AS transcript_count,
  tr.last_call_date,
  r.account_id IS NOT NULL AS has_renewal_record,
  CASE
    WHEN r.account_id IS NULL OR (coalesce(tr.transcript_count, 0) = 0 AND coalesce(k.complaints_total, 0) < 20) THEN 'insufficient'
    WHEN coalesce(tr.transcript_count, 0) = 0 OR coalesce(k.complaints_total, 0) < 50 THEN 'limited'
    ELSE 'sufficient'
  END AS data_sufficiency
FROM silver.accounts a
CROSS JOIN params p
LEFT JOIN silver.sellers s ON a.owner_seller_id = s.seller_id
LEFT JOIN silver.renewals r ON a.account_id = r.account_id
LEFT JOIN cmp_kpi k ON a.account_id = k.account_id
LEFT JOIN cmp_cat cc ON a.account_id = cc.account_id
LEFT JOIN trend2 t ON a.account_id = t.account_id
LEFT JOIN tr ON a.account_id = tr.account_id;
