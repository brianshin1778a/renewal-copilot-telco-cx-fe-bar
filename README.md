# Renewal Copilot for Telco CX

FE Bar prototype. All customer, seller and usage data is synthetic.

## Problem

Aurora CX Cloud (CCaaS) sellers walk into telco renewal meetings without a joined-up view of risk. The hero account, Telco Norte MX (ACC-001: 120 seats, $215K ARR, contract ends 2027-03-31), faces a +5% uplift (about $225.8K) while a competitor, Nimbus Contact, prices about 18% lower (about $176K). The first meeting with the Director of Customer Retention is on 2027-01-12. Across a book of 12 renewals (about $25M ARR), sellers need a grounded brief and a next best action (NBA) for each meeting. The agent must abstain when data is missing (ACC-012). Enablement leaders need to see whether the copilot is used, how fast it is, how good it is, and which ARR is still uncovered.

## Architecture (stages)

1. **Lakeflow:** a Spark Declarative Pipeline (`pipelines/renewal_copilot_pipeline`) ingests the raw files into bronze, silver and gold, with expectations and quarantine tables.
2. **Unity Catalog:** catalog schemas `raw`, `bronze`, `silver`, `gold`, `ops` and `ml`; row filters give each seller only their accounts (enablement leaders see all), plus email classification tags, `rc_*` tags and comments.
3. **ML / Gen AI:** AI functions extract transcript signals (04a), risk scoring and play matching (04b), the `renewal_agent` agent registered in Unity Catalog and served (04c, code in `agent/`), and MLflow evaluation (04d).
4. **Lakebase:** the Postgres project `renewal-copilot-db` holds the app's operational writes (`ops.nba_decisions`, `ops.app_events`) and a synced, row-filtered copy of the brief context. A landing job merges the ops rows into gold Delta tables.
5. **Genie Agent:** the Genie space "Renewal Copilot – Enablement Insights" over 9 governed tables (06).
6. **Databricks App:** `apps/renewal_copilot` (Streamlit, user authorization). It generates the brief, records the seller decision in Lakebase, asks Genie, and links the dashboard (07).
7. **AI/BI dashboard:** `dashboards/Renewal Copilot – Enablement Impact.lvdash.json`, with 5 tiles: adoption, speed, quality, coverage and value model (08).

## Run order

| Step | Asset | What it does |
| --- | --- | --- |
| 1 | `01_generate_data` | Generates the synthetic raw files into the landing volume and checks them against spec targets |
| 2 | Pipeline `renewal_copilot_pipeline` (`pipelines/`), then `02_pipeline_evidence` | Builds bronze, silver and gold; records the update and the KPI baseline |
| 3 | `03_governance` | Row filters, tags and comments, with access tests |
| 4 | `04a_extract`, `04b_risk`, `04c_agent`, `04d_eval` | Extraction, risk and plays, agent registration and serving, evaluation |
| 5 | `05_lakebase`, then the landing job (runs `05_land_lakebase_to_gold`) | Lakebase project, ops tables, synced table, and the ops-to-gold landing |
| 6 | `06_genie_space` | Creates the Genie space and runs the benchmark questions |
| 7 | App `apps/renewal_copilot` (deploy), then `07_app_e2e` | Deploys the app and runs the end-to-end check through the app's own code |
| 8 | Dashboard `.lvdash.json` (publish), then `08_dashboard` | Publishes the dashboard and exports and cross-checks each dataset |

## How to reproduce

1. Clone this repo into a Databricks Git folder.
2. Pick a Unity Catalog catalog you can create schemas in, and a SQL warehouse. Set the catalog in each notebook's setup cell (notebooks 07 and 08 take it as a `CATALOG` widget); the dates are fixed to as_of_date 2027-01-05.
3. Run the steps in the table above in order. Point the pipeline's target catalog at your catalog, set `CATALOG` in `apps/renewal_copilot/app.yaml`, and attach your SQL warehouse, serving endpoint, Genie space and Lakebase database as the app's resources (app.yaml reads them with `valueFrom`).
4. The dashboard's dataset SQL names the catalog explicitly: replace it in the `.lvdash.json` before publishing, then put the new dashboard id in `DASHBOARD_ID` in `app.yaml` and redeploy the app.
5. Re-running notebook 01 needs a full refresh of the pipeline. Evidence files are never overwritten: set the `RERUN_REASON` widget to write a timestamped copy.

Run proof is in evidence/ (text exports per phase); notebooks are committed without outputs. Review check "notebooks have outputs committed" is INFO: Superseded: per-phase run logs in evidence/ are the run proof (submission accepts logged output); output commits were not usable for this Git folder.

Assumptions shown on the dashboard: the speed baseline is 40 working hours (5 business days × 8 h, assumption), and the value model inputs (40 sellers, 6 meetings per seller per quarter, 2.25 h saved, $120/h) come from the spec. The quality tile's eval scores read `ml.agent_eval_results` (per-case 04d results). See `evidence/README.md` for the stage-to-evidence map, the connected ACC-001 journey and known limitations.
