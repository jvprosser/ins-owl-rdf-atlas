-- Trino Iceberg port of ddl/hive_iceberg/car_insurance_claims_fnol.sql.
-- Select the Iceberg catalog before running. Schema names match the Hive databases.
-- Additive FNOL tables for an already-loaded car_insurance_claims lake.
-- Notice grain is not a claim. Fresh full seed: tables are also in
-- car_insurance_claims_iceberg.sql. Seed row 88: car_insurance_claims_seed_fnol_88.sql.

USE car_insurance_claims;

CREATE TABLE IF NOT EXISTS car_insurance_claims.fnol (
  fnol_id                   BIGINT    COMMENT 'PK. Surrogate first-notice id (not a claim_id).',
  fnol_number               varchar    COMMENT 'Business key, e.g. FNOL-2026-00088.',
  report_timestamp          timestamp(6) COMMENT 'When the notice was taken.',
  reported_by_relationship  varchar    COMMENT 'POLICYHOLDER | AGENT | OTHER.',
  intake_channel            varchar    COMMENT 'APP | PHONE | PORTAL.',
  intake_purpose_code       varchar    COMMENT 'RECORD_ONLY_NOTIFICATION | CLAIM_INTAKE.',
  policy_id                 BIGINT    COMMENT 'FK -> insurance_policy.policy_id.',
  insurable_object_id       BIGINT    COMMENT 'FK -> insurable_object / vehicle.',
  loss_event_id             BIGINT    COMMENT 'FK -> loss_event.loss_event_id.',
  estimated_loss_amount     DECIMAL(18,2) COMMENT 'Reporter estimate at notice; not a reserve.',
  triage_status_code        varchar    COMMENT 'OPEN | DENIED | INCIDENT_ONLY | ADJUSTER_REVIEW | CONVERTED.',
  claim_id                  BIGINT    COMMENT 'Nullable FK -> claim.claim_id after convert_fnol_to_claim.',
  run_id                    varchar    COMMENT 'Optional agent run that last wrote triage.',
  created_at                timestamp(6) COMMENT 'Row creation timestamp.'
)
COMMENT 'First notice of loss. One notice file; not a claim until convert_fnol_to_claim.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['triage_status_code', 'year(report_timestamp)'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.primary_key', 'llm.business_key', 'llm.foreign_keys', 'llm.grain'], ARRAY['personal_auto_pc_claims', 'FirstNoticeOfLoss', 'fnol_id', 'fnol_number', 'policy_id->insurance_policy.policy_id;insurable_object_id->insurable_object.insurable_object_id;loss_event_id->loss_event.loss_event_id;claim_id->claim.claim_id', 'one first-notice file (not a claim)'])
);

CREATE TABLE IF NOT EXISTS car_insurance_claims.fnol_injury (
  fnol_injury_id            BIGINT    COMMENT 'PK. Surrogate injury reported at FNOL.',
  fnol_id                   BIGINT    COMMENT 'FK -> fnol.fnol_id.',
  party_id                  BIGINT    COMMENT 'Optional injured party.',
  injury_severity_code      varchar    COMMENT 'MINOR | MODERATE | SEVERE | UNKNOWN.',
  body_part_code            varchar    COMMENT 'Optional body-part code.',
  created_at                timestamp(6) COMMENT 'Row creation timestamp.'
)
COMMENT 'Injury reported on a notice before a claim exists (not claim_injury).'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['year(created_at)'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.primary_key', 'llm.foreign_keys', 'llm.grain'], ARRAY['personal_auto_pc_claims', 'FnolInjury', 'fnol_injury_id', 'fnol_id->fnol.fnol_id;party_id->party.party_id', 'one injury reported on a first notice'])
);

CREATE TABLE IF NOT EXISTS car_insurance_claims.fnol_third_party_vehicle (
  fnol_third_party_vehicle_id BIGINT COMMENT 'PK. Surrogate third-party vehicle at FNOL.',
  fnol_id                   BIGINT    COMMENT 'FK -> fnol.fnol_id.',
  vin                       varchar    COMMENT 'Optional third-party VIN.',
  make_name                 varchar    COMMENT 'Optional make.',
  model_name                varchar    COMMENT 'Optional model.',
  license_plate_number      varchar    COMMENT 'Optional plate.',
  created_at                timestamp(6) COMMENT 'Row creation timestamp.'
)
COMMENT 'Third-party vehicle on a notice before a claim exists.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['year(created_at)'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.primary_key', 'llm.foreign_keys', 'llm.grain'], ARRAY['personal_auto_pc_claims', 'FnolThirdPartyVehicle', 'fnol_third_party_vehicle_id', 'fnol_id->fnol.fnol_id', 'one third-party vehicle reported on a first notice'])
);

INVALIDATE METADATA car_insurance_claims.fnol;
INVALIDATE METADATA car_insurance_claims.fnol_injury;
INVALIDATE METADATA car_insurance_claims.fnol_third_party_vehicle;
