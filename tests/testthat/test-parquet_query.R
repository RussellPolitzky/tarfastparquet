# parquet_query() needs a targets store to resolve paths,
# so we run these inside a temporary targets project.

test_that("parquet_query aggregation works", {
  skip_on_cran()

  tar_dir <- tempfile("pq_agg_")
  dir.create(tar_dir)
  withr::defer(unlink(tar_dir, recursive = TRUE))

  src_path <- normalizePath("../../R/tar_pq_dt.R", winslash = "/", mustWork = FALSE)

  withr::with_dir(tar_dir, {
    writeLines(c(
      'library(targets)',
      sprintf('source("%s")', src_path),
      'list(',
      '  tar_pq_dt(',
      '    name = sales,',
      '    command = data.table::data.table(',
      '      id  = 1:10000,',
      '      x   = rnorm(10000),',
      '      grp = sample(c("A", "B", "C"), 10000, replace = TRUE)',
      '    )',
      '  )',
      ')'
    ), "_targets.R")

    targets::tar_make(callr_function = NULL, reporter = "silent")

    result <- parquet_query(sales,
      "SELECT grp, COUNT(*) AS n FROM sales GROUP BY grp ORDER BY grp")

    expect_equal(nrow(result), 3)
    expect_setequal(result$grp, c("A", "B", "C"))
    expect_equal(sum(result$n), 10000)
  })
})

test_that("parquet_query filter works", {
  skip_on_cran()

  tar_dir <- tempfile("pq_filter_")
  dir.create(tar_dir)
  withr::defer(unlink(tar_dir, recursive = TRUE))

  src_path <- normalizePath("../../R/tar_pq_dt.R", winslash = "/", mustWork = FALSE)

  withr::with_dir(tar_dir, {
    writeLines(c(
      'library(targets)',
      sprintf('source("%s")', src_path),
      'list(',
      '  tar_pq_dt(',
      '    name = nums,',
      '    command = data.table::data.table(x = rnorm(10000))',
      '  )',
      ')'
    ), "_targets.R")

    targets::tar_make(callr_function = NULL, reporter = "silent")

    result <- parquet_query(nums, "SELECT * FROM nums WHERE x > 2")
    expect_lt(nrow(result), 10000)
    expect_true(all(result$x > 2))
  })
})

test_that("parquet_query LIMIT works", {
  skip_on_cran()

  tar_dir <- tempfile("pq_limit_")
  dir.create(tar_dir)
  withr::defer(unlink(tar_dir, recursive = TRUE))

  src_path <- normalizePath("../../R/tar_pq_dt.R", winslash = "/", mustWork = FALSE)

  withr::with_dir(tar_dir, {
    writeLines(c(
      'library(targets)',
      sprintf('source("%s")', src_path),
      'list(',
      '  tar_pq_dt(',
      '    name = mydata,',
      '    command = data.table::data.table(x = 1:1000)',
      '  )',
      ')'
    ), "_targets.R")

    targets::tar_make(callr_function = NULL, reporter = "silent")

    result <- parquet_query(mydata, "SELECT * FROM mydata LIMIT 5")
    expect_equal(nrow(result), 5)
  })
})

test_that("parquet_query full scan works", {
  skip_on_cran()

  tar_dir <- tempfile("pq_full_")
  dir.create(tar_dir)
  withr::defer(unlink(tar_dir, recursive = TRUE))

  src_path <- normalizePath("../../R/tar_pq_dt.R", winslash = "/", mustWork = FALSE)

  withr::with_dir(tar_dir, {
    writeLines(c(
      'library(targets)',
      sprintf('source("%s")', src_path),
      'list(',
      '  tar_pq_dt(',
      '    name = allrows,',
      '    command = data.table::data.table(x = 1:500)',
      '  )',
      ')'
    ), "_targets.R")

    targets::tar_make(callr_function = NULL, reporter = "silent")

    result <- parquet_query(allrows, "SELECT * FROM allrows")
    expect_equal(nrow(result), 500)
  })
})

test_that("parquet_query computed columns work", {
  skip_on_cran()

  tar_dir <- tempfile("pq_calc_")
  dir.create(tar_dir)
  withr::defer(unlink(tar_dir, recursive = TRUE))

  src_path <- normalizePath("../../R/tar_pq_dt.R", winslash = "/", mustWork = FALSE)

  withr::with_dir(tar_dir, {
    writeLines(c(
      'library(targets)',
      sprintf('source("%s")', src_path),
      'list(',
      '  tar_pq_dt(',
      '    name = vals,',
      '    command = data.table::data.table(x = c(1.0, 2.0, 3.0))',
      '  )',
      ')'
    ), "_targets.R")

    targets::tar_make(callr_function = NULL, reporter = "silent")

    result <- parquet_query(vals, "SELECT x, x * 2 AS x2 FROM vals")
    expect_equal(result$x2, c(2, 4, 6))
  })
})
