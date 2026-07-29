# Methodological notes

Reference notes for the estimators, selection procedure, and diagnostics,
collecting decisions and findings that belong with the methodology rather
than with `CLAUDE.md`'s constitution or `docs/DEVELOPMENT.md`'s operational
gotchas. See `CLAUDE.md` sections A5-A7 for the specification these notes
document, and its References section for the source literature.

## Estimation (Phase 3, section A5)

Both estimators are `emdi::fh()`: the standard model by REML (Fay and
Herriot, 1979; Rao and Molina, 2015), the measurement-error model by the
Ybarra-Lohr method-of-moments correction (Ybarra and Lohr, 2008). The
standard model treats auxiliaries as known constants; the ME model
corrects for their own sampling variance via the `Ci` array (section
A5.2). See `docs/DEVELOPMENT.md` for the operational detail behind
getting the `Ci` array construction right.

## Selection (Phase 4, section A6)

The selection criterion is a residual-based, method-agnostic AIC/BIC/
KIC/adjusted-R² family, not Marhuenda et al.'s (2014) bootstrap
conditional AIC -- `CLAUDE.md` section A6 documents why the latter is
impractical here (too slow per candidate, and unavailable at all for the
ME model, which has no likelihood to base a bootstrap correction on).
The residual source is `emdi`'s regression fitted value (`X %*% beta`),
never the EBLUP -- using the EBLUP collapses selection to the empty model
whenever shrinkage is heavy, since the EBLUP tracks the direct estimate
regardless of which auxiliaries are fitted (see the diagnostics note
below: the same EBLUP-vs-regression distinction resurfaces in the bias
diagnostic, from the opposite direction).

## Diagnostics (Phase 5, section A7)

### The bias diagnostic needs a practical-significance guard, not just a p-value

Section A7.6's check -- regress direct estimates on model estimates, test
the slope against 1 and the intercept against 0 -- is the standard SAE
validation convention (see Rao and Molina, 2015, and the wider small-area
literature this convention comes from). Two things, found empirically
during Phase 5 development, matter for using it correctly:

1. **The direction of shrinkage mechanically inflates the slope away from
   1.** The model estimate has less variance than the direct estimate
   whenever there is real shrinkage (`gamma_i < 1`), so regressing the
   higher-variance direct estimate on the lower-variance model estimate
   is a classic errors-in-variables setup: more genuine shrinkage (a
   *better*-behaved model, in the sense the efficiency diagnostic cares
   about) mechanically produces *more* slope deviation from 1, not less.
   A model with heavy, well-calibrated shrinkage and a model with
   pathological shrinkage can both show a slope above 1; the test cannot
   tell them apart from the slope value alone. `R/fct_diagnostics.R`'s
   test fixtures needed real tuning (a between-domain-to-sampling-variance
   ratio giving `gamma` around 0.6-0.8) to find parameters where a
   genuinely well-behaved model's slope stays close enough to 1 for the
   diagnostic to pass at all -- this is not a hypothetical edge case.
2. **A p-value alone over-triggers on precise models.** A very well-fitting
   model has a very small standard error on the slope estimate, so even a
   practically trivial deviation (slope = 1.0047 in one fixture) came out
   "significant" at the conventional 0.05 level. `compute_bias_diagnostic()`
   therefore requires **both** statistical significance and a practically
   meaningful deviation (`sae_diagnostics_config$bias_slope_practical_threshold`,
   `bias_intercept_practical_threshold`) before treating the diagnostic as
   failed -- otherwise the verdict would cry wolf on models that are, in
   every practical sense, fine, which undermines trust in the warning
   exactly as much as burying a real failure does.

### Standardised residuals and standardised random effects are the same quantity here

Section A7.5 asks for normality checks on both the standardised residuals
and the standardised random effects. In the Fay-Herriot model's
one-observation-per-domain structure, these are mathematically identical:
the EBLUP random-effect prediction is `u_hat_i = gamma_i * residual_i`
(the standard FH formula), and standardising each by its own theoretical
variance collapses to the same value for both --
`residual_i / sqrt(vardir_i + sigmau2)` and
`u_hat_i / sqrt(sigmau2 * gamma_i)` are algebraically identical, verified
both symbolically and numerically (to machine precision) during Phase 5
development. This is a structural property of having exactly one
observation per random-effect group, not a bug or a missed opportunity for
a second check -- `R/fct_diagnostics.R` computes one quantity and presents
it under both headings, with this note, rather than pretend two
independent checks exist where there is one.

A related finding: `emdi`'s own `model$std_real_residuals` field is
reliably unit-variance in standard mode (SD ≈ 1.01 on `eusilcA_smpAgg`)
but not in ME mode (SD ≈ 0.39 on the same kind of fit) -- whatever it
represents there, it is not comparable to a theoretical N(0,1), so it is
not used. The residual is instead reconstructed directly as
`direct - emdi's regression fitted value`, divided by
`sqrt(vardir + sigmau2)` in both modes. In ME mode this remains an
approximation: the Ybarra-Lohr fit's true residual variance additionally
reflects the auxiliary measurement-error correction, which this formula
does not model. ME-mode normality checks should be read as indicative,
not exact -- the same kind of caveat section A6 already applies to
ME-mode selection criteria.

### The influence measure is a GLS-leverage Cook's-distance analog, not a citation

`emdi` provides no influence measure, and there is no standard published
"Cook's distance for a Fay-Herriot model" formula to reproduce --
`CLAUDE.md` section A7.5 itself allows "Cook's distance or an equivalent
influence measure" for this reason. `compute_influence()` builds the
standard weighted-least-squares generalisation directly: the hat matrix
`H = X (X'WX)^-1 X'W` with `W = diag(1 / (vardir + sigmau2))` (the FH
model's own GLS weights), leverage `h_ii = H_ii`, and the classical
`D_i = (resid_i^2 / p) * h_ii / (1-h_ii)^2` applied to those quantities.
Verified empirically (not merely derived): leverage values sum to exactly
the parameter count `p` (the standard hat-matrix sanity check), and an
artificially injected outlier is correctly ranked most influential out of
94 real domains, at roughly 900 times the median domain's value.

### Report rendering: no Quarto, no Pandoc

See `CLAUDE.md` section A7's own note (added in Phase 5): Quarto/Pandoc
rendering cannot run inside this application's client-side WebAssembly
runtime, confirmed from three independent sources before adopting the
alternative. The report is a self-contained HTML document built directly
in R, with PDF export via the browser's own print function against
`inst/report/print.css`. See `docs/DEVELOPMENT.md` for the further,
purely technical finding that plot text needed `svglite` rather than base
R's own `grDevices::svg()`, which rendered visibly corrupted text in a
real browser.

## Dashboard (Phase 6, section A8)

### The optional map ships, but as a static choropleth, not `leaflet`

Section A8's map has been an open decision since Phase 0. It ships in
Phase 6, but deliberately not as a `leaflet` map: `leaflet`'s default
basemap tiles are fetched from a network tile server at render time,
which is silently broken in this application's actual target environment
(an offline training room, section A1) -- a map that renders correctly in
a connected dev browser and shows blank grey tiles in the field is the
same "works locally, fails in the real environment" pattern behind the
Phase 3/A11 test-parity lessons, wearing a cartographic hat. Bundling an
offline tile cache was considered and rejected: a second, separate weight
on top of the already-153MB bundle (section A3), for basemap context this
application's choropleths do not need (an area's shade is meaningful
relative to its neighbours, not to a street map underneath it).

The map instead reuses `R/fct_report.R`'s existing `render_plot_svg()`/
`svg_tag()` pipeline -- `sf::plot()` rendered to inline SVG via
`svglite`, exactly like every other plot in this application. This adds
no new spatial dependency (`sf` was already bundled transitively via
`emdi`, confirmed in Phase 0; Phase 6 is only the first code to call it
directly, hence `tools/ci_dependencies.R`'s addition), fetches nothing
over the network at render time, and degrades exactly as section A8
requires: gated behind a user-supplied boundary file, with every other
dashboard view unaffected by its absence. See `R/mod_dashboard.R`'s own
`mod_dashboard_map_ui()` documentation for the full reasoning. GeoJSON is
the only supported boundary format for v1 -- zipped-shapefile upload is a
straightforward but non-trivial multi-file-input addition, recorded as a
v1.1 item rather than silently dropped.

### The flagged-domains panel is one function, read by every view

`compute_flagged_domains()` (`R/fct_dashboard.R`) is the single source of
truth for which domains are untrustworthy and why. Every dashboard view
that needs to know -- the always-visible panel itself, the estimates
table's row styling and default sort, and the scatter/CV-comparison
plots' colouring -- reads this same function's output rather than
recomputing its own notion of "flagged", precisely so a domain cannot be
flagged in one view and not another. "High CV" uses the more severe of
the two section A7.9 thresholds (`cv_threshold_caution`, the
not-recommended-for-publication boundary), a deliberate choice to keep
the panel conservative about what counts as untrustworthy rather than
firing on the merely "publish with caution" band.
