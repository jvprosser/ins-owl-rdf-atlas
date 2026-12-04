-- Trino Iceberg port of ddl/hive_iceberg/underwriting_rental_value.sql.
-- Select the Iceberg catalog before running. Schema names match the Hive databases.
-- =============================================================================
-- ACORD 810 rental value worksheet — Trino Iceberg DDL
-- =============================================================================
-- Engine target : Trino Iceberg v2
-- Database      : underwriting
-- Prerequisite  : underwriting_iceberg.sql and underwriting_sov.sql applied
--
-- businessincome-rentalvalue-scanned.json is one ACORD 810 (2015/12) page
-- for Oakridge Plaza, premises 001 / building 001. Coverage basis is
-- Rental Value Only. Net rental value and the selected limit are both
-- 480000, which is the business income line on the statement of values.
-- The rent roll sums to annual gross rent 435000 and to 18500 square feet.
-- Word scores stay on ocr_word. On this page the words under 0.8 are
-- Rostova 0.658, Elena 0.712, and 1/3 0.742.
-- =============================================================================

USE underwriting;


CREATE TABLE IF NOT EXISTS underwriting.rental_value_worksheet (
  worksheet_id                  varchar    COMMENT 'PK. One ACORD 810 worksheet.',
  submission_id                 BIGINT    COMMENT 'FK -> submissions.submission_id.',
  form_number                   varchar    COMMENT 'ACORD 810.',
  form_edition                  varchar    COMMENT '2015/12.',
  worksheet_date                varchar    COMMENT 'Worksheet date, ISO-8601.',
  named_insured                 varchar    COMMENT 'Named insured.',
  premises_number               varchar    COMMENT 'Premises number, e.g. 001.',
  building_number               varchar    COMMENT 'Building number, e.g. 001.',
  premises_address              varchar    COMMENT 'Address printed on the worksheet.',
  coverage_type                 varchar    COMMENT 'Rental Value Only, Business Income, or BI & Extra Expense.',
  financial_period              varchar    COMMENT 'Projection period printed on the worksheet.',
  annual_gross_rent             BIGINT    COMMENT 'Occupied-space annual gross rent.',
  tenant_contributions          BIGINT    COMMENT 'Tenant taxes, CAM, and insurance contributions.',
  fair_rental_value_vacant      BIGINT    COMMENT 'Fair rental value of vacant space.',
  total_gross_rental_income     BIGINT    COMMENT 'Sum of gross rent, contributions, and vacant rental value.',
  janitorial_services           BIGINT    COMMENT 'Non-continuing janitorial expense.',
  landscaping_and_snow_removal  BIGINT    COMMENT 'Non-continuing landscaping and snow removal.',
  utilities                     BIGINT    COMMENT 'Non-continuing utilities.',
  ordinary_payroll              BIGINT    COMMENT 'Non-continuing ordinary payroll.',
  property_management_fees      BIGINT    COMMENT 'Variable property management fees.',
  total_deductions              BIGINT    COMMENT 'Sum of the non-continuing expenses.',
  net_rental_value              BIGINT    COMMENT 'Total gross rental income minus total deductions.',
  selected_limit                BIGINT    COMMENT 'Selected limit of insurance.',
  monthly_limitation            varchar    COMMENT 'Monthly limitation fraction, e.g. 1/3.',
  coinsurance_percentage        varchar    COMMENT 'Coinsurance percent, or empty when the worksheet says N/A.'
)
COMMENT 'ACORD 810 business income / extra expense / rental value worksheet.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['submission_id'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.primary_key', 'llm.foreign_keys', 'llm.grain'], ARRAY['underwriting', 'RentalValueWorksheet', 'worksheet_id', 'submission_id->submissions.submission_id', 'one rental value worksheet'])
);


CREATE TABLE IF NOT EXISTS underwriting.rental_value_tenant (
  tenant_id                     varchar    COMMENT 'PK. One rent-roll unit.',
  worksheet_id                  varchar    COMMENT 'FK -> rental_value_worksheet.worksheet_id.',
  submission_id                 BIGINT    COMMENT 'FK -> submissions.submission_id.',
  unit                          varchar    COMMENT 'Unit letter or number.',
  tenant_name                   varchar    COMMENT 'Tenant name.',
  square_footage                INT       COMMENT 'Unit area in square feet.',
  annual_base_rent              BIGINT    COMMENT 'Annual base rent.'
)
COMMENT 'Rent roll lines on an ACORD 810 worksheet.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['submission_id'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.primary_key', 'llm.foreign_keys', 'llm.grain'], ARRAY['underwriting', 'RentalValueTenant', 'tenant_id', 'worksheet_id->rental_value_worksheet.worksheet_id;submission_id->submissions.submission_id', 'one tenant on a rental value worksheet'])
);
