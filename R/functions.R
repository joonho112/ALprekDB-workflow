# ============================================================================
# ALprekDB-workflow — Pipeline Helper Functions
# ============================================================================
# Functions used by _targets.R for configuration, data production, database
# writes, validation summaries, and file exports.
# ============================================================================


# ── Configuration ─────────────────────────────────────────────────────────────

#' Load workflow configuration from config.yml
#'
#' Reads config.yml in the project root. If the file does not exist, copies
#' config-example.yml (which defaults to synthetic mode) and uses that.
#'
#' @return A named list with configuration keys.
load_config <- function() {
  config_path <- "config.yml"
  example_path <- "config-example.yml"


  if (!file.exists(config_path)) {
    if (file.exists(example_path)) {
      file.copy(example_path, config_path)
      cli::cli_alert_info(
        "No config.yml found. Copied config-example.yml (synthetic mode)."
      )
    } else {
      # Minimal fallback
      return(list(
        mode       = "synthetic",
        output_dir = "output",
        db_path    = "output/db/alprekdb.duckdb",
        synthetic  = list(
          n_classrooms = 50,
          n_students   = 500,
          n_years      = 4,
          seed         = 42
        )
      ))
    }
  }

  cfg <- yaml::read_yaml(config_path)

  # Validate required keys
  if (is.null(cfg$mode)) cfg$mode <- "synthetic"
  if (is.null(cfg$output_dir)) cfg$output_dir <- "output"
  if (is.null(cfg$db_path)) cfg$db_path <- "output/db/alprekdb.duckdb"

  if (cfg$mode == "real") {
    if (is.null(cfg$data_dir) || !dir.exists(cfg$data_dir)) {
      stop(
        "mode = 'real' requires a valid 'data_dir' path in config.yml. ",
        "Current value: ", cfg$data_dir %||% "(not set)",
        call. = FALSE
      )
    }
    required_file_keys <- c("budget_files", "classroom_files", "student_files")
    missing <- required_file_keys[!required_file_keys %in% names(cfg)]
    if (length(missing) > 0) {
      stop(
        "mode = 'real' requires these keys in config.yml: ",
        paste(missing, collapse = ", "),
        call. = FALSE
      )
    }
  }

  if (cfg$mode == "synthetic") {
    if (is.null(cfg$synthetic)) {
      cfg$synthetic <- list(
        n_classrooms = 50, n_students = 500, n_years = 4, seed = 42
      )
    }
  }

  cfg
}


# ── Database Writer ───────────────────────────────────────────────────────────

#' Write all processed data to DuckDB
#'
#' Creates (or recreates) a DuckDB database with all panels and the master
#' dataset. Returns the database file path for targets file tracking.
#'
#' @param db_path Path to the DuckDB file.
#' @param budget alprek_budget_panel object.
#' @param classroom alprek_classroom_panel object.
#' @param student alprek_student_panel (enriched with transform).
#' @param master alprek_linkage_master object.
#' @return Character path to the database file (for tar_target format="file").
write_database <- function(db_path, budget, classroom, student, master) {
  dir.create(dirname(db_path), recursive = TRUE, showWarnings = FALSE)
  if (file.exists(db_path)) file.remove(db_path)

  conn <- db_init(db_path)
  on.exit(db_close(conn))

  db_write_panel(conn, budget)
  db_write_panel(conn, classroom)
  db_write_panel(conn, student)
  db_write_master(conn, master)

  db_path
}


# ── Validation Summary ────────────────────────────────────────────────────────

#' Build a combined validation summary across all modules
#'
#' In real mode, aggregates per-module validation results from the
#' *_process_years() outputs plus linkage validation. In synthetic mode,
#' only linkage validation is available (synthetic data is deterministic
#' and always passes module-level checks).
#'
#' @param mode Character: "real" or "synthetic".
#' @param master alprek_linkage_master object.
#' @param budget_result (Optional) Output from budget_process_years().
#' @param classroom_result (Optional) Output from classroom_process_years().
#' @param student_result (Optional) Output from student_process_years().
#' @return List with validation summaries for each module.
build_validation_summary <- function(mode, master,
                                     budget_result = NULL,
                                     classroom_result = NULL,
                                     student_result = NULL) {
  linkage_val <- linkage_validate(master)

  if (mode == "real" &&
      !is.null(budget_result) &&
      !is.null(classroom_result) &&
      !is.null(student_result)) {
    list(
      budget    = budget_result$validation_summary,
      classroom = classroom_result$validation_summary,
      student   = student_result$validation_summary,
      linkage   = linkage_val
    )
  } else {
    list(
      linkage = linkage_val
    )
  }
}


# ── Export Helper ─────────────────────────────────────────────────────────────

#' Export a panel or master to CSV + RDS, returning file paths
#'
#' @param obj Panel or master object.
#' @param base_dir Base output directory.
#' @param prefix File name prefix (e.g., "budget_panel").
#' @param module One of "budget", "classroom", "student", "linkage".
#' @return Character vector of exported file paths.
export_all_formats <- function(obj, base_dir, prefix, module) {
  dir.create(base_dir, recursive = TRUE, showWarnings = FALSE)
  paths <- character()

  if (module == "linkage") {
    linkage_dir <- file.path(base_dir, "linkage")
    dir.create(linkage_dir, recursive = TRUE, showWarnings = FALSE)
    linkage_base <- file.path(linkage_dir, "master")
    linkage_export_csv(obj, linkage_base)
    linkage_export_rds(obj, file.path(linkage_dir, "master.rds"))
    paths <- c(
      paste0(linkage_base, "_classroom.csv"),
      paste0(linkage_base, "_student.csv"),
      file.path(linkage_dir, "master.rds")
    )
  } else {
    csv_path <- file.path(base_dir, paste0(prefix, ".csv"))
    rds_path <- file.path(base_dir, paste0(prefix, ".rds"))

    export_fn_csv <- switch(module,
      budget    = budget_export_csv,
      classroom = classroom_export_csv,
      student   = student_export_csv
    )
    export_fn_rds <- switch(module,
      budget    = budget_export_rds,
      classroom = classroom_export_rds,
      student   = student_export_rds
    )

    export_fn_csv(obj, csv_path)
    export_fn_rds(obj, rds_path)
    paths <- c(csv_path, rds_path)
  }

  paths
}
