# Unit tests for R/utils_parse.R: encoding and delimiter detection, and the
# safe CSV read built on top of them. Every case CLAUDE.md section A4 names
# explicitly gets its own fixture: UTF-8 with and without BOM, Latin-1,
# semicolon-delimited, and a delimiter that must be caught rather than
# silently mis-parsed into one column.

fixture <- function(name) testthat::test_path("fixtures", name)

test_that("detect_encoding finds a UTF-8 BOM", {
  info <- detect_encoding(fixture("utf8_bom.csv"))
  expect_equal(info$encoding, "UTF-8")
  expect_true(info$bom)
})

test_that("detect_encoding identifies plain UTF-8 (no BOM) via byte validity", {
  info <- detect_encoding(fixture("clean_census.csv"))
  expect_equal(info$encoding, "UTF-8")
  expect_false(info$bom)
})

test_that("detect_encoding falls back to latin1 for non-UTF-8 bytes", {
  info <- detect_encoding(fixture("latin1.csv"))
  expect_equal(info$encoding, "latin1")
  expect_false(info$bom)
})

test_that("count_delim_outside_quotes ignores a delimiter inside a quoted field", {
  expect_equal(count_delim_outside_quotes('a,b,"c,d",e', ","), 3)
  expect_equal(count_delim_outside_quotes('"a, b", c, d', ","), 2)
})

test_that("count_delim_outside_quotes handles an RFC4180 escaped quote (\"\") without losing quote state", {
  # 'a,"b""c",d' -> fields: a | b"c | d -> 2 delimiters outside quotes
  expect_equal(count_delim_outside_quotes('a,"b""c",d', ","), 2)
})

test_that("detect_delimiter finds semicolon in a French-locale-style export", {
  text <- paste(readLines(fixture("semicolon.csv"), encoding = "UTF-8"), collapse = "\n")
  info <- detect_delimiter(text)
  expect_true(info$confident)
  expect_equal(info$delimiter, ";")
})

test_that("detect_delimiter refuses to guess when no candidate is consistent", {
  info <- detect_delimiter("domain_id\nA\nB\nC")
  expect_false(info$confident)
  expect_true(is.na(info$delimiter))
})

test_that("detect_delimiter is not confused by a quoted field containing the delimiter", {
  text <- 'domain_id,direct_est,direct_var,name\nA,10.5,1.2,"Smith, John"\nB,20.1,0.9,"Doe, Jane"'
  info <- detect_delimiter(text)
  expect_true(info$confident)
  expect_equal(info$delimiter, ",")
})

test_that("parse_csv succeeds on clean UTF-8, BOM, Latin-1, and semicolon fixtures", {
  for (f in c("clean_census.csv", "utf8_bom.csv", "latin1.csv", "semicolon.csv")) {
    r <- parse_csv(fixture(f))
    expect_true(r$ok, info = f)
    expect_true(is.data.frame(r$data), info = f)
    expect_gt(ncol(r$data), 1)
  }
})

test_that("parse_csv strips the BOM from the first column name rather than leaving it embedded", {
  r <- parse_csv(fixture("utf8_bom.csv"))
  expect_equal(names(r$data)[1], "domain_id")
  expect_equal(nchar(names(r$data)[1]), 9)
})

test_that("parse_csv decodes Latin-1 accented characters correctly", {
  r <- parse_csv(fixture("latin1.csv"))
  expect_true(r$ok)
  expect_true("Île-de-France" %in% r$data$region)
})

test_that("parse_csv reports a structured, translatable failure for an ambiguous delimiter -- not a mis-parsed single column", {
  r <- parse_csv(fixture("ambiguous_delimiter.csv"))
  expect_false(r$ok)
  expect_null(r$data)
  expect_true(nzchar(r$key))
  expect_type(r$params, "list")
})

test_that("parse_csv catches a genuinely single-column file (no delimiter at all)", {
  path <- tempfile(fileext = ".csv")
  writeLines(c("domain_id", "A", "B", "C"), path)
  r <- parse_csv(path)
  expect_false(r$ok)
  unlink(path)
})
