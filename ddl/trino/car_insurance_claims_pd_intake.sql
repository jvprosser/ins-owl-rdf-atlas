-- Trino Iceberg port of ddl/hive_iceberg/car_insurance_claims_pd_intake.sql.
-- Select the Iceberg catalog before running. Schema names match the Hive databases.
-- Additive PD intake / SMS tables for an already-loaded car_insurance_claims lake.
-- Fresh full seed: tables are in car_insurance_claims_iceberg.sql.

USE car_insurance_claims;

CREATE TABLE IF NOT EXISTS car_insurance_claims.claim_police_intake (
  claim_id                  BIGINT    COMMENT 'FK -> claim.claim_id.',
  incident_report_number    varchar    COMMENT 'Agency incident / exchange-slip number from the policyholder.',
  source_code               varchar    COMMENT 'POLICYHOLDER_APP.',
  collected_at              timestamp(6) COMMENT 'When the policyholder submitted the number.',
  run_id                    varchar    COMMENT 'Optional agent run that prompted collection.'
)
COMMENT 'Policyholder-supplied police incident report number before a police_report row exists.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['year(collected_at)']
);

CREATE TABLE IF NOT EXISTS car_insurance_claims.claim_outbound_message (
  message_id                BIGINT    COMMENT 'PK. Surrogate outbound message id.',
  claim_id                  BIGINT    COMMENT 'FK -> claim.claim_id.',
  channel_code              varchar    COMMENT 'SMS.',
  to_phone                  varchar    COMMENT 'PII. Destination phone (E.164 when possible).',
  body_text                 varchar    COMMENT 'Curated message body. No carrier send.',
  purpose_code              varchar    COMMENT 'COLLECT_INCIDENT_REPORT_NUMBER.',
  run_id                    varchar    COMMENT 'Agent run that created the message.',
  created_at                timestamp(6) COMMENT 'Row creation timestamp.'
)
COMMENT 'Demo evidence for outbound SMS (no carrier).'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['purpose_code', 'year(created_at)']
);

-- Existing pd_task tables: add the incident-number column (no-op if already present).
ALTER TABLE car_insurance_claims.pd_task ADD COLUMN IF NOT EXISTS incident_report_number varchar COMMENT 'Agency incident number for REQUEST_POLICE_REPORT.';

INVALIDATE METADATA car_insurance_claims.claim_police_intake;
INVALIDATE METADATA car_insurance_claims.claim_outbound_message;
INVALIDATE METADATA car_insurance_claims.pd_task;
