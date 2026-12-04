-- Trino Iceberg port of ddl/hive_iceberg/car_insurance_claims_iceberg.sql.
-- Select the Iceberg catalog before running. Schema names match the Hive databases.
-- =============================================================================
-- Car Insurance Claims — Trino Iceberg DDL
-- =============================================================================
-- Engine target : Trino with the Iceberg connector
-- Format        : Iceberg v2, Parquet data files (default write format)
-- Database      : car_insurance_claims
--
-- PURPOSE
--   Physical schema for a personal auto Property and Casualty (P&C) claims
--   warehouse, aligned to Association for Cooperative Operations Research and
--   Development (ACORD) / Object Management Group (OMG) P&C concepts and ready
--   for mapping into a Web Ontology Language (OWL) Terminological Box (TBox)
--   and Resource Description Framework (RDF) Assertion Box (ABox).
--
-- PLANNING DECISIONS (accepted)
--   D1  Lifecycle          : wide-row claim_lifecycle + claim_lifecycle_event (high-value add)
--   D2  Reserves           : claim_reserve + claim_reserve_component (+ txn)
--   D3  Parties            : party + person/organization + party roles
--   D4  Vehicle–Policy     : policy_insurable_object (=1 active link pattern)
--   D5  Reserve history    : claim_reserve_transaction allowed; is_current flag
--   D6  Identity           : surrogate keys; business keys documented for OWL
--   D7  Post-MVT axis      : light standards alignment in properties; then dict
--   D8  Coverage           : first-class coverage + policy_coverage
--   D9  Loss vs claim      : loss_event + claim
--   D10 Money              : DECIMAL(18,2) + ISO 4217 currency_code
--   D11 Codes              : ref_code_list / ref_code (SKOS-ready)
--   D12 PII                : person holds PII; organization for vendors/firms
--
-- HIGH-VALUE EXTENSION (accepted): drivers, geo_location, police report, fault,
--   injuries, damage assessment, claim folder/documents, settlement offers,
--   subrogation, recoveries, litigation, fraud/SIU assessment, other insurance,
--   lifecycle events.
--
-- ACRONYMS (defined once for agent / Large Language Model (LLM) context)
--   ACORD  Association for Cooperative Operations Research and Development
--   ABox   Assertion Box (OWL instance data)
--   BI     Bodily Injury
--   CDP    Cloudera Data Platform
--   DDL    Data Definition Language
--   FIBO   Financial Industry Business Ontology
--   FK     Foreign Key
--   FNOL   First Notice of Loss
--   IBNR   Incurred But Not Reported (reserve concept; not modeled as table yet)
--   IRI    Internationalized Resource Identifier
--   ISO    International Organization for Standardization
--   LLM    Large Language Model
--   MVT    Minimal Viable TBox
--   OEM    Original Equipment Manufacturer
--   OMG    Object Management Group
--   OWL    Web Ontology Language
--   P&C    Property and Casualty
--   PD     Property Damage
--   PII    Personally Identifiable Information
--   PK     Primary Key
--   RDF    Resource Description Framework
--   SHACL  Shapes Constraint Language
--   SIU    Special Investigations Unit (fraud investigation function)
--   SKOS   Simple Knowledge Organization System
--   SWRL   Semantic Web Rule Language
--   TBox   Terminological Box (OWL schema: classes, properties, axioms)
--   VIN    Vehicle Identification Number
--
-- ENTITY RELATIONSHIP SPINE (logical FK graph; not Hive-enforced)
--   party 1──1 person | organization
--   party 1──* party_postal_address
--   party 1──* policy_party_role *──1 insurance_policy
--   party 1──1 driver (driver is a person party specialization)
--   geo_location (first-class) <- loss_event, police_report
--   insurance_policy 1──* policy_coverage *──1 coverage
--   insurance_policy 1──* policy_insurable_object *──1 insurable_object
--   insurance_policy 1──* policy_driver *──1 driver
--   insurable_object 1──1 vehicle
--   loss_event 1──* claim
--   loss_event 1──* loss_driver *──1 driver
--   loss_event 0──1 geo_location
--   loss_event 0──* police_report
--   insurance_policy 1──* claim
--   claim 0──1 insurable_object (vehicle)
--   claim 0──1 policy_coverage
--   claim 1──* claim_party_role *──1 party
--   claim 1──* claim_lifecycle
--   claim 1──* claim_lifecycle_event
--   claim 1──* claim_reserve 1──* claim_reserve_component
--   claim_reserve 1──* claim_reserve_transaction
--   claim 1──* claim_payment
--   claim 1──* claim_recovery
--   claim 1──* repair_engagement *──1 party (vendor organization)
--   claim 1──* claim_injury *──1 party (injured person)
--   claim 1──* damage_assessment
--   claim 1──* fault_determination
--   claim 1──* claim_offer
--   claim 1──* subrogation_case
--   claim 1──* litigation_case
--   claim 1──* fraud_assessment
--   claim 1──* other_insurance
--   claim 1──1 claim_folder 1──* claim_document
--   subrogation_case / salvage / deductible -> claim_recovery
--
-- OWL / RDF MAPPING HINTS (see extra_properties llm.* on each table)
--   Tables map to owl:Class; columns to owl:DatatypeProperty or coded concepts;
--   FK columns map to owl:ObjectProperty. Preferred IRI pattern (D6):
--     https://example.org/ins/id/{TableCamel}/{surrogate_id}
--   Business keys (claim_number, policy_number, vin) are owl:hasKey candidates.
--
-- AGENT / LLM PROPERTY CONVENTION (custom extra_properties)
--   llm.domain                  Business domain tag
--   llm.ontology_class          Primary OWL class name for this table
--   llm.acord_concept           Closest ACORD information-model concept
--   llm.omg_pc_entity           Closest OMG P&C entity
--   llm.fibo_alignment          FIBO alignment note (often "extend")
--   llm.primary_key             Surrogate PK column(s)
--   llm.business_key            Natural / business key column(s)
--   llm.foreign_keys            Semicolon-separated child->parent.col refs
--   llm.object_properties       Suggested RDF object property names
--   llm.pii                     true|false|mixed — Personally Identifiable Info
--   llm.sensitivity             public|internal|confidential|restricted
--   llm.grain                   What one row represents
--   llm.partitioning_rationale  Why the Iceberg partition spec was chosen
--   llm.competency_questions    Questions this table helps answer
--   llm.related_tables          Neighbor tables for join discovery
--   llm.decision_refs           Planning decision ids that shaped this table
--   llm.notes                   Extra context for retrieval-augmented agents
--
-- NOTES
--   * Iceberg does not enforce PK/FK; relationships are documented for
--     humans, LLMs, and SHACL/OWL layers.
--   * Trino creates Iceberg tables with CREATE TABLE and a WITH clause.
--   * Adjust LOCATION via database managed location or cluster defaults.
-- =============================================================================

CREATE SCHEMA IF NOT EXISTS car_insurance_claims
COMMENT 'Personal auto P&C insurance warehouse: parties, policies, coverages, vehicles, loss events, claims, reserves, payments, repairs, plus high-value FNOL/claims entities (drivers, geo_location, police reports, fault, injuries, assessments, documents, offers, subrogation, recoveries, litigation, fraud/SIU, other insurance, lifecycle events). Iceberg analytics and OWL/RDF semantic mapping (ACORD/OMG/FIBO-aligned).';

USE car_insurance_claims;


-- =============================================================================
-- REFERENCE / CODE LISTS (SKOS-ready controlled vocabularies)
-- =============================================================================

CREATE TABLE IF NOT EXISTS car_insurance_claims.ref_code_list (
  code_list_id        varchar  COMMENT 'PK. Stable list identifier, e.g. CLAIM_STATUS, COVERAGE_TYPE, PARTY_ROLE_TYPE. Maps to skos:ConceptScheme.',
  code_list_name      varchar  COMMENT 'Human-readable name of the code list for UI and agent display.',
  description         varchar  COMMENT 'Long-form definition of the vocabulary purpose and ownership.',
  owning_steward      varchar  COMMENT 'Data steward team (e.g. Claims, Actuarial, Underwriting).',
  is_acord_aligned    BOOLEAN COMMENT 'True when values are intended to align with ACORD codelist semantics.',
  created_at          timestamp(6) COMMENT 'Row creation timestamp (UTC recommended).'
)
COMMENT 'SKOS-ready registry of controlled vocabularies (code lists) used across the car insurance claims domain. Each list groups allowable code_value rows in ref_code. Agents should resolve free-text status fields to these lists before reasoning.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.acord_concept', 'llm.omg_pc_entity', 'llm.fibo_alignment', 'llm.primary_key', 'llm.business_key', 'llm.foreign_keys', 'llm.object_properties', 'llm.pii', 'llm.sensitivity', 'llm.grain', 'llm.partitioning_rationale', 'llm.competency_questions', 'llm.related_tables', 'llm.decision_refs', 'llm.notes'], ARRAY['personal_auto_pc_claims', 'CodeList', 'Codelist', 'Code / Domain', 'extend: controlled vocabulary; align codes via SKOS', 'code_list_id', 'code_list_id', '', 'hasCode', 'false', 'internal', 'one controlled vocabulary / concept scheme', 'unpartitioned; small reference dimension', 'Which code lists exist? Which steward owns CLAIM_STATUS?', 'ref_code', 'D11', 'Seed lists: PARTY_TYPE, PARTY_ROLE_TYPE, POLICY_STATUS, POLICY_TYPE, COVERAGE_TYPE, CLAIM_STATUS, LOSS_CAUSE, RESERVE_TYPE, PAYMENT_CATEGORY, PAYMENT_STATUS, PAYEE_TYPE, PRIMARY_USE, GENDER, MARITAL_STATUS, ADDRESS_TYPE, ORGANIZATION_TYPE, LIMIT_BASIS, ESTIMATE_STATUS, RESERVE_STATUS, DRIVER_RELATIONSHIP, LICENSE_STATUS, INJURY_SEVERITY, BODY_REGION, ASSESSMENT_TYPE, OFFER_STATUS, SUBROGATION_STATUS, RECOVERY_TYPE, LITIGATION_STATUS, FRAUD_ASSESSMENT_OUTCOME, DOCUMENT_TYPE, FAULT_BASIS, LIFECYCLE_EVENT_TYPE, LOCATION_TYPE, OTHER_INSURANCE_TYPE.'])
);


CREATE TABLE IF NOT EXISTS car_insurance_claims.ref_code (
  code_list_id        varchar  COMMENT 'FK -> ref_code_list.code_list_id. Concept scheme membership.',
  code_value          varchar  COMMENT 'PK part. Machine code, e.g. OPEN, COLLISION, ADJUSTER. Maps to skos:Concept notation.',
  code_label          varchar  COMMENT 'Display label (skos:prefLabel).',
  description         varchar  COMMENT 'Definition (skos:definition). Critical for LLM disambiguation.',
  is_active           BOOLEAN COMMENT 'Soft-deprecate codes without breaking historical facts.',
  sort_order          INT     COMMENT 'Optional UI / report ordering.',
  parent_code_value   varchar  COMMENT 'Optional hierarchy within the same list (skos:broader).',
  external_acord_code varchar  COMMENT 'Optional ACORD codelist value for interoperability.',
  created_at          timestamp(6) COMMENT 'Row creation timestamp (UTC recommended).'
)
COMMENT 'Allowable coded values for a ref_code_list. Use these codes in transactional tables (*_code columns) instead of free text so OWL enumerations and SHACL in-value constraints stay stable.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['code_list_id'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.acord_concept', 'llm.omg_pc_entity', 'llm.fibo_alignment', 'llm.primary_key', 'llm.business_key', 'llm.foreign_keys', 'llm.object_properties', 'llm.pii', 'llm.sensitivity', 'llm.grain', 'llm.partitioning_rationale', 'llm.competency_questions', 'llm.related_tables', 'llm.decision_refs', 'llm.notes'], ARRAY['personal_auto_pc_claims', 'CodeValue', 'Codelist value', 'Code', 'extend: SKOS concept; optional exactMatch to ACORD', 'code_list_id+code_value', 'code_list_id+code_value', 'code_list_id->ref_code_list.code_list_id', 'inCodeList;broaderCode', 'false', 'internal', 'one code value within a list', 'identity partition on code_list_id for list-scoped scans', 'What does claim_status_code=REOPENED mean? Valid payee_type_code values?', 'ref_code_list', 'D11', 'Composite PK is logical only. Prefer joining on (code_list_id, code_value).'])
);


-- =============================================================================
-- PARTY MODEL (ACORD / OMG Party + Person / Organization)
-- =============================================================================

CREATE TABLE IF NOT EXISTS car_insurance_claims.party (
  party_id            BIGINT  COMMENT 'PK. Surrogate party identifier. OWL IRI local name candidate.',
  party_type_code     varchar  COMMENT 'FK-code -> ref_code(PARTY_TYPE): PERSON | ORGANIZATION. Discriminator for person vs organization subtype tables.',
  created_at          timestamp(6) COMMENT 'Party record creation timestamp.',
  source_system       varchar  COMMENT 'System of record that minted party_id (lineage for agents).'
)
COMMENT 'Canonical Party hub (ACORD/OMG). Every person or organization that can play roles on policies or claims has exactly one party_id. Do not store PII here; see person and party_postal_address.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['party_type_code'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.acord_concept', 'llm.omg_pc_entity', 'llm.fibo_alignment', 'llm.primary_key', 'llm.business_key', 'llm.foreign_keys', 'llm.object_properties', 'llm.pii', 'llm.sensitivity', 'llm.grain', 'llm.partitioning_rationale', 'llm.competency_questions', 'llm.related_tables', 'llm.decision_refs', 'llm.notes'], ARRAY['personal_auto_pc_claims', 'Party', 'Party', 'Party', 'subClassOf FIBO independent party / legal person patterns where applicable', 'party_id', '', '', 'hasPersonDetail;hasOrganizationDetail;hasPostalAddress;playsPolicyRole;playsClaimRole', 'false', 'internal', 'one party (person or organization)', 'identity partition on party_type_code for subtype-oriented scans', 'Is party X a person or organization? What roles does party X play?', 'person;organization;party_postal_address;policy_party_role;claim_party_role;repair_engagement', 'D3,D12', 'Subtype exclusivity: PERSON rows must exist in person; ORGANIZATION rows in organization.'])
);


CREATE TABLE IF NOT EXISTS car_insurance_claims.person (
  party_id                 BIGINT  COMMENT 'PK/FK -> party.party_id where party_type_code=PERSON.',
  first_name               varchar  COMMENT 'PII. Given name.',
  last_name                varchar  COMMENT 'PII. Family name.',
  birth_date               DATE    COMMENT 'PII. Date of birth (canonical name; was date_of_birth).',
  gender_code              varchar  COMMENT 'Code -> ref_code(GENDER).',
  marital_status_code      varchar  COMMENT 'Code -> ref_code(MARITAL_STATUS).',
  email_address            varchar  COMMENT 'PII. Primary email (was email).',
  phone_number             varchar  COMMENT 'PII. Primary phone in E.164 when possible.',
  customer_tenure_years    INT     COMMENT 'Years as customer; underwriting/risk feature.',
  prior_claims_count       INT     COMMENT 'Count of prior claims known at underwriting/servicing time.',
  prior_fraud_indicator    BOOLEAN COMMENT 'Prior fraud history indicator (was prior_fraud_flag).',
  created_at               timestamp(6) COMMENT 'Person detail creation timestamp.'
)
COMMENT 'Person subtype of Party. Holds demographic and contact PII for individual policyholders, claimants, adjusters (if persons), attorneys, etc. Migrated from legacy policyholders table plus other person roles.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.acord_concept', 'llm.omg_pc_entity', 'llm.fibo_alignment', 'llm.primary_key', 'llm.business_key', 'llm.foreign_keys', 'llm.object_properties', 'llm.pii', 'llm.sensitivity', 'llm.grain', 'llm.partitioning_rationale', 'llm.competency_questions', 'llm.related_tables', 'llm.decision_refs', 'llm.notes'], ARRAY['personal_auto_pc_claims', 'Person', 'Person', 'Person', 'subClassOf FIBO Person / human being concepts', 'party_id', '', 'party_id->party.party_id', 'detailOfParty', 'true', 'restricted', 'one natural person party', 'unpartitioned or cluster-default; PII table — restrict access', 'Who is the person behind party_id? Prior fraud or claims history?', 'party;party_postal_address;policy_party_role;claim_party_role', 'D3,D12', 'Legacy policyholders maps here when party plays POLICYHOLDER role. Mask PII in LLM prompts unless authorized.'])
);


CREATE TABLE IF NOT EXISTS car_insurance_claims.organization (
  party_id                 BIGINT  COMMENT 'PK/FK -> party.party_id where party_type_code=ORGANIZATION.',
  legal_name               varchar  COMMENT 'Registered legal name (e.g. body shop corporation).',
  trade_name               varchar  COMMENT 'Doing-business-as / brand name shown on estimates.',
  organization_type_code   varchar  COMMENT 'Code -> ref_code(ORGANIZATION_TYPE): REPAIR_VENDOR | LAW_FIRM | INSURER | LIENHOLDER | OTHER.',
  tax_identifier           varchar  COMMENT 'Sensitive. Tax id when required for payments; protect like PII.',
  created_at               timestamp(6) COMMENT 'Organization detail creation timestamp.'
)
COMMENT 'Organization subtype of Party for repair vendors, law firms, lienholders, carriers, etc. Replaces denormalized body_shop_name / vendor_id strings on repair tables.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['organization_type_code'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.acord_concept', 'llm.omg_pc_entity', 'llm.fibo_alignment', 'llm.primary_key', 'llm.business_key', 'llm.foreign_keys', 'llm.object_properties', 'llm.pii', 'llm.sensitivity', 'llm.grain', 'llm.partitioning_rationale', 'llm.competency_questions', 'llm.related_tables', 'llm.decision_refs', 'llm.notes'], ARRAY['personal_auto_pc_claims', 'Organization', 'Organization', 'Organization', 'subClassOf FIBO FormalOrganization / LegalEntity patterns', 'party_id', 'legal_name', 'party_id->party.party_id', 'detailOfParty;performsRepair', 'mixed', 'confidential', 'one organization party', 'identity partition on organization_type_code for vendor vs law-firm scans', 'Which repair vendors exist? Legal name for vendor_party_id on a repair?', 'party;repair_engagement;claim_payment;claim_party_role', 'D3,D12', 'tax_identifier is sensitive even though not always classified as consumer PII.'])
);


CREATE TABLE IF NOT EXISTS car_insurance_claims.party_postal_address (
  address_id                        BIGINT  COMMENT 'PK. Surrogate address identifier.',
  party_id                          BIGINT  COMMENT 'FK -> party.party_id. Address owner.',
  address_type_code                 varchar  COMMENT 'Code -> ref_code(ADDRESS_TYPE): MAILING | GARAGING | BILLING | PHYSICAL.',
  street_line_1                     varchar  COMMENT 'PII. Address line 1 (was street_address).',
  street_line_2                     varchar  COMMENT 'PII. Address line 2 optional.',
  city_name                         varchar  COMMENT 'PII. City / locality.',
  country_subdivision_code          varchar  COMMENT 'State/province code (was state). Prefer ISO 3166-2 subdivision where applicable.',
  postal_code                       varchar  COMMENT 'PII. Postal/ZIP code (was zip_code).',
  country_code                      varchar  COMMENT 'ISO 3166-1 alpha-2 country code.',
  valid_from_date                   DATE    COMMENT 'Address effective from (inclusive).',
  valid_to_date                     DATE    COMMENT 'Address effective to (inclusive); NULL = current.',
  created_at                        timestamp(6) COMMENT 'Row creation timestamp.'
)
COMMENT 'Postal addresses for parties with type and validity window. Supports mailing vs garaging distinctions common in auto underwriting and claims.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['country_subdivision_code'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.acord_concept', 'llm.omg_pc_entity', 'llm.fibo_alignment', 'llm.primary_key', 'llm.business_key', 'llm.foreign_keys', 'llm.object_properties', 'llm.pii', 'llm.sensitivity', 'llm.grain', 'llm.partitioning_rationale', 'llm.competency_questions', 'llm.related_tables', 'llm.decision_refs', 'llm.notes'], ARRAY['personal_auto_pc_claims', 'PostalAddress', 'Address', 'Geographic Location / Address', 'align to FIBO address / contact constructs', 'address_id', '', 'party_id->party.party_id', 'addressForParty', 'true', 'restricted', 'one address version for a party', 'identity partition on country_subdivision_code for regional analytics (legacy policyholders.state)', 'What is the mailing address for a policyholder? Garaging state for a vehicle owner?', 'party;person;policy_insurable_object', 'D3,D12', 'Legacy policyholders address columns land here with address_type_code=MAILING.'])
);


-- =============================================================================
-- POLICY AND COVERAGE
-- =============================================================================

CREATE TABLE IF NOT EXISTS car_insurance_claims.insurance_policy (
  policy_id                 BIGINT  COMMENT 'PK. Surrogate policy identifier.',
  policy_number             varchar  COMMENT 'Business key. Human-facing policy number. owl:hasKey candidate.',
  issuing_insurer_party_id  BIGINT  COMMENT 'FK -> party/organization. Issuing carrier when multi-carrier warehouse.',
  policy_type_code          varchar  COMMENT 'Code -> ref_code(POLICY_TYPE): PERSONAL_AUTO | ...',
  policy_status_code        varchar  COMMENT 'Code -> ref_code(POLICY_STATUS): ACTIVE | LAPSED | CANCELLED | EXPIRED | PENDING.',
  effective_date            DATE    COMMENT 'Policy term start (inclusive).',
  expiration_date           DATE    COMMENT 'Policy term end (inclusive/exclusive per carrier rule — document in ETL).',
  cancellation_date         DATE    COMMENT 'Mid-term cancellation date if applicable.',
  annual_premium_amount     DECIMAL(18,2) COMMENT 'Annualized premium amount.',
  premium_currency_code     varchar  COMMENT 'ISO 4217 currency code for premium (e.g. USD). CHAR(3) semantic; stored as varchar for Hive portability.',
  created_at                timestamp(6) COMMENT 'Policy record creation timestamp.'
)
COMMENT 'Insurance policy contract header (ACORD Policy / OMG Agreement subtype / FIBO Insurance Policy extension point). Coverage limits and deductibles live in policy_coverage, not as single booleans on this row.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['policy_status_code', 'year(effective_date)'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.acord_concept', 'llm.omg_pc_entity', 'llm.fibo_alignment', 'llm.primary_key', 'llm.business_key', 'llm.foreign_keys', 'llm.object_properties', 'llm.pii', 'llm.sensitivity', 'llm.grain', 'llm.partitioning_rationale', 'llm.competency_questions', 'llm.related_tables', 'llm.decision_refs', 'llm.notes'], ARRAY['personal_auto_pc_claims', 'AutoInsurancePolicy', 'Policy', 'Agreement / Policy', 'subClassOf FIBO InsurancePolicy (extend for PersonalAuto)', 'policy_id', 'policy_number', 'issuing_insurer_party_id->party.party_id', 'hasPolicyholder;hasPolicyPartyRole;hasPolicyCoverage;coversInsurableObject;hasClaim;issuedBy', 'false', 'confidential', 'one insurance policy contract header', 'status + year(effective_date) for term and in-force analytics (legacy policies partitioning)', 'Is policy P in force on loss date? What is annual premium? Who is primary policyholder?', 'policy_party_role;policy_coverage;policy_insurable_object;claim', 'D4,D8,D10', 'Legacy policies.deductible_amount and coverage_limit and collision/comprehensive flags migrate to policy_coverage rows.'])
);


CREATE TABLE IF NOT EXISTS car_insurance_claims.policy_party_role (
  policy_party_role_id  BIGINT  COMMENT 'PK. Surrogate for a party playing a role on a policy.',
  policy_id             BIGINT  COMMENT 'FK -> insurance_policy.policy_id.',
  party_id              BIGINT  COMMENT 'FK -> party.party_id.',
  role_type_code        varchar  COMMENT 'Code -> ref_code(PARTY_ROLE_TYPE): POLICYHOLDER | NAMED_INSURED | LIENHOLDER | AGENT | UNDERWRITER.',
  effective_date        DATE    COMMENT 'Role effective from.',
  expiration_date       DATE    COMMENT 'Role effective to; NULL = current.',
  is_primary_role       BOOLEAN COMMENT 'True for primary policyholder / primary named insured.',
  created_at            timestamp(6) COMMENT 'Row creation timestamp.'
)
COMMENT 'ACORD/OMG Party Role on a Policy. Replaces a single policyholder_id FK on the policy header and supports lienholders and named insureds.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['role_type_code'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.acord_concept', 'llm.omg_pc_entity', 'llm.fibo_alignment', 'llm.primary_key', 'llm.business_key', 'llm.foreign_keys', 'llm.object_properties', 'llm.pii', 'llm.sensitivity', 'llm.grain', 'llm.partitioning_rationale', 'llm.competency_questions', 'llm.related_tables', 'llm.decision_refs', 'llm.notes'], ARRAY['personal_auto_pc_claims', 'PolicyPartyRole', 'Party Role (Policy)', 'Party Role', 'extend: role/relator pattern between party and contract', 'policy_party_role_id', 'policy_id+party_id+role_type_code+effective_date', 'policy_id->insurance_policy.policy_id;party_id->party.party_id', 'roleOnPolicy;rolePlayedByParty;hasPolicyholder(shortcut)', 'false', 'confidential', 'one party-role assignment on a policy for a time range', 'identity partition on role_type_code (policyholder vs lienholder scans)', 'Who is the primary policyholder on policy P? Which parties are named insureds?', 'insurance_policy;party;person', 'D3', 'OWL shortcut property hasPolicyholder can be a property chain: policy -> PolicyPartyRole(POLICYHOLDER) -> party.'])
);


CREATE TABLE IF NOT EXISTS car_insurance_claims.coverage (
  coverage_id           BIGINT  COMMENT 'PK. Surrogate coverage product identifier.',
  coverage_type_code    varchar  COMMENT 'Code -> ref_code(COVERAGE_TYPE): COLLISION | COMPREHENSIVE | BI_LIABILITY | PD_LIABILITY | RENTAL | MED_PAY | UMBI | UMPD | ...',
  coverage_name         varchar  COMMENT 'Display name for the coverage product.',
  description           varchar  COMMENT 'Business definition of what the coverage indemnifies.',
  is_active             BOOLEAN COMMENT 'Whether coverage may be newly bound.'
)
COMMENT 'Catalog of coverage types (ACORD coverage / OMG Coverage). Instantiated on policies via policy_coverage. Replaces has_collision_coverage / has_comprehensive_coverage booleans.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['coverage_type_code'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.acord_concept', 'llm.omg_pc_entity', 'llm.fibo_alignment', 'llm.primary_key', 'llm.business_key', 'llm.foreign_keys', 'llm.object_properties', 'llm.pii', 'llm.sensitivity', 'llm.grain', 'llm.partitioning_rationale', 'llm.competency_questions', 'llm.related_tables', 'llm.decision_refs', 'llm.notes'], ARRAY['personal_auto_pc_claims', 'Coverage', 'Coverage', 'Coverage', 'extend: FIBO hasCoverageArea / insurance product features', 'coverage_id', 'coverage_type_code', '', 'instantiatedAsPolicyCoverage', 'false', 'internal', 'one coverage type in the product catalog', 'identity partition on coverage_type_code', 'What coverages exist? Difference between COLLISION and COMPREHENSIVE?', 'policy_coverage;claim', 'D8', 'Keep catalog small and code-driven; prefer ref_code labels for LLM glossaries.'])
);


CREATE TABLE IF NOT EXISTS car_insurance_claims.policy_coverage (
  policy_coverage_id      BIGINT  COMMENT 'PK. Surrogate for coverage bound on a policy (OMG Policy Coverage Detail).',
  policy_id               BIGINT  COMMENT 'FK -> insurance_policy.policy_id.',
  coverage_id             BIGINT  COMMENT 'FK -> coverage.coverage_id.',
  deductible_amount       DECIMAL(18,2) COMMENT 'Deductible for this coverage.',
  coverage_limit_amount   DECIMAL(18,2) COMMENT 'Limit amount for this coverage.',
  limit_basis_code        varchar  COMMENT 'Code -> ref_code(LIMIT_BASIS): PER_OCCURRENCE | PER_PERSON | COMBINED_SINGLE_LIMIT | AGGREGATE.',
  currency_code           varchar  COMMENT 'ISO 4217 currency for deductible and limit amounts.',
  effective_date          DATE    COMMENT 'Coverage endorsement effective from.',
  expiration_date         DATE    COMMENT 'Coverage endorsement effective to; NULL = through policy term.',
  is_active               BOOLEAN COMMENT 'Whether this binding is currently active.',
  created_at              timestamp(6) COMMENT 'Row creation timestamp.'
)
COMMENT 'OMG Policy Coverage Detail: link among Policy, Coverage, and (via claim.policy_coverage_id) Claim. Stores per-coverage deductible and limit instead of policy-level single limit/deductible.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['is_active'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.acord_concept', 'llm.omg_pc_entity', 'llm.fibo_alignment', 'llm.primary_key', 'llm.business_key', 'llm.foreign_keys', 'llm.object_properties', 'llm.pii', 'llm.sensitivity', 'llm.grain', 'llm.partitioning_rationale', 'llm.competency_questions', 'llm.related_tables', 'llm.decision_refs', 'llm.notes'], ARRAY['personal_auto_pc_claims', 'PolicyCoverage', 'Policy Coverage', 'Policy Coverage Detail', 'extend: coverage detail under InsurancePolicy', 'policy_coverage_id', 'policy_id+coverage_id+effective_date', 'policy_id->insurance_policy.policy_id;coverage_id->coverage.coverage_id', 'coverageOnPolicy;ofCoverageType;claimedUnder', 'false', 'confidential', 'one coverage binding on a policy for a time range', 'identity partition on is_active for in-force coverage scans', 'Does policy P have COLLISION? What is the BI limit? Deductible for comprehensive?', 'insurance_policy;coverage;claim;claim_payment', 'D8,D10', 'SHACL later: claim.date_of_loss within policy and policy_coverage effective windows.'])
);


-- =============================================================================
-- INSURABLE OBJECT / VEHICLE
-- =============================================================================

CREATE TABLE IF NOT EXISTS car_insurance_claims.insurable_object (
  insurable_object_id         BIGINT  COMMENT 'PK. Surrogate for any insurable object (vehicle, etc.).',
  insurable_object_type_code  varchar  COMMENT 'Code -> ref_code(INSURABLE_OBJECT_TYPE): VEHICLE | ... OMG Insurable Object discriminator.',
  created_at                  timestamp(6) COMMENT 'Row creation timestamp.'
)
COMMENT 'OMG Insurable Object hub. Vehicles and future object types (e.g. equipment) specialize this identifier. Claims and policy links should prefer insurable_object_id for polymorphism.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['insurable_object_type_code'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.acord_concept', 'llm.omg_pc_entity', 'llm.fibo_alignment', 'llm.primary_key', 'llm.business_key', 'llm.foreign_keys', 'llm.object_properties', 'llm.pii', 'llm.sensitivity', 'llm.grain', 'llm.partitioning_rationale', 'llm.competency_questions', 'llm.related_tables', 'llm.decision_refs', 'llm.notes'], ARRAY['personal_auto_pc_claims', 'InsurableObject', 'Risk / Insured Object', 'Insurable Object', 'extend: asset/collateral-like insured thing', 'insurable_object_id', '', '', 'hasVehicleDetail;coveredUnderPolicy;involvedInClaim', 'false', 'internal', 'one insurable object identity', 'identity partition on type for polymorphic scans', 'What type of object is insured under id X?', 'vehicle;policy_insurable_object;claim', 'D4', 'For this auto domain, most rows are VEHICLE with a matching vehicle subtype row.'])
);


CREATE TABLE IF NOT EXISTS car_insurance_claims.vehicle (
  insurable_object_id                     BIGINT  COMMENT 'PK/FK -> insurable_object.insurable_object_id where type=VEHICLE. Legacy vehicle_id maps here.',
  vin                                     varchar  COMMENT 'Vehicle Identification Number. owl:hasKey / inverse-functional candidate.',
  make_name                               varchar  COMMENT 'Manufacturer make (was make).',
  model_name                              varchar  COMMENT 'Model name (was model).',
  model_year                              INT     COMMENT 'Model year (was year).',
  trim_name                               varchar  COMMENT 'Trim level (was trim).',
  license_plate_number                    varchar  COMMENT 'Plate number (was license_plate). Semi-sensitive.',
  registration_country_subdivision_code   varchar  COMMENT 'Registration state/province (was registration_state).',
  primary_use_code                        varchar  COMMENT 'Code -> ref_code(PRIMARY_USE): COMMUTE | PLEASURE | BUSINESS | FARM.',
  annual_mileage_amount                   INT     COMMENT 'Stated annual mileage (was annual_mileage).',
  telematics_installed_indicator          BOOLEAN COMMENT 'Telematics device installed (was has_telematics_installed).',
  estimated_market_value_amount           DECIMAL(18,2) COMMENT 'Estimated market value (was INT estimated_market_value).',
  market_value_currency_code              varchar  COMMENT 'ISO 4217 currency for market value.',
  created_at                              timestamp(6) COMMENT 'Row creation timestamp.'
)
COMMENT 'Vehicle specialization of Insurable Object (OMG Vehicle). Asset inventory for covered automobiles including VIN, specs, telematics, and usage.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['make_name', 'model_year'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.acord_concept', 'llm.omg_pc_entity', 'llm.fibo_alignment', 'llm.primary_key', 'llm.business_key', 'llm.foreign_keys', 'llm.object_properties', 'llm.pii', 'llm.sensitivity', 'llm.grain', 'llm.partitioning_rationale', 'llm.competency_questions', 'llm.related_tables', 'llm.decision_refs', 'llm.notes'], ARRAY['personal_auto_pc_claims', 'Vehicle', 'Vehicle', 'Vehicle', 'extend: tangible asset / vehicle under insurance', 'insurable_object_id', 'vin', 'insurable_object_id->insurable_object.insurable_object_id', 'detailOfInsurableObject;coveredByPolicy;involvedInClaim', 'mixed', 'confidential', 'one vehicle asset', 'make_name + model_year for actuarial/vehicle-risk analytics (legacy vehicles partitioning)', 'Which vehicle VIN is on claim C? Market value and telematics for vehicle V?', 'insurable_object;policy_insurable_object;claim;repair_engagement', 'D4,D6,D10', 'Legacy vehicles.policy_id removed; use policy_insurable_object for policy links and history.'])
);


CREATE TABLE IF NOT EXISTS car_insurance_claims.policy_insurable_object (
  policy_insurable_object_id  BIGINT  COMMENT 'PK. Surrogate for policy–object coverage link.',
  policy_id                   BIGINT  COMMENT 'FK -> insurance_policy.policy_id.',
  insurable_object_id         BIGINT  COMMENT 'FK -> insurable_object.insurable_object_id (vehicle).',
  effective_date              DATE    COMMENT 'Object added to policy effective from. Supports endorsements (D4).',
  expiration_date             DATE    COMMENT 'Removed/replaced effective to; NULL = current.',
  garaging_address_id         BIGINT  COMMENT 'Optional FK -> party_postal_address.address_id for garaging location.',
  is_primary_vehicle          BOOLEAN COMMENT 'Primary vehicle on the policy when multiple.',
  created_at                  timestamp(6) COMMENT 'Row creation timestamp.'
)
COMMENT 'Associative entity linking policies to insured vehicles/objects with effective dating. Enforces the industry pattern that coverage of an object under a policy can change over time without rewriting vehicle rows.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['year(effective_date)'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.acord_concept', 'llm.omg_pc_entity', 'llm.fibo_alignment', 'llm.primary_key', 'llm.business_key', 'llm.foreign_keys', 'llm.object_properties', 'llm.pii', 'llm.sensitivity', 'llm.grain', 'llm.partitioning_rationale', 'llm.competency_questions', 'llm.related_tables', 'llm.decision_refs', 'llm.notes'], ARRAY['personal_auto_pc_claims', 'PolicyInsurableObject', 'Policy risk / insured item link', 'Insurable Object is covered as defined in Policy Coverage Detail (related)', 'extend: contract covers asset relationship', 'policy_insurable_object_id', 'policy_id+insurable_object_id+effective_date', 'policy_id->insurance_policy.policy_id;insurable_object_id->insurable_object.insurable_object_id;garaging_address_id->party_postal_address.address_id', 'coversInsurableObject;coveredByPolicy', 'false', 'confidential', 'one policy–object association for a time range', 'year(effective_date) for endorsement-era pruning', 'Which vehicles were on policy P on date D? Which policy covers VIN V on loss date?', 'insurance_policy;insurable_object;vehicle;claim', 'D4', 'SHACL triangle: claim.policy_id and claim.insurable_object_id should match an active policy_insurable_object row on loss_date.'])
);


-- =============================================================================
-- LOSS EVENT AND CLAIM (FNOL)
-- =============================================================================

CREATE TABLE IF NOT EXISTS car_insurance_claims.loss_event (
  loss_event_id               BIGINT  COMMENT 'PK. Surrogate loss occurrence identifier.',
  loss_datetime               timestamp(6) COMMENT 'Best-known date/time of loss (may be date-only in source with 00:00).',
  loss_date                   DATE    COMMENT 'Loss calendar date; preferred partition/analytics field.',
  loss_cause_code             varchar  COMMENT 'Code -> ref_code(LOSS_CAUSE): COLLISION | THEFT | WEATHER | VANDALISM | GLASS | OTHER.',
  location_id                 BIGINT  COMMENT 'FK -> geo_location.location_id. First-class loss scene (prefer over fragmented postal fields).',
  loss_location_postal_code   varchar  COMMENT 'Optional postal/region code where loss occurred (legacy/denormalized).',
  loss_location_country_subdivision_code varchar COMMENT 'State/province of loss location (denormalized convenience).',
  loss_description            varchar  COMMENT 'Free-text FNOL narrative; useful for NLP agents; may contain PII.',
  created_at                  timestamp(6) COMMENT 'Row creation timestamp.'
)
COMMENT 'Real-world loss occurrence (peril event). Separated from claim (D9) so one loss can relate to multiple claims/coverages over time. Claim.fnol_report_datetime remains the notice timestamp.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['year(loss_date)', 'loss_cause_code'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.acord_concept', 'llm.omg_pc_entity', 'llm.fibo_alignment', 'llm.primary_key', 'llm.business_key', 'llm.foreign_keys', 'llm.object_properties', 'llm.pii', 'llm.sensitivity', 'llm.grain', 'llm.partitioning_rationale', 'llm.competency_questions', 'llm.related_tables', 'llm.decision_refs', 'llm.notes'], ARRAY['personal_auto_pc_claims', 'LossEvent', 'Loss / Accident', 'Loss occurrence (related to Claim)', 'extend: event/occurrence underpinning Claim', 'loss_event_id', '', 'location_id->geo_location.location_id', 'givesRiseToClaim;occurredAtLocation;hasPoliceReport;hasLossDriver', 'mixed', 'confidential', 'one loss occurrence', 'year(loss_date)+loss_cause_code for actuarial accident-year and cause analytics', 'What caused the loss? How many claims stem from loss_event L? Where did it occur?', 'claim;geo_location;police_report;loss_driver;fault_determination;other_insurance', 'D9,high_value_location', 'Legacy claims.date_of_loss migrates to loss_date/loss_datetime.'])
);


CREATE TABLE IF NOT EXISTS car_insurance_claims.claim (
  claim_id                    BIGINT  COMMENT 'PK. Surrogate claim identifier.',
  claim_number                varchar  COMMENT 'Business key. FNOL/case number. owl:hasKey candidate.',
  loss_event_id               BIGINT  COMMENT 'FK -> loss_event.loss_event_id. Occurrence underlying this claim.',
  policy_id                   BIGINT  COMMENT 'FK -> insurance_policy.policy_id. Policy against which claim is filed.',
  insurable_object_id         BIGINT  COMMENT 'FK -> insurable_object.insurable_object_id. Usually the damaged/involved vehicle.',
  policy_coverage_id          BIGINT  COMMENT 'FK -> policy_coverage.policy_coverage_id. Coverage path for the claim when known.',
  fnol_report_datetime        timestamp(6) COMMENT 'First Notice of Loss report timestamp (expanded from report_date).',
  claim_status_code           varchar  COMMENT 'Code -> ref_code(CLAIM_STATUS): OPEN | CLOSED | REOPENED | DENIED | IN_LITIGATION.',
  fraudulent_claim_indicator  BOOLEAN COMMENT 'Fraud indicator (was is_fraudulent_flag). Prefer workflow classes in OWL for suspected vs confirmed.',
  litigation_indicator        BOOLEAN COMMENT 'True when claim is in litigation (broader than attorney_retained_flag).',
  subrogation_indicator       BOOLEAN COMMENT 'True when subrogation/recovery is pursued (was subrogation_flag).',
  total_loss_indicator        BOOLEAN COMMENT 'True when vehicle is total loss.',
  created_at                  timestamp(6) COMMENT 'Claim case creation timestamp.'
)
COMMENT 'Master claim / FNOL case (ACORD Claim / OMG Claim). Tracks status and risk indicators (fraud, litigation, subrogation, total loss). Financials, lifecycle, payments, and repairs are child tables. Attorney retention also represented via claim_party_role ATTORNEY.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['year(fnol_report_datetime)', 'claim_status_code'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.acord_concept', 'llm.omg_pc_entity', 'llm.fibo_alignment', 'llm.primary_key', 'llm.business_key', 'llm.foreign_keys', 'llm.object_properties', 'llm.pii', 'llm.sensitivity', 'llm.grain', 'llm.partitioning_rationale', 'llm.competency_questions', 'llm.related_tables', 'llm.decision_refs', 'llm.notes'], ARRAY['personal_auto_pc_claims', 'AutoClaim', 'Claim', 'Claim', 'subClassOf / extend FIBO Claim', 'claim_id', 'claim_number', 'loss_event_id->loss_event.loss_event_id;policy_id->insurance_policy.policy_id;insurable_object_id->insurable_object.insurable_object_id;policy_coverage_id->policy_coverage.policy_coverage_id', 'arisesFromPolicy;involvesVehicle;underPolicyCoverage;fromLossEvent;hasLifecycle;hasReserve;hasPayout;hasRepairEngagement;hasClaimPartyRole', 'false', 'confidential', 'one claim case / FNOL file', 'year(fnol_report_datetime)+claim_status_code for operational queues and accident-year style pruning (legacy used YEAR(date_of_loss); loss_date remains on loss_event)', 'Which policy and vehicle are on claim C? Is C in subrogation or litigation? Fraud flag?', 'loss_event;insurance_policy;vehicle;policy_coverage;claim_party_role;claim_lifecycle;claim_reserve;claim_payment;repair_engagement', 'D6,D9', 'OWL MVT: AutoClaim exactly 1 arisesFromPolicy and exactly 1 involvesVehicle (when insurable_object_id present). Triangle consistency via SHACL against policy_insurable_object.'])
);


CREATE TABLE IF NOT EXISTS car_insurance_claims.claim_party_role (
  claim_party_role_id     BIGINT  COMMENT 'PK. Surrogate for a party playing a role on a claim.',
  claim_id                BIGINT  COMMENT 'FK -> claim.claim_id.',
  party_id                BIGINT  COMMENT 'FK -> party.party_id.',
  role_type_code          varchar  COMMENT 'Code -> ref_code(PARTY_ROLE_TYPE): CLAIMANT | INSURED | ADJUSTER | ATTORNEY | ADVERSE_PARTY | WITNESS | MEDICAL_PROVIDER.',
  assigned_at             timestamp(6) COMMENT 'When the role assignment started (critical for adjuster cycle time).',
  unassigned_at           timestamp(6) COMMENT 'When the role assignment ended; NULL if current.',
  is_current_assignment   BOOLEAN COMMENT 'True for the active assignment of this role type (e.g. current adjuster).',
  created_at              timestamp(6) COMMENT 'Row creation timestamp.'
)
COMMENT 'ACORD/OMG Party Role on a Claim. Replaces assigned_adjuster_id string and attorney_retained_flag-only modeling. Supports adjuster history, attorneys, claimants, and adverse parties.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['role_type_code', 'is_current_assignment'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.acord_concept', 'llm.omg_pc_entity', 'llm.fibo_alignment', 'llm.primary_key', 'llm.business_key', 'llm.foreign_keys', 'llm.object_properties', 'llm.pii', 'llm.sensitivity', 'llm.grain', 'llm.partitioning_rationale', 'llm.competency_questions', 'llm.related_tables', 'llm.decision_refs', 'llm.notes'], ARRAY['personal_auto_pc_claims', 'ClaimPartyRole', 'Party Role (Claim)', 'Party Role', 'extend: party role / relator on Claim', 'claim_party_role_id', 'claim_id+party_id+role_type_code+assigned_at', 'claim_id->claim.claim_id;party_id->party.party_id', 'roleOnClaim;rolePlayedByParty;assignedToAdjuster(shortcut)', 'false', 'confidential', 'one party-role assignment on a claim for a time range', 'role_type_code + current flag for adjuster workload and attorney involvement scans', 'Who is the current adjuster on claim C? Is an attorney retained? Who is the claimant?', 'claim;party;person;organization;claim_lifecycle', 'D3', 'D1 keeps claim_lifecycle.current_adjuster_party_id as optional denormalized convenience for marts; this table is authoritative for role history.'])
);


-- =============================================================================
-- OPERATIONAL LIFECYCLE (D1 wide-row)
-- =============================================================================

CREATE TABLE IF NOT EXISTS car_insurance_claims.claim_lifecycle (
  claim_lifecycle_id          BIGINT  COMMENT 'PK. Surrogate lifecycle record id (was milestone_id).',
  claim_id                    BIGINT  COMMENT 'FK -> claim.claim_id.',
  intake_datetime             timestamp(6) COMMENT 'Intake phase timestamp (was intake_timestamp).',
  triage_datetime             timestamp(6) COMMENT 'Triage phase timestamp.',
  inspection_datetime         timestamp(6) COMMENT 'Inspection phase timestamp.',
  settlement_offer_datetime   timestamp(6) COMMENT 'Settlement offer timestamp.',
  closed_datetime             timestamp(6) COMMENT 'Claim closed timestamp.',
  current_adjuster_party_id   BIGINT  COMMENT 'Denormalized FK -> party.party_id for current adjuster (optional convenience; authoritative history in claim_party_role).',
  last_updated_at             timestamp(6) COMMENT 'Last update to this lifecycle row.'
)
COMMENT 'Operational cycle-time wide row (D1): intake, triage, inspection, settlement offer, closed. Prefer claim_party_role for adjuster history. Future claim_lifecycle_event table may reify phases as events without replacing this mart-friendly row.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['bucket(current_adjuster_party_id, 16)'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.acord_concept', 'llm.omg_pc_entity', 'llm.fibo_alignment', 'llm.primary_key', 'llm.business_key', 'llm.foreign_keys', 'llm.object_properties', 'llm.pii', 'llm.sensitivity', 'llm.grain', 'llm.partitioning_rationale', 'llm.competency_questions', 'llm.related_tables', 'llm.decision_refs', 'llm.notes'], ARRAY['personal_auto_pc_claims', 'ClaimLifecycle', 'Claim process / status timestamps', 'Claim Folder process milestones (related)', 'extend: process schedule / event dates on Claim', 'claim_lifecycle_id', 'claim_id', 'claim_id->claim.claim_id;current_adjuster_party_id->party.party_id', 'lifecycleOf;assignedToAdjuster', 'false', 'internal', 'one wide lifecycle record per claim (or versioned row if ETL keeps history)', 'bucket adjuster for workload distribution queries (legacy partitioned by assigned_adjuster_id)', 'Cycle time intake-to-close for claim C? When was inspection completed?', 'claim;claim_party_role', 'D1,D3', 'Temporal order constraints (intake<=triage<=...) belong in SHACL/SPARQL, not Iceberg DDL.'])
);


-- =============================================================================
-- RESERVES (D2 / D5)
-- =============================================================================

CREATE TABLE IF NOT EXISTS car_insurance_claims.claim_reserve (
  claim_reserve_id              BIGINT  COMMENT 'PK. Surrogate reserve header id (was reserve_id).',
  claim_id                      BIGINT  COMMENT 'FK -> claim.claim_id.',
  reserve_status_code           varchar  COMMENT 'Code -> ref_code(RESERVE_STATUS): OPEN | CLOSED.',
  currency_code                 varchar  COMMENT 'ISO 4217 currency for all amounts on this reserve header/components.',
  initial_loss_reserve_amount   DECIMAL(18,2) COMMENT 'Initial loss reserve set at setup (was initial_loss_reserve).',
  revised_reserve_total_amount  DECIMAL(18,2) COMMENT 'Current revised total reserve (was revised_reserve_total).',
  is_current                    BOOLEAN COMMENT 'D5: true for the current reserve header version used in reporting.',
  last_updated_at               timestamp(6) COMMENT 'Last actuarial/claims update (was last_updated).',
  created_at                    timestamp(6) COMMENT 'Row creation timestamp.'
)
COMMENT 'Claim reserve header (OMG Claim Amount / reserve patterns; ACME-style LossReserve). PD/BI/expense breakdowns are in claim_reserve_component. History of changes in claim_reserve_transaction.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['is_current', 'reserve_status_code'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.acord_concept', 'llm.omg_pc_entity', 'llm.fibo_alignment', 'llm.primary_key', 'llm.business_key', 'llm.foreign_keys', 'llm.object_properties', 'llm.pii', 'llm.sensitivity', 'llm.grain', 'llm.partitioning_rationale', 'llm.competency_questions', 'llm.related_tables', 'llm.decision_refs', 'llm.notes'], ARRAY['personal_auto_pc_claims', 'ClaimReserve', 'Claim reserve / financials', 'Claim Amount (reserve)', 'extend: claim financial obligation / reserve', 'claim_reserve_id', 'claim_id+is_current', 'claim_id->claim.claim_id', 'reserveForClaim;hasReserveComponent;hasReserveTransaction', 'false', 'confidential', 'one reserve header version for a claim', 'is_current + status for actuarial current-vs-history scans', 'What is the current total reserve on claim C? Initial vs revised reserve?', 'claim;claim_reserve_component;claim_reserve_transaction;claim_payment', 'D2,D5,D10', 'Do not mark hasReserve functional in OWL unless business confirms single current header; use is_current=true filter in queries.'])
);


CREATE TABLE IF NOT EXISTS car_insurance_claims.claim_reserve_component (
  claim_reserve_component_id  BIGINT  COMMENT 'PK. Surrogate component id.',
  claim_reserve_id            BIGINT  COMMENT 'FK -> claim_reserve.claim_reserve_id.',
  reserve_type_code           varchar  COMMENT 'Code -> ref_code(RESERVE_TYPE): LOSS_PD | LOSS_BI | EXPENSE_ALE | EXPENSE_LEGAL | EXPENSE_ADJUSTING | RENTAL | OTHER.',
  reserve_amount              DECIMAL(18,2) COMMENT 'Component reserve amount in header currency.',
  created_at                  timestamp(6) COMMENT 'Row creation timestamp.',
  last_updated_at             timestamp(6) COMMENT 'Last update timestamp.'
)
COMMENT 'Typed reserve components. Migrates legacy property_damage_reserve and bodily_injury_reserve columns into LOSS_PD and LOSS_BI codes; supports expense reserves aligned to industry Loss vs Expense patterns.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['reserve_type_code'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.acord_concept', 'llm.omg_pc_entity', 'llm.fibo_alignment', 'llm.primary_key', 'llm.business_key', 'llm.foreign_keys', 'llm.object_properties', 'llm.pii', 'llm.sensitivity', 'llm.grain', 'llm.partitioning_rationale', 'llm.competency_questions', 'llm.related_tables', 'llm.decision_refs', 'llm.notes'], ARRAY['personal_auto_pc_claims', 'ClaimReserveComponent', 'Reserve category amount', 'Claim Amount classification', 'extend: typed monetary component', 'claim_reserve_component_id', 'claim_reserve_id+reserve_type_code', 'claim_reserve_id->claim_reserve.claim_reserve_id', 'componentOfReserve', 'false', 'confidential', 'one typed reserve amount under a reserve header', 'identity partition on reserve_type_code for PD vs BI vs expense analytics', 'What is the BI reserve on claim C? Expense vs loss reserve split?', 'claim_reserve;claim', 'D2,D10', 'Legacy: property_damage_reserve -> LOSS_PD; bodily_injury_reserve -> LOSS_BI.'])
);


CREATE TABLE IF NOT EXISTS car_insurance_claims.claim_reserve_transaction (
  claim_reserve_txn_id    BIGINT  COMMENT 'PK. Surrogate reserve ledger transaction id.',
  claim_reserve_id        BIGINT  COMMENT 'FK -> claim_reserve.claim_reserve_id.',
  transaction_datetime    timestamp(6) COMMENT 'When the reserve change was booked.',
  reserve_type_code       varchar  COMMENT 'Code -> ref_code(RESERVE_TYPE). Component affected by the delta.',
  change_amount           DECIMAL(18,2) COMMENT 'Signed delta to the component reserve (positive increase / negative decrease).',
  reason_code             varchar  COMMENT 'Code or short reason for the change (e.g. NEW_INFO, SETTLEMENT, REOPEN).',
  created_by_party_id     BIGINT  COMMENT 'Optional FK -> party.party_id of adjuster/actuarial user.',
  created_at              timestamp(6) COMMENT 'Row creation timestamp.'
)
COMMENT 'Reserve change history (D5). Enables audit of how case reserves evolved; current balances remain on claim_reserve / claim_reserve_component.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['year(transaction_datetime)', 'reserve_type_code'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.acord_concept', 'llm.omg_pc_entity', 'llm.fibo_alignment', 'llm.primary_key', 'llm.business_key', 'llm.foreign_keys', 'llm.object_properties', 'llm.pii', 'llm.sensitivity', 'llm.grain', 'llm.partitioning_rationale', 'llm.competency_questions', 'llm.related_tables', 'llm.decision_refs', 'llm.notes'], ARRAY['personal_auto_pc_claims', 'ClaimReserveTransaction', 'Reserve transaction', 'Claim Amount transaction (related)', 'extend: financial transaction against reserve', 'claim_reserve_txn_id', '', 'claim_reserve_id->claim_reserve.claim_reserve_id;created_by_party_id->party.party_id', 'transactionForReserve;createdByParty', 'false', 'confidential', 'one reserve adjustment event', 'year(transaction_datetime)+reserve_type_code for time-series reserve analytics', 'How did PD reserve change over time for claim C?', 'claim_reserve;claim_reserve_component;claim', 'D2,D5,D10', 'Optional table for warehouses that only store current balances; keep for actuarial auditability.'])
);


-- =============================================================================
-- PAYMENTS / CLAIM AMOUNTS (ledger)
-- =============================================================================

CREATE TABLE IF NOT EXISTS car_insurance_claims.claim_payment (
  claim_payment_id            BIGINT  COMMENT 'PK. Surrogate payment id (was transaction_id).',
  claim_id                    BIGINT  COMMENT 'FK -> claim.claim_id.',
  payment_datetime            timestamp(6) COMMENT 'Best-known payment timestamp.',
  payment_date                DATE    COMMENT 'Payment calendar date; partition-friendly (was transaction_date).',
  payment_category_code       varchar  COMMENT 'Code -> ref_code(PAYMENT_CATEGORY): LOSS | EXPENSE | RENTAL | SALVAGE | MEDICAL | OTHER (was payment_category).',
  payment_amount              DECIMAL(18,2) COMMENT 'Gross amount paid for this transaction (was amount_paid).',
  deductible_applied_amount   DECIMAL(18,2) COMMENT 'Deductible applied on this payment (was deductible_applied).',
  currency_code               varchar  COMMENT 'ISO 4217 currency code.',
  payee_party_id              BIGINT  COMMENT 'FK -> party.party_id. Payee as first-class party when known.',
  payee_type_code             varchar  COMMENT 'Code -> ref_code(PAYEE_TYPE): INSURED | BODY_SHOP | CLAIMANT | ATTORNEY | LIENHOLDER | OTHER (was payee_type).',
  payment_status_code         varchar  COMMENT 'Code -> ref_code(PAYMENT_STATUS): PENDING | ISSUED | CLEARED | VOID | STOPPED (was payment_status).',
  policy_coverage_id          BIGINT  COMMENT 'Optional FK -> policy_coverage.policy_coverage_id for coverage-level payment attribution.',
  created_at                  timestamp(6) COMMENT 'Row creation timestamp.'
)
COMMENT 'Financial ledger of claim disbursements (OMG Claim Amount payments / ACORD payment concepts). Categorized by payment type, payee party/type, deductible, and settlement status.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['year(payment_date)', 'payment_category_code'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.acord_concept', 'llm.omg_pc_entity', 'llm.fibo_alignment', 'llm.primary_key', 'llm.business_key', 'llm.foreign_keys', 'llm.object_properties', 'llm.pii', 'llm.sensitivity', 'llm.grain', 'llm.partitioning_rationale', 'llm.competency_questions', 'llm.related_tables', 'llm.decision_refs', 'llm.notes'], ARRAY['personal_auto_pc_claims', 'ClaimPayment', 'Claim payment', 'Claim Amount (payment)', 'align/extend FIBO Payment patterns under Claim', 'claim_payment_id', '', 'claim_id->claim.claim_id;payee_party_id->party.party_id;policy_coverage_id->policy_coverage.policy_coverage_id', 'payoutForClaim;payoutUnderPolicy(chain);paidToParty;underPolicyCoverage', 'false', 'confidential', 'one disbursement / payment transaction', 'year(payment_date)+payment_category_code matches legacy claim_payout_transactions partitioning', 'Total paid on claim C? Payments to body shops vs insureds? Payments under collision coverage?', 'claim;party;policy_coverage;claim_reserve', 'D10,D11', 'OWL property chain candidate: payoutForClaim o arisesFromPolicy => payoutUnderPolicy.'])
);


-- =============================================================================
-- REPAIR / VENDOR ENGAGEMENT
-- =============================================================================

CREATE TABLE IF NOT EXISTS car_insurance_claims.repair_engagement (
  repair_engagement_id              BIGINT  COMMENT 'PK. Surrogate repair engagement id (was repair_id).',
  claim_id                          BIGINT  COMMENT 'FK -> claim.claim_id.',
  vendor_party_id                   BIGINT  COMMENT 'FK -> party.party_id (organization repair vendor). Replaces vendor_id + body_shop_name.',
  estimate_status_code              varchar  COMMENT 'Code -> ref_code(ESTIMATE_STATUS): ESTIMATED | APPROVED | IN_REPAIR | COMPLETED | SUPPLEMENTED.',
  estimated_repair_hours            DECIMAL(8,2) COMMENT 'Estimated labor hours (precision widened from DECIMAL(5,2)).',
  parts_cost_oem_amount             DECIMAL(18,2) COMMENT 'OEM parts cost (was parts_cost_oem).',
  parts_cost_aftermarket_amount     DECIMAL(18,2) COMMENT 'Aftermarket parts cost (was parts_cost_aftermarket).',
  labor_cost_amount                 DECIMAL(18,2) COMMENT 'Labor cost (was labor_cost).',
  rental_car_days_count             INT     COMMENT 'Rental days (was rental_car_days).',
  rental_car_total_amount           DECIMAL(18,2) COMMENT 'Rental total cost (was rental_car_total_cost).',
  currency_code                     varchar  COMMENT 'ISO 4217 currency for money columns.',
  created_at                        timestamp(6) COMMENT 'Row creation timestamp.',
  last_updated_at                   timestamp(6) COMMENT 'Last update timestamp.'
)
COMMENT 'Repair shop / vendor performance and estimate facts for a claim: hours, OEM vs aftermarket parts, labor, and rental car spend. Vendor identity is a Party/Organization.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['bucket(vendor_party_id, 32)'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.acord_concept', 'llm.omg_pc_entity', 'llm.fibo_alignment', 'llm.primary_key', 'llm.business_key', 'llm.foreign_keys', 'llm.object_properties', 'llm.pii', 'llm.sensitivity', 'llm.grain', 'llm.partitioning_rationale', 'llm.competency_questions', 'llm.related_tables', 'llm.decision_refs', 'llm.notes'], ARRAY['personal_auto_pc_claims', 'RepairEngagement', 'Repair / vendor service', 'Assessment / service provider engagement (related)', 'extend: service engagement + monetary amounts', 'repair_engagement_id', '', 'claim_id->claim.claim_id;vendor_party_id->party.party_id', 'repairOfClaim;performedByVendor;repairForVehicle(chain)', 'false', 'internal', 'one repair estimate/engagement for a claim and vendor', 'bucket(vendor_party_id) for vendor performance queries (legacy partitioned by vendor_id)', 'OEM vs aftermarket parts cost for claim C? Which vendor repaired the vehicle? Rental days?', 'claim;organization;party;vehicle;claim_payment', 'D3,D10', 'Join organization for legal_name/trade_name. Property chain: repairOfClaim o involvesVehicle => repairForVehicle.'])
);


-- =============================================================================
-- HIGH-VALUE EXTENSION: GEO_LOCATION
-- Table is geo_location (not location): LOCATION is reserved in Impala.
-- PK/FK column stays location_id.
-- =============================================================================

CREATE TABLE IF NOT EXISTS car_insurance_claims.geo_location (
  location_id                       BIGINT  COMMENT 'PK. Surrogate location identifier.',
  location_type_code                varchar  COMMENT 'Code -> ref_code(LOCATION_TYPE): LOSS_SCENE | GARAGING | INTERSECTION | PARKING_LOT | HIGHWAY | OTHER.',
  location_name                     varchar  COMMENT 'Optional place name (intersection name, landmark, facility).',
  street_line_1                     varchar  COMMENT 'Street address line 1 when known.',
  street_line_2                     varchar  COMMENT 'Street address line 2 optional.',
  city_name                         varchar  COMMENT 'City / locality.',
  country_subdivision_code          varchar  COMMENT 'State/province code.',
  postal_code                       varchar  COMMENT 'Postal/ZIP code.',
  country_code                      varchar  COMMENT 'ISO 3166-1 alpha-2.',
  latitude                          DECIMAL(9,6) COMMENT 'Optional geocode latitude (WGS84).',
  longitude                         DECIMAL(9,6) COMMENT 'Optional geocode longitude (WGS84).',
  created_at                        timestamp(6) COMMENT 'Row creation timestamp.'
)
COMMENT 'First-class geographic location for loss scenes, garaging, and related claim geography. Prefer referencing location_id from loss_event and police_report instead of duplicating address fragments.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['country_subdivision_code'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.acord_concept', 'llm.omg_pc_entity', 'llm.fibo_alignment', 'llm.primary_key', 'llm.business_key', 'llm.foreign_keys', 'llm.object_properties', 'llm.pii', 'llm.sensitivity', 'llm.grain', 'llm.partitioning_rationale', 'llm.competency_questions', 'llm.related_tables', 'llm.decision_refs', 'llm.notes'], ARRAY['personal_auto_pc_claims', 'Location', 'Location / Place', 'Geographic Location', 'align to FIBO location / address constructs', 'location_id', '', '', 'locationOfLoss;locationOfReport', 'mixed', 'internal', 'one geographic place', 'subdivision code for regional loss analytics', 'Where did the loss occur? Which losses are in state S?', 'loss_event;police_report;claim', 'high_value_location', 'Distinct from party_postal_address (party contact). Loss geography belongs here.'])
);


-- =============================================================================
-- HIGH-VALUE EXTENSION: DRIVERS
-- =============================================================================

CREATE TABLE IF NOT EXISTS car_insurance_claims.driver (
  driver_id                         BIGINT  COMMENT 'PK. Surrogate driver identifier.',
  party_id                          BIGINT  COMMENT 'FK -> party.party_id (PERSON). Driver is a person party.',
  license_number                    varchar  COMMENT 'PII/sensitive. Driver license number (mask in LLM contexts).',
  license_country_subdivision_code  varchar  COMMENT 'Licensing state/province.',
  license_country_code              varchar  COMMENT 'ISO 3166-1 alpha-2 of licensing authority country.',
  license_status_code               varchar  COMMENT 'Code -> ref_code(LICENSE_STATUS): VALID | SUSPENDED | EXPIRED | REVOKED | UNKNOWN.',
  license_class_code                varchar  COMMENT 'License class if captured (e.g. passenger auto).',
  date_first_licensed               DATE    COMMENT 'Optional first-licensed date for experience calculations.',
  created_at                        timestamp(6) COMMENT 'Row creation timestamp.'
)
COMMENT 'Driver identity separate from policyholder. Links to person via party_id. Used by policy_driver (rated/declared drivers) and loss_driver (operators in the loss).'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['license_country_subdivision_code'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.acord_concept', 'llm.omg_pc_entity', 'llm.fibo_alignment', 'llm.primary_key', 'llm.business_key', 'llm.foreign_keys', 'llm.object_properties', 'llm.pii', 'llm.sensitivity', 'llm.grain', 'llm.partitioning_rationale', 'llm.competency_questions', 'llm.related_tables', 'llm.decision_refs', 'llm.notes'], ARRAY['personal_auto_pc_claims', 'Driver', 'Driver', 'Person in driver role / operator', 'extend: person role; not a FIBO core class', 'driver_id', 'license_country_code+license_country_subdivision_code+license_number', 'party_id->party.party_id', 'driverIsParty;listedOnPolicy;operatedInLoss', 'true', 'restricted', 'one licensed (or unlicensed-known) driver person', 'licensing subdivision for DMV-oriented joins and regional driver analytics', 'Who was the driver on the loss? Is the driver a listed policy driver?', 'party;person;policy_driver;loss_driver;fault_determination', 'high_value_driver', 'Unlicensed operators: allow NULL license_number with license_status_code=UNKNOWN or UNLICENSED if seeded.'])
);


CREATE TABLE IF NOT EXISTS car_insurance_claims.policy_driver (
  policy_driver_id                  BIGINT  COMMENT 'PK. Surrogate for driver listed/rated on a policy.',
  policy_id                         BIGINT  COMMENT 'FK -> insurance_policy.policy_id.',
  driver_id                         BIGINT  COMMENT 'FK -> driver.driver_id.',
  driver_relationship_code          varchar  COMMENT 'Code -> ref_code(DRIVER_RELATIONSHIP): NAMED_INSURED | SPOUSE | CHILD | OTHER_RESIDENT | EXCLUDED | PERMISSIVE.',
  is_primary_driver                 BOOLEAN COMMENT 'True if primary rated driver.',
  is_excluded_driver                BOOLEAN COMMENT 'True if explicitly excluded from coverage.',
  effective_date                    DATE    COMMENT 'Driver added to policy effective from.',
  expiration_date                   DATE    COMMENT 'Driver removed/excluded effective to; NULL = current.',
  created_at                        timestamp(6) COMMENT 'Row creation timestamp.'
)
COMMENT 'Drivers declared or rated on an auto policy (including excluded drivers). Distinct from the operator involved in a specific loss (see loss_driver).'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['is_excluded_driver'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.acord_concept', 'llm.omg_pc_entity', 'llm.fibo_alignment', 'llm.primary_key', 'llm.business_key', 'llm.foreign_keys', 'llm.object_properties', 'llm.pii', 'llm.sensitivity', 'llm.grain', 'llm.partitioning_rationale', 'llm.competency_questions', 'llm.related_tables', 'llm.decision_refs', 'llm.notes'], ARRAY['personal_auto_pc_claims', 'PolicyDriver', 'Driver on Policy', 'Party Role / rated driver on Agreement', 'extend: role linking person to InsurancePolicy', 'policy_driver_id', 'policy_id+driver_id+effective_date', 'policy_id->insurance_policy.policy_id;driver_id->driver.driver_id', 'listedOnPolicy;listsDriver', 'false', 'confidential', 'one driver listing on a policy for a time range', 'excluded vs included driver scans for coverage disputes', 'Was loss operator a listed driver on policy P? Who is excluded?', 'insurance_policy;driver;loss_driver;claim', 'high_value_driver', 'Coverage dispute SHACL: loss_driver not in policy_driver and not permissive may imply denial review.'])
);


CREATE TABLE IF NOT EXISTS car_insurance_claims.loss_driver (
  loss_driver_id                    BIGINT  COMMENT 'PK. Surrogate for a driver involvement in a loss.',
  loss_event_id                     BIGINT  COMMENT 'FK -> loss_event.loss_event_id.',
  driver_id                         BIGINT  COMMENT 'FK -> driver.driver_id. Operator involved in the loss.',
  claim_id                          BIGINT  COMMENT 'Optional FK -> claim.claim_id when involvement is claim-scoped.',
  insurable_object_id               BIGINT  COMMENT 'Optional FK -> vehicle being operated at time of loss.',
  driver_role_code                  varchar  COMMENT 'Code: INSURED_OPERATOR | ADVERSE_OPERATOR | PERMISSIVE_USER | UNKNOWN_OPERATOR.',
  was_cited_indicator               BOOLEAN COMMENT 'True if traffic citation issued to this driver.',
  impairment_suspected_indicator    BOOLEAN COMMENT 'Suspected impairment/alcohol/drugs if captured at FNOL.',
  created_at                        timestamp(6) COMMENT 'Row creation timestamp.'
)
COMMENT 'Operators involved in a loss event (insured and adverse). Bridges driver identity to loss_event and optionally to claim and vehicle operated.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['driver_role_code'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.acord_concept', 'llm.omg_pc_entity', 'llm.fibo_alignment', 'llm.primary_key', 'llm.business_key', 'llm.foreign_keys', 'llm.object_properties', 'llm.pii', 'llm.sensitivity', 'llm.grain', 'llm.partitioning_rationale', 'llm.competency_questions', 'llm.related_tables', 'llm.decision_refs', 'llm.notes'], ARRAY['personal_auto_pc_claims', 'LossDriver', 'Driver involved in loss', 'Person involvement in Claim/Loss', 'extend: participation in loss event', 'loss_driver_id', 'loss_event_id+driver_id+driver_role_code', 'loss_event_id->loss_event.loss_event_id;driver_id->driver.driver_id;claim_id->claim.claim_id;insurable_object_id->insurable_object.insurable_object_id', 'operatedInLoss;operatedVehicle;involvedInClaim', 'false', 'confidential', 'one driver participation in one loss', 'role code for insured vs adverse operator analytics', 'Who drove the insured vehicle? Was the adverse driver cited?', 'loss_event;driver;claim;vehicle;fault_determination;police_report', 'high_value_driver,D9', 'Prefer linking fault_determination.at_fault_driver_id to driver_id used here.'])
);


-- =============================================================================
-- HIGH-VALUE EXTENSION: POLICE REPORT, FAULT, INJURY, DAMAGE
-- =============================================================================

CREATE TABLE IF NOT EXISTS car_insurance_claims.police_report (
  police_report_id                  BIGINT  COMMENT 'PK. Surrogate police report identifier.',
  loss_event_id                     BIGINT  COMMENT 'FK -> loss_event.loss_event_id.',
  claim_id                          BIGINT  COMMENT 'Optional FK -> claim.claim_id when report is claim-filed.',
  report_number                     varchar  COMMENT 'Business key from agency (report/case number).',
  agency_name                       varchar  COMMENT 'Reporting law-enforcement agency name.',
  agency_party_id                   BIGINT  COMMENT 'Optional FK -> party/organization for the agency.',
  report_datetime                   timestamp(6) COMMENT 'When the report was taken / filed.',
  report_date                       DATE    COMMENT 'Report calendar date for partitioning.',
  location_id                       BIGINT  COMMENT 'Optional FK -> geo_location.location_id of incident as recorded by police.',
  citation_issued_indicator         BOOLEAN COMMENT 'True if any citation issued (detail may be on loss_driver).',
  narrative_summary                 varchar  COMMENT 'Short police narrative if stored; may contain PII.',
  created_at                        timestamp(6) COMMENT 'Row creation timestamp.'
)
COMMENT 'Law-enforcement incident/police report associated with a loss (common FNOL artifact). Supports report number lookup and linkage to geo_location and claims.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['year(report_date)'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.acord_concept', 'llm.omg_pc_entity', 'llm.fibo_alignment', 'llm.primary_key', 'llm.business_key', 'llm.foreign_keys', 'llm.object_properties', 'llm.pii', 'llm.sensitivity', 'llm.grain', 'llm.partitioning_rationale', 'llm.competency_questions', 'llm.related_tables', 'llm.decision_refs', 'llm.notes'], ARRAY['personal_auto_pc_claims', 'PoliceReport', 'Police Report / Accident Report', 'Claim Document subtype (related)', 'extend: evidence document for Claim', 'police_report_id', 'agency_name+report_number', 'loss_event_id->loss_event.loss_event_id;claim_id->claim.claim_id;location_id->geo_location.location_id;agency_party_id->party.party_id', 'documentsLoss;documentsClaim;reportedAtLocation', 'mixed', 'confidential', 'one police/accident report', 'year(report_date) for FNOL document-era pruning', 'Is there a police report for loss L? What is the report number?', 'loss_event;claim;geo_location;claim_document;loss_driver', 'high_value_police_report', 'Binary/PDF payload should live in claim_document with document_type_code=POLICE_REPORT; this table holds structured metadata.'])
);


CREATE TABLE IF NOT EXISTS car_insurance_claims.fault_determination (
  fault_determination_id            BIGINT  COMMENT 'PK. Surrogate fault determination identifier.',
  claim_id                          BIGINT  COMMENT 'FK -> claim.claim_id.',
  loss_event_id                     BIGINT  COMMENT 'FK -> loss_event.loss_event_id.',
  at_fault_driver_id                BIGINT  COMMENT 'Optional FK -> driver.driver_id determined at fault (or primary at-fault).',
  at_fault_party_id                 BIGINT  COMMENT 'Optional FK -> party.party_id when fault is organizational/other.',
  insured_fault_percent             DECIMAL(5,2) COMMENT 'Insured comparative negligence percent (0-100).',
  adverse_fault_percent             DECIMAL(5,2) COMMENT 'Adverse party fault percent (0-100).',
  fault_basis_code                  varchar  COMMENT 'Code -> ref_code(FAULT_BASIS): POLICE | ADJUSTER | LEGAL | SHARED | UNKNOWN.',
  determination_status_code         varchar  COMMENT 'PRELIMINARY | FINAL | DISPUTED.',
  determination_datetime            timestamp(6) COMMENT 'When determination was recorded.',
  notes                             varchar  COMMENT 'Free-text rationale; may be used by agents with care.',
  created_at                        timestamp(6) COMMENT 'Row creation timestamp.'
)
COMMENT 'Liability / comparative negligence determination for a claim/loss. Supports subrogation and BI/PD allocation decisions.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['determination_status_code'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.acord_concept', 'llm.omg_pc_entity', 'llm.fibo_alignment', 'llm.primary_key', 'llm.business_key', 'llm.foreign_keys', 'llm.object_properties', 'llm.pii', 'llm.sensitivity', 'llm.grain', 'llm.partitioning_rationale', 'llm.competency_questions', 'llm.related_tables', 'llm.decision_refs', 'llm.notes'], ARRAY['personal_auto_pc_claims', 'FaultDetermination', 'Liability / Fault', 'Assessment Result (liability)', 'extend: assessment outcome on Claim', 'fault_determination_id', 'claim_id+determination_status_code+determination_datetime', 'claim_id->claim.claim_id;loss_event_id->loss_event.loss_event_id;at_fault_driver_id->driver.driver_id;at_fault_party_id->party.party_id', 'faultForClaim;atFaultDriver;atFaultParty', 'false', 'confidential', 'one fault/liability determination version for a claim', 'status for final vs disputed liability queues', 'What is insured fault percent on claim C? Who is at fault?', 'claim;loss_event;driver;subrogation_case;litigation_case', 'high_value_fault', 'SHACL soft rule: insured_fault_percent + adverse_fault_percent ~= 100 when both present.'])
);


CREATE TABLE IF NOT EXISTS car_insurance_claims.claim_injury (
  claim_injury_id                   BIGINT  COMMENT 'PK. Surrogate injury record id.',
  claim_id                          BIGINT  COMMENT 'FK -> claim.claim_id.',
  injured_party_id                  BIGINT  COMMENT 'FK -> party.party_id (PERSON) who was injured.',
  injury_severity_code             varchar  COMMENT 'Code -> ref_code(INJURY_SEVERITY): MINOR | MODERATE | SEVERE | FATAL | UNKNOWN.',
  body_region_code                  varchar  COMMENT 'Code -> ref_code(BODY_REGION): HEAD | NECK | BACK | UPPER_EXT | LOWER_EXT | CHEST | OTHER | MULTIPLE.',
  injury_description                varchar  COMMENT 'Clinical/FNOL injury description; may contain sensitive health info.',
  medical_provider_party_id         BIGINT  COMMENT 'Optional FK -> party/organization treating provider.',
  treatment_start_date              DATE    COMMENT 'First treatment date if known.',
  treatment_end_date                DATE    COMMENT 'Treatment end / MMI date if known.',
  ambulance_used_indicator          BOOLEAN COMMENT 'Ambulance/EMS used.',
  hospitalization_indicator         BOOLEAN COMMENT 'Hospital admission occurred.',
  created_at                        timestamp(6) COMMENT 'Row creation timestamp.'
)
COMMENT 'Bodily injury details for a claim beyond BI reserve amounts. Captures injured person, severity, body region, and care indicators for BI claims handling and litigation risk.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['injury_severity_code'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.acord_concept', 'llm.omg_pc_entity', 'llm.fibo_alignment', 'llm.primary_key', 'llm.business_key', 'llm.foreign_keys', 'llm.object_properties', 'llm.pii', 'llm.sensitivity', 'llm.grain', 'llm.partitioning_rationale', 'llm.competency_questions', 'llm.related_tables', 'llm.decision_refs', 'llm.notes'], ARRAY['personal_auto_pc_claims', 'ClaimInjury', 'Injury / Bodily Injury', 'Injury / Assessment related to Claim', 'extend: claim impact on person (sensitive)', 'claim_injury_id', 'claim_id+injured_party_id+body_region_code', 'claim_id->claim.claim_id;injured_party_id->party.party_id;medical_provider_party_id->party.party_id', 'injuryOnClaim;injuredParty;treatedByProvider', 'true', 'restricted', 'one injury record for an injured party on a claim', 'severity for BI triage and severity analytics', 'Were there injuries on claim C? Severity and body region? Treating provider?', 'claim;party;person;claim_reserve_component;litigation_case;claim_payment', 'high_value_injury', 'Health-sensitive: restrict LLM access. Multiple injuries per claim/person allowed.'])
);


CREATE TABLE IF NOT EXISTS car_insurance_claims.damage_assessment (
  damage_assessment_id              BIGINT  COMMENT 'PK. Surrogate assessment identifier.',
  claim_id                          BIGINT  COMMENT 'FK -> claim.claim_id.',
  insurable_object_id               BIGINT  COMMENT 'FK -> insurable_object/vehicle assessed.',
  assessor_party_id                 BIGINT  COMMENT 'FK -> party (appraiser, adjuster, or vendor) performing assessment.',
  assessment_type_code              varchar  COMMENT 'Code -> ref_code(ASSESSMENT_TYPE): STAFF_APPRAISAL | INDEPENDENT_APPRAISAL | DESK_REVIEW | DRONE | PHOTO.',
  assessment_datetime               timestamp(6) COMMENT 'When assessment was performed.',
  assessment_date                   DATE    COMMENT 'Assessment calendar date.',
  estimated_repair_amount           DECIMAL(18,2) COMMENT 'Estimated repair cost from this assessment.',
  actual_cash_value_amount          DECIMAL(18,2) COMMENT 'Actual cash value (ACV) if evaluated.',
  total_loss_indicator              BOOLEAN COMMENT 'Assessor opinion that unit is total loss.',
  currency_code                     varchar  COMMENT 'ISO 4217 currency.',
  assessment_notes                  varchar  COMMENT 'Free-text assessment summary.',
  created_at                        timestamp(6) COMMENT 'Row creation timestamp.'
)
COMMENT 'Formal property-damage appraisal/assessment distinct from repair_engagement (shop estimate/work). Supports independent appraisals, ACV, and total-loss opinions.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['year(assessment_date)', 'assessment_type_code'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.acord_concept', 'llm.omg_pc_entity', 'llm.fibo_alignment', 'llm.primary_key', 'llm.business_key', 'llm.foreign_keys', 'llm.object_properties', 'llm.pii', 'llm.sensitivity', 'llm.grain', 'llm.partitioning_rationale', 'llm.competency_questions', 'llm.related_tables', 'llm.decision_refs', 'llm.notes'], ARRAY['personal_auto_pc_claims', 'DamageAssessment', 'Appraisal / Damage Estimate', 'Assessment', 'extend: appraisal/assessment on insured asset', 'damage_assessment_id', '', 'claim_id->claim.claim_id;insurable_object_id->insurable_object.insurable_object_id;assessor_party_id->party.party_id', 'assessmentForClaim;assessesObject;performedByAssessor', 'false', 'confidential', 'one damage appraisal/assessment event', 'year + assessment type for appraisal workload and ACV studies', 'What was ACV on claim C? Staff vs independent appraisal amounts?', 'claim;vehicle;repair_engagement;claim_offer;party', 'high_value_damage_assessment,D10', 'repair_engagement = shop path; damage_assessment = formal appraisal path. Both may exist.'])
);


-- =============================================================================
-- HIGH-VALUE EXTENSION: CLAIM FOLDER / DOCUMENTS
-- =============================================================================

CREATE TABLE IF NOT EXISTS car_insurance_claims.claim_folder (
  claim_folder_id                   BIGINT  COMMENT 'PK. Surrogate claim folder id.',
  claim_id                          BIGINT  COMMENT 'FK -> claim.claim_id. Typically 1:1 with claim.',
  folder_status_code                varchar  COMMENT 'OPEN | CLOSED | ARCHIVED.',
  created_at                        timestamp(6) COMMENT 'Folder creation timestamp.',
  closed_at                         timestamp(6) COMMENT 'Folder closed/archived timestamp.'
)
COMMENT 'OMG Claim Folder: logical container for claim documents and artifacts. One folder per claim in most implementations.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.acord_concept', 'llm.omg_pc_entity', 'llm.fibo_alignment', 'llm.primary_key', 'llm.business_key', 'llm.foreign_keys', 'llm.object_properties', 'llm.pii', 'llm.sensitivity', 'llm.grain', 'llm.partitioning_rationale', 'llm.competency_questions', 'llm.related_tables', 'llm.decision_refs', 'llm.notes'], ARRAY['personal_auto_pc_claims', 'ClaimFolder', 'Claim file / folder', 'Claim Folder', 'extend: document collection for Claim', 'claim_folder_id', 'claim_id', 'claim_id->claim.claim_id', 'folderForClaim;containsDocument', 'false', 'confidential', 'one document folder for a claim', 'unpartitioned small hub; documents carry volume partitions', 'What folder holds documents for claim C?', 'claim;claim_document', 'high_value_documents', 'OWL: Claim documentedIn ClaimFolder; folder contains ClaimDocument.'])
);


CREATE TABLE IF NOT EXISTS car_insurance_claims.claim_document (
  claim_document_id                 BIGINT  COMMENT 'PK. Surrogate document id.',
  claim_folder_id                   BIGINT  COMMENT 'FK -> claim_folder.claim_folder_id.',
  claim_id                          BIGINT  COMMENT 'FK -> claim.claim_id (denormalized for partition/prune).',
  document_type_code                varchar  COMMENT 'Code -> ref_code(DOCUMENT_TYPE): FNOL | POLICE_REPORT | PHOTO | ESTIMATE | MEDICAL | RELEASE | CORRESPONDENCE | OTHER.',
  document_title                    varchar  COMMENT 'Display title.',
  mime_type                         varchar  COMMENT 'MIME type (application/pdf, image/jpeg, ...).',
  storage_uri                       varchar  COMMENT 'Object-store URI / path to binary (not stored in Iceberg row payload).',
  source_system                     varchar  COMMENT 'ECM/FNOL system that holds the binary.',
  received_datetime                 timestamp(6) COMMENT 'When document was received.',
  received_date                     DATE    COMMENT 'Received calendar date.',
  related_police_report_id          BIGINT  COMMENT 'Optional FK -> police_report when document is that report scan.',
  related_damage_assessment_id      BIGINT  COMMENT 'Optional FK -> damage_assessment supporting docs.',
  pii_indicator                     BOOLEAN COMMENT 'True if document likely contains PII/PHI.',
  created_at                        timestamp(6) COMMENT 'Row creation timestamp.'
)
COMMENT 'OMG Claim Document metadata for files in a claim folder. Binary content remains in object storage referenced by storage_uri; this table is the catalog for agents and analytics.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['year(received_date)', 'document_type_code'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.acord_concept', 'llm.omg_pc_entity', 'llm.fibo_alignment', 'llm.primary_key', 'llm.business_key', 'llm.foreign_keys', 'llm.object_properties', 'llm.pii', 'llm.sensitivity', 'llm.grain', 'llm.partitioning_rationale', 'llm.competency_questions', 'llm.related_tables', 'llm.decision_refs', 'llm.notes'], ARRAY['personal_auto_pc_claims', 'ClaimDocument', 'Attachment / Document', 'Claim Document', 'extend: evidence/document resource', 'claim_document_id', 'storage_uri', 'claim_folder_id->claim_folder.claim_folder_id;claim_id->claim.claim_id;related_police_report_id->police_report.police_report_id;related_damage_assessment_id->damage_assessment.damage_assessment_id', 'documentInFolder;documentForClaim;supportsAssessment;supportsPoliceReport', 'mixed', 'restricted', 'one document metadata record', 'year(received_date)+document_type for retrieval and retention workflows', 'Which photos exist for claim C? Is the police report PDF attached?', 'claim_folder;claim;police_report;damage_assessment', 'high_value_documents', 'Do not embed document bytes in the table; agents should fetch via storage_uri with authz.'])
);


-- =============================================================================
-- HIGH-VALUE EXTENSION: OFFERS, SUBROGATION, RECOVERIES, LITIGATION, FRAUD
-- =============================================================================

CREATE TABLE IF NOT EXISTS car_insurance_claims.claim_offer (
  claim_offer_id                    BIGINT  COMMENT 'PK. Surrogate settlement offer id.',
  claim_id                          BIGINT  COMMENT 'FK -> claim.claim_id.',
  offer_datetime                    timestamp(6) COMMENT 'When offer was extended.',
  offer_date                        DATE    COMMENT 'Offer calendar date.',
  offer_amount                      DECIMAL(18,2) COMMENT 'Amount offered to settle.',
  currency_code                     varchar  COMMENT 'ISO 4217 currency.',
  offer_status_code                 varchar  COMMENT 'Code -> ref_code(OFFER_STATUS): EXTENDED | ACCEPTED | REJECTED | COUNTERED | WITHDRAWN | EXPIRED.',
  offer_type_code                   varchar  COMMENT 'FULL_SETTLEMENT | PARTIAL | POLICY_LIMITS | WALKAWAY.',
  payee_party_id                    BIGINT  COMMENT 'FK -> party.party_id receiving the offer.',
  policy_coverage_id                BIGINT  COMMENT 'Optional FK -> policy_coverage under which offer is made.',
  accepted_datetime                 timestamp(6) COMMENT 'Acceptance timestamp if accepted.',
  notes                             varchar  COMMENT 'Offer rationale / conditions summary.',
  created_at                        timestamp(6) COMMENT 'Row creation timestamp.'
)
COMMENT 'OMG Claim Offer: settlement proposals to claimant/third party, with accept/reject/counter status. Distinct from claim_payment (money movement after agreement).'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['year(offer_date)', 'offer_status_code'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.acord_concept', 'llm.omg_pc_entity', 'llm.fibo_alignment', 'llm.primary_key', 'llm.business_key', 'llm.foreign_keys', 'llm.object_properties', 'llm.pii', 'llm.sensitivity', 'llm.grain', 'llm.partitioning_rationale', 'llm.competency_questions', 'llm.related_tables', 'llm.decision_refs', 'llm.notes'], ARRAY['personal_auto_pc_claims', 'ClaimOffer', 'Settlement Offer', 'Claim Offer', 'extend: offer/commitment related to Claim', 'claim_offer_id', '', 'claim_id->claim.claim_id;payee_party_id->party.party_id;policy_coverage_id->policy_coverage.policy_coverage_id', 'offerOnClaim;offeredToParty;underPolicyCoverage;resultsInPayment', 'false', 'confidential', 'one settlement offer instance', 'year + status for negotiation analytics and open-offer queues', 'Was a settlement offer accepted on claim C? Offer vs paid amounts?', 'claim;claim_payment;party;policy_coverage;claim_lifecycle', 'high_value_offer,D10', 'OMG: Claim Offer results in Claim Amount/payment when accepted.'])
);


CREATE TABLE IF NOT EXISTS car_insurance_claims.subrogation_case (
  subrogation_case_id               BIGINT  COMMENT 'PK. Surrogate subrogation case id.',
  claim_id                          BIGINT  COMMENT 'FK -> claim.claim_id.',
  adverse_party_id                  BIGINT  COMMENT 'FK -> party.party_id adverse responsible party when known.',
  adverse_carrier_party_id          BIGINT  COMMENT 'FK -> party/organization adverse insurer when known.',
  other_insurance_id                BIGINT  COMMENT 'Optional FK -> other_insurance.other_insurance_id.',
  subrogation_status_code           varchar  COMMENT 'Code -> ref_code(SUBROGATION_STATUS): OPEN | DEMANDED | NEGOTIATING | RECOVERED | CLOSED_UNRECOVERABLE | WAIVED.',
  demand_amount                     DECIMAL(18,2) COMMENT 'Amount demanded from adverse party/carrier.',
  recovered_amount                  DECIMAL(18,2) COMMENT 'Amount recovered to date (also detailed in claim_recovery).',
  currency_code                     varchar  COMMENT 'ISO 4217 currency.',
  opened_date                       DATE    COMMENT 'Subrogation case opened.',
  closed_date                       DATE    COMMENT 'Subrogation case closed.',
  statute_limitations_date          DATE    COMMENT 'Optional SOL / filing deadline.',
  created_at                        timestamp(6) COMMENT 'Row creation timestamp.'
)
COMMENT 'Subrogation recovery case for a claim (expands claim.subrogation_indicator). Tracks adverse party/carrier, demand, status, and recovered totals.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['subrogation_status_code', 'year(opened_date)'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.acord_concept', 'llm.omg_pc_entity', 'llm.fibo_alignment', 'llm.primary_key', 'llm.business_key', 'llm.foreign_keys', 'llm.object_properties', 'llm.pii', 'llm.sensitivity', 'llm.grain', 'llm.partitioning_rationale', 'llm.competency_questions', 'llm.related_tables', 'llm.decision_refs', 'llm.notes'], ARRAY['personal_auto_pc_claims', 'SubrogationCase', 'Subrogation', 'Recovery / Claim Amount related', 'extend: recovery claim against third party', 'subrogation_case_id', 'claim_id', 'claim_id->claim.claim_id;adverse_party_id->party.party_id;adverse_carrier_party_id->party.party_id;other_insurance_id->other_insurance.other_insurance_id', 'subrogationForClaim;seeksRecoveryFrom;adverseCarrier;hasRecovery', 'false', 'confidential', 'one subrogation case for a claim (or split case if multiple adverses)', 'status + year opened for recovery inventory management', 'Is claim C in subrogation? Demand vs recovered? Adverse carrier?', 'claim;claim_recovery;other_insurance;fault_determination;party', 'high_value_subrogation,D10', 'When subrogation_case exists, claim.subrogation_indicator should be true (SHACL warning if not).'])
);


CREATE TABLE IF NOT EXISTS car_insurance_claims.claim_recovery (
  claim_recovery_id                 BIGINT  COMMENT 'PK. Surrogate recovery (inflow) transaction id.',
  claim_id                          BIGINT  COMMENT 'FK -> claim.claim_id.',
  subrogation_case_id               BIGINT  COMMENT 'Optional FK -> subrogation_case.subrogation_case_id.',
  recovery_type_code                varchar  COMMENT 'Code -> ref_code(RECOVERY_TYPE): SUBROGATION | SALVAGE | DEDUCTIBLE_RECOVERY | CONTRIBUTION | OTHER.',
  recovery_datetime                 timestamp(6) COMMENT 'When recovery was received/booked.',
  recovery_date                     DATE    COMMENT 'Recovery calendar date.',
  recovery_amount                   DECIMAL(18,2) COMMENT 'Amount recovered (inflow). Not a claim_payment.',
  currency_code                     varchar  COMMENT 'ISO 4217 currency.',
  payer_party_id                    BIGINT  COMMENT 'FK -> party.party_id who paid the recovery (carrier, salvager, insured).',
  salvage_vendor_party_id           BIGINT  COMMENT 'Optional FK -> party for salvage buyer/yard.',
  payment_status_code               varchar  COMMENT 'PENDING | RECEIVED | VOID.',
  created_at                        timestamp(6) COMMENT 'Row creation timestamp.'
)
COMMENT 'Inbound recoveries (subrogation receipts, salvage proceeds, deductible recovery). Distinct from claim_payment outflows. Completes the financial picture with reserves and payments.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['year(recovery_date)', 'recovery_type_code'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.acord_concept', 'llm.omg_pc_entity', 'llm.fibo_alignment', 'llm.primary_key', 'llm.business_key', 'llm.foreign_keys', 'llm.object_properties', 'llm.pii', 'llm.sensitivity', 'llm.grain', 'llm.partitioning_rationale', 'llm.competency_questions', 'llm.related_tables', 'llm.decision_refs', 'llm.notes'], ARRAY['personal_auto_pc_claims', 'ClaimRecovery', 'Recovery / Salvage', 'Claim Amount (recovery/collection)', 'extend: incoming payment/recovery vs disbursement', 'claim_recovery_id', '', 'claim_id->claim.claim_id;subrogation_case_id->subrogation_case.subrogation_case_id;payer_party_id->party.party_id;salvage_vendor_party_id->party.party_id', 'recoveryForClaim;recoveryForSubrogation;paidByParty', 'false', 'confidential', 'one recovery inflow transaction', 'year + recovery type for salvage vs subrogation cash analytics', 'Total salvage and subrogation recovered on claim C? Net paid = payments - recoveries?', 'claim;subrogation_case;claim_payment;claim_reserve', 'high_value_recovery,D10', 'Never model recoveries as negative claim_payment; keep ledger direction explicit for agents.'])
);


CREATE TABLE IF NOT EXISTS car_insurance_claims.litigation_case (
  litigation_case_id                BIGINT  COMMENT 'PK. Surrogate litigation case id.',
  claim_id                          BIGINT  COMMENT 'FK -> claim.claim_id.',
  litigation_status_code            varchar  COMMENT 'Code -> ref_code(LITIGATION_STATUS): PRE_SUIT | FILED | IN_DISCOVERY | SETTLED | DISMISSED | JUDGMENT | CLOSED.',
  docket_number                     varchar  COMMENT 'Court docket / case number.',
  venue_name                        varchar  COMMENT 'Court / venue name.',
  venue_country_subdivision_code    varchar  COMMENT 'State/province of venue.',
  plaintiff_party_id                BIGINT  COMMENT 'FK -> party.party_id plaintiff.',
  defendant_party_id                BIGINT  COMMENT 'FK -> party.party_id defendant (often insured or carrier).',
  plaintiff_counsel_party_id        BIGINT  COMMENT 'FK -> party/organization plaintiff counsel.',
  defense_counsel_party_id          BIGINT  COMMENT 'FK -> party/organization defense counsel.',
  filed_date                        DATE    COMMENT 'Suit filed date.',
  served_date                       DATE    COMMENT 'Service date if tracked.',
  closed_date                       DATE    COMMENT 'Litigation closed date.',
  demand_amount                     DECIMAL(18,2) COMMENT 'Litigation demand amount if known.',
  currency_code                     varchar  COMMENT 'ISO 4217 currency.',
  created_at                        timestamp(6) COMMENT 'Row creation timestamp.'
)
COMMENT 'Litigation / suit case expanding claim.litigation_indicator. Captures docket, venue, parties, counsel, and key dates for legal ops and BI severity analytics.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['litigation_status_code', 'year(filed_date)'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.acord_concept', 'llm.omg_pc_entity', 'llm.fibo_alignment', 'llm.primary_key', 'llm.business_key', 'llm.foreign_keys', 'llm.object_properties', 'llm.pii', 'llm.sensitivity', 'llm.grain', 'llm.partitioning_rationale', 'llm.competency_questions', 'llm.related_tables', 'llm.decision_refs', 'llm.notes'], ARRAY['personal_auto_pc_claims', 'LitigationCase', 'Suit / Litigation', 'Legal action related to Claim', 'extend: legal proceeding linked to Claim', 'litigation_case_id', 'docket_number+venue_name', 'claim_id->claim.claim_id;plaintiff_party_id->party.party_id;defendant_party_id->party.party_id;plaintiff_counsel_party_id->party.party_id;defense_counsel_party_id->party.party_id', 'litigationForClaim;hasPlaintiff;hasDefendant;hasCounsel', 'false', 'confidential', 'one suit/litigation matter on a claim', 'status + year filed for legal inventory', 'Is claim C in suit? Docket number? Counsel?', 'claim;claim_party_role;claim_injury;claim_offer;party', 'high_value_litigation', 'ATTORNEY rows in claim_party_role remain; this table holds case-level structure. Indicator on claim should align.'])
);


CREATE TABLE IF NOT EXISTS car_insurance_claims.litigation_task (
  litigation_task_id        BIGINT    COMMENT 'PK. Surrogate litigation task id.',
  litigation_case_id        BIGINT    COMMENT 'FK -> litigation_case.litigation_case_id (nullable if suit row missing).',
  claim_id                  BIGINT    COMMENT 'FK -> claim.claim_id.',
  task_type_code            varchar    COMMENT 'COMPLETE_FILE | ESCALATE_DISCOVERY | DRAFT_HOLD.',
  task_status_code          varchar    COMMENT 'OPEN | DONE | CANCELLED.',
  due_date                  DATE      COMMENT 'Optional due date.',
  run_id                    varchar    COMMENT 'Agent run that created the task.',
  created_at                timestamp(6) COMMENT 'Row creation timestamp.'
)
COMMENT 'Work item opened by LitigationAgent from playbook next_step (file completeness or discovery aging).'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['task_status_code', 'year(created_at)'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.primary_key', 'llm.foreign_keys', 'llm.grain'], ARRAY['personal_auto_pc_claims', 'LitigationTask', 'litigation_task_id', 'claim_id->claim.claim_id;litigation_case_id->litigation_case.litigation_case_id', 'one work item on a litigated claim'])
);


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
  partitioning = ARRAY['year(collected_at)'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.primary_key', 'llm.foreign_keys', 'llm.grain'], ARRAY['personal_auto_pc_claims', 'ClaimPoliceIntake', 'claim_id+collected_at', 'claim_id->claim.claim_id', 'one policyholder submission of an incident report number'])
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
COMMENT 'Demo evidence for outbound SMS (no carrier). Policyholder is asked to enter the incident report number in the app.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['purpose_code', 'year(created_at)'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.primary_key', 'llm.foreign_keys', 'llm.grain'], ARRAY['personal_auto_pc_claims', 'ClaimOutboundMessage', 'message_id', 'claim_id->claim.claim_id', 'one outbound SMS (or other channel) tied to a claim'])
);


CREATE TABLE IF NOT EXISTS car_insurance_claims.pd_task (
  pd_task_id                BIGINT    COMMENT 'PK. Surrogate PD work-item id.',
  claim_id                  BIGINT    COMMENT 'FK -> claim.claim_id.',
  loss_event_id             BIGINT    COMMENT 'Optional FK -> loss_event.loss_event_id.',
  task_type_code            varchar    COMMENT 'COLLECT_INCIDENT_NUMBER | REQUEST_POLICE_REPORT | DETERMINE_FAULT | PD_REVIEW.',
  task_status_code          varchar    COMMENT 'OPEN | DONE | CANCELLED.',
  due_date                  DATE      COMMENT 'Optional due date.',
  incident_report_number    varchar    COMMENT 'Agency incident number for REQUEST_POLICE_REPORT (from claim_police_intake).',
  run_id                    varchar    COMMENT 'Agent run that created the task.',
  created_at                timestamp(6) COMMENT 'Row creation timestamp.'
)
COMMENT 'Work item opened by PdClaimsAgent from playbook next_step (collect incident number, police report request, fault, or PD review).'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['task_status_code', 'year(created_at)'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.primary_key', 'llm.foreign_keys', 'llm.grain'], ARRAY['personal_auto_pc_claims', 'PdTask', 'pd_task_id', 'claim_id->claim.claim_id;loss_event_id->loss_event.loss_event_id', 'one work item on a property-damage claim'])
);


CREATE TABLE IF NOT EXISTS car_insurance_claims.fraud_assessment (
  fraud_assessment_id               BIGINT  COMMENT 'PK. Surrogate fraud/SIU assessment id.',
  claim_id                          BIGINT  COMMENT 'FK -> claim.claim_id.',
  assessment_datetime               timestamp(6) COMMENT 'When assessment result was recorded.',
  assessment_date                   DATE    COMMENT 'Assessment calendar date.',
  siu_referral_indicator            BOOLEAN COMMENT 'True if referred to Special Investigations Unit (SIU).',
  outcome_code                      varchar  COMMENT 'Code -> ref_code(FRAUD_ASSESSMENT_OUTCOME): SUSPECTED | CONFIRMED | CLEARED | INCONCLUSIVE | PENDING.',
  risk_score                        DECIMAL(7,4) COMMENT 'Optional model/investigative risk score.',
  assessor_party_id                 BIGINT  COMMENT 'FK -> party.party_id investigator/adjuster/SIU.',
  rationale_summary                 varchar  COMMENT 'Short rationale; avoid dumping raw investigative PII into LLM prompts.',
  created_at                        timestamp(6) COMMENT 'Row creation timestamp.'
)
COMMENT 'OMG-style Fraud Assessment / SIU outcome for a claim. Expands claim.fraudulent_claim_indicator into suspected vs confirmed vs cleared with investigative metadata.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['outcome_code', 'year(assessment_date)'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.acord_concept', 'llm.omg_pc_entity', 'llm.fibo_alignment', 'llm.primary_key', 'llm.business_key', 'llm.foreign_keys', 'llm.object_properties', 'llm.pii', 'llm.sensitivity', 'llm.grain', 'llm.partitioning_rationale', 'llm.competency_questions', 'llm.related_tables', 'llm.decision_refs', 'llm.notes'], ARRAY['personal_auto_pc_claims', 'FraudAssessment', 'SIU / Fraud Investigation', 'Fraud Assessment (Assessment Result)', 'extend: assessment result on Claim', 'fraud_assessment_id', '', 'claim_id->claim.claim_id;assessor_party_id->party.party_id', 'fraudAssessmentForClaim;assessedByParty', 'mixed', 'restricted', 'one fraud/SIU assessment result (history allowed)', 'outcome + year for SIU caseload and confirmed-fraud analytics', 'Was claim C referred to SIU? Confirmed fraud or cleared?', 'claim;party;claim_document', 'high_value_fraud', 'OWL class hints: SuspectedFraudulentClaim vs ConfirmedFraudulentClaim from outcome_code. Keep investigative detail access-controlled.'])
);


CREATE TABLE IF NOT EXISTS car_insurance_claims.other_insurance (
  other_insurance_id                BIGINT  COMMENT 'PK. Surrogate other-insurance record id.',
  claim_id                          BIGINT  COMMENT 'FK -> claim.claim_id.',
  loss_event_id                     BIGINT  COMMENT 'Optional FK -> loss_event.loss_event_id.',
  other_insurance_type_code         varchar  COMMENT 'Code -> ref_code(OTHER_INSURANCE_TYPE): ADVERSE_AUTO | INSURED_OTHER_AUTO | HEALTH | WORKERS_COMP | UMBRELLA | UNKNOWN.',
  carrier_party_id                  BIGINT  COMMENT 'FK -> party/organization of the other carrier.',
  carrier_name_raw                  varchar  COMMENT 'Raw carrier name when party not yet mastered.',
  policy_number                     varchar  COMMENT 'Other carrier policy number if known.',
  claim_number                      varchar  COMMENT 'Other carrier claim number if known.',
  coverage_type_code                varchar  COMMENT 'Optional coverage type on the other policy.',
  contact_phone                     varchar  COMMENT 'PII/business contact phone for other carrier adjuster unit.',
  is_primary_on_loss                BOOLEAN COMMENT 'Whether other insurance is deemed primary.',
  created_at                        timestamp(6) COMMENT 'Row creation timestamp.'
)
COMMENT 'Other / adverse insurance discovered on a loss or claim. Supports coordination of benefits, subrogation targeting, and adverse carrier linkage.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['other_insurance_type_code'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.acord_concept', 'llm.omg_pc_entity', 'llm.fibo_alignment', 'llm.primary_key', 'llm.business_key', 'llm.foreign_keys', 'llm.object_properties', 'llm.pii', 'llm.sensitivity', 'llm.grain', 'llm.partitioning_rationale', 'llm.competency_questions', 'llm.related_tables', 'llm.decision_refs', 'llm.notes'], ARRAY['personal_auto_pc_claims', 'OtherInsurance', 'Other Insurance', 'Related Agreement / other policy on Claim', 'extend: related InsurancePolicy reference (external)', 'other_insurance_id', 'carrier_party_id+policy_number', 'claim_id->claim.claim_id;loss_event_id->loss_event.loss_event_id;carrier_party_id->party.party_id', 'otherInsuranceOnClaim;issuedByCarrier;usedInSubrogation', 'mixed', 'confidential', 'one other-insurance policy/claim reference on a loss/claim', 'type for adverse-auto vs health/comp coordination paths', 'What adverse carrier covers the other vehicle? Other insurance claim number?', 'claim;loss_event;subrogation_case;party;organization', 'high_value_other_insurance', 'External policies are references, not rows in insurance_policy (unless brought in-house).'])
);


-- =============================================================================
-- HIGH-VALUE EXTENSION: LIFECYCLE EVENTS (complements D1 wide-row)
-- =============================================================================

CREATE TABLE IF NOT EXISTS car_insurance_claims.claim_lifecycle_event (
  claim_lifecycle_event_id          BIGINT  COMMENT 'PK. Surrogate lifecycle event id.',
  claim_id                          BIGINT  COMMENT 'FK -> claim.claim_id.',
  event_type_code                   varchar  COMMENT 'Code -> ref_code(LIFECYCLE_EVENT_TYPE): INTAKE | TRIAGE | INSPECTION | APPRAISAL | OFFER | ACCEPTANCE | PAYMENT | REOPEN | CLOSE | SIU_REFERRAL | SUIT_FILED | OTHER.',
  event_datetime                    timestamp(6) COMMENT 'When the event occurred.',
  event_date                        DATE    COMMENT 'Event calendar date.',
  actor_party_id                    BIGINT  COMMENT 'FK -> party.party_id who performed/recorded the event (adjuster, system user, vendor).',
  related_claim_offer_id            BIGINT  COMMENT 'Optional FK -> claim_offer.claim_offer_id.',
  related_claim_payment_id          BIGINT  COMMENT 'Optional FK -> claim_payment.claim_payment_id.',
  related_damage_assessment_id      BIGINT  COMMENT 'Optional FK -> damage_assessment.damage_assessment_id.',
  event_notes                       varchar  COMMENT 'Short event note.',
  created_at                        timestamp(6) COMMENT 'Row creation timestamp.'
)
COMMENT 'Event-stream complement to wide-row claim_lifecycle (D1 amended). Each phase/action is a row for sequencing, SLA analytics, and OWL process modeling. Wide-row remains useful for cycle-time marts.'
WITH (
  format = 'PARQUET',
  format_version = 2,
  partitioning = ARRAY['year(event_date)', 'event_type_code'],
  extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.acord_concept', 'llm.omg_pc_entity', 'llm.fibo_alignment', 'llm.primary_key', 'llm.business_key', 'llm.foreign_keys', 'llm.object_properties', 'llm.pii', 'llm.sensitivity', 'llm.grain', 'llm.partitioning_rationale', 'llm.competency_questions', 'llm.related_tables', 'llm.decision_refs', 'llm.notes'], ARRAY['personal_auto_pc_claims', 'ClaimLifecycleEvent', 'Claim activity / status event', 'Claim process event (related to Claim Folder activities)', 'extend: dated occurrence in claim process', 'claim_lifecycle_event_id', 'claim_id+event_type_code+event_datetime', 'claim_id->claim.claim_id;actor_party_id->party.party_id;related_claim_offer_id->claim_offer.claim_offer_id;related_claim_payment_id->claim_payment.claim_payment_id;related_damage_assessment_id->damage_assessment.damage_assessment_id', 'eventOnClaim;performedByActor;precedesEvent', 'false', 'internal', 'one claim process event', 'year + event type for SLA and funnel analytics', 'Event sequence for claim C? Time from intake to offer? Who closed the claim?', 'claim;claim_lifecycle;claim_offer;claim_payment;damage_assessment;party', 'D1,high_value_lifecycle_event', 'ETL may sync milestone timestamps into claim_lifecycle for convenience while this table remains authoritative for history.'])
);


-- =============================================================================
-- FNOL (notice grain — not a claim)
-- =============================================================================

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


-- =============================================================================
-- END OF DDL
-- =============================================================================
-- Suggested follow-ons (not in this file):
--   1) Seed DML for ref_code_list / ref_code (including high-value code lists)
--   2) Iceberg tags/branches for medallion layers if used
--   3) SHACL shapes for triangle + temporal + fault percent rules
--   4) OWL MVT Turtle from llm.ontology_class / llm.object_properties
-- =============================================================================
