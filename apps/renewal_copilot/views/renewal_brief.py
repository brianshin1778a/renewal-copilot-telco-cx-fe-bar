"""Page 2: Renewal Brief (renewal_agent as the signed-in user; Accept / Edit / Reject writes ops.nba_decisions)."""
import streamlit as st

import copilot_core as core
import ui

st.title("Renewal Brief")
ident = ui.identity()
rows, as_of = ui.queue(ident)
meetings = [r for r in rows if r["meeting_id"]]
if not meetings:
    st.info("No upcoming meetings are visible to you.")
    st.stop()

ids = [r["meeting_id"] for r in meetings]
default = st.session_state.get("selected_meeting")
mid = st.selectbox("Meeting", ids, index=ids.index(default) if default in ids else 0,
                   format_func=lambda m: next(f"{r['meeting_id']} - {r['account_name']} - {r['meeting_date']} "
                                              f"({r['risk_band']} risk, {r['days_to_renewal']} days to renewal)"
                                              for r in meetings if r["meeting_id"] == m))
meeting = next(r for r in meetings if r["meeting_id"] == mid)
st.session_state["selected_meeting"] = mid
st.caption(f"{meeting['meeting_title']} | organizer: {meeting['organizer_role']} | as of {as_of}")

briefs = st.session_state.setdefault("briefs", {})
if st.button("Generate brief", type="primary"):
    with st.spinner("renewal_agent is preparing the brief (about 1-2 minutes)..."):
        try:
            b = core.generate_brief(ident.client, meeting)
        except Exception as e:  # noqa: BLE001
            st.error(f"renewal_agent call failed: {str(e)[:300]}")
            st.stop()
    with ui.pg() as conn:
        b["event_id"] = core.log_event(conn, ident, "brief_generated", account_id=meeting["account_id"],
                                       latency_ms=b["agent_latency_ms"], notes=f"meeting_id={mid}; trace={b['agent_trace_id']}")
    b["decision"] = None
    briefs[mid] = b

b = briefs.get(mid)
if not b:
    st.stop()
out = b["brief"]
st.caption(f"generated {b['generated_at']:%Y-%m-%d %H:%M:%S} UTC in {b['agent_latency_ms'] / 1000:.1f} s | "
           f"trace {b['agent_trace_id']} | confidence {out.get('confidence')}")
if out.get("abstained"):
    st.warning(f"The agent abstained: {out.get('abstain_reason')}")
st.subheader("Brief")
st.markdown(out.get("brief") or "_none_")
col1, col2 = st.columns(2)
with col1:
    st.subheader("Risks")
    for r in out.get("risks") or []:
        st.markdown(f"* {r if isinstance(r, str) else r.get('risk') or r}")
with col2:
    st.subheader("Discovery questions")
    for q in out.get("discovery_questions") or []:
        st.markdown(f"* {q}")
st.subheader(f"Next best action (play {out.get('play_id') or 'none'})")
st.info(out.get("next_best_action") or "No NBA proposed.")
if out.get("supporting_play_ids"):
    st.caption("Supporting plays: " + ", ".join(out["supporting_play_ids"]))
with st.expander("Citations", expanded=False):
    for c in out.get("citations") or []:
        st.markdown(f"* `{c}`")

st.subheader("Your decision")
if b.get("decision"):
    d = b["decision"]
    st.success(f"Recorded: {d['decision']} | decision_id {d['decision_id']} | decided {d['decided_at']:%Y-%m-%d %H:%M:%S} UTC")
    st.stop()
edited = st.text_area("Edit the NBA (used when you click Edit and accept)", value=out.get("next_best_action") or "")
c1, c2, c3 = st.columns(3)
choice = None
if c1.button("Accept"):
    choice = ("accepted", None)
if c2.button("Edit and accept"):
    choice = ("edited", edited)
if c3.button("Reject"):
    choice = ("rejected", None)
if choice:
    try:
        with ui.pg() as conn:
            b["decision"] = core.record_decision(conn, ident, b, choice[0], choice[1])
    except ValueError as e:
        st.error(str(e))
        st.stop()
    st.rerun()
