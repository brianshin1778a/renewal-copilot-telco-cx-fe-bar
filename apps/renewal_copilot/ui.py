"""Streamlit helpers shared by the pages: signed-in identity (OBO) and the Lakebase connection (app service principal)."""
import streamlit as st
from databricks.sdk import WorkspaceClient

import copilot_core as core


def identity() -> core.Identity:
    """The signed-in user from the headers Databricks Apps forwards. The email is hashed and never shown or stored."""
    h = st.context.headers
    token = h.get("X-Forwarded-Access-Token")
    email = h.get("X-Forwarded-Email") or h.get("X-Forwarded-Preferred-Username") or ""
    if not token:
        st.error("User authorization is not available: the app needs the sql, model-serving and genie user scopes.")
        st.stop()
    return core.identity_from(email, token)


@st.cache_resource
def app_client() -> WorkspaceClient:
    """App service principal (used only for Lakebase)."""
    return WorkspaceClient()


def pg():
    return core.pg_connect(app_client())


@st.cache_data(ttl=300, show_spinner=False)
def _visible(seller_hash: str, _uw) -> list:
    return sorted(core.visible_account_ids(_uw))


def visible_accounts(ident: core.Identity) -> set:
    """Accounts this user can see in Unity Catalog (row filter, user authorization). Fails closed."""
    try:
        return set(_visible(ident.seller_hash, ident.client))
    except Exception as e:  # noqa: BLE001
        st.error(f"Could not check your account access in Unity Catalog: {str(e)[:200]}")
        st.stop()


def queue(ident: core.Identity):
    with pg() as conn:
        return core.meeting_queue(conn, visible_accounts(ident))
