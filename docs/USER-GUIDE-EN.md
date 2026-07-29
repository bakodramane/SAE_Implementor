# User guide (English)

*[Guide de l'utilisateur en français : `USER-GUIDE-FR.md`]*

This guide walks a survey practitioner through SAE_Implementor end to end:
preparing your CSV, running the application, and — most importantly —
reading and acting on what it tells you about your model's quality. It
assumes no prior R programming experience. Every screen name, button
label, and message quoted here is copied exactly from the running
application (`inst/i18n/translations.json`), not paraphrased from memory —
if the application's wording ever changes, this guide is out of date and
should be corrected to match, not the other way around.

Three bundled example datasets accompany this guide — see
`inst/extdata/README.md` and the codebook next to each CSV. The training
exercise sheet (`TRAINING-EXERCISES-EN.md`) walks a trainee through all
three; this guide focuses on how the application itself works.

## 1. What this application does

SAE_Implementor takes a prepared CSV of **area-level** (district, region,
etc.) direct survey estimates and auxiliary variables, and produces
**small area estimates** — model-based estimates that borrow strength from
auxiliary information to be more precise than the direct survey estimate
alone, especially for domains with a small sample. It does not work with
individual-record (unit-level) microdata; you prepare the area-level
summary yourself before uploading it.

Two design commitments matter for how you should read this guide:

- **The application will tell you loudly when a model should not be
  trusted.** It never produces a confident-looking result that is quietly
  wrong. Section 6 below is the single most important section in this
  guide for that reason.
- **It works fully offline**, once loaded, and needs no internet
  connection to run, estimate, or produce a report.

## 2. Preparing your CSV

Your file needs one row per domain (district, region, ...), with these
columns:

| What you need | Notes |
|---|---|
| A domain identifier | Text or number, unique in every row. |
| A direct estimate | The number your survey produced for each domain (a mean, a total, a rate — whatever indicator you are estimating). Leave this **blank** for a domain your survey did not cover but your auxiliary data does cover (an "out-of-sample" domain, common in agricultural surveys — see below). |
| A sampling variance or standard error | How uncertain your direct estimate is. The application asks you which one you have, and squares a standard error automatically. Must be a positive number for every domain that has a direct estimate. |
| One or more auxiliary variables | Numeric columns you believe are related to your target indicator (e.g. cultivated area, population, a census indicator). Must be present for **every** domain, including out-of-sample ones. |
| (Recommended) achieved sample size per domain | Not required, but strongly recommended — it drives the shrinkage diagnostic that shows small domains borrowing more from the model. |

**Where do your auxiliaries come from?** This changes which columns you
need and which model the application fits:

- If your auxiliaries come from a **complete census or an administrative
  register**, their values are known exactly. This is the simpler,
  standard model.
- If your auxiliaries come from a **sample survey or a sample-based
  census**, they are themselves estimates with their own sampling error.
  You additionally need, **for each such auxiliary, a column giving that
  auxiliary's own sampling variance** — the application will ask you to
  pair each auxiliary with its variance column explicitly; it never
  guesses this pairing.

**Out-of-sample domains.** If your direct survey covers fewer domains than
your census (a common situation — an agricultural sample survey typically
covers a subset of the districts an agricultural census covers), leave
`direct_est` blank for the domains your survey did not reach, but keep
their auxiliary values. The application detects these automatically,
predicts them from the model alone, and flags them everywhere an estimate
is shown — because, unlike an in-sample domain, there is no direct estimate
to check them against.

The application validates your file and gives you a specific, actionable
message for every problem it finds — a duplicate domain identifier,
missing or non-positive sampling variances, non-numeric values in a
numeric column, missing auxiliaries for an out-of-sample domain,
near-perfectly correlated auxiliaries, too few domains for a stable model,
a survey-mode auxiliary with no variance pairing, and implausible
sampling-variance values. If you see one of these, the described column is
the place to look — the application does not proceed until it is fixed.

## 3. Running the application, step by step

The navigation bar has seven tabs, in the order you use them:

**Upload → Column mapping → Method → Auxiliary selection → Estimation →
Diagnostics and report → Dashboard**

### Upload

Choose your prepared CSV file. The application detects the file's
character encoding and column delimiter automatically and shows you a
preview (row and column counts, detected encoding, detected delimiter). If
it cannot confidently detect the delimiter, or the file parses into a
single column, it tells you so specifically rather than guessing.

### Column mapping

Assign each of your CSV's columns to a role: **Domain identifier**,
**Direct estimate**, **Sampling variance or standard error** (with a
toggle asking *"Does that column hold a variance or a standard error?"*),
**Sample size per domain (optional)**, and **Auxiliary variables** (you can
select more than one). The application makes a sensible automatic guess
from your column names, which you can always override. Validation results
are not shown on this screen — they appear on the next one, **Method**,
once mapping is complete.

### Method

This screen has two parts. First, answer: **"Where do your auxiliary
variables come from?"**

- *"A complete census or administrative register (values known exactly)"*
  — standard mode.
- *"A sample survey or sample-based census (values are themselves
  estimates)"* — this reveals a pairing interface: **"Assign the column
  giving each auxiliary's own sampling variance"**, with one dropdown per
  auxiliary, each labelled *"Sampling-variance column for '<name>'"*.

Second, below that, the **validation results** for your mapped columns:
once every required role is mapped, you will see either **"Validated: *N*
in-sample domain(s), *N* out-of-sample domain(s)"**, or a specific error
message telling you exactly what to fix. This is also where you will see
any warnings — for example, too few in-sample domains for a stable model —
that do not block you from proceeding but should make you treat the
results with caution.

### Auxiliary selection

If you have more than one candidate auxiliary, this screen runs automatic
selection for you rather than leaving you to guess which to include.
Choose a **selection criterion** (Conditional AIC is the default; AIC,
BIC, KIC, and adjusted R² are also offered) and a **search strategy**
(forward, backward, both directions, or exhaustive best-subset for small
candidate sets). You can **force-include** an auxiliary you know must stay
in the model, or **force-exclude** one you know should never be
considered.

Click **"Run selection"**. The result shows the **selection path** — every
candidate model considered, in order, with its criterion value and which
variable was added, removed, or considered at each step, ending in the
**final model**. This is deliberately not a black box: you can see exactly
why each auxiliary was kept or dropped. See section 5 below for how to
read it, especially in survey (measurement-error) mode.

### Estimation

Click **"Run estimation"**. This fits the model chosen by the previous
screens (standard Fay–Herriot, or Fay–Herriot with measurement error) and
shows you the estimated coefficients, the random-effect variance, and a
full table: domain, direct estimate, direct MSE/CV, model estimate, model
MSE/CV, and the out-of-sample flag. If the between-domain (random-effect)
variance comes out at or near zero, the application tells you plainly that
the model has collapsed to a synthetic regression estimator — domain
direct estimates are contributing almost nothing, and you should read the
results with that in mind.

### Diagnostics and report

This screen shows the **verdict** first — see section 6, which is the
heart of this guide — and lets you generate a full, self-contained,
bilingual HTML report (with a settings file for reproducing the run). To
get a PDF, open the downloaded HTML report in your own browser and use its
print function, choosing "Save as PDF" — the report is built to print
cleanly.

### Dashboard

An explorable, interactive version of the same evidence: a sortable,
filterable, CSV-exportable estimates table; a direct-versus-model scatter;
a CV comparison; a ranking-stability view (how domain rankings shift
between direct and model estimates — important, since policymakers rank
areas); a shrinkage plot; residual diagnostics; and an optional choropleth
map if you upload a GeoJSON boundary file. **Above all of these, the
flagged-domains panel is always visible** — every domain that is
out-of-sample, has a high CV, is highly influential on the fit, or shows a
large disagreement between its direct and model estimates, each with the
specific reason it is flagged. You do not need to sort or filter anything
to see it.

## 4. Choosing census-mode versus survey-mode

Ask yourself one question about each auxiliary: **is its value known
exactly, or is it itself an estimate?**

- A national agricultural census, a population census, or an
  administrative register gives you a value known exactly — use **census
  mode**.
- A large household survey, or a sample-based agricultural census, gives
  you a value that is itself an estimate, with its own sampling error — use
  **survey mode**, and provide that auxiliary's sampling-variance column
  when asked.

Getting this wrong in the direction of treating a survey-based auxiliary
as if it were exact tends to **understate** how uncertain your final model
is — the application's own methodology notes (`docs/METHODS.md`) explain
why ignoring an auxiliary's own measurement error attenuates the fitted
relationship and understates the model's MSE. When in doubt, if the number
came from a sample rather than a complete count, use survey mode.

## 5. Reading the selection path

The selection path table (Auxiliary selection screen, and the exported
report) lists every candidate model the search considered, in order, with
columns for the step, the action taken (Start, Add, Remove, Consider),
which variable, which auxiliaries are in the model at that point, and the
criterion value — with the chosen model at each step marked, and the final
model marked separately.

**In survey (measurement-error) mode, look at the signal-to-noise table
too.** For each candidate auxiliary, it shows the auxiliary's own mean
sampling variance against its between-domain variance. A high sampling
variance relative to between-domain variance means the auxiliary is
measured too imprecisely to be worth much, even if it looks strongly
related to your target on paper. This is why selection is run separately
within each mode rather than reusing a standard-mode selection: **a strong
auxiliary measured with a lot of error can lose to a weaker auxiliary
measured precisely.** When the two modes disagree on which auxiliaries to
keep, the application says so explicitly — this disagreement is one of the
most instructive things you can show a trainee.

## 6. Interpreting the diagnostics and the verdict — what to do when the model should not be trusted

**Read the verdict before anything else on the Diagnostics and report
screen, or in the dashboard's flagged-domains panel.** It is placed first
on purpose.

You will see one of two headlines:

- **"Model quality: passes both checks"** — the model shows no material
  bias against the direct estimates, and gives a real, non-negligible
  reduction in CV compared with direct estimation. You may still want to
  look at the individual domain quality classes (below) before publishing
  any specific number.
- **"Model quality: do not trust this model without further work"** — one
  or both of two checks failed:
  - **The bias diagnostic failed**: regressing your direct estimates on
    your model estimates gives a slope meaningfully different from 1, or
    an intercept meaningfully different from 0 — more than chance alone
    would explain. In plain terms, the model is systematically over- or
    under-estimating in a way that is not just an artefact of a
    well-fitting model's own precision (the application checks for a
    *practically* meaningful deviation, not merely a statistically
    detectable one, precisely so it does not cry wolf on a model that is
    fine in every practical sense).
  - **The efficiency gain is negligible**: the model's median CV
    reduction, compared with the direct estimates, falls below a
    configured threshold. In plain terms, going to the trouble of fitting
    a model has not actually bought you more precision.

**What to do when you see the failure verdict:**

1. **Do not publish the numbers as-is, and do not present them with the
   same confidence you would give a passing model.** The report says this
   explicitly: every number remains numerically accurate, but none of it
   is evidence the model is fit for publication or policy use.
2. **Check whether the auxiliary actually makes sense**, not just whether
   it was administratively convenient to obtain. `inst/extdata/example_problematic_no_signal.csv`
   exists specifically to show that a plausible-sounding but irrelevant
   auxiliary produces exactly this failure.
3. **Notice that the bias diagnostic and the efficiency diagnostic can
   disagree.** A model can pass the bias check while still failing on
   efficiency — this happens when the model has shrunk heavily towards the
   direct estimate everywhere, which makes it look unbiased almost by
   construction, while adding no real precision. This is exactly why the
   verdict looks at **both** checks rather than either alone: relying on
   the bias check by itself would have missed this model's real problem.
4. **Go back to auxiliary selection** and try a different, more
   plausible auxiliary, or force-exclude the one that is not helping.
5. **Look at individual domain quality classes** regardless — even in a
   model that passes overall, individual domains can still fall in the
   *"Publish with caution"* or *"Not recommended"* CV bands (the defaults
   are CV ≤ 20% publishable, 20–33% publish with caution, above 33% not
   recommended — adjustable, not authoritative).
6. **Never treat an out-of-sample domain's estimate as equivalent to an
   in-sample one.** It rests entirely on the model, with no direct estimate
   to check it against; the application flags these everywhere.

Beyond the headline verdict, the diagnostics screen and report also show:
data summary, model output (coefficients, random-effect variance, FH R²),
model diagnostics (normality checks on standardised residuals, and
high-influence domains via a Cook's-distance analog — a domain that alone
is driving the fit), a bias-diagnostic scatter with the 45-degree line, an
efficiency comparison with the aggregate RRMSE reduction, and the
shrinkage plot showing that domains with a smaller achieved sample size
shrink further towards the model prediction.

## 7. Where to go next

- `inst/extdata/README.md` and the three codebooks — the bundled example
  datasets, with exactly what each one demonstrates and how to load it.
- `TRAINING-EXERCISES-EN.md` — a course exercise sheet built around the
  contrast between census mode and survey mode, and between a clean model
  and a problematic one.
- `docs/METHODS.md` — the methodological reasoning behind the estimators,
  the selection criterion, and the diagnostics, if you want the "why"
  behind what this guide tells you to do.
