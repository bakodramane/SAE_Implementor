# Training exercise sheet (English)

*[Feuille d'exercices en français : `TRAINING-EXERCISES-FR.md`]*

For course use alongside `USER-GUIDE-EN.md`. Allow roughly 90 minutes for
all four exercises with discussion. Each exercise uses one of the three
bundled example datasets in `inst/extdata/` — upload the file named in
each exercise exactly as it is, with no edits, unless an exercise
explicitly tells you to change something.

## Before you start

Open the application and keep `USER-GUIDE-EN.md` beside you. You will move
through the same seven tabs for every exercise: **Upload → Column mapping
→ Method → Auxiliary selection → Estimation → Diagnostics and report →
Dashboard**.

## Exercise 1 — The clean case: `example_census_cereal_yield.csv`

**Goal:** see the whole pipeline work end to end on a well-behaved model.

1. Upload `example_census_cereal_yield.csv`.
2. Map: domain identifier → `domain_id`, direct estimate → `direct_est`,
   sampling variance or standard error → `direct_var` (as **variance**),
   sample size per domain → `n_domain`, auxiliary variables →
   `cultivated_area_1000ha`.
3. On Method, choose *"A complete census or administrative register
   (values known exactly)"*.
4. On Estimation, click **"Run estimation"**.
5. On Diagnostics and report, read the verdict headline.

**Questions to discuss:**

- What does the verdict say? Does that match what you would expect from a
  dataset described as "clean"?
- Look at the shrinkage plot. Which domains sit closest to their own
  direct estimate, and which shrink more towards the model prediction?
  What do those domains have in common?
- Open the dashboard. Is the flagged-domains panel empty or not? Why?

## Exercise 2 — Measurement error and out-of-sample domains: `example_survey_livestock_me.csv`

**Goal:** see the measurement-error model and out-of-sample handling
together, and notice what changes and what does not compared with
Exercise 1.

1. Upload `example_survey_livestock_me.csv`.
2. Map: domain identifier → `domain_id`, direct estimate → `direct_est`,
   sampling variance or standard error → `direct_var` (as **variance**),
   sample size per domain → `n_domain`, auxiliary variables →
   `fodder_area_ha`.
3. On Method, choose *"A sample survey or sample-based census (values are
   themselves estimates)"*. Pair `fodder_area_ha` with `fodder_area_ha_var`
   when asked.
4. Run estimation, then look at diagnostics and the dashboard.

**Questions to discuss:**

- How many domains are out-of-sample? Find them in the estimates table.
  What is shown for their direct estimate? What is shown for their model
  estimate?
- Open the dashboard's flagged-domains panel. Are the out-of-sample
  domains listed there? What reason is given?
- **Now repeat step 3, but choose the census option instead of the survey
  option** (leave the auxiliary as `fodder_area_ha`, ignore the pairing
  prompt). Compare the estimated coefficients and the random-effect
  variance with what you got in survey mode. This is not the "correct" way
  to run this dataset — it is deliberately the wrong choice, so you can
  see for yourself why the auxiliary-mode question in section 4 of the
  user guide matters, rather than only being told it matters.

## Exercise 3 — When the model should not be trusted: `example_problematic_no_signal.csv`

**Goal:** see the verdict fail, and learn to read *why* rather than just
*that* it failed.

1. Upload `example_problematic_no_signal.csv`.
2. Map: domain identifier → `domain_id`, direct estimate → `direct_est`,
   sampling variance or standard error → `direct_var` (as **variance**),
   sample size per domain → `n_domain`, auxiliary variables →
   `extension_staff`.
3. On Method, choose *"A complete census or administrative register
   (values known exactly)"*.
4. Run estimation, then open Diagnostics and report. **Read the verdict
   headline before scrolling to any other number.**

**Questions to discuss:**

- Which of the two checks failed — bias, efficiency, or both? What does
  that specific failure mean in plain language (see user guide section 6)?
- Check the bias diagnostic's slope and intercept specifically. Did the
  bias check pass or fail here? If your answer surprises you, re-read
  the note in `example_problematic_no_signal_codebook.md` about why a
  model can pass the bias check while still being useless.
- Did the file fail to **upload**, or fail to **validate**, or did it load
  and validate cleanly and only fail at the **diagnostics** step? Why does
  that distinction matter for how you would explain this result to a
  colleague who only sees the final report?
- If you were advising the office that collected this data, what would
  you tell them to do differently before trying again?

## Exercise 4 — The three side by side

**Goal:** consolidate the contrast between all three.

Without re-running anything, discuss as a group:

1. What is the one thing that is true about `example_census_cereal_yield.csv`
   and `example_survey_livestock_me.csv` but false about
   `example_problematic_no_signal.csv`?
2. What is the one thing that is true about `example_survey_livestock_me.csv`
   but not the other two?
3. A trainee says: *"The model converged without an error, so the
   estimates must be fine."* Using what you saw in Exercise 3, explain
   why this statement is wrong, and what you would check instead before
   trusting a set of small area estimates.
