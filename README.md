# Are morning flights really more punctual?

[Project website](https://tangerine-jc.github.io/final_project_jc/) · [Final report](https://tangerine-jc.github.io/final_project_jc/report.html) · [Original proposal](proposal.md)

We analyzed 7,001,619 BTS domestic flight records from January through December 2025. Among completed, non-diverted flights with a recorded arrival delay, 13.15% of morning departures and 26.37% of later departures arrived at least 15 minutes late. The gap was −14.50 percentage points after standardizing within comparable directional routes, reporting carriers and months.

Junze Cao, Chengshun Zhao, Zhiyue Liu, Cecilia Zhao, and Cindy Wang.

## Where to find the work

| Location | Contents |
|---|---|
| [site/](site/) | Website pages, shared figures and tables, and the [final report source](site/report.Rmd). The report and topic pages use the same national, route, airport and disruption sections. |
| [analysis/](analysis/) | [Final regional notebook](analysis/final_sec_5_climate_v2.Rmd), the [Hawaii and Alaska write-up](analysis/Hawaii_Alaska_Analysis.md), and the earlier [climate](analysis/flight_climate_2025.Rmd) and [integrated airport](analysis/flight_section5_integrated.Rmd) notebooks. |
| [data/bts/2025/](data/bts/2025/) | Twelve original BTS ZIP files. The [source manifest](outputs/annual/data_manifest.csv) records filenames, download URLs, row counts and checksums. |
| [outputs/annual/](outputs/annual/) | Monthly quality checks, airport rankings, and counts by hour, route–carrier–month–hour, airport–month–hour and date–period. |
| [outputs/weather/](outputs/weather/) | ASOS station coverage, JFK validation, match audits, weather-stratified rates, bootstrap intervals and adjusted comparisons. |
| [R/](R/) and [scripts/](scripts/) | Data definitions, build scripts, validation and website rendering. |
| [reports/](reports/) and [outputs/pilot/](outputs/pilot/) | Earlier Chinese [progress report](flight_progress_report.Rmd) and HTML, plus the February and August pilot tables. |

## Render the report and website

Run these commands from the repository root. The report was verified with R 4.6.1 and Pandoc. RStudio includes Pandoc. Restore the recorded R package versions into a local library using `renv.lock`.

```sh
Rscript --vanilla -e '
  dir.create(".report-library", showWarnings = FALSE)
  .libPaths(c(normalizePath(".report-library"), .libPaths()))
  if (!requireNamespace("renv", quietly = TRUE))
    install.packages("renv", lib = ".report-library", repos = "https://cloud.r-project.org")
  renv::restore(library = ".report-library", prompt = FALSE)
'
R_LIBS_USER="$PWD/.report-library" Rscript --vanilla scripts/render.R annual
```

In the remaining commands, set `R_LIBS_USER="$PWD/.report-library"` when using the restored library.

Open `preview/annual/index.html` or `preview/annual/report.html`. The site uses the committed annual and weather summary tables. The final report and regional appendix share results computed from the committed BTS ZIPs, including the scheduled-flight composite and regional summaries. Generated HTML for the public site is served from the `gh-pages` branch. To revisit the two-month pilot, use `Rscript --vanilla scripts/render.R pilot`.

## Verify the public release

```sh
git fetch origin
Rscript --vanilla scripts/check_publication.R --published
```

This checks the original BTS hashes, any locally cached ASOS files, the source commit recorded in the deployment, and the unauthenticated public copies against the deployed HTML. Omit `--published` to check input hashes only.

## Rebuild and validate the input tables

### BTS annual counts

```sh
Rscript --vanilla scripts/build_data.R annual
Rscript --vanilla scripts/check_annual.R
```

The annual checks reconcile event counts and denominators across all 12 months and compare the New York airport summer results with the original ZIPs. Morning is 06:00–09:59 local scheduled departure and later is 10:00–21:59. Arrival-delay rates use completed, non-diverted flights with valid arrival delays. Cancellation, diversion, the 15-minute trip composite and severe disruption use eligible scheduled flights. The report and [BTS field definitions](https://www.transtats.bts.gov/Fields.asp?gnoyr_VQ=FGJ) give the full definitions.

### Departure weather

Weather processing links the BTS flight records to the Iowa Environmental Mesonet ASOS archive at 21 airports. Rebuilding the linked observations and model also requires `clock`, `curl`, `fixest` and `jsonlite`.

```sh
Rscript --vanilla scripts/build_weather.R
Rscript --vanilla scripts/analyze_weather.R
Rscript --vanilla scripts/check_weather.R
```

Use `Rscript --vanilla scripts/build_weather.R jfk` for the smaller JFK-only build under `outputs/weather_jfk/`. The full build caches IEM downloads in `data/weather_cache/`. The weather audit records source URLs and hashes. IEM may revise historical observations, so the committed summaries are the reference for the published figures.

The full build generates local observation, linked-flight and model-input files under `outputs/weather/`. The site renders from the committed summaries. To export the existing four weather figures as 300 dpi PNGs, set `WEATHER_FIGURE_DIR="$PWD/preview/annual/weather-figures"` before rendering.
