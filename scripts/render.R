source("R/flights.R")
args <- commandArgs(trailingOnly = TRUE)
scope <- match.arg(if (length(args)) args[1] else "pilot", c("pilot","annual"))
Sys.setenv(FLIGHT_TABLES = normalizePath(file.path("outputs",scope), mustWork = TRUE))
# RStudio's terminal on macOS may not export the bundled Pandoc location.
if (!rmarkdown::pandoc_available()) {
  bundled <- Sys.glob("/Applications/RStudio.app/Contents/Resources/app/quarto/bin/tools/*/pandoc")
  arch <- if (Sys.info()[["machine"]] == "arm64") "aarch64" else "x86_64"
  candidate <- bundled[basename(dirname(bundled)) == arch]
  if (length(candidate)) Sys.setenv(RSTUDIO_PANDOC = dirname(candidate[1]))
}
if (!rmarkdown::pandoc_available()) stop("Install Pandoc or set RSTUDIO_PANDOC to its directory.")
out <- file.path("preview",scope)
dir.create(out, recursive = TRUE, showWarnings = FALSE)
out <- normalizePath(out)
for (page in list.files("site", pattern = "^[a-z]+\\.Rmd$", full.names = TRUE)) {
  rmarkdown::render(page, output_dir = out, quiet = TRUE, envir = new.env(parent = globalenv()),
    output_format = rmarkdown::html_document(css = "style.css", self_contained = TRUE,
      includes = rmarkdown::includes(before_body = "_nav.html")))
}
message(file.path(out,"index.html"))
