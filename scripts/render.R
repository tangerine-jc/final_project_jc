source("R/flights.R")
source("R/climate.R")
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
css <- normalizePath("site/style.css")

regional <- regional_analysis("data/bts/2025")
pages <- c(list.files("site", pattern = "^[a-z]+\\.Rmd$", full.names = TRUE),
           "analysis/final_sec_5_climate_v2.Rmd")
for (page in pages) {
  name <- tools::file_path_sans_ext(basename(page))
  if (name == "final_sec_5_climate_v2") name <- "climate"
  page_env <- new.env(parent = globalenv())
  if (name %in% c("report", "climate")) page_env$regional <- regional
  rmarkdown::render(
    page, output_file = paste0(name, ".html"), output_dir = out, quiet = TRUE,
    envir = page_env,
    output_format = rmarkdown::html_document(
      css = css, self_contained = TRUE, toc = name == "climate", toc_depth = 2,
      includes = rmarkdown::includes(before_body = nav))
  )
}
message(file.path(out, "index.html"))
