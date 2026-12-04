-- Trino Iceberg port of ddl/hive_iceberg/underwriting_sov.sql.
-- Select the Iceberg catalog before running. Schema names match the Hive databases.
-- =============================================================================
-- Statement of values — Trino Iceberg DDL
-- =============================================================================
-- Engine target : Trino Iceberg v2
-- Database      : underwriting
-- Prerequisite  : underwriting_iceberg.sql already applied
--
-- One row per subject of insurance at a location and building.
-- Oakridge_Plaza_Statement_of_Values.csv is location 001 / building 001:
--   Building                         4250000  RC   90%          deductible 5000
--   Business Income & Extra Expense   480000  ALS  1/3 Monthly  deductible 72
--   Equipment Breakdown              4250000  RC   N/A          deductible 5000
--   Outdoor Signs                      35000  RC   80%          deductible 1000
-- Equipment Breakdown repeats the building limit, so the routing total
-- excludes it: 4250000 + 480000 + 35000 = 4765000.
-- =============================================================================

USE underwriting;


CREATE TABLE IF NOT EXISTS underwriting.statement_of_values (
  sov_id                    varchar    COMMENT 'PK. One coverage line.',
  submission_id             BIGINT    COMMENT 'FK -> submissions.submission_id.',
  loc_number                varchar    COMMENT 'Location number, e.g. 001.',
  bldg_number               varchar    COMMENT 'Building number, e.g. 001.',
  named_insured             varchar    COMMENT 'Named insured on the schedule.',
  street_address            varchar    COMMENT 'Street address.',
  city                      varchar    COMMENT 'City.',
  state                     varchar    COMMENT 'State.',
  zip                       varchar    COMMENT 'ZIP code.',
  subject_of_insurance      varchar    COMMENT 'Building, Business Income & Extra Expense, Equipment Breakdown, Outdoor Signs.',
  occupancy                 varchar    COMMENT 'Occupancy description.',
  construction_type         varchar    COMMENT 'Schedule text, e.g. Masonry Non-Combustible (ISO 4).',
  year_built                INT       COMMENT 'Year built.',
  area_sq_ft                INT       COMMENT 'Building area in square feet.',
  sprinklered               BOOLEAN   COMMENT 'True when the schedule says Yes.',
  protection_class          varchar    COMMENT 'Public protection class as printed, e.g. 02.',
  limit_amount              BIGINT    COMMENT 'Coverage limit in whole currency units.',
  valuation                 varchar    COMMENT 'RC, ALS (12 Mos), or other valuation text.',
  coinsurance               varchar    COMMENT '90%, 80%, N/A, or 1/3 Monthly.',
  deductible                INT       COMMENT 'Deductible amount, or waiting period hours for business income.'
)
COMMENT 'Statement of values. One row per subject of insurance.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['submission_id'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.primary_key', 'llm.foreign_keys', 'llm.grain'], ARRAY['underwriting', 'StatementOfValues', 'sov_id', 'submission_id->submissions.submission_id', 'one subject of insurance at a location and building'])
);
