args <- commandArgs(trailingOnly = TRUE)
stopifnot(length(args) == 0L || identical(args, "--published"))

check_hashes <- function(paths, expected) {
  hashes <- vapply(paths, function(path) digest::digest(file = path, algo = "sha256"), character(1))
  stopifnot(identical(unname(hashes), expected))
}

manifest <- readr::read_csv("outputs/annual/data_manifest.csv", show_col_types = FALSE)
stopifnot(identical(sort(as.integer(manifest$month)), 1:12), !anyDuplicated(manifest$file))
check_hashes(file.path("data/bts/2025", manifest$file), manifest$sha256)
message("All 12 BTS files match the source manifest.")

weather_cache <- "data/weather_cache"
if (dir.exists(weather_cache)) {
  stations <- readr::read_csv("outputs/weather/station_coverage.csv", show_col_types = FALSE)
  files <- file.path(weather_cache, paste0(stations$airport, "-2025.csv"))
  available <- file.exists(files)
  check_hashes(files[available], stations$sha256[available])
  message(sum(available), " cached ASOS files match the station manifest.")
}

if (identical(args, "--published")) {
  git <- function(arguments, stdout = TRUE) {
    result <- system2("git", arguments, stdout = stdout)
    status <- if (isTRUE(stdout)) attr(result, "status") else result
    if (!is.null(status) && status != 0L) stop("git failed: ", paste(arguments, collapse = " "))
    invisible(result)
  }
  source_commit <- git(c("rev-parse", "origin/main"))
  publication <- "origin/gh-pages"
  release_message <- git(c("show", "-s", "--format=%B", publication))
  stopifnot(paste("Source commit", source_commit) %in% release_message)
  pages <- git(c("ls-tree", "--name-only", publication))
  pages <- pages[grepl("^[a-z]+\\.html$", pages)]
  stopifnot(all(c("index.html", "report.html", "weather.html") %in% pages))

  verify_page <- function(page) {
    artifact <- tempfile()
    live <- tempfile()
    on.exit(unlink(c(artifact, live)))
    git(c("show", paste0(publication, ":", page)), stdout = artifact)
    path <- if (page == "index.html") "" else page
    url <- paste0("https://tangerine-jc.github.io/final_project_jc/", path)
    curl::curl_download(url, live, quiet = TRUE)
    if (!identical(digest::digest(file = live, algo = "sha256"),
                   digest::digest(file = artifact, algo = "sha256"))) {
      stop("Public page differs from the release artifact: ", url)
    }
  }
  for (page in pages) verify_page(page)
  message(length(pages), " public pages match the release artifacts for source ", source_commit, ".")
}
