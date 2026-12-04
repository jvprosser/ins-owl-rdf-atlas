-- Trino Iceberg port of ddl/hive_iceberg/underwriting_iceberg.sql.
-- Select the Iceberg catalog before running. Schema names match the Hive databases.
-- =============================================================================
-- Underwriting submissions — Trino Iceberg DDL
-- =============================================================================
-- Engine target : Trino Iceberg v2
-- Database      : underwriting
-- Demo cases    : 9100 decline class, 9101 inspection boundary,
--                 9102 survey then flood referral, 9103 straight-through,
--                 9104 senior referral, 9105 human review,
--                 9106 TIV knockout, 9107 unassigned (then bind)
-- submission_id is the bigint surrogate. submission_number is SUB-9100.
--
-- JSON contract (Studio / MCP): packs/underwriting/fixtures/
-- CREATE TABLE shape: COMMENT, then WITH (format_version, partitioning, extra_properties).
-- =============================================================================

CREATE SCHEMA IF NOT EXISTS underwriting;
USE underwriting;


CREATE TABLE IF NOT EXISTS underwriting.submissions (
  submission_id             BIGINT    COMMENT 'PK. Studio claim_id (9200).',
  submission_number         varchar    COMMENT 'Business key (SUB-9200). Not the lookup id.',
  producer_id               varchar    COMMENT 'Producer / broker identifier.',
  applicant_tax_id          varchar    COMMENT 'Applicant tax id (demo values only).',
  line_of_business          varchar    COMMENT 'Primary line, e.g. COMMERCIAL_PROPERTY.',
  class_code                varchar    COMMENT 'Appetite class code.',
  total_insured_value       BIGINT    COMMENT 'Total insured value in whole currency units.',
  submission_timestamp      timestamp(6) COMMENT 'When the submission was ingested.',
  submission_status_code    varchar    COMMENT 'OPEN | DECLINED | QUOTED | REFERRED.'
)
COMMENT 'Underwriting submission spine (one row per Studio claim_id).'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['submission_status_code'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.primary_key', 'llm.grain'], ARRAY['underwriting', 'Submission', 'submission_id', 'one submission'])
);


CREATE TABLE IF NOT EXISTS underwriting.mvr_reports (
  mvr_id                    varchar    COMMENT 'PK. Motor vehicle report id.',
  submission_id             BIGINT    COMMENT 'FK -> submissions.submission_id.',
  violation_count           INT       COMMENT 'Count of violations on the report.',
  major_violation           BOOLEAN   COMMENT 'True when a major violation is present.',
  report_status_code        varchar    COMMENT 'ON_FILE | REQUESTED.'
)
COMMENT 'Motor vehicle report rows for a submission.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['report_status_code'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.primary_key', 'llm.foreign_keys', 'llm.grain'], ARRAY['underwriting', 'MvrReport', 'mvr_id', 'submission_id->submissions.submission_id', 'one MVR report'])
);


CREATE TABLE IF NOT EXISTS underwriting.property_risk_scores (
  risk_score_id             varchar    COMMENT 'PK. Property risk score id.',
  submission_id             BIGINT    COMMENT 'FK -> submissions.submission_id.',
  is_in_flood_plain         BOOLEAN   COMMENT 'True when the location is in a flood plain.',
  inspection_completed      BOOLEAN   COMMENT 'True when the property inspection is on file.',
  flood_zone                varchar    COMMENT 'Flood zone code, or NONE.'
)
COMMENT 'Property flood and inspection flags for CEL routing.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['flood_zone'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.primary_key', 'llm.foreign_keys', 'llm.grain'], ARRAY['underwriting', 'PropertyRiskScore', 'risk_score_id', 'submission_id->submissions.submission_id', 'one property risk score'])
);


CREATE TABLE IF NOT EXISTS underwriting.loss_history_summary (
  loss_summary_id           varchar    COMMENT 'PK. Loss history summary id.',
  submission_id             BIGINT    COMMENT 'FK -> submissions.submission_id.',
  prior_claims_count        INT       COMMENT 'Prior claims counted for referral and bind.',
  has_open_loss_past_36m    BOOLEAN   COMMENT 'True when an open loss exists in the past 36 months.',
  financial_stability_tier  varchar    COMMENT 'A | B | C. Rating table key.'
)
COMMENT 'Loss history and financial stability tier for a submission.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['financial_stability_tier'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.primary_key', 'llm.foreign_keys', 'llm.grain'], ARRAY['underwriting', 'LossHistorySummary', 'loss_summary_id', 'submission_id->submissions.submission_id', 'one loss history summary'])
);


CREATE TABLE IF NOT EXISTS underwriting.appetite_class_codes (
  class_code                varchar    COMMENT 'PK. Class code (4812 and 5921 are prohibited).',
  appetite_status_code      varchar    COMMENT 'PROHIBITED | ACCEPT.'
)
COMMENT 'Governed appetite list. Playbook CEL is the runtime knockout.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['appetite_status_code'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.primary_key', 'llm.grain'], ARRAY['underwriting', 'AppetiteClassCode', 'class_code', 'one class code'])
);


CREATE TABLE IF NOT EXISTS underwriting.submission_decline (
  decline_id                varchar    COMMENT 'PK. Decline row id.',
  submission_id             BIGINT    COMMENT 'FK -> submissions.submission_id.',
  reason_code               varchar    COMMENT 'Allow-listed reason. OUT_OF_APPETITE.',
  run_id                    varchar    COMMENT 'Agent run id.',
  created_at                timestamp(6) COMMENT 'Row creation timestamp.'
)
COMMENT 'Playbook decline write (write_submission_decline).'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['reason_code'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.primary_key', 'llm.foreign_keys', 'llm.grain'], ARRAY['underwriting', 'SubmissionDecline', 'decline_id', 'submission_id->submissions.submission_id', 'one decline'])
);


CREATE TABLE IF NOT EXISTS underwriting.quote_issuance (
  quote_id                  varchar    COMMENT 'PK. Indicative quote id.',
  submission_id             BIGINT    COMMENT 'FK -> submissions.submission_id.',
  rating_tier               varchar    COMMENT 'A | B | C | STANDARD. Computed by the catalog.',
  premium_cents             BIGINT    COMMENT 'Premium in cents. Computed by the catalog.',
  run_id                    varchar    COMMENT 'Agent run id.',
  created_at                timestamp(6) COMMENT 'Row creation timestamp.'
)
COMMENT 'Indicative quote write (write_quote_issuance). Premium is not an agent argument.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['rating_tier'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.primary_key', 'llm.foreign_keys', 'llm.grain'], ARRAY['underwriting', 'QuoteIssuance', 'quote_id', 'submission_id->submissions.submission_id', 'one indicative quote'])
);


CREATE TABLE IF NOT EXISTS underwriting.data_enrichment_request (
  enrichment_id             varchar    COMMENT 'PK. Third-party data request id.',
  submission_id             BIGINT    COMMENT 'FK -> submissions.submission_id.',
  provider_type             varchar    COMMENT 'Allow-listed provider. INSPECTION.',
  run_id                    varchar    COMMENT 'Agent run id.',
  created_at                timestamp(6) COMMENT 'Row creation timestamp.'
)
COMMENT 'Inspection / data order (write_data_enrichment_request).'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['provider_type'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.primary_key', 'llm.foreign_keys', 'llm.grain'], ARRAY['underwriting', 'DataEnrichmentRequest', 'enrichment_id', 'submission_id->submissions.submission_id', 'one enrichment request'])
);


CREATE TABLE IF NOT EXISTS underwriting.referral_queue (
  referral_id               varchar    COMMENT 'PK. Referral row id.',
  submission_id             BIGINT    COMMENT 'FK -> submissions.submission_id.',
  queue_code                varchar    COMMENT 'SENIOR_UW.',
  run_id                    varchar    COMMENT 'Agent run id.',
  created_at                timestamp(6) COMMENT 'Row creation timestamp.'
)
COMMENT 'Senior underwriter queue (write_referral_queue).'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['queue_code'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.primary_key', 'llm.foreign_keys', 'llm.grain'], ARRAY['underwriting', 'ReferralQueue', 'referral_id', 'submission_id->submissions.submission_id', 'one referral'])
);


CREATE TABLE IF NOT EXISTS underwriting.person (
  party_id                  BIGINT    COMMENT 'PK. Demo underwriter party id (14 = Riley Cho).',
  first_name                varchar    COMMENT 'Given name.',
  last_name                 varchar    COMMENT 'Family name.'
)
COMMENT 'Person rows for underwriter assignment. Demo owner is party 14.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['party_id'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.primary_key', 'llm.grain'], ARRAY['underwriting', 'Person', 'party_id', 'one person'])
);


CREATE TABLE IF NOT EXISTS underwriting.submission_party_role (
  submission_party_role_id  varchar    COMMENT 'PK. Surrogate for a party playing a role on a submission.',
  submission_id             BIGINT    COMMENT 'FK -> submissions.submission_id.',
  party_id                  BIGINT    COMMENT 'FK -> person.party_id.',
  role_type_code            varchar    COMMENT 'UNDERWRITER.',
  assigned_at               timestamp(6) COMMENT 'When the role assignment started.',
  unassigned_at             timestamp(6) COMMENT 'When the role assignment ended; NULL if current.',
  is_current_assignment     BOOLEAN   COMMENT 'True for the active assignment of this role type.',
  created_at                timestamp(6) COMMENT 'Row creation timestamp.'
)
COMMENT 'Current and historical underwriter assignment. Authoritative owner of a submission.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['role_type_code', 'is_current_assignment'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.primary_key', 'llm.foreign_keys', 'llm.grain'], ARRAY['underwriting', 'SubmissionPartyRole', 'submission_party_role_id', 'submission_id->submissions.submission_id;party_id->person.party_id', 'one role assignment on a submission'])
);


CREATE TABLE IF NOT EXISTS underwriting.agent_run_audit (
  run_id                    varchar    COMMENT 'PK part. Agent Studio / workflow run id.',
  event_ts                  timestamp(6) COMMENT 'Event timestamp UTC.',
  claim_id                  varchar    COMMENT 'Studio claim_id / submission id.',
  event_type                varchar    COMMENT 'Playbook next_step or audit event type.',
  next_step                 varchar    COMMENT 'Playbook step id.',
  agent_role                varchar    COMMENT 'Worker role id.',
  lane                      varchar    COMMENT 'Routing lane.',
  needs_llm                 BOOLEAN   COMMENT 'Whether LLM tools were allowed.',
  terminal                  BOOLEAN   COMMENT 'Whether router marked terminal.',
  reason_probe_ids          varchar    COMMENT 'JSON array of probe ids.',
  payload_json              varchar    COMMENT 'playbook_version, cel, and lake snapshot.'
)
COMMENT 'Append-only underwriting decision audit (Impala table-append).'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['run_id'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class'], ARRAY['underwriting_agent', 'AgentRunAuditEvent'])
);


CREATE TABLE IF NOT EXISTS underwriting.agent_run_evidence (
  run_id                    varchar    COMMENT 'FK/logical -> agent_run_audit.run_id.',
  evidence_ts               timestamp(6) COMMENT 'Evidence timestamp UTC.',
  claim_id                  varchar    COMMENT 'Studio claim_id / submission id.',
  evidence_type             varchar    COMMENT 'VALIDATION|WORKER_OUTPUT|other.',
  probe_id                  varchar    COMMENT 'Optional probe id.',
  content_format            varchar    COMMENT 'json|text.',
  content_text              varchar    COMMENT 'Evidence payload.',
  content_uri               varchar    COMMENT 'Optional external URI.'
)
COMMENT 'Evidence artifacts for an underwriting agent run.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['run_id'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class'], ARRAY['underwriting_agent', 'AgentRunEvidence'])
);
