# tarfastparquet

Fast parquet storage for `{targets}` pipelines. Writes data frames via **polars** (Rust engine, ~3s for 50M rows) and reads/queries via **DuckDB** (sub-second SQL on parquet without loading into RAM).

## Why

| Method | Write 50M rows | Read 50M rows | Query (agg) |
|--------|---------------|---------------|-------------|
| qs2 | 10s | 6s | — |
| DuckDB native | 25s | 2s | 0.3s |
| Arrow parquet | 12s | 3s | — |
| **tarfastparquet** | **3s** | **3.4s** | **0.2s** |

## Installation

```r
# Dependencies
install.packages(c("targets", "duckdb", "DBI", "data.table"))
install.packages("polars", repos = "https://community.r-multiverse.org")

# Install tarfastparquet
remotes::install_github("RussellPolitzky/tarfastparquet")
```

## Quick Start

```r
library(targets)
library(tarfastparquet)

# _targets.R
list(
  # Store a large dataset as parquet (fast write via polars)
  tar_pq_dt(
    name = sales,
    command = load_sales_data()
  ),

  # Query it with SQL — only the result enters RAM
  tar_parquet_query(
    name = spend_by_region,
    source = sales,
    query = "SELECT region, SUM(amount) AS total
             FROM sales GROUP BY region"
  )
)
```

## Key Functions

| Function | Purpose |
|----------|---------|
| `tar_pq_dt()` | Target factory — writes parquet via polars, reads as data.table via DuckDB |
| `tar_parquet_query()` | Target factory — SQL query against upstream parquet, **no RAM loading** |
| `tar_format_pq_dt()` | Storage format for use with `tar_target(..., format = ...)` |
| `parquet_query()` | Interactive SQL query against a stored parquet target |

## How `tar_parquet_query()` Works

When targets detects an upstream dependency, it normally loads the full dataset into RAM. `tar_parquet_query()` prevents this using `retrieval = "none"` internally:

- **Dependency is tracked** — if the upstream parquet changes, this target reruns
- **Upstream is never loaded** — DuckDB queries the parquet file directly on disk
- **Only the result enters RAM** — a `GROUP BY` on 50M rows returns 26 rows in ~0.2s

## Dynamic Branching

Works with `pattern = map(...)`:

```r
list(
  tar_target(batch_ids, 1:5),

  tar_pq_dt(
    name = batch_data,
    command = generate_batch(batch_ids),
    pattern = map(batch_ids)
  )
)
```

Each branch gets its own parquet file. `tar_read(batch_data)` combines all branches as a data.table.

## Interactive Querying

```r
# After tar_make(), query any parquet target from your console
parquet_query(
  sales,
  "SELECT * FROM sales WHERE amount > 1000 ORDER BY amount DESC LIMIT 10"
)
```

## License

MIT
