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
| [data/reference/](data/reference/) | Airport coordinate snapshot, source ZIP hashes and Earth imagery credits. |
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

Serve the rendered directory over HTTP for the interactive route explorer.

```sh
python3 -m http.server 8765 --bind 127.0.0.1 --directory preview/annual
```

Open [the local homepage](http://127.0.0.1:8765/) or [the local report](http://127.0.0.1:8765/report.html). The final report and regional appendix share results computed from the original BTS ZIPs, including the scheduled-flight composite and regional summaries. The weather pages use the committed summary tables, including the airport-day counts used for the 14-day moving-block sensitivity analysis. To render the two-month pilot, use `Rscript --vanilla scripts/render.R pilot`.

The build emits nine HTML pages, `style.css` and `assets/` in `preview/annual`. The assets include the derived route JSON and static overview. GitHub Pages serves the contents of that directory from the root of the `gh-pages` branch. When publishing, include the assets and preserve the release message line `Source commit <main SHA>`. All in-site URLs are relative, including the route explorer’s assets.

### Globe and fonts

The site ships the official [Globe.GL 2.45.1 distribution](https://cdn.jsdelivr.net/npm/globe.gl@2.45.1/dist/globe.gl.min.js), including its bundled Three.js r183, with the [Globe.GL](site/assets/vendor/Globe.GL-LICENSE.txt) and [Three.js](site/assets/vendor/Three.js-LICENSE.txt) licenses. The built JS SHA-256 is `7c033e295fdd9c32e842fd68849996d13c43cb8e8f6f4b455abf9f3489103027`. The browser and site build use this local file, with no CDN resolution or Node build step. [Barlow Condensed](site/assets/fonts/Barlow-OFL.txt) and [Source Sans 3](site/assets/fonts/SourceSans3-OFL.txt) are self-hosted WOFF2 under the SIL Open Font License. The [route reference notes](data/reference/README.md) cover the coordinate and imagery sources.

The Earth layers adapt [Watched’s MIT shaders](https://github.com/dev-Armaan/satellites/tree/2da3000fd62e3d9702155ffa9156ba00d9886133/src/globe) at commit `2da3000`. The [Watched license](site/assets/watched-earth/Watched-MIT.txt) and [texture attribution](data/reference/README.md#route-counts-and-imagery) accompany the local assets. A local pinned Three.js r183 core module supplies the new shader and geometry primitives. All 6,938 annual route arcs are drawn together in one line batch. Globe.GL supplies the interactive camera and highlighted route arcs.

## Verify the build and public release

```sh
Rscript --vanilla scripts/check_annual.R
Rscript --vanilla scripts/check_publication.R --built
```

The build checks compare all nine pages, local URLs, report anchors, headline numbers and the JFK → LAX counts against the source. After publishing, fetch both branches and compare the public pages and assets with their release artifacts.

```sh
git fetch origin
Rscript --vanilla scripts/check_publication.R --published
```

Run the publication script without flags for the input manifest checks alone.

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
