-- Trino Iceberg port of ddl/hive_iceberg/underwriting_large_loss.sql.
-- Select the Iceberg catalog before running. Schema names match the Hive databases.
-- =============================================================================
-- Large loss narrative — Trino Iceberg DDL
-- =============================================================================
-- Engine target : Trino Iceberg v2
-- Database      : underwriting
-- Prerequisite  : underwriting_iceberg.sql already applied
--
-- large-loss-narrative-scanned.json is a signed narrative for Oakridge Plaza.
-- Loss date 2024-02-18, amount 14250. The Apex invoice lines sum to 14250
-- and the invoice is paid in full. That date is before the Hartford loss
-- run terms that start 12/01/2024.
-- Word scores stay on ocr_word. The words under 0.8 are Rostova 0.741 and
-- Elena 0.768.
-- =============================================================================

USE underwriting;


CREATE TABLE IF NOT EXISTS underwriting.large_loss_narrative (
  narrative_id              varchar    COMMENT 'PK. One large loss narrative.',
  submission_id             BIGINT    COMMENT 'FK -> submissions.submission_id.',
  named_insured             varchar    COMMENT 'Named insured.',
  date_prepared             varchar    COMMENT 'Date prepared, ISO-8601.',
  related_claim_date        varchar    COMMENT 'Date of loss, ISO-8601.',
  related_claim_amount      BIGINT    COMMENT 'Claim amount in whole currency units.',
  author                    varchar    COMMENT 'Narrative author.',
  author_title              varchar    COMMENT 'Author title.',
  claim_description         varchar    COMMENT 'Loss narrative.',
  future_mitigation         varchar    COMMENT 'Steps taken to prevent recurrence.',
  signature_detected        BOOLEAN   COMMENT 'True when the narrative signature is detected.',
  contractor_name           varchar    COMMENT 'Invoice contractor.',
  invoice_number            varchar    COMMENT 'Invoice number.',
  invoice_date              varchar    COMMENT 'Invoice date, ISO-8601.',
  invoice_total             BIGINT    COMMENT 'Invoice total in whole currency units.',
  invoice_status            varchar    COMMENT 'Paid in Full or another status printed on the invoice.'
)
COMMENT 'Large loss narrative and the remediation invoice header.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['submission_id'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.primary_key', 'llm.foreign_keys', 'llm.grain'], ARRAY['underwriting', 'LargeLossNarrative', 'narrative_id', 'submission_id->submissions.submission_id', 'one large loss narrative'])
);


CREATE TABLE IF NOT EXISTS underwriting.large_loss_invoice_line (
  line_id                   varchar    COMMENT 'PK. One invoice line.',
  narrative_id              varchar    COMMENT 'FK -> large_loss_narrative.narrative_id.',
  submission_id             BIGINT    COMMENT 'FK -> submissions.submission_id.',
  description               varchar    COMMENT 'Line description.',
  amount                    BIGINT    COMMENT 'Line amount in whole currency units.'
)
COMMENT 'Remediation invoice lines for a large loss narrative.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['submission_id'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.primary_key', 'llm.foreign_keys', 'llm.grain'], ARRAY['underwriting', 'LargeLossInvoiceLine', 'line_id', 'narrative_id->large_loss_narrative.narrative_id;submission_id->submissions.submission_id', 'one remediation invoice line'])
);


CREATE TABLE IF NOT EXISTS underwriting.large_loss_remediation (
  action_id                 varchar    COMMENT 'PK. One remediation step.',
  narrative_id              varchar    COMMENT 'FK -> large_loss_narrative.narrative_id.',
  submission_id             BIGINT    COMMENT 'FK -> submissions.submission_id.',
  action_text               varchar    COMMENT 'Remediation action.'
)
COMMENT 'Remediation steps listed on a large loss narrative.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['submission_id'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.primary_key', 'llm.foreign_keys', 'llm.grain'], ARRAY['underwriting', 'LargeLossRemediation', 'action_id', 'narrative_id->large_loss_narrative.narrative_id;submission_id->submissions.submission_id', 'one remediation step'])
);
