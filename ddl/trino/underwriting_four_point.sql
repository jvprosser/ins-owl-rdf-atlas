-- Trino Iceberg port of ddl/hive_iceberg/underwriting_four_point.sql.
-- Select the Iceberg catalog before running. Schema names match the Hive databases.
-- =============================================================================
-- 4-point system update verification — Trino Iceberg DDL
-- =============================================================================
-- Engine target : Trino Iceberg v2
-- Database      : underwriting
-- Prerequisite  : underwriting_iceberg.sql already applied
--
-- 4-point-inspection-scanned.json is one page for Oakridge Plaza, built 2004.
-- Roof: TPO membrane, full replacement 2021.
-- Plumbing: copper / PVC, original 2004, no polybutylene.
-- Electrical: copper 800-amp, original 2004, no aluminum branch wiring.
-- HVAC: rooftop units, partial replacement 2023.
-- Word scores stay on ocr_word. On this page the words under 0.8 are
-- OConnor 0.718 and James 0.742.
-- =============================================================================

USE underwriting;


CREATE TABLE IF NOT EXISTS underwriting.four_point_inspection (
  inspection_id             varchar    COMMENT 'PK. One 4-point inspection.',
  submission_id             BIGINT    COMMENT 'FK -> submissions.submission_id.',
  form_title                varchar    COMMENT '4-POINT SYSTEM UPDATE VERIFICATION.',
  inspection_date           varchar    COMMENT 'Inspection date, ISO-8601.',
  property_address          varchar    COMMENT 'Address printed on the inspection.',
  named_insured             varchar    COMMENT 'Named insured.',
  year_built                INT       COMMENT 'Year built printed on the inspection.',
  inspector_name            varchar    COMMENT 'Inspector name.',
  license_number            varchar    COMMENT 'Inspector license number.',
  company_name              varchar    COMMENT 'Inspection company.',
  signature_detected        BOOLEAN   COMMENT 'True when a signature is detected.',
  date_signed               varchar    COMMENT 'Signature date, ISO-8601.'
)
COMMENT '4-point roof, plumbing, electrical, and HVAC inspection.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['submission_id'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.primary_key', 'llm.foreign_keys', 'llm.grain'], ARRAY['underwriting', 'FourPointInspection', 'inspection_id', 'submission_id->submissions.submission_id', 'one 4-point inspection'])
);


CREATE TABLE IF NOT EXISTS underwriting.four_point_system (
  system_id                 varchar    COMMENT 'PK. One inspected system.',
  inspection_id             varchar    COMMENT 'FK -> four_point_inspection.inspection_id.',
  submission_id             BIGINT    COMMENT 'FK -> submissions.submission_id.',
  system_name               varchar    COMMENT 'roof, plumbing, electrical, or hvac.',
  system_type               varchar    COMMENT 'System description printed on the form.',
  year_last_updated         INT       COMMENT 'Year the system was last updated.',
  update_type               varchar    COMMENT 'Full Replacement, Partial Replacement, or Original.',
  notes                     varchar    COMMENT 'Inspector notes for the system.'
)
COMMENT 'Roof, plumbing, electrical, and HVAC rows on a 4-point inspection.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['submission_id'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.primary_key', 'llm.foreign_keys', 'llm.grain'], ARRAY['underwriting', 'FourPointSystem', 'system_id', 'inspection_id->four_point_inspection.inspection_id;submission_id->submissions.submission_id', 'one system on a 4-point inspection'])
);
