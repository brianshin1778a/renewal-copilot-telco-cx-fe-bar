# Evidence

Text proof that each phase ran. All files are written through the notebooks' `write_evidence()` helper, which redacts emails, absolute paths, workspace URLs and tokens, and never overwrites an existing file (re-runs get a timestamped copy with a `rerun_reason`).

**Note on notebook outputs:** notebooks are committed as code only. `.ipynb` output commits could not be turned on for this Git folder: the admin setting is on, but the `.databricks/commit_outputs` option never appeared. Instead, each notebook ends with a cell that exports its saved cell outputs, redacted through `write_evidence()`, to `evidence/<phase>_notebook_run.log`.

| Phase | Stage | File | What it proves |
| --- | --- | --- | --- |
| 1 | Synthetic data | `01_data_manifest.json` | First run: 18 checks against spec targets, all PASS |
| 1 | Synthetic data | `01_data_manifest_20261228T232017.json` | Re-run after review fixes (redaction, Procurement Manager check): 19/19 PASS |
| 1 | Synthetic data | `01_notebook_run.log` | Saved output of every cell in `01_generate_data` |

Later phases (Lakeflow, Unity Catalog, ML/Gen AI, Lakebase, Genie, App, Dashboard) are added as they run.
