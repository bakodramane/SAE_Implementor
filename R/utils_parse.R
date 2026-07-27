#' Detect a CSV file's byte encoding
#'
#' Distinguishes the three cases CLAUDE.md section A4 requires this
#' application to handle without guessing wrong: UTF-8 with a byte-order
#' mark, UTF-8 without one, and Latin-1 (ISO-8859-1), which is common in
#' older locale-configured spreadsheet exports. Reads at most 1 MB, which is
#' ample for encoding detection on any realistic area-level CSV.
#'
#' @param path Character. Path to the file.
#' @return A list with `encoding` ("UTF-8" or "latin1") and `bom` (logical).
detect_encoding <- function(path) {
  raw <- readBin(path, what = "raw", n = min(file.size(path), 1e6))
  if (length(raw) >= 3 && identical(raw[1:3], as.raw(c(0xEF, 0xBB, 0xBF)))) {
    return(list(encoding = "UTF-8", bom = TRUE))
  }
  txt <- tryCatch(rawToChar(raw), error = function(e) NULL)
  if (!is.null(txt) && validUTF8(txt)) {
    return(list(encoding = "UTF-8", bom = FALSE))
  }
  list(encoding = "latin1", bom = FALSE)
}

#' Decode a file's full text given a detected encoding
#'
#' @param path Character. Path to the file.
#' @param enc_info List as returned by [detect_encoding()].
#' @return A single UTF-8-encoded character string, BOM stripped if present.
read_decoded_text <- function(path, enc_info) {
  raw <- readBin(path, what = "raw", n = file.size(path))
  if (isTRUE(enc_info$bom) && length(raw) >= 3) {
    raw <- raw[-(1:3)]
  }
  x <- rawToChar(raw)
  Encoding(x) <- enc_info$encoding
  enc2utf8(x)
}

#' Count delimiter occurrences outside quoted regions
#'
#' A plain character count breaks on a valid CSV quoted field that itself
#' contains the delimiter (e.g. a domain name `"Paris, 75"` in a
#' comma-delimited file) -- it would see an inconsistent count and reject an
#' otherwise well-formed file. This walks the line once, tracking
#' RFC4180-style double-quote state (`""` is an escaped quote within a
#' quoted field), and only counts the delimiter while outside quotes.
#'
#' @param line Character scalar.
#' @param delim Character scalar, the delimiter to count.
#' @return Integer count.
count_delim_outside_quotes <- function(line, delim) {
  chars <- strsplit(line, "", fixed = TRUE)[[1]]
  n <- length(chars)
  in_quotes <- FALSE
  count <- 0L
  i <- 1L
  while (i <= n) {
    ch <- chars[i]
    if (identical(ch, '"')) {
      if (in_quotes && i < n && identical(chars[i + 1L], '"')) {
        i <- i + 1L
      } else {
        in_quotes <- !in_quotes
      }
    } else if (!in_quotes && identical(ch, delim)) {
      count <- count + 1L
    }
    i <- i + 1L
  }
  count
}

#' Detect the field delimiter used by a CSV's text
#'
#' Considers comma, semicolon, and tab -- the three delimiters this
#' application's audience realistically produces, semicolon in particular
#' from French-locale spreadsheet exports (CLAUDE.md section A4). A
#' delimiter is only accepted when it appears the same number of times,
#' greater than zero, on every sampled line, counted outside quoted regions
#' (see [count_delim_outside_quotes()]); an inconsistent or all-zero count
#' means the guess cannot be trusted, and this returns `confident = FALSE`
#' rather than silently defaulting to comma -- the single-column-parse
#' failure mode CLAUDE.md requires this application to catch explicitly,
#' not pass downstream.
#'
#' @param text Character. Full decoded file text.
#' @param candidates Character vector of delimiter characters to consider.
#' @param sample_lines Integer. Maximum number of non-blank lines to sample.
#' @return A list with `delimiter` (character or `NA`) and `confident`
#'   (logical).
detect_delimiter <- function(text, candidates = c(",", ";", "\t"), sample_lines = 20) {
  lines <- strsplit(text, "\r\n|\r|\n")[[1]]
  lines <- lines[nzchar(trimws(lines))]
  if (length(lines) == 0) {
    return(list(delimiter = NA_character_, confident = FALSE))
  }
  lines <- utils::head(lines, sample_lines)

  scores <- vapply(candidates, function(delim) {
    counts <- vapply(lines, count_delim_outside_quotes, integer(1), delim = delim)
    if (length(unique(counts)) == 1L && counts[1] > 0L) counts[1] else -1L
  }, integer(1))

  best <- which.max(scores)
  if (scores[best] <= 0) {
    return(list(delimiter = NA_character_, confident = FALSE))
  }
  list(delimiter = candidates[best], confident = TRUE)
}

#' Parse an uploaded CSV with encoding and delimiter detection
#'
#' Orchestrates [detect_encoding()] and [detect_delimiter()], then reads the
#' file. Never guesses past the point of confidence: an ambiguous delimiter,
#' or a parse that still yields a single column despite a "confident"
#' delimiter (e.g. because of unusual quoting), is reported as a structured
#' failure rather than returned as data.
#'
#' @param path Character. Path to the uploaded file.
#' @return A list with `ok` (logical). On success: `data` (data.frame),
#'   `encoding`, `delimiter`. On failure: `data = NULL`, `key`
#'   (an i18n translation template) and `params` (values to
#'   `sprintf()` into it after translation).
parse_csv <- function(path) {
  enc_info <- detect_encoding(path)
  full_text <- read_decoded_text(path, enc_info)
  delim_info <- detect_delimiter(full_text)

  if (!isTRUE(delim_info$confident)) {
    return(list(
      ok = FALSE, data = NULL, encoding = enc_info$encoding, delimiter = NA_character_,
      key = "We could not confidently determine the column delimiter for this file. Check that it uses a comma, semicolon, or tab consistently, with the same number of fields on every row.",
      params = list()
    ))
  }

  df <- tryCatch(
    utils::read.csv(
      text = full_text, sep = delim_info$delimiter, stringsAsFactors = FALSE,
      check.names = FALSE, na.strings = c("NA", "N/A", "")
    ),
    error = function(e) NULL
  )

  if (is.null(df) || ncol(df) <= 1) {
    return(list(
      ok = FALSE, data = NULL, encoding = enc_info$encoding, delimiter = delim_info$delimiter,
      key = "The file parsed into a single column using delimiter \"%s\". This usually means the delimiter was detected incorrectly, or the file is not a valid CSV. Check the file and try again.",
      params = list(delim_info$delimiter)
    ))
  }

  list(ok = TRUE, data = df, encoding = enc_info$encoding, delimiter = delim_info$delimiter)
}
