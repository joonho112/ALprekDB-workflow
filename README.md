# ALprekDB-workflow

**Production workflow for processing Alabama First Class Pre-K administrative data.**

This repository provides the `targets` pipeline and Quarto analysis report that orchestrate the [ALprekDB](https://github.com/joonho112/ALprekDB) R package for reproducible data processing. It works out of the box with synthetic data and switches to real confidential ADECE data via a configuration file.

## What is This?

The **ALprekDB R package** is the processing engine: 85 exported functions that read, clean, validate, transform, link, and export Alabama Pre-K administrative records. The package handles the *how* of data processing.

**ALprekDB-workflow** is the production orchestration layer: it manages *when* and *in what order* those functions execute, caches intermediate results, and produces analysis reports. Think of it as the conductor that coordinates the orchestra.

| Component | Repository | Role |
|-----------|-----------|------|
| ALprekDB | [github.com/joonho112/ALprekDB](https://github.com/joonho112/ALprekDB) | R package (processing engine) |
| ALprekDB-workflow | This repository | Pipeline + reporting (orchestration) |

## Architecture

```
Raw Excel files (.xlsx)              ALprekDB package (v0.5.0)
from ADECE                           85 exported functions
       |                                      |
       v                                      v
+-----------------------------------------------------------+
|              _targets.R pipeline                          |
|                                                           |
|  File Tracking ── Config ── Process ── Transform          |
|       |              |          |           |             |
|       v              v          v           v             |
|  Linkage ── Validation ── DuckDB ── Exports ── Report    |
+-----------------------------------------------------------+
       |                          |                  |
       v                          v                  v
  _targets/ cache            output/ dir        HTML/PDF report
  (content-hash)          (CSV, RDS, DuckDB)   (analysis-report)
```

**Pipeline modes:**
- **Synthetic** (default): No data files needed. Uses `alprek_synthetic_*()` generators.
- **Real**: Processes actual ADECE Excel files with content-hash caching.

## Quick Start (Synthetic Data)

```bash
git clone https://github.com/joonho112/ALprekDB-workflow.git
cd ALprekDB-workflow
```

In R:

```r
# 1. Restore package dependencies
renv::restore()

# 2. Run the pipeline (synthetic mode by default)
targets::tar_make()

# 3. Explore
targets::tar_visnetwork()           # Interactive dependency graph
targets::tar_read(budget_panel)     # Read any target
targets::tar_read(master)           # Read the linked master dataset
```

The analysis report will be generated at `output/report/analysis-report.html`.

## Setup for Real Data

```bash
# 1. Copy the config template
cp config-example.yml config.yml

# 2. Edit config.yml:
#    - Set mode: "real"
#    - Set data_dir to your ADECE data folder
#    - Verify file names match your Excel files
```

```r
# 3. Run the pipeline
targets::tar_make()
```

On the first run with real data, the full pipeline takes approximately **90 seconds**. Subsequent runs with no data changes complete in **under 1 second** thanks to content-hash caching.

## Configuration Reference

The `config.yml` file controls pipeline behavior. Copy `config-example.yml` and customize:

| Key | Description | Default |
|-----|-------------|---------|
| `mode` | `"synthetic"` or `"real"` | `"synthetic"` |
| `data_dir` | Path to ADECE Excel files (real mode only) | — |
| `budget_files` | Budget file names by year (real mode) | — |
| `classroom_files` | Classroom file names by year (real mode) | — |
| `student_files` | Student file names by year (real mode) | — |
| `synthetic.n_classrooms` | Classrooms per year (synthetic mode) | 50 |
| `synthetic.n_students` | Students per year (synthetic mode) | 500 |
| `synthetic.n_years` | Number of school years, 1-4 (synthetic mode) | 4 |
| `synthetic.seed` | Random seed (synthetic mode) | 42 |
| `output_dir` | Output directory for exports | `"output"` |
| `db_path` | DuckDB database path | `"output/db/alprekdb.duckdb"` |

`config.yml` is gitignored (it may contain local file paths).

## Pipeline Targets

### Real Mode (30 targets)

| Stage | Targets | Description |
|-------|---------|-------------|
| 1. File Tracking | `budget_file_2122` ... `student_file_2425` (12) | Content-hash monitoring of source Excel files |
| 2. Configuration | `budget_configs`, `classroom_configs`, `student_configs` (3) | Module configuration objects |
| 3. Processing | `budget_result`, `classroom_result`, `student_result` (3) | read -> clean -> validate -> bind |
| 4. Panel Extraction | `budget_panel`, `classroom_panel`, `student_panel` (3) | Extract panels from results |
| 5. Transform | `student_enriched` (1) | 27 derived variables (gain scores, chronic absence, risk index) |
| 6. Linkage | `master` (1) | 2-level master dataset (classroom + student) |
| 7. Validation | `validation_summary` (1) | Aggregate 37 validation checks |
| 8. Database | `db_file` (1) | DuckDB persistent storage |
| 9. Exports | `export_budget`, `export_classroom`, `export_student`, `export_linkage` (4) | CSV + RDS files |
| 10. Report | `analysis_report` (1) | Quarto HTML analysis report |

### Synthetic Mode (12 targets)

Generates panels directly from `alprek_synthetic_*()` (skipping file tracking, configuration, and per-module processing), then follows the same downstream path: linkage, validation, database, exports, and report.

## Analysis Report

The pipeline automatically renders `report/analysis-report.qmd` as the final target. The report includes:

1. **Overview** - Dataset dimensions, data mode indicator
2. **Processing Summary** - Record counts by year, validation results
3. **Budget Analysis** - Per-classroom funding distributions, delivery type comparisons, OSR vs. Other shares
4. **Classroom Characteristics** - Delivery type counts, teacher degree/experience distributions
5. **Student Outcomes** - Demographics, GOLD literacy fall-to-spring growth, chronic absence rates
6. **Cross-Module Linkage** - Master dataset dimensions, per-child budget distributions
7. **Appendix** - Pipeline execution summary, session info

The report reads all data from the `targets` cache via `tar_read()`, ensuring it always reflects the current pipeline state.

## Performance

| Scenario | Time |
|----------|------|
| Full run (real data, 4 years) | ~90 seconds |
| Cached run (no changes) | <1 second |
| Incremental (1 new file) | 20-30 seconds |
| Full run (synthetic data) | ~15 seconds |

## Repository Structure

```
ALprekDB-workflow/
+-- _targets.R                    # Pipeline definition (dual-mode)
+-- config-example.yml            # Config template (committed)
+-- config.yml                    # User config (gitignored)
+-- R/
|   +-- functions.R               # Pipeline helper functions
+-- report/
|   +-- analysis-report.qmd       # Data-driven Quarto report
|   +-- _quarto.yml               # Quarto project config
+-- output/                       # (gitignored) Pipeline outputs
+-- _targets/                     # (gitignored) targets cache
+-- .gitignore
+-- .Rprofile                     # renv activation
+-- renv.lock                     # Dependency snapshot
+-- ALprekDB-workflow.Rproj       # RStudio project file
+-- LICENSE                       # MIT
+-- README.md
```

## Prerequisites

- **R** >= 4.1.0
- **ALprekDB** >= 0.5.0 (installed from GitHub)
- **Quarto** CLI (for report rendering)
- All other R packages are managed by `renv`

Install ALprekDB if not already available:

```r
remotes::install_github("joonho112/ALprekDB")
```

## Key Commands

```r
# Run the full pipeline
targets::tar_make()

# Visualize the dependency graph
targets::tar_visnetwork()

# Check which targets need updating
targets::tar_outdated()

# Read a specific target
targets::tar_read(budget_panel)
targets::tar_read(master)
targets::tar_read(validation_summary)

# Clean and rebuild from scratch
targets::tar_destroy()
targets::tar_make()
```

## Related

- [ALprekDB R package](https://github.com/joonho112/ALprekDB) - Processing engine
- [ALprekDB documentation](https://joonho112.github.io/ALprekDB/) - API reference and vignettes

## Author

JoonHo Lee, Ph.D.
Assistant Professor, The University of Alabama
[jlee296@ua.edu](mailto:jlee296@ua.edu)
ORCID: [0009-0006-4019-8703](https://orcid.org/0009-0006-4019-8703)

## License

MIT
