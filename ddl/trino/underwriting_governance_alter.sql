-- Trino Iceberg port of ddl/hive_iceberg/underwriting_governance_alter.sql.
-- Select the Iceberg catalog before running. Schema names match the Hive databases.
-- =============================================================================
-- Underwriting governance columns for playbook 2.2.0
-- Prerequisite: underwriting_iceberg.sql already applied
-- =============================================================================
-- Adds the facts P00–P40 read. Existing rows stay null until
-- underwriting_governance_seed.sql runs.
-- =============================================================================

USE underwriting;

ALTER TABLE underwriting.submissions ADD COLUMN IF NOT EXISTS naics_code            varchar;
ALTER TABLE underwriting.submissions ADD COLUMN IF NOT EXISTS has_ofac_match        BOOLEAN;
ALTER TABLE underwriting.submissions ADD COLUMN IF NOT EXISTS siu_score             INT;
ALTER TABLE underwriting.submissions ADD COLUMN IF NOT EXISTS tax_lien_unresolved   BOOLEAN;

ALTER TABLE underwriting.property_risk_scores ADD COLUMN IF NOT EXISTS has_survey_on_file    BOOLEAN;
ALTER TABLE underwriting.property_risk_scores ADD COLUMN IF NOT EXISTS survey_age_months     INT;
ALTER TABLE underwriting.property_risk_scores ADD COLUMN IF NOT EXISTS wind_tier             INT;
ALTER TABLE underwriting.property_risk_scores ADD COLUMN IF NOT EXISTS has_recent_cat_run    BOOLEAN;
ALTER TABLE underwriting.property_risk_scores ADD COLUMN IF NOT EXISTS construction_type     varchar;
ALTER TABLE underwriting.property_risk_scores ADD COLUMN IF NOT EXISTS year_built            INT;
ALTER TABLE underwriting.property_risk_scores ADD COLUMN IF NOT EXISTS wiring_updated        BOOLEAN;
ALTER TABLE underwriting.property_risk_scores ADD COLUMN IF NOT EXISTS protection_class      varchar;
ALTER TABLE underwriting.property_risk_scores ADD COLUMN IF NOT EXISTS has_sprinklers        BOOLEAN;
ALTER TABLE underwriting.property_risk_scores ADD COLUMN IF NOT EXISTS square_footage        INT;

ALTER TABLE underwriting.loss_history_summary ADD COLUMN IF NOT EXISTS claims_count_36m      INT;
ALTER TABLE underwriting.loss_history_summary ADD COLUMN IF NOT EXISTS total_incurred_36m    BIGINT;
ALTER TABLE underwriting.loss_history_summary ADD COLUMN IF NOT EXISTS financial_score       INT;
