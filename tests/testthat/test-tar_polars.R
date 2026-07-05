test_that("write and read round-trip works for data.table", {
  DT <- data.table::data.table(
    id  = 1:1000,
    x   = rnorm(1000),
    y   = runif(1000),
    grp = sample(letters[1:5], 1000, replace = TRUE)
  )

  tmp <- tempfile(fileext = ".parquet")
  on.exit(unlink(tmp))

  # Write

  pl_df <- polars::as_polars_df(DT)
  pl_df$write_parquet(tmp)

  expect_true(file.exists(tmp))
  expect_gt(file.size(tmp), 0)

  # Read
  pq_path <- gsub("\\\\", "/", tmp)
  con <- DBI::dbConnect(duckdb::duckdb(), dbdir = ":memory:")
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
  DT_read <- data.table::setDT(DBI::dbGetQuery(con,
    sprintf("SELECT * FROM read_parquet('%s')", pq_path)))

  expect_s3_class(DT_read, "data.table")
  expect_equal(nrow(DT_read), 1000)
  expect_equal(ncol(DT_read), 4)
  expect_setequal(names(DT_read), names(DT))
  expect_identical(DT_read$id, DT$id)
  expect_equal(DT_read$x, DT$x, tolerance = 1e-10)
  expect_identical(DT_read$grp, DT$grp)
})

test_that("write and read round-trip works for plain data.frame", {
  df <- data.frame(a = 1:50, b = letters[1:50], stringsAsFactors = FALSE)

  tmp <- tempfile(fileext = ".parquet")
  on.exit(unlink(tmp))

  pl_df <- polars::as_polars_df(df)
  pl_df$write_parquet(tmp)

  pq_path <- gsub("\\\\", "/", tmp)
  con <- DBI::dbConnect(duckdb::duckdb(), dbdir = ":memory:")
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
  df_read <- data.table::setDT(DBI::dbGetQuery(con,
    sprintf("SELECT * FROM read_parquet('%s')", pq_path)))

  expect_equal(nrow(df_read), 50)
  expect_true(all(c("a", "b") %in% names(df_read)))
  expect_identical(df_read$a, 1:50)
  expect_identical(df_read$b, letters[1:50])
})

test_that("empty data.table round-trips correctly", {
  DT_empty <- data.table::data.table(x = numeric(0), y = character(0))

  tmp <- tempfile(fileext = ".parquet")
  on.exit(unlink(tmp))

  pl_df <- polars::as_polars_df(DT_empty)
  pl_df$write_parquet(tmp)

  pq_path <- gsub("\\\\", "/", tmp)
  con <- DBI::dbConnect(duckdb::duckdb(), dbdir = ":memory:")
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
  DT_read <- data.table::setDT(DBI::dbGetQuery(con,
    sprintf("SELECT * FROM read_parquet('%s')", pq_path)))

  expect_equal(nrow(DT_read), 0)
  expect_equal(names(DT_read), c("x", "y"))
})

test_that("single row round-trips correctly", {
  DT_one <- data.table::data.table(x = 42, name = "hello")

  tmp <- tempfile(fileext = ".parquet")
  on.exit(unlink(tmp))

  pl_df <- polars::as_polars_df(DT_one)
  pl_df$write_parquet(tmp)

  pq_path <- gsub("\\\\", "/", tmp)
  con <- DBI::dbConnect(duckdb::duckdb(), dbdir = ":memory:")
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
  DT_read <- data.table::setDT(DBI::dbGetQuery(con,
    sprintf("SELECT * FROM read_parquet('%s')", pq_path)))

  expect_equal(nrow(DT_read), 1)
  expect_equal(DT_read$x, 42)
  expect_equal(DT_read$name, "hello")
})

test_that("column types are preserved", {
  DT_types <- data.table::data.table(
    int_col  = 1:10,
    dbl_col  = as.double(1:10) + 0.5,
    chr_col  = letters[1:10],
    lgl_col  = rep(c(TRUE, FALSE), 5),
    date_col = as.Date("2024-01-01") + 0:9
  )

  tmp <- tempfile(fileext = ".parquet")
  on.exit(unlink(tmp))

  pl_df <- polars::as_polars_df(DT_types)
  pl_df$write_parquet(tmp)

  pq_path <- gsub("\\\\", "/", tmp)
  con <- DBI::dbConnect(duckdb::duckdb(), dbdir = ":memory:")
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
  DT_read <- data.table::setDT(DBI::dbGetQuery(con,
    sprintf("SELECT * FROM read_parquet('%s')", pq_path)))

  expect_type(DT_read$int_col, "integer")
  expect_type(DT_read$dbl_col, "double")
  expect_type(DT_read$chr_col, "character")
  expect_type(DT_read$lgl_col, "logical")
  expect_equal(as.Date(DT_read$date_col), DT_types$date_col)
})
