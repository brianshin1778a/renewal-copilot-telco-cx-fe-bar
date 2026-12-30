"""Page 1: Meeting Queue (Lakebase synced table, sorted by risk band then days to renewal from as_of_date)."""
import pandas as pd
import streamlit as st

import ui

st.title("Meeting Queue")
ident = ui.identity()
rows, as_of = ui.queue(ident)
st.caption(f"As of {as_of} (synthetic as_of_date; all day counts are measured from it). "
           "Source: Lakebase synced table of the renewal brief context, limited to the accounts you can see.")
if not rows:
    st.info("No accounts or upcoming meetings are visible to you.")
    st.stop()

df = pd.DataFrame(rows)
band_icon = {"high": "HIGH", "medium": "MEDIUM", "low": "LOW", "none": "n/a (abstain)"}
df["risk"] = df["risk_band"].map(band_icon)
c1, c2, c3 = st.columns(3)
c1.metric("Accounts", df["account_id"].nunique())
c2.metric("Upcoming meetings", int(df["meeting_id"].notna().sum()))
c3.metric("ARR in queue (USD)", f"{df.drop_duplicates('account_id')['arr_usd'].sum():,.0f}")

st.dataframe(
    df[["risk", "renewal_risk_score", "account_id", "account_name", "days_to_renewal", "renewal_end_date", "arr_usd",
        "meeting_id", "meeting_date", "days_to_meeting", "meeting_title", "organizer_role"]],
    hide_index=True, use_container_width=True,
    column_config={"arr_usd": st.column_config.NumberColumn("ARR (USD)", format="%.0f"),
                   "renewal_risk_score": "risk score", "days_to_renewal": "days to renewal",
                   "days_to_meeting": "days to meeting"})

meetings = [r for r in rows if r["meeting_id"]]
if meetings:
    pick = st.selectbox("Open a meeting in Renewal Brief", [r["meeting_id"] for r in meetings],
                        format_func=lambda m: next(f"{r['meeting_id']} - {r['account_name']} - {r['meeting_date']}"
                                                   for r in meetings if r["meeting_id"] == m))
    if st.button("Open brief"):
        st.session_state["selected_meeting"] = pick
        st.switch_page("views/renewal_brief.py")
