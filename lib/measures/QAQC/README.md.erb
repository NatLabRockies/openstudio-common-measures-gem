###### (Automatically generated documentation)

# QAQC

## Description
Runs checks from the structured QAQC module in `openstudio-standards` and creates an HTML report. Optionally, the measure can create both HTML and Markdown reports.

## Checklists
- **Model Readiness** (`model_readiness`) checks model inputs and configuration before simulation.
- **Simulation Review** (`simulation_review`) checks simulation results and model performance. Checks requiring simulation data are skipped when the matching SQL file is unavailable.
- **Reference Alignment** (`reference_alignment`) compares applicable model features with the selected reference standard. Choose a 90.1 vintage as the target standard.
- **Utility-Bill Calibration** (`utility_bill_calibration`) compares simulation results against utility bills attached to the model.
- **Benchmark Comparison** (`benchmark_comparison`) compares the model against a separately simulated benchmark. It selects only benchmark comparison checks.

At least one checklist must be selected. The Target Standard / Template list contains the templates available to Create Typical; select **No target standard** to let standard-dependent checks report that they were skipped. Relative screening reports deviations as reasonableness findings. Strict reference matching uses the QAQC default 0.1% tolerance for applicable numeric comparisons. Neither mode is a compliance determination.

When Reference Alignment overlaps Model Readiness, the measure runs each check once using the alignment settings.

For post-simulation checks, the model and SQL file should come from the same completed simulation. To collect the additional outputs used by selected checks, call `OpenstudioStandards::QAQC::QAQCRunner#prepare_simulation_outputs` before simulation and rerun the model. This reporting measure does not alter model output requests or run a simulation.

Benchmark comparisons require both the model-under-review SQL file and a supplied **Benchmark SQL File** path; the EUI checks also require a target standard. This reporting measure does not create or simulate a benchmark model. The `run_benchmark` argument and `benchmark_sql_path` argument expose the canonical `benchmark_comparison` checklist.

## Outputs
The measure writes `report.html` in its run directory. Selecting both formats also writes `report.md`. Individual check statuses, flag counts, and finding messages are registered in the workflow results.

## Compatibility
The installed `openstudio-standards` gem must include `OpenstudioStandards::QAQC::QAQCRunner` and the canonical checklist names listed above. Older versions without these checklists are not supported.
The common-measures gem currently pins `openstudio-standards` 0.8.5; its dependency must be updated once a release containing these checklists is available.
