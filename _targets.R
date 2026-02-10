# ============================================================================
# ALprekDB-workflow — Reproducible Pipeline with targets
# ============================================================================
# Production data processing pipeline for Alabama First Class Pre-K
# administrative data, with dual-mode support:
#
#   Synthetic mode (default): Generates fake data using ALprekDB synthetic
#     generators. Works out of the box with no configuration.
#
#   Real mode: Processes actual ADECE Excel files. Requires config.yml
#     with data_dir and file paths (see config-example.yml).
#
# Usage:
#   targets::tar_make()          # Run the pipeline
#   targets::tar_visnetwork()    # Visualize dependency graph
#   targets::tar_outdated()      # Check which targets need updating
#   targets::tar_read(master)    # Read a target from the cache
# ============================================================================

library(targets)
library(tarchetypes)

# ── Options ──────────────────────────────────────────────────────────────────
tar_option_set(
  packages = c("ALprekDB", "dplyr")
)

# Load helper functions
tar_source("R/functions.R")

# ── Load Configuration ───────────────────────────────────────────────────────
cfg <- load_config()


# ============================================================================
# Pipeline Definition — Conditional on mode
# ============================================================================

if (cfg$mode == "real") {

  # ========================================================================
  # REAL MODE: Full 30-target pipeline with content-hash file tracking
  # ========================================================================

  list(

    # ── Stage 1: Source File Tracking ──────────────────────────────────────
    # tar_file() hashes file content; pipeline re-runs when files change.

    # Budget source files
    tar_file(budget_file_2122,
      file.path(cfg$data_dir, cfg$budget_files[["2021-2022"]])),
    tar_file(budget_file_2223,
      file.path(cfg$data_dir, cfg$budget_files[["2022-2023"]])),
    tar_file(budget_file_2324,
      file.path(cfg$data_dir, cfg$budget_files[["2023-2024"]])),
    tar_file(budget_file_2425,
      file.path(cfg$data_dir, cfg$budget_files[["2024-2025"]])),

    # Classroom source files
    tar_file(classroom_file_2122,
      file.path(cfg$data_dir, cfg$classroom_files[["2021-2022"]])),
    tar_file(classroom_file_2223,
      file.path(cfg$data_dir, cfg$classroom_files[["2022-2023"]])),
    tar_file(classroom_file_2324,
      file.path(cfg$data_dir, cfg$classroom_files[["2023-2024"]])),
    tar_file(classroom_file_2425,
      file.path(cfg$data_dir, cfg$classroom_files[["2024-2025"]])),

    # Student source files
    tar_file(student_file_2122,
      file.path(cfg$data_dir, cfg$student_files[["2021-2022"]])),
    tar_file(student_file_2223,
      file.path(cfg$data_dir, cfg$student_files[["2022-2023"]])),
    tar_file(student_file_2324,
      file.path(cfg$data_dir, cfg$student_files[["2023-2024"]])),
    tar_file(student_file_2425,
      file.path(cfg$data_dir, cfg$student_files[["2024-2025"]])),


    # ── Stage 2: Configuration ─────────────────────────────────────────────

    tar_target(budget_configs, list(
      budget_config("2021-2022", budget_file_2122),
      budget_config("2022-2023", budget_file_2223),
      budget_config("2023-2024", budget_file_2324),
      budget_config("2024-2025", budget_file_2425)
    )),

    tar_target(classroom_configs, list(
      classroom_config("2021-2022", classroom_file_2122),
      classroom_config("2022-2023", classroom_file_2223),
      classroom_config("2023-2024", classroom_file_2324),
      classroom_config("2024-2025", classroom_file_2425)
    )),

    tar_target(student_configs, list(
      student_config("2021-2022", student_file_2122),
      student_config("2022-2023", student_file_2223),
      student_config("2023-2024", student_file_2324),
      student_config("2024-2025", student_file_2425)
    )),


    # ── Stage 3: Per-Module Processing (read → clean → validate → bind) ───

    tar_target(budget_result,    budget_process_years(budget_configs)),
    tar_target(classroom_result, classroom_process_years(classroom_configs)),
    tar_target(student_result,   student_process_years(student_configs)),

    # Extract panels from results
    tar_target(budget_panel,    budget_result$panel),
    tar_target(classroom_panel, classroom_result$panel),
    tar_target(student_panel,   student_result$panel),


    # ── Stage 4: Student Transform (27 derived variables) ──────────────────

    tar_target(student_enriched, student_transform(student_panel)),


    # ── Stage 5: Cross-Module Linkage ──────────────────────────────────────

    tar_target(master, linkage_create_master(
      budget_panel, classroom_panel, student_enriched
    )),


    # ── Stage 6: Validation Summary ───────────────────────────────────────

    tar_target(validation_summary, build_validation_summary(
      mode    = "real",
      master  = master,
      budget_result    = budget_result,
      classroom_result = classroom_result,
      student_result   = student_result
    )),


    # ── Stage 7: DuckDB Database ──────────────────────────────────────────

    tar_target(db_file, write_database(
      cfg$db_path, budget_panel, classroom_panel, student_enriched, master
    ), format = "file"),


    # ── Stage 8: Exports (CSV + RDS for each module) ──────────────────────

    tar_target(export_budget, export_all_formats(
      budget_panel, cfg$output_dir, "budget_panel", "budget"
    ), format = "file"),

    tar_target(export_classroom, export_all_formats(
      classroom_panel, cfg$output_dir, "classroom_panel", "classroom"
    ), format = "file"),

    tar_target(export_student, export_all_formats(
      student_enriched, cfg$output_dir, "student_panel", "student"
    ), format = "file"),

    tar_target(export_linkage, export_all_formats(
      master, cfg$output_dir, "master", "linkage"
    ), format = "file"),


    # ── Stage 9: Analysis Report ──────────────────────────────────────────

    tar_target(analysis_report, {
      # Depend on upstream targets to trigger re-render when data changes
      list(budget_panel, classroom_panel, student_enriched, master, validation_summary)
      quarto::quarto_render("report/analysis-report.qmd", output_format = "html")
      "output/report/analysis-report.html"
    }, format = "file")
  )

} else {

  # ========================================================================
  # SYNTHETIC MODE: Generate panels directly from synthetic generators
  # ========================================================================

  syn <- cfg$synthetic

  list(

    # ── Stage 1: Generate Panels ──────────────────────────────────────────
    # Synthetic generators return S3 panel objects directly.

    tar_target(budget_panel, alprek_synthetic_budget(
      n_classrooms = syn$n_classrooms,
      n_years      = syn$n_years,
      seed         = syn$seed
    )),

    tar_target(classroom_panel, alprek_synthetic_classroom(
      n_classrooms = syn$n_classrooms,
      n_years      = syn$n_years,
      seed         = syn$seed
    )),

    tar_target(student_panel, alprek_synthetic_student(
      n_students   = syn$n_students,
      n_classrooms = syn$n_classrooms,
      n_years      = syn$n_years,
      seed         = syn$seed
    )),

    # Synthetic student data already includes derived variables
    # (gain scores, chronic absence, risk index), so no transform needed.
    tar_target(student_enriched, student_panel),


    # ── Stage 2: Cross-Module Linkage ─────────────────────────────────────

    tar_target(master, linkage_create_master(
      budget_panel, classroom_panel, student_enriched
    )),


    # ── Stage 3: Validation Summary ───────────────────────────────────────

    tar_target(validation_summary, build_validation_summary(
      mode   = "synthetic",
      master = master
    )),


    # ── Stage 4: DuckDB Database ──────────────────────────────────────────

    tar_target(db_file, write_database(
      cfg$db_path, budget_panel, classroom_panel, student_enriched, master
    ), format = "file"),


    # ── Stage 5: Exports (CSV + RDS for each module) ──────────────────────

    tar_target(export_budget, export_all_formats(
      budget_panel, cfg$output_dir, "budget_panel", "budget"
    ), format = "file"),

    tar_target(export_classroom, export_all_formats(
      classroom_panel, cfg$output_dir, "classroom_panel", "classroom"
    ), format = "file"),

    tar_target(export_student, export_all_formats(
      student_enriched, cfg$output_dir, "student_panel", "student"
    ), format = "file"),

    tar_target(export_linkage, export_all_formats(
      master, cfg$output_dir, "master", "linkage"
    ), format = "file"),


    # ── Stage 6: Analysis Report ──────────────────────────────────────────

    tar_target(analysis_report, {
      # Depend on upstream targets to trigger re-render when data changes
      list(budget_panel, classroom_panel, student_enriched, master, validation_summary)
      quarto::quarto_render("report/analysis-report.qmd", output_format = "html")
      "output/report/analysis-report.html"
    }, format = "file")
  )
}
