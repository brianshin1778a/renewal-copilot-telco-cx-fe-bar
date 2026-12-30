"""Renewal Copilot app core (Phase 7): identity, Lakebase access, renewal_agent calls, Genie routing, event logging.

Used by the Streamlit pages and by the 07_app_e2e notebook (same code path).

Configuration comes only from environment variables that app.yaml fills from the app's declared resources
(postgres, sql-warehouse, serving-endpoint, genie-space). There are no hostnames, tokens or secrets in this code:
the workspace host comes from the SDK's environment, Postgres host/user from the platform-injected PG* variables,
and Postgres passwords are short-lived OAuth credentials minted at connect time.

Authorization
  * User authorization (OBO) for the SQL warehouse, the renewal_agent endpoint and Genie: every call uses the
    signed-in user's forwarded token, so Unity Catalog row filters follow that user.
  * Lakebase (Postgres) uses the app service principal: it reads the synced brief context and writes
    ops.nba_decisions / ops.app_events. Meeting Queue rows are intersected with the accounts the signed-in user can
    see in Unity Catalog (OBO warehouse query), so the queue follows the user even though the synced table is a
    static seller-scoped snapshot.
"""
from __future__ import annotations

import hashlib
import json
import os
import re
import time
from dataclasses import dataclass
from datetime import date, datetime, timezone

import psycopg
import psycopg.sql
import requests
from databricks.sdk import WorkspaceClient
from databricks.sdk.core import Config

# ── Configuration (from app.yaml resource references) ──
CATALOG = os.environ.get("CATALOG", "")
WAREHOUSE_ID = os.environ.get("DATABRICKS_WAREHOUSE_ID", "")
SERVING_ENDPOINT = os.environ.get("SERVING_ENDPOINT", "")
GENIE_SPACE_ID = os.environ.get("GENIE_SPACE_ID", "")
LAKEBASE_ENDPOINT = os.environ.get("LAKEBASE_ENDPOINT", "")  # endpoint or branch resource name (valueFrom: postgres)
PG_DATABASE = os.environ.get("PGDATABASE", "databricks_postgres")
SYNCED_TABLE = os.environ.get("SYNCED_TABLE", "gold.account_brief_context_synced")
DASHBOARD_ID = os.environ.get("DASHBOARD_ID", "")
PERSONA = os.environ.get("DEFAULT_PERSONA", "AE")

RISK_ORDER = {"high": 0, "medium": 1, "low": 2}
DECISIONS = ("accepted", "edited", "rejected")
_IDENT_RE = re.compile(r"^[A-Za-z0-9_]+$")


def utc_now() -> datetime:
    return datetime.now(timezone.utc)


def seller_hash(email: str) -> str:
    """First 8 hex chars of sha256(lower(email)). The email itself is never stored or shown."""
    return hashlib.sha256((email or "").strip().lower().encode()).hexdigest()[:8]


# ── Identity ──
@dataclass
class Identity:
    seller_hash: str
    persona: str
    client: WorkspaceClient  # acts as the signed-in user (OBO)


def user_client(user_token: str | None) -> WorkspaceClient:
    """WorkspaceClient that acts as the signed-in user. In the app: the forwarded user token (OBO).
    Outside the app (E2E notebook): the notebook user's own credentials."""
    if not user_token:
        return WorkspaceClient()
    host = Config().host  # from the app environment, not hardcoded
    return WorkspaceClient(config=Config(host=host, token=user_token, auth_type="pat"))


def identity_from(email: str, user_token: str | None) -> Identity:
    return Identity(seller_hash=seller_hash(email), persona=PERSONA, client=user_client(user_token))


# ── Lakebase (app service principal) ──
def _resolve_endpoint(w: WorkspaceClient) -> str:
    ep = LAKEBASE_ENDPOINT.strip()
    if "/endpoints/" in ep:
        return ep
    if ep.startswith("projects/"):
        branch = "/".join(ep.split("/")[:4])  # projects/<p>/branches/<b>
        eps = w.api_client.do("GET", f"/api/2.0/postgres/{branch}/endpoints").get("endpoints", [])
        rw = [e["name"] for e in eps if e.get("status", {}).get("endpoint_type") == "ENDPOINT_TYPE_READ_WRITE"]
        if rw:
            return rw[0]
    raise RuntimeError("LAKEBASE_ENDPOINT is not set to a Lakebase endpoint or branch resource name")


def pg_connect(w: WorkspaceClient | None = None, read_only: bool = False):
    """Connect to Lakebase with a short-lived OAuth credential (never logged).
    In the app: as the app service principal (PGUSER is injected). Elsewhere: as the caller."""
    w = w or WorkspaceClient()
    ep = _resolve_endpoint(w)
    host = os.environ.get("PGHOST") or w.api_client.do("GET", f"/api/2.0/postgres/{ep}")["status"]["hosts"]["host"]
    user = os.environ.get("PGUSER") or w.current_user.me().user_name
    token = w.api_client.do("POST", "/api/2.0/postgres/credentials", body={"endpoint": ep})["token"]
    conn = psycopg.connect(host=host, port=int(os.environ.get("PGPORT", 5432)), dbname=PG_DATABASE, user=user,
                           password=token, sslmode="require", connect_timeout=15)
    conn.read_only = read_only
    return conn


def _synced_table_sql():
    schema, table = SYNCED_TABLE.split(".")
    return psycopg.sql.Identifier(schema, table)


# ── Unity Catalog visibility (OBO warehouse) ──
def run_sql_as_user(uw: WorkspaceClient, statement: str, params=None, timeout_s: int = 120) -> list:
    from databricks.sdk.service.sql import StatementState
    resp = uw.statement_execution.execute_statement(warehouse_id=WAREHOUSE_ID, statement=statement,
                                                    parameters=params or [], wait_timeout="30s")
    deadline = time.time() + timeout_s
    while resp.status.state in (StatementState.PENDING, StatementState.RUNNING) and time.time() < deadline:
        time.sleep(1)
        resp = uw.statement_execution.get_statement(resp.statement_id)
    if resp.status.state != StatementState.SUCCEEDED:
        raise RuntimeError(f"SQL failed: {resp.status.state} {getattr(resp.status.error, 'message', '')}")
    return (resp.result.data_array or []) if resp.result else []


def visible_account_ids(uw: WorkspaceClient) -> set:
    """Accounts the signed-in user can see (gold row filter applies to the user's own identity)."""
    if not _IDENT_RE.match(CATALOG or ""):
        raise RuntimeError("CATALOG is not set to a valid catalog name")
    return {r[0] for r in run_sql_as_user(uw, f"SELECT account_id FROM {CATALOG}.gold.account_360")}


# ── Page 1: Meeting Queue ──
def meeting_queue(conn, visible: set | None) -> tuple[list[dict], date | None]:
    """Accounts and their upcoming meetings from the Lakebase synced table, sorted by risk band
    (high, medium, low, none), then days to renewal, then meeting date; days measured from as_of_date."""
    q = psycopg.sql.SQL(
        "SELECT account_id, account_name, risk_band, renewal_risk_score, as_of_date, renewal_end_date, "
        "days_to_renewal, arr_usd, abstain, upcoming_meetings FROM {}").format(_synced_table_sql())
    rows, as_of = [], None
    for (acc, name, band, score, as_of_d, end, dtr, arr, abstain, meetings) in conn.execute(q).fetchall():
        if visible is not None and acc not in visible:
            continue
        as_of = as_of or as_of_d
        meetings = meetings if isinstance(meetings, list) else json.loads(meetings or "[]")
        for m in meetings or [{}]:
            mdate = date.fromisoformat(m["meeting_date"]) if m.get("meeting_date") else None
            rows.append({
                "risk_band": band or "none", "renewal_risk_score": score, "account_id": acc, "account_name": name,
                "days_to_renewal": (end - as_of_d).days if end and as_of_d else dtr, "renewal_end_date": end,
                "arr_usd": float(arr) if arr is not None else None,
                "meeting_id": m.get("invite_id"), "meeting_date": mdate, "meeting_title": m.get("title"),
                "days_to_meeting": (mdate - as_of_d).days if mdate and as_of_d else None,
                "organizer_role": m.get("organizer_role"), "abstain": bool(abstain)})
    rows.sort(key=lambda r: (RISK_ORDER.get(r["risk_band"], 3), r["days_to_renewal"] if r["days_to_renewal"] is not None else 10**6,
                             r["meeting_date"] or date.max, r["account_id"]))
    return rows, as_of


# ── Page 2: Renewal Brief ──
def generate_brief(uw: WorkspaceClient, meeting: dict) -> dict:
    """Calls renewal_agent as the signed-in user. generated_at = when the brief was requested."""
    question = (f"Prepare my renewal brief for meeting {meeting['meeting_id']} ({meeting.get('meeting_title')}) "
                f"with {meeting['account_name']} on {meeting.get('meeting_date')}.")
    generated_at = utc_now()
    t0 = time.time()
    resp = uw.api_client.do("POST", f"/serving-endpoints/{SERVING_ENDPOINT}/invocations", body={
        "input": [{"role": "user", "content": question}],
        "custom_inputs": {"account_id": meeting["account_id"]},
        "databricks_options": {"return_trace": True}})
    latency_ms = int((time.time() - t0) * 1000)
    out = resp.get("custom_outputs")
    if not out:
        out = json.loads(resp["output"][0]["content"][0]["text"])
    trace = (resp.get("databricks_output") or {}).get("trace") or {}
    trace_id = (trace.get("info") or {}).get("trace_id") or resp.get("id")
    return {"brief": out, "agent_trace_id": trace_id, "agent_latency_ms": latency_ms, "generated_at": generated_at,
            "meeting_id": meeting["meeting_id"], "account_id": meeting["account_id"]}


def record_decision(conn, ident: Identity, brief: dict, decision: str, edited_nba: str | None = None) -> dict:
    """One row in ops.nba_decisions. accepted: final = agent NBA; edited: final = seller text; rejected: final NULL."""
    if decision not in DECISIONS:
        raise ValueError(f"decision must be one of {DECISIONS}")
    agent_nba = brief["brief"].get("next_best_action")
    if decision == "edited":
        if not (edited_nba or "").strip():
            raise ValueError("an edited decision needs the edited NBA text")
        final_nba = edited_nba.strip()
    else:
        final_nba = agent_nba if decision == "accepted" else None
    row = conn.execute(
        """INSERT INTO ops.nba_decisions (meeting_id, account_id, play_id, agent_nba, final_nba, decision, seller_hash,
                                          agent_trace_id, generated_at, decided_at, agent_latency_ms)
           VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, now(), %s)
           RETURNING decision_id::text, decided_at""",
        (brief["meeting_id"], brief["account_id"], brief["brief"].get("play_id"), agent_nba, final_nba, decision,
         ident.seller_hash, brief["agent_trace_id"], brief["generated_at"], brief["agent_latency_ms"])).fetchone()
    conn.commit()
    return {"decision_id": row[0], "decided_at": row[1], "decision": decision, "final_nba": final_nba}


def log_event(conn, ident: Identity, event_type: str, routing_mode: str | None = None, account_id: str | None = None,
              latency_ms: int | None = None, notes: str | None = None) -> str:
    row = conn.execute(
        """INSERT INTO ops.app_events (seller_hash, persona, event_type, routing_mode, account_id, latency_ms, notes)
           VALUES (%s, %s, %s, %s, %s, %s, %s) RETURNING event_id::text""",
        (ident.seller_hash, ident.persona, event_type, routing_mode, account_id, latency_ms, notes)).fetchone()
    conn.commit()
    return row[0]


# ── Page 3: Ask Genie (routing written from scratch) ──
# 'meeting' alone is not a prep signal (e.g. "time from meeting invite to an approved NBA" is a metric lookup)
_PREP = [r"\bprep(are|aring)?\b", r"\bbrief(ing)?\b", r"\bmeeting with\b",
         r"\b(for|before|in|at|ahead of) (my|the|this|our|next|upcoming) meeting\b", r"\bINV-\d{4}\b", r"\btalk(ing)? (track|points)\b",
         r"\bagenda\b", r"\bdiscovery questions?\b", r"\bobjections?\b", r"\bnegotiat", r"\blead with\b", r"\bpitch\b"]
_MULTI = [r"\bwhy\b", r"\bexplain\b", r"\band then\b", r"\bstep[- ]by[- ]step\b", r"\bplan\b", r"\brecommend",
          r"\bshould (i|we)\b", r"\bhow (do|can|should) (i|we)\b", r"\bwhat if\b", r"\broot cause\b", r"\bstrategy\b"]


def route(question: str) -> tuple[str, list[str]]:
    """'agent' for meeting-prep or multi-step questions, 'standard' for simple lookups. Returns (mode, matched signals)."""
    q = question or ""
    prep = [p for p in _PREP if re.search(p, q, re.IGNORECASE)]
    multi = [p for p in _MULTI if re.search(p, q, re.IGNORECASE)]
    if q.count("?") > 1:
        multi.append("several questions")
    signals = [f"prep:{p}" for p in prep] + [f"multi:{p}" for p in multi]
    return ("agent" if signals else "standard"), signals


def _enum(v):
    return getattr(v, "value", v)


def genie_standard(uw: WorkspaceClient, question: str) -> dict:
    """Genie Conversation API, chat mode (one new conversation per question)."""
    msg = uw.genie.start_conversation_and_wait(GENIE_SPACE_ID, question)
    out = {"target": "genie_chat_mode", "status": _enum(msg.status), "text": None, "sql": [], "columns": [], "rows": [],
           "conversation_id": msg.conversation_id, "message_id": msg.message_id or msg.id}
    for a in msg.attachments or []:
        if a.text and a.text.content and not out["text"]:
            out["text"] = a.text.content
        if a.query and a.query.query and not out["sql"]:
            out["sql"].append(a.query.query)
            out["text"] = out["text"] or a.query.description
            res = uw.genie.get_message_attachment_query_result(GENIE_SPACE_ID, msg.conversation_id, out["message_id"], a.attachment_id)
            sr = res.statement_response
            if sr and sr.manifest and sr.manifest.schema:
                out["columns"] = [c.name for c in sr.manifest.schema.columns]
            out["rows"] = (sr.result.data_array or []) if sr and sr.result else []
    return out


def genie_agent_mode(uw: WorkspaceClient, question: str, timeout_s: int = 600) -> dict:
    """Genie Agent mode API (Server-Sent Events). Returns the final report text, SQL run and result tables."""
    headers = uw.config.authenticate()
    headers.update({"Accept": "text/event-stream", "Content-Type": "application/json"})
    body = {"input": [{"type": "message", "role": "user", "content": [{"type": "input_text", "text": question}]}]}
    final = None
    with requests.post(f"{uw.config.host}/api/2.0/genie/agents/{GENIE_SPACE_ID}/responses", headers=headers,
                       json=body, stream=True, timeout=timeout_s) as r:
        r.raise_for_status()
        for line in r.iter_lines(decode_unicode=True):
            if line and line.startswith("data:"):
                ev = json.loads(line[5:])
                if ev.get("type") in ("response.completed", "response.failed", "response.incomplete"):
                    final = ev.get("response")
    final = final or {}
    out = {"target": "genie_agent_mode", "status": final.get("status"), "text": None, "sql": [], "tables": [],
           "conversation_id": final.get("conversation_id"), "response_id": final.get("id")}
    texts = []
    for item in final.get("output") or []:
        if item.get("type") == "message":
            texts += [c.get("text", "") for c in item.get("content") or [] if c.get("type") == "output_text"]
        elif item.get("type") == "function_call":
            try:
                args = json.loads(item.get("arguments") or "{}")
            except ValueError:
                args = {}
            out["sql"] += [v for v in args.values() if isinstance(v, str) and re.search(r"\bselect\b", v, re.IGNORECASE)]
        elif item.get("type") == "function_call_output" and item.get("output"):
            out["tables"].append(str(item["output"]))
    out["text"] = "\n\n".join(t for t in texts if t) or None
    if final.get("error"):
        out["error"] = str(final["error"])
    return out


def ask(uw: WorkspaceClient, conn, ident: Identity, question: str, account_id: str | None = None) -> dict:
    """Route, answer as the signed-in user, and log one genie_question event with routing_mode and latency_ms."""
    mode, signals = route(question)
    t0 = time.time()
    error = None
    try:
        ans = genie_agent_mode(uw, question) if mode == "agent" else genie_standard(uw, question)
    except Exception as e:  # noqa: BLE001 - shown to the user and logged as a failed question
        ans, error = {"target": "genie_agent_mode" if mode == "agent" else "genie_chat_mode", "status": "ERROR"}, str(e)[:300]
    latency_ms = int((time.time() - t0) * 1000)
    acc = account_id or (m.group(0).upper() if (m := re.search(r"\bACC-\d{3}\b", question, re.IGNORECASE)) else None)
    notes = f"target={ans['target']}; status={ans.get('status')}; conversation_id={ans.get('conversation_id')}"
    event_id = log_event(conn, ident, "genie_question", routing_mode=mode, account_id=acc, latency_ms=latency_ms, notes=notes)
    ans.update({"routing_mode": mode, "routing_signals": signals, "latency_ms": latency_ms, "event_id": event_id})
    if error:
        ans["error"] = error
    return ans


def dashboard_url(w: WorkspaceClient | None = None) -> str | None:
    """Link (not embed) to the Phase 8 AI/BI dashboard, built from the runtime host; None until it is published."""
    if not DASHBOARD_ID:
        return None
    return f"{(w or WorkspaceClient()).config.host.rstrip('/')}/dashboardsv3/{DASHBOARD_ID}/published"
