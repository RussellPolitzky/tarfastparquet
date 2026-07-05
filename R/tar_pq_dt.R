#' Polars-parquet storage format for targets
#'
#' Creates a `tar_format()` specification that writes data frames as
#' parquet files using polars (fast Rust engine) and reads them back
#' as `data.table` via DuckDB's `read_parquet()`.
#'
#' @return A character string encoding the custom format, suitable
#'   for the `format` argument of [targets::tar_target()] or
#'   [targets::tar_option_set()].
#'
#' @details
#' The write function converts the R object to a polars DataFrame and
#' writes parquet. The read function uses DuckDB's `read_parquet()` to
#' scan the file and returns a `data.table`.
#'
#' Both functions are self-contained (no closures) as required by
#' [targets::tar_format()].
#'
#' @examples
#' \dontrun{
#' library(targets)
#' tar_target(
#'   name = my_data,
#'   command = data.frame(x = 1:100, y = rnorm(100)),
#'   format = tar_format_pq_dt()
#' )
#' }
#'
#' @export
tar_format_pq_dt <- function() {
  write <- function(object, path) {}
  body(write) <- quote({
    pl_df <- polars::as_polars_df(object)
    pl_df$write_parquet(path)
  })

  read <- function(path) {}
  body(read) <- quote({
    pq_path <- gsub("\\\\", "/", path)
    con <- DBI::dbConnect(duckdb::duckdb(), dbdir = ":memory:")
    on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
    data.table::setDT(DBI::dbGetQuery(con,
      sprintf("SELECT * FROM read_parquet('%s')", pq_path)))
  })

  targets::tar_format(read = read, write = write)
}


#' Target factory: polars-parquet backed targets
#'
#' A convenience wrapper around [targets::tar_target_raw()] that uses
#' [tar_format_pq_dt()] as the storage format. Your command returns a
#' `data.frame` or `data.table`; it gets written as parquet via polars
#' and read back as `data.table` via DuckDB.
#'
#' @param name Unquoted target name.
#' @param command R expression producing a data frame.
#' @param pattern Optional dynamic branching pattern (e.g. `map(x)`).
#' @param ... Additional arguments passed to [targets::tar_target_raw()]
#'   (e.g. `iteration`, `cue`, `deployment`).
#' @return A target object.
#'
#' @details
#' Downstream targets can also query the stored parquet file directly
#' using [parquet_query()] for zero-materialization SQL access.
#'
#' Supports dynamic branching with `pattern = map(...)` and
#' `iteration = "vector"` (the default).
#'
#' @examples
#' \dontrun{
#' library(targets)
#' list(
#'   tar_pq_dt(
#'     name = big_data,
#'     command = data.table::data.table(x = rnorm(1e6), grp = sample(letters, 1e6, TRUE))
#'   )
#' )
#' }
#'
#' @export
tar_pq_dt <- function(name, command, pattern = NULL, ...) {
  name_chr <- deparse(substitute(name))

  targets::tar_target_raw(
    name = name_chr,
    command = substitute(command),
    pattern = substitute(pattern),
    format = tar_format_pq_dt(),
    ...
  )
}


#' Query a parquet-backed target with DuckDB
#'
#' Uses DuckDB's `read_parquet()` to execute a SQL query directly
#' against a parquet file on disk. Only the query result set enters
#' R memory — the full dataset is never loaded.
#'
#' The parquet file is exposed as a view using the target name,
#' so you reference it naturally in your SQL.
#'
#' @param target Unquoted target name. The path is resolved
#'   automatically via the targets store.
#' @param query SQL query string. Use the target name as the table
#'   name (e.g. `"SELECT * FROM sales LIMIT 10"`).
#' @param as_dt Logical. If `TRUE` (default), returns a `data.table`.
#'   If `FALSE`, returns a plain `data.frame`.
#' @return A `data.table` (default) or `data.frame` with the query result.
#'
#' @examples
#' \dontrun{
#' # Inside a targets pipeline
#' parquet_query(
#'   sales,
#'   "SELECT region, SUM(amount) AS total
#'    FROM sales GROUP BY region"
#' )
#' }
#'
#' @export
parquet_query <- function(target, query, as_dt = TRUE) {
  target_name <- deparse(substitute(target))
  store <- targets::tar_config_get("store")
  raw_path <- file.path(store, "objects", target_name)
  pq_path <- gsub("\\\\", "/", normalizePath(raw_path, winslash = "/"))

  con <- DBI::dbConnect(duckdb::duckdb(), dbdir = ":memory:")
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))

  DBI::dbExecute(con, sprintf(
    "CREATE VIEW \"%s\" AS SELECT * FROM read_parquet('%s')",
    target_name, pq_path
  ))

  result <- DBI::dbGetQuery(con, query)
  if (as_dt) data.table::setDT(result)
  result
}

#' Target factory for SQL queries against parquet-backed targets
#'
#' Creates a target that queries an upstream parquet-backed target
#' via DuckDB SQL **without loading the upstream data into RAM**.
#' Uses `retrieval = "none"` internally so the upstream target's
#' full dataset is never materialized in memory.
#'
#' @param name Unquoted name for this target.
#' @param source Unquoted name of the upstream parquet target to query.
#' @param query SQL query string. Use the source target name as
#'   the table name in SQL.
#' @param as_dt Logical. If `TRUE` (default), returns a `data.table`.
#'   If `FALSE`, returns a plain `data.frame`.
#' @param ... Additional arguments passed to [targets::tar_target_raw()]
#'   (e.g. `cue`, `deployment`).
#' @return A target object.
#'
#' @details
#' The dependency on `source` is tracked by targets (the target
#' reruns if the upstream parquet changes), but the upstream data
#' is never loaded into R memory. Only the SQL query result enters
#' RAM.
#'
#' @examples
#' \dontrun{
#' list(
#'   tar_pq_dt(
#'     name = transactions,
#'     command = load_big_data()
#'   ),
#'   tar_parquet_query(
#'     name = spend_by_region,
#'     source = transactions,
#'     query = "SELECT region, SUM(amount) AS total
#'              FROM transactions GROUP BY region"
#'   )
#' )
#' }
#'
#' @export
tar_parquet_query <- function(name, source, query, as_dt = TRUE, ...) {
  name_chr <- deparse(substitute(name))
  source_chr <- deparse(substitute(source))

  # Build command that references `source` (for dependency detection)
  # but uses parquet_query to read from disk without materialization
  cmd <- substitute({
    parquet_query(SRC_SYMBOL, QUERY, as_dt = AS_DT)
  }, env = list(
    SRC_SYMBOL = as.name(source_chr),
    QUERY = query,
    AS_DT = as_dt
  ))

  targets::tar_target_raw(
    name = name_chr,
    command = cmd,
    retrieval = "none",
    ...
  )
}
