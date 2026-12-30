"""Renewal Copilot for Telco CX: Databricks App entry point (Streamlit, 3 pages)."""
import streamlit as st

import copilot_core as core
import ui

st.set_page_config(page_title="Renewal Copilot", layout="wide")

ident = ui.identity()
with st.sidebar:
    st.markdown("### Renewal Copilot")
    st.caption(f"Signed in as seller `{ident.seller_hash}` ({ident.persona}). Data access follows your Unity Catalog permissions.")
    url = core.dashboard_url(ui.app_client())
    if url:
        st.link_button("Renewal Copilot dashboard", url)
    else:
        st.caption("Renewal Copilot dashboard: link appears here once the Phase 8 dashboard is published.")

nav = st.navigation([
    st.Page("views/meeting_queue.py", title="Meeting Queue", default=True),
    st.Page("views/renewal_brief.py", title="Renewal Brief"),
    st.Page("views/ask_genie.py", title="Ask Genie"),
])
nav.run()
