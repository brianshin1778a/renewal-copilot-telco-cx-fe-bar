-- Bronze: raw sellers.csv from the landing volume via Auto Loader.
CREATE OR REFRESH STREAMING TABLE bronze.sellers (
  seller_id STRING COMMENT 'Seller identifier as landed (expected SLR-nnn).',
  seller_name STRING COMMENT 'Fictional seller display name.',
  role STRING COMMENT 'Seller role (AE or SC).',
  email STRING COMMENT 'Seller login email (one row maps to the workspace user); sensitive, never export unredacted.',
  region STRING COMMENT 'Seller region.',
  _rescued_data STRING COMMENT 'Auto Loader rescued data (values that did not fit the inferred schema).',
  _source_file STRING COMMENT 'Landing file path the row came from (_metadata.file_path).',
  _ingested_at TIMESTAMP COMMENT 'Time the row was ingested by the pipeline.'
)
COMMENT 'Bronze: raw sellers.csv rows (AEs and SCs) ingested with Auto Loader. Contains emails; source of silver.sellers.'
AS SELECT
  seller_id, seller_name, role, email, region,
  _rescued_data,
  _metadata.file_path AS _source_file,
  current_timestamp() AS _ingested_at
FROM STREAM read_files(
  :landing_path,
  format => 'csv',
  header => true,
  inferColumnTypes => false,
  pathGlobFilter => 'sellers.csv'
);
