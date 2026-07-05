test_that("tar_pq_dt creates a valid target object", {
  tgt <- tar_pq_dt(
    name = test_target,
    command = data.table::data.table(a = 1:5)
  )

  expect_s3_class(tgt, "tar_target")
  expect_equal(tgt$settings$name, "test_target")
})

test_that("tar_format_pq_dt returns a valid format string", {
  fmt <- tar_format_pq_dt()
  expect_type(fmt, "character")
  expect_length(fmt, 1)
})

test_that("full pipeline runs and reads back correctly", {
  skip_on_cran()

  tar_dir <- tempfile("tarfastparquet_test_")
  dir.create(tar_dir)
  withr::defer(unlink(tar_dir, recursive = TRUE))

  src_path <- system.file("R", "tar_pq_dt.R", package = "tarfastparquet")
  if (src_path == "") {
    # If running during development (not installed), use relative path
    src_path <- normalizePath("../../R/tar_pq_dt.R", winslash = "/", mustWork = FALSE)
  }

  withr::with_dir(tar_dir, {
    writeLines(c(
      'library(targets)',
      sprintf('source("%s")', gsub("\\\\", "/", src_path)),
      'list(',
      '  tar_pq_dt(',
      '    name = my_data,',
      '    command = data.table::data.table(x = 1:100, y = rnorm(100))',
      '  )',
      ')'
    ), "_targets.R")

    targets::tar_make(callr_function = NULL, reporter = "silent")

    result <- targets::tar_read(my_data)
    expect_s3_class(result, "data.table")
    expect_equal(nrow(result), 100)
    expect_equal(names(result), c("x", "y"))

    # Query the stored parquet
    pq_path <- file.path("_targets", "objects", "my_data")
    expect_true(file.exists(pq_path))

    query_result <- parquet_query(my_data, "SELECT AVG(x) AS mean_x FROM my_data")
    expect_equal(query_result$mean_x, 50.5, tolerance = 0.01)
  })
})

test_that("pipeline skips on second run (up to date)", {
  skip_on_cran()

  tar_dir <- tempfile("tarfastparquet_skip_")
  dir.create(tar_dir)
  withr::defer(unlink(tar_dir, recursive = TRUE))

  src_path <- normalizePath("../../R/tar_pq_dt.R", winslash = "/", mustWork = FALSE)


  withr::with_dir(tar_dir, {
    writeLines(c(
      'library(targets)',
      sprintf('source("%s")', gsub("\\\\", "/", src_path)),
      'list(',
      '  tar_pq_dt(',
      '    name = my_data,',
      '    command = data.table::data.table(x = 1:10)',
      '  )',
      ')'
    ), "_targets.R")

    targets::tar_make(callr_function = NULL, reporter = "silent")
    targets::tar_make(callr_function = NULL, reporter = "silent")

    progress <- targets::tar_progress()
    expect_equal(
      progress$progress[progress$name == "my_data"],
      "skipped"
    )
  })
})

test_that("dynamic branching with map works", {
  skip_on_cran()

  tar_dir <- tempfile("tarfastparquet_map_")
  dir.create(tar_dir)
  withr::defer(unlink(tar_dir, recursive = TRUE))

  src_path <- normalizePath("../../R/tar_pq_dt.R", winslash = "/", mustWork = FALSE)

  withr::with_dir(tar_dir, {
    writeLines(c(
      'library(targets)',
      sprintf('source("%s")', gsub("\\\\", "/", src_path)),
      'list(',
      '  tar_target(groups, c("A", "B", "C")),',
      '  tar_target_raw(',
      '    name = "group_data",',
      '    command = quote({',
      '      data.table::data.table(',
      '        id  = seq_len(100),',
      '        x   = rnorm(100),',
      '        grp = groups',
      '      )',
      '    }),',
      '    format = tar_format_pq_dt(),',
      '    pattern = quote(map(groups)),',
      '    iteration = "vector"',
      '  ),',
      '  tar_target(',
      '    name = combined_count,',
      '    command = nrow(group_data)',
      '  )',
      ')'
    ), "_targets.R")

    targets::tar_make(callr_function = NULL, reporter = "silent")

    # Check combined result
    expect_equal(targets::tar_read(combined_count), 300)

    # Read single branch
    b1 <- targets::tar_read(group_data, branches = 1)
    expect_s3_class(b1, "data.table")
    expect_equal(nrow(b1), 100)

    # Read all branches combined
    all_data <- targets::tar_read(group_data)
    expect_equal(nrow(all_data), 300)
    expect_setequal(unique(all_data$grp), c("A", "B", "C"))
  })
})
