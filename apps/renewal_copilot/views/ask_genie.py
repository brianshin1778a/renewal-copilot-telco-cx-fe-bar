"""Page 3: Ask Genie (Genie Conversation API as the signed-in user; meeting-prep / multi-step -> agent mode)."""
import pandas as pd
import streamlit as st

import copilot_core as core
import ui

st.title("Ask Genie")
ident = ui.identity()
st.caption("Space: Renewal Copilot – Enablement Insights. Meeting-prep and multi-step questions go to Genie Agent mode; "
           "simple lookups go to standard (chat) mode. Every question is logged with its routing and latency.")

history = st.session_state.setdefault("genie_history", [])
question = st.chat_input("Ask about renewals, plays, complaints or copilot usage")
if question:
    mode, _ = core.route(question)
    with st.spinner(f"Asking Genie ({mode} mode)..."):
        with ui.pg() as conn:
            history.append((question, core.ask(ident.client, conn, ident, question)))

for q, a in reversed(history):
    with st.chat_message("user"):
        st.markdown(q)
    with st.chat_message("assistant"):
        st.caption(f"routing: {a['routing_mode']} ({a['target']}) | {a['latency_ms'] / 1000:.1f} s | status {a.get('status')} | "
                   f"event {a['event_id']}")
        if a.get("error"):
            st.error(a["error"])
        if a.get("text"):
            st.markdown(a["text"])
        if a.get("rows"):
            st.dataframe(pd.DataFrame(a["rows"], columns=a.get("columns") or None), hide_index=True)
        for s in a.get("sql") or []:
            with st.expander("SQL"):
                st.code(s, language="sql")
