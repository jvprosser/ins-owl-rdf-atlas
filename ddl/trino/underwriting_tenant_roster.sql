-- Trino Iceberg port of ddl/hive_iceberg/underwriting_tenant_roster.sql.
-- Select the Iceberg catalog before running. Schema names match the Hive databases.
-- =============================================================================
-- Tenant roster — Trino Iceberg DDL
-- =============================================================================
-- Engine target : Trino Iceberg v2
-- Database      : underwriting
-- Prerequisite  : underwriting_iceberg.sql already applied
--
-- tenant-roster-scanned.json is the Oakridge Plaza roster as of 2026-11-15.
-- Four units total 18500 sq ft, vacancy is 0, and the signature is present.
-- Units A–D and their areas match the ACORD 810 rent roll.
-- Unit A states there is no commercial cooking.
-- Word scores stay on ocr_word. The lowest word on the page is Manager at 0.812.
-- =============================================================================

USE underwriting;


CREATE TABLE IF NOT EXISTS underwriting.tenant_roster (
  roster_id                     varchar    COMMENT 'PK. One tenant roster.',
  submission_id                 BIGINT    COMMENT 'FK -> submissions.submission_id.',
  named_insured                 varchar    COMMENT 'Named insured.',
  property_address              varchar    COMMENT 'Property address.',
  as_of_date                    varchar    COMMENT 'Roster date, ISO-8601.',
  total_rentable_area_sq_ft     INT       COMMENT 'Total rentable area.',
  occupied_area_sq_ft           INT       COMMENT 'Occupied area.',
  vacant_area_sq_ft             INT       COMMENT 'Vacant area.',
  vacancy_rate_percentage       DOUBLE    COMMENT 'Vacancy rate as printed, e.g. 0.0.',
  total_units                   INT       COMMENT 'Unit count printed on the summary.',
  certified_by                  varchar    COMMENT 'Certifying party.',
  signature_detected            BOOLEAN   COMMENT 'True when a certification signature is detected.'
)
COMMENT 'Tenant roster header and building occupancy summary.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['submission_id'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.primary_key', 'llm.foreign_keys', 'llm.grain'], ARRAY['underwriting', 'TenantRoster', 'roster_id', 'submission_id->submissions.submission_id', 'one tenant roster'])
);


CREATE TABLE IF NOT EXISTS underwriting.tenant_roster_unit (
  unit_id                       varchar    COMMENT 'PK. One roster unit.',
  roster_id                     varchar    COMMENT 'FK -> tenant_roster.roster_id.',
  submission_id                 BIGINT    COMMENT 'FK -> submissions.submission_id.',
  unit_number                   varchar    COMMENT 'Unit letter or number.',
  tenant_name                   varchar    COMMENT 'Tenant name.',
  area_sq_ft                    INT       COMMENT 'Unit area.',
  percent_of_total_area         DOUBLE    COMMENT 'Share of building area as printed.',
  business_classification       varchar    COMMENT 'Business classification.',
  operations_description        varchar    COMMENT 'Operations description.',
  lease_expiration              varchar    COMMENT 'Lease expiration, ISO-8601.'
)
COMMENT 'Units on a tenant roster.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['submission_id'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.primary_key', 'llm.foreign_keys', 'llm.grain'], ARRAY['underwriting', 'TenantRosterUnit', 'unit_id', 'roster_id->tenant_roster.roster_id;submission_id->submissions.submission_id', 'one unit on a tenant roster'])
);
