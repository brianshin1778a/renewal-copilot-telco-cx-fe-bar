-- Bronze: raw accounts.csv from the landing volume via Auto Loader.
-- All business columns stay STRING here; typing and validation happen in silver.
CREATE OR REFRESH STREAMING TABLE bronze.accounts (
  account_id STRING COMMENT 'Account identifier as landed (expected ACC-nnn).',
  account_name STRING COMMENT 'Fictional telecom customer name.',
  country STRING COMMENT 'Customer country.',
  industry_segment STRING COMMENT 'Telecom segment (mobile, convergent, fixed, ...).',
  region STRING COMMENT 'Sales region.',
  owner_seller_id STRING COMMENT 'Owning seller id (SLR-nnn).',
  designed_risk_profile STRING COMMENT 'Synthetic design label (high/medium/low/insufficient); for evaluation only, not a model input.',
  agent_assist_adoption_pct STRING COMMENT 'Agent Assist adoption percent, as text.',
  ivr_containment_pct STRING COMMENT 'IVR containment percent, as text.',
  ivr_containment_trend STRING COMMENT 'IVR containment trend label, as text.',
  _rescued_data STRING COMMENT 'Auto Loader rescued data (values that did not fit the inferred schema).',
  _source_file STRING COMMENT 'Landing file path the row came from (_metadata.file_path).',
  _ingested_at TIMESTAMP COMMENT 'Time the row was ingested by the pipeline.'
)
COMMENT 'Bronze: raw accounts.csv rows ingested incrementally with Auto Loader from raw.landing. Source of silver.accounts.'
AS SELECT
  account_id, account_name, country, industry_segment, region, owner_seller_id,
  designed_risk_profile, agent_assist_adoption_pct, ivr_containment_pct, ivr_containment_trend,
  _rescued_data,
  _metadata.file_path AS _source_file,
  current_timestamp() AS _ingested_at
FROM STREAM read_files(
  :landing_path,
  format => 'csv',
  header => true,
  inferColumnTypes => false,
  pathGlobFilter => 'accounts.csv'
);
