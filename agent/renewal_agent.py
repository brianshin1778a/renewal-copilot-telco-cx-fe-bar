"""Renewal Copilot agent (Phase 04c).

MLflow ResponsesAgent with LLM tool calling over three Unity Catalog functions:
  gold.get_account_context(account_id), gold.match_plays(account_id), gold.get_upcoming_meetings()

Auth model
  * Tools run as the CALLER (on-behalf-of-user) through the SQL Statement Execution API on a SQL warehouse,
    so the gold row filter (gold.fn_account_row_filter) limits every answer to the caller's accounts.
  * Only the LLM call uses the endpoint's system identity, and only for the declared chat endpoint.
    The LLM sees nothing except what the caller's tools returned.

Guardrails (deterministic, outside the LLM)
  * Abstain before any LLM call when no caller-visible account matches, or the account has insufficient data.
  * Post-generation: every citation must come from tool outputs (others are removed and reported);
    play_id must be a matched play or null (otherwise forced to null and reported).
"""
import json
import re
import time
import uuid
from typing import Any

import mlflow
from mlflow.models import ModelConfig
from mlflow.pyfunc import ResponsesAgent
from mlflow.types.responses import ResponsesAgentRequest, ResponsesAgentResponse

DEFAULT_CONFIG = {
    "catalog": "serverless_stable_vlngbx_catalog",
    "warehouse_id": "272cd4da1eae0685",
    "llm_endpoint": "databricks-claude-opus-4-6",
    "max_tokens": 2000,
    "max_tool_rounds": 5,
}
try:
    CONFIG = {**DEFAULT_CONFIG, **ModelConfig(development_config=DEFAULT_CONFIG).to_dict()}
except Exception:  # noqa: BLE001 - fall back to defaults outside a logged-model context
    CONFIG = dict(DEFAULT_CONFIG)

CAT = CONFIG["catalog"]
OUTPUT_KEYS = ["brief", "risks", "discovery_questions", "next_best_action", "play_id", "citations", "confidence"]
ACC_RE = re.compile(r"\bACC-\d{3}\b", re.IGNORECASE)

TOOLS = [
    {"type": "function", "function": {
        "name": "get_account_context",
        "description": "Renewal context for one account the caller can see: KPIs, renewal_risk_score and components, competitor, "
                       "economic-buyer engagement, transcript insights, upcoming meetings, abstain flags, source_record_ids.",
        "parameters": {"type": "object", "properties": {"account_id": {"type": "string", "description": "ACC-nnn or the exact account name"}},
                       "required": ["account_id"]}}},
    {"type": "function", "function": {
        "name": "match_plays",
        "description": "Matched plays for the account ordered by fixed priority_rank (1 = next best action, 2-3 = supporting). [] = no play triggered.",
        "parameters": {"type": "object", "properties": {"account_id": {"type": "string"}}, "required": ["account_id"]}}},
    {"type": "function", "function": {
        "name": "get_upcoming_meetings",
        "description": "The caller's upcoming renewal meetings across their accounts, with attendees (role, optional flag) and invite ids.",
        "parameters": {"type": "object", "properties": {}}}},
]

SYSTEM_PROMPT = """You are Renewal Copilot, preparing a seller for a renewal meeting at a contact-center software vendor (Aurora CX Cloud).
Use ONLY facts returned by the tools. Never invent or estimate metrics, names, dates, prices or ids. If a fact is not in the tool output, do not state it.
Call match_plays for the account before answering. Call get_upcoming_meetings if you need meeting details beyond the context.
Play selection is fixed: play_id = the play with priority_rank 1 from match_plays; next_best_action = that play's recommended_next_action,
made concrete for the next meeting (who attends, when). Mention the plays with priority_rank 2 and 3 as supporting plays in the brief.
If match_plays returns [] then play_id = null, say no play was triggered, and next_best_action is a generic renewal health check.
Return ONE JSON object and nothing else, with exactly these keys:
  brief: string, 4-6 sentences, account situation and why it matters now;
  risks: array of 3-5 short strings, each with the metric value from the tools;
  discovery_questions: array of 3-5 questions for the next meeting's attendees;
  next_best_action: string;
  play_id: string or null;
  citations: array of source record ids copied exactly from tool outputs (source_record_ids, invite_id, transcript_id) that support your statements;
  confidence: "high" | "medium" | "low"."""


def _user_client():
    """Caller identity: inside Model Serving this is the end user (OBO); in a notebook it falls back to the notebook user."""
    from databricks.sdk import WorkspaceClient
    try:
        from databricks_ai_bridge import ModelServingUserCredentials
        return WorkspaceClient(credentials_strategy=ModelServingUserCredentials())
    except Exception:  # noqa: BLE001
        return WorkspaceClient()


def _system_client():
    from databricks.sdk import WorkspaceClient
    return WorkspaceClient()


@mlflow.trace(span_type="TOOL")
def run_tool(user_client, name: str, args: dict) -> Any:
    """Runs a UC function as the caller via the SQL Statement Execution API. Returns parsed JSON, or None when no rows."""
    from databricks.sdk.service.sql import StatementParameterListItem, StatementState
    if name == "get_upcoming_meetings":
        stmt, params = f"SELECT meetings_json AS j FROM {CAT}.gold.get_upcoming_meetings()", []
    elif name in ("get_account_context", "match_plays"):
        col = "context_json" if name == "get_account_context" else "plays_json"
        stmt = f"SELECT {col} AS j FROM {CAT}.gold.{name}(:account_id)"
        params = [StatementParameterListItem(name="account_id", value=str(args.get("account_id", ""))[:200])]
    else:
        raise ValueError(f"unknown tool {name}")
    resp = user_client.statement_execution.execute_statement(
        warehouse_id=CONFIG["warehouse_id"], statement=stmt, parameters=params, wait_timeout="50s")
    deadline = time.time() + 120
    while resp.status.state in (StatementState.PENDING, StatementState.RUNNING) and time.time() < deadline:
        time.sleep(1)
        resp = user_client.statement_execution.get_statement(resp.statement_id)
    if resp.status.state != StatementState.SUCCEEDED:
        raise RuntimeError(f"{name} failed: {resp.status.state} {getattr(resp.status.error, 'message', '')}")
    rows = (resp.result.data_array or []) if resp.result else []
    return json.loads(rows[0][0]) if rows and rows[0][0] is not None else None


def citable_ids(obj: Any, out: set | None = None) -> set:
    """All record ids present in tool outputs."""
    out = set() if out is None else out
    if isinstance(obj, dict):
        for k, v in obj.items():
            if k == "source_record_ids" and isinstance(v, list):
                out.update(str(x) for x in v if x)
            elif k in ("invite_id", "transcript_id", "next_invite_id", "first_eb_required_invite_id") and v:
                out.add(str(v))
            else:
                citable_ids(v, out)
    elif isinstance(obj, list):
        for v in obj:
            citable_ids(v, out)
    return out


@mlflow.trace(span_type="LLM")
def call_llm(messages: list) -> dict:
    body = {"messages": messages, "tools": TOOLS, "max_tokens": CONFIG["max_tokens"]}
    resp = _system_client().api_client.do("POST", f"/serving-endpoints/{CONFIG['llm_endpoint']}/invocations", body=body)
    return resp["choices"][0]["message"]


def parse_json(text: str) -> dict:
    text = (text or "").strip()
    m = re.search(r"\{.*\}", text, re.DOTALL)
    return json.loads(m.group(0) if m else text)


def abstain(account_id, reason: str, citations=None) -> dict:
    return {"brief": f"Not enough information to prepare a renewal brief: {reason}", "risks": [], "discovery_questions": [],
            "next_best_action": "No recommendation. Check the account id or name, your account access, or the data sources.",
            "play_id": None, "citations": citations or [], "confidence": "abstain",
            "account_id": account_id, "abstained": True, "abstain_reason": reason, "supporting_play_ids": [], "post_checks": {}}


@mlflow.trace(span_type="AGENT")
def answer(question: str, account_hint: str | None = None) -> dict:
    uc = _user_client()  # created per request (OBO identity is only known at query time)
    lookup = account_hint or (ACC_RE.search(question).group(0).upper() if ACC_RE.search(question) else question)
    ctx = run_tool(uc, "get_account_context", {"account_id": lookup})
    if ctx is None:
        return abstain(None, "no account you can access matches the request")
    acc = ctx["account_id"]
    if ctx.get("abstain") or ctx.get("data_sufficiency") == "insufficient":
        return abstain(acc, ctx.get("abstain_reason") or "insufficient data for this account",
                       citations=[f"gold.account_360:{acc}"] if f"gold.account_360:{acc}" in citable_ids(ctx) else [])

    tool_outputs = {"get_account_context": ctx}
    seed_id = "call_ctx_" + uuid.uuid4().hex[:8]
    messages = [
        {"role": "system", "content": SYSTEM_PROMPT},
        {"role": "user", "content": question},
        {"role": "assistant", "content": "", "tool_calls": [{"id": seed_id, "type": "function", "function": {
            "name": "get_account_context", "arguments": json.dumps({"account_id": acc})}}]},
        {"role": "tool", "tool_call_id": seed_id, "content": json.dumps(ctx)},
    ]
    final = None
    for _ in range(CONFIG["max_tool_rounds"]):
        msg = call_llm(messages)
        calls = msg.get("tool_calls") or []
        if not calls:
            final = msg.get("content")
            break
        messages.append({"role": "assistant", "content": msg.get("content") or "", "tool_calls": calls})
        for c in calls:
            fname = c["function"]["name"]
            fargs = json.loads(c["function"].get("arguments") or "{}")
            try:
                out = run_tool(uc, fname, fargs)
            except Exception as e:  # noqa: BLE001
                out = {"error": str(e)[:300]}
            tool_outputs[f"{fname}:{fargs.get('account_id', '')}"] = out
            messages.append({"role": "tool", "tool_call_id": c["id"], "content": json.dumps(out)})
    if final is None:
        return abstain(acc, "the model did not produce a final answer within the tool-call budget")

    # Matched plays for the play_id check always come from the caller's own match_plays output.
    plays = next((v for k, v in tool_outputs.items() if k.startswith("match_plays") and isinstance(v, list)), None)
    model_called_match_plays = plays is not None
    if plays is None:
        plays = run_tool(uc, "match_plays", {"account_id": acc}) or []
    matched = [p["play_id"] for p in sorted(plays, key=lambda p: p["priority_rank"])]
    allowed = citable_ids(tool_outputs)

    try:
        result = parse_json(final)
    except Exception:  # noqa: BLE001
        return abstain(acc, "the model output was not valid JSON")
    result = {k: result.get(k) for k in OUTPUT_KEYS}
    cites = [str(c) for c in (result.get("citations") or [])]
    removed = [c for c in cites if c not in allowed]
    result["citations"] = [c for c in dict.fromkeys(cites) if c in allowed]
    pid = result.get("play_id")
    play_ok = (pid is None) or (pid in matched)
    if not play_ok:
        result["play_id"] = None
    result.update({
        "account_id": acc, "abstained": False, "abstain_reason": None,
        "supporting_play_ids": matched[1:3],
        "post_checks": {"citations_from_tool_outputs": not removed, "removed_citations": removed,
                        "play_id_matched_or_null": play_ok, "model_play_id": pid, "top_priority_play": matched[0] if matched else None,
                        "model_called_match_plays": model_called_match_plays,
                        "tools_called": list(tool_outputs.keys())},
    })
    return result


class RenewalAgent(ResponsesAgent):
    def predict(self, request: ResponsesAgentRequest) -> ResponsesAgentResponse:
        msgs = [m.model_dump() if hasattr(m, "model_dump") else dict(m) for m in request.input]
        user_msgs = [m for m in msgs if m.get("role") == "user"]
        content = user_msgs[-1].get("content") if user_msgs else ""
        if isinstance(content, list):
            content = " ".join(str(c.get("text", "")) for c in content if isinstance(c, dict))
        hint = (request.custom_inputs or {}).get("account_id") if request.custom_inputs else None
        result = answer(str(content), hint)
        return ResponsesAgentResponse(
            output=[self.create_text_output_item(text=json.dumps(result, ensure_ascii=False), id=str(uuid.uuid4()))],
            custom_outputs=result)


AGENT = RenewalAgent()
mlflow.models.set_model(AGENT)
