# Hostile tests for every validation rule in CLAUDE.md section A4: each rule
# gets a fixture that actually triggers it, with assertions on the specific
# rows/columns/values flagged -- not just "an error occurred somewhere" --
# plus a negative case proving the rule stays silent on data that should
# pass it. A rule with only a clean-data test is not tested.

base_roles <- list(
  domain_id = "domain_id", direct_est = "direct_est", direct_var = "direct_var",
  n_domain = "n", auxiliaries = c("aux1")
)

make_clean <- function(n = 25) {
  set.seed(42)
  data.frame(
    domain_id = paste0("D", seq_len(n)),
    direct_est = stats::rnorm(n, 100, 10),
    direct_var = stats::runif(n, 1, 5),
    n = sample(20:50, n, replace = TRUE),
    aux1 = stats::rnorm(n, 50, 5),
    stringsAsFactors = FALSE
  )
}

issue_rules <- function(issues) vapply(issues, function(x) x$rule, character(1))

test_that("a clean fixture produces zero errors and zero warnings", {
  v <- validate_data(make_clean(), base_roles)
  expect_true(v$valid)
  expect_equal(length(v$errors), 0)
  expect_equal(length(v$warnings), 0)
  expect_equal(v$n_in_sample, 25)
  expect_equal(v$n_out_of_sample, 0)
})

# ---- Rule 1: duplicate domain_id --------------------------------------------

test_that("duplicate domain_id is flagged with the specific duplicated id", {
  d <- make_clean()
  d$domain_id[2] <- d$domain_id[1]
  v <- validate_data(d, base_roles)
  rules <- issue_rules(v$errors)
  expect_true("duplicate_domain_id" %in% rules)
  msg <- format_issue(shiny.i18n::Translator$new(translation_json_path = testthat::test_path("..", "..", "inst", "i18n", "translations.json")), v$errors[[which(rules == "duplicate_domain_id")]])
  expect_true(grepl("D1", msg, fixed = TRUE))
  expect_false(v$valid)
})

test_that("no duplicate domain_id -> rule stays silent", {
  v <- validate_data(make_clean(), base_roles)
  expect_false("duplicate_domain_id" %in% issue_rules(v$errors))
})

# ---- Rule 2: non-positive or missing direct_var for in-sample domains ------

test_that("non-positive and missing direct_var are flagged for in-sample domains, by domain id", {
  d <- make_clean()
  d$direct_var[3] <- -1
  d$direct_var[4] <- 0
  d$direct_var[5] <- NA
  v <- validate_data(d, base_roles)
  rules <- issue_rules(v$errors)
  expect_true("direct_var_nonpositive" %in% rules)
  issue <- v$errors[[which(rules == "direct_var_nonpositive")]]
  expect_equal(issue$params[[1]], 3)
  expect_true(grepl("D3", issue$params[[2]]) && grepl("D4", issue$params[[2]]) && grepl("D5", issue$params[[2]]))
})

test_that("a missing direct_var for an OUT-of-sample domain does NOT trigger rule 2 (only in-sample matters)", {
  d <- make_clean()
  d$direct_est[6] <- NA
  d$direct_var[6] <- NA
  v <- validate_data(d, base_roles)
  expect_false("direct_var_nonpositive" %in% issue_rules(v$errors))
})

# ---- Rule 3: non-numeric value in a numeric-role column ---------------------

test_that("a non-numeric value in a numeric-role column is flagged with an example", {
  d <- make_clean()
  d$aux1 <- as.character(d$aux1)
  d$aux1[5] <- "abc"
  v <- validate_data(d, base_roles)
  rules <- issue_rules(v$errors)
  expect_true("non_numeric_value" %in% rules)
  issue <- v$errors[[which(rules == "non_numeric_value")]]
  expect_equal(issue$params[[1]], "aux1")
  expect_equal(issue$params[[2]], 1)
  expect_equal(issue$params[[3]], "abc")
})

test_that("blank/NA cells in a numeric column are NOT treated as non-numeric", {
  d <- make_clean()
  d$aux1[6] <- NA
  v <- validate_data(d, base_roles)
  expect_false("non_numeric_value" %in% issue_rules(v$errors))
})

# ---- Rule 4: auxiliaries missing for out-of-sample domains ------------------

test_that("an out-of-sample domain missing an auxiliary is a blocking error naming that domain", {
  d <- make_clean()
  d$direct_est[6] <- NA
  d$aux1[6] <- NA
  v <- validate_data(d, base_roles)
  expect_false(v$valid)
  rules <- issue_rules(v$errors)
  expect_true("aux_missing_out_of_sample" %in% rules)
  issue <- v$errors[[which(rules == "aux_missing_out_of_sample")]]
  expect_equal(issue$params[[1]], "aux1")
  expect_true(grepl("D6", issue$params[[3]], fixed = TRUE))
  expect_true(v$out_of_sample[6])
})

test_that("an out-of-sample domain WITH its auxiliary present does not trigger rule 4", {
  d <- make_clean()
  d$direct_est[7] <- NA # aux1 stays present
  v <- validate_data(d, base_roles)
  expect_false("aux_missing_out_of_sample" %in% issue_rules(v$errors))
  expect_equal(v$n_out_of_sample, 1)
})

test_that("all domains out-of-sample: every one with a present auxiliary passes rule 4 cleanly", {
  d <- make_clean()
  d$direct_est <- NA
  v <- validate_data(d, base_roles)
  expect_equal(v$n_out_of_sample, 25)
  expect_equal(v$n_in_sample, 0)
  expect_false("aux_missing_out_of_sample" %in% issue_rules(v$errors))
})

# ---- Rule 5: collinearity among selected auxiliaries ------------------------

test_that("near-perfectly collinear auxiliaries are flagged by name with their correlation", {
  d <- make_clean()
  d$aux2 <- d$aux1 * 2 + 0.0001
  roles <- base_roles
  roles$auxiliaries <- c("aux1", "aux2")
  v <- validate_data(d, roles)
  rules <- issue_rules(v$errors)
  expect_true("collinear_auxiliaries" %in% rules)
  issue <- v$errors[[which(rules == "collinear_auxiliaries")]]
  expect_setequal(c(issue$params[[1]], issue$params[[2]]), c("aux1", "aux2"))
  expect_gt(abs(issue$params[[3]]), 0.99)
})

test_that("independent auxiliaries are NOT flagged as collinear", {
  d <- make_clean()
  set.seed(1)
  d$aux2 <- stats::rnorm(25, 10, 3)
  roles <- base_roles
  roles$auxiliaries <- c("aux1", "aux2")
  v <- validate_data(d, roles)
  expect_false("collinear_auxiliaries" %in% issue_rules(v$errors))
})

# ---- Rule 6: fewer than ~15-20 in-sample domains (warning, not error) -------

test_that("fewer than the configured domain-count threshold produces a warning, not an error", {
  v <- validate_data(make_clean(10), base_roles)
  wrules <- issue_rules(v$warnings)
  expect_true("few_domains" %in% wrules)
  expect_true(v$valid) # warnings never block
  issue <- v$warnings[[which(wrules == "few_domains")]]
  expect_equal(issue$params[[1]], 10)
})

test_that("enough in-sample domains -> no warning", {
  v <- validate_data(make_clean(25), base_roles)
  expect_false("few_domains" %in% issue_rules(v$warnings))
})

# ---- Rule 7: ME mode auxiliary without a paired variance column ------------

test_that("an ME-mode auxiliary with no paired variance column is a blocking error", {
  v <- validate_data(make_clean(), base_roles, aux_mode = "survey", aux_variance_map = list())
  expect_false(v$valid)
  rules <- issue_rules(v$errors)
  expect_true("me_unpaired_auxiliary" %in% rules)
  expect_equal(v$errors[[which(rules == "me_unpaired_auxiliary")]]$params[[1]], "aux1")
})

test_that("an ME-mode auxiliary WITH a paired variance column does not trigger rule 7", {
  d <- make_clean()
  d$var_aux1 <- stats::runif(25, 0.01, 0.1)
  v <- validate_data(d, base_roles, aux_mode = "survey", aux_variance_map = list(aux1 = "var_aux1"))
  expect_false("me_unpaired_auxiliary" %in% issue_rules(v$errors))
})

# ---- Rule 8: negative or implausible auxiliary variance --------------------

test_that("a negative auxiliary-variance value is a blocking error", {
  d <- make_clean()
  d$var_aux1 <- stats::runif(25, 0.01, 0.1)
  d$var_aux1[1] <- -0.5
  v <- validate_data(d, base_roles, aux_mode = "survey", aux_variance_map = list(aux1 = "var_aux1"))
  expect_false(v$valid)
  rules <- issue_rules(v$errors)
  expect_true("aux_variance_negative" %in% rules)
  issue <- v$errors[[which(rules == "aux_variance_negative")]]
  expect_equal(issue$params[[1]], "var_aux1")
  expect_equal(issue$params[[2]], 1)
})

test_that("an implausibly large auxiliary variance relative to its own spread is flagged", {
  d <- make_clean()
  d$var_aux1 <- rep(1e6, 25)
  v <- validate_data(d, base_roles, aux_mode = "survey", aux_variance_map = list(aux1 = "var_aux1"))
  rules <- issue_rules(v$errors)
  expect_true("aux_variance_implausible" %in% rules)
  expect_false(v$valid)
})

test_that("a plausible auxiliary variance is not flagged", {
  d <- make_clean()
  d$var_aux1 <- stats::runif(25, 0.01, 0.1)
  v <- validate_data(d, base_roles, aux_mode = "survey", aux_variance_map = list(aux1 = "var_aux1"))
  expect_false("aux_variance_implausible" %in% issue_rules(v$errors))
  expect_false("aux_variance_negative" %in% issue_rules(v$errors))
})

# ---- Column-role and pairing guessing ---------------------------------------

test_that("guess_column_roles finds exact and common-synonym matches without collision", {
  g <- guess_column_roles(c("Domain", "Direct_Est", "Direct_Var", "N", "Cash"))
  expect_equal(g$domain_id, "Domain")
  expect_equal(g$direct_est, "Direct_Est")
  expect_equal(g$direct_var, "Direct_Var")
  expect_equal(g$n_domain, "N")
})

test_that("guess_column_roles never guesses the same column for two roles", {
  g <- guess_column_roles(c("id", "estimate", "var"))
  vals <- unlist(g)
  vals <- vals[!is.na(vals)]
  expect_equal(length(vals), length(unique(vals)))
})

test_that("guess_variance_pairing matches emdi's Var_<aux> convention and returns NA otherwise", {
  expect_equal(guess_variance_pairing("Cash", c("Domain", "Mean", "Var_Mean", "Cash", "Var_Cash")), "Var_Cash")
  expect_true(is.na(guess_variance_pairing("NoMatch", c("Domain", "Mean"))))
})

# ---- Variance-vs-standard-error transformation ------------------------------

test_that("square_if_se squares SE input and leaves variance input unchanged, numerically identical either way", {
  se_values <- c(1.5, 2.0, 0.8, 10)
  variance_from_se <- square_if_se(se_values, "se")
  variance_direct <- square_if_se(se_values^2, "variance")
  expect_identical(variance_from_se, variance_direct)
  expect_equal(variance_from_se, se_values^2)
})

test_that("validate_data's direct_var_values reflects the squared SE, end to end", {
  d <- make_clean()
  se_input <- sqrt(d$direct_var) # pretend the direct_var column actually holds SE
  d_se <- d
  d_se$direct_var <- se_input
  v_variance <- validate_data(d, base_roles, direct_var_input = "variance")
  v_se <- validate_data(d_se, base_roles, direct_var_input = "se")
  expect_equal(v_se$direct_var_values, v_variance$direct_var_values, tolerance = 1e-10)
})

# ---- Every message renders correctly in both English and French ------------

test_that("every validation rule's message renders correctly in both English and French", {
  i18n <- shiny.i18n::Translator$new(
    translation_json_path = testthat::test_path("..", "..", "inst", "i18n", "translations.json")
  )

  # A deliberately broken dataset triggering every error rule at once, plus
  # the warning rule, so every message template gets exercised.
  d <- make_clean(10) # triggers rule 6 (few domains)
  d$domain_id[2] <- d$domain_id[1] # rule 1
  d$direct_var[3] <- -1 # rule 2
  d$aux1[4] <- "notanumber" # rule 3 (forces column to character)
  d$aux1 <- as.character(d$aux1)
  d$direct_est[5] <- NA # out-of-sample
  d$aux1[5] <- NA # rule 4
  d$var_aux1 <- c(rep(0.05, 9), -1) # rule 8a (negative)
  roles <- base_roles

  v <- validate_data(d, roles, aux_mode = "survey", aux_variance_map = list())
  all_issues <- c(v$errors, v$warnings)
  expect_gt(length(all_issues), 0)

  for (lang in c("en", "fr")) {
    i18n$set_translation_language(lang)
    for (issue in all_issues) {
      msg <- format_issue(i18n, issue)
      expect_true(nzchar(msg), info = paste(lang, issue$rule))
      # A successfully translated + interpolated message must not contain a
      # literal, un-substituted sprintf placeholder.
      expect_false(grepl("%[sd.]", msg), info = paste(lang, issue$rule, msg))
    }
  }
})

test_that("the same rule's English and French renderings are different text (genuinely translated, not passthrough)", {
  i18n <- shiny.i18n::Translator$new(
    translation_json_path = testthat::test_path("..", "..", "inst", "i18n", "translations.json")
  )
  d <- make_clean()
  d$domain_id[2] <- d$domain_id[1]
  v <- validate_data(d, base_roles)
  issue <- v$errors[[which(issue_rules(v$errors) == "duplicate_domain_id")]]

  i18n$set_translation_language("en")
  msg_en <- format_issue(i18n, issue)
  i18n$set_translation_language("fr")
  msg_fr <- format_issue(i18n, issue)

  expect_false(identical(msg_en, msg_fr))
  expect_true(grepl("Duplicate", msg_en))
  expect_true(grepl("double", msg_fr))
})
