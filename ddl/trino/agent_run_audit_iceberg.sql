-- Trino Iceberg port of ddl/hive_iceberg/agent_run_audit_iceberg.sql.
-- Select the Iceberg catalog before running. Schema names match the Hive databases.
  -- =============================================================================
  -- Agent run audit tables (WAP branches via Iceberg MCP)
  -- Prerequisite for begin_agent_audit_run / append_* / promote_* helpers.
  -- =============================================================================

  USE car_insurance_claims;

  CREATE TABLE IF NOT EXISTS car_insurance_claims.agent_run_audit (
    run_id              varchar  COMMENT 'PK part. Agent Studio / workflow run id',
    event_ts            timestamp(6) COMMENT 'Event timestamp UTC',
    claim_id            varchar  COMMENT 'Claim surrogate id as string',
    event_type          varchar  COMMENT 'ROUTE_DECISION|WORKER_START|WORKER_END|ERROR|STOP',
    next_step           varchar  COMMENT 'Playbook step id',
    agent_role          varchar  COMMENT 'Worker role id',
    lane                varchar  COMMENT 'Routing lane',
    needs_llm           BOOLEAN COMMENT 'Whether LLM tools were allowed',
    terminal            BOOLEAN COMMENT 'Whether router marked terminal',
    reason_probe_ids    varchar  COMMENT 'JSON array of probe ids',
    payload_json        varchar  COMMENT 'Full decision / event JSON'
  )
  COMMENT 'Append-only agent routing/worker audit events. Writes should target Iceberg branches branch_agent_run_<run_id>.'
  WITH (
    format = 'PARQUET',
    format_version = 2,
    partitioning = ARRAY['run_id'],
    extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.notes'], ARRAY['personal_auto_pc_claims_agent', 'AgentRunAuditEvent', 'WAP: agents write on audit branches; promote after accepted run.'])
  );


  CREATE TABLE IF NOT EXISTS car_insurance_claims.agent_run_evidence (
    run_id              varchar  COMMENT 'FK/logical -> agent_run_audit.run_id',
    evidence_ts         timestamp(6) COMMENT 'Evidence timestamp UTC',
    claim_id            varchar,
    evidence_type       varchar  COMMENT 'SPARQL_TRACE|VALIDATION|GRAPH_TTL|WORKER_OUTPUT',
    probe_id            varchar  COMMENT 'Optional probe id',
    content_format      varchar  COMMENT 'json|turtle|text',
    content_text        varchar  COMMENT 'Evidence payload',
    content_uri         varchar  COMMENT 'Optional external URI if payload stored elsewhere'
  )
  COMMENT 'Evidence artifacts for an agent run (probe traces, validation, graph excerpts). Branch-write via Iceberg MCP.'
  WITH (
    format = 'PARQUET',
    format_version = 2,
    partitioning = ARRAY['run_id'],
    extra_properties = MAP(ARRAY['llm.domain', 'llm.ontology_class', 'llm.notes'], ARRAY['personal_auto_pc_claims_agent', 'AgentRunEvidence', 'Keep PII out of evidence payloads unless required and masked via Ranger.'])
  );
