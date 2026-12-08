source("R/flights.R")
source("R/climate.R")
source("R/route_map.R")
args <- commandArgs(trailingOnly = TRUE)
scope <- match.arg(if (length(args)) args[1] else "annual", c("annual", "pilot"))
Sys.setenv(FLIGHT_TABLES = normalizePath(file.path("outputs", scope), mustWork = TRUE))

# RStudio's terminal on macOS may not export the bundled Pandoc location.
if (!rmarkdown::pandoc_available()) {
  bundled <- Sys.glob("/Applications/RStudio.app/Contents/Resources/app/quarto/bin/tools/*/pandoc")
  arch <- if (Sys.info()[["machine"]] == "arm64") "aarch64" else "x86_64"
  candidate <- bundled[basename(dirname(bundled)) == arch]
  if (length(candidate)) Sys.setenv(RSTUDIO_PANDOC = dirname(candidate[1]))
}
if (!rmarkdown::pandoc_available()) stop("Install Pandoc or set RSTUDIO_PANDOC to its directory.")

out <- file.path("preview", scope)
dir.create(out, recursive = TRUE, showWarnings = FALSE)
out <- normalizePath(out)
nav <- normalizePath("site/_nav.html")
header <- normalizePath("site/_head.html")
end <- normalizePath("site/_end.html")
stopifnot(all(file.copy(c("site/style.css", "site/assets"), out, recursive = TRUE,
                        overwrite = TRUE)))
reference_files <- file.path("data/reference", c("airports-2025.csv", "airports-sources.csv"))
stopifnot(all(file.copy(reference_files, file.path(out, "assets"), overwrite = TRUE)))
route_map <- route_map_data(scope)
write_route_json(route_map, file.path(out, "assets", "route-data.json"))
write_route_overview(route_map, file.path(out, "assets", "route-overview.png"))

regional <- regional_analysis("data/bts/2025")
pages <- c(list.files("site", pattern = "^[a-z]+\\.Rmd$", full.names = TRUE),
           "analysis/final_sec_5_climate_v2.Rmd")
for (page in pages) {
  name <- tools::file_path_sans_ext(basename(page))
  if (name == "final_sec_5_climate_v2") name <- "climate"
  page_env <- new.env(parent = globalenv())
  if (name %in% c("index", "report", "climate")) page_env$regional <- regional
  if (name == "index") page_env$route_map <- route_map
  rmarkdown::render(
    page, output_file = paste0(name, ".html"), output_dir = out, quiet = TRUE,
    envir = page_env,
    output_format = rmarkdown::html_document(
      self_contained = TRUE, toc = name == "climate", toc_depth = 2,
      includes = rmarkdown::includes(in_header = header, before_body = nav, after_body = end))
  )
}
message(file.path(out, "index.html"))
