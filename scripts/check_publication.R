args <- commandArgs(trailingOnly = TRUE)
stopifnot(length(args) == 0L || (length(args) == 1L && args %in% c("--built", "--published")))
expected_pages <- paste0(c("airports", "climate", "disruptions", "index", "methods",
                           "overall", "report", "routes", "weather"), ".html")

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

if (identical(args, "--built")) {
  root <- "preview/annual"
  files <- list.files(root, pattern = "^[a-z]+[.]html$")
  stopifnot(identical(files, expected_pages))
  pages <- setNames(lapply(file.path(root, files), xml2::read_html), files)
  all_ids <- lapply(pages, function(page) xml2::xml_attr(xml2::xml_find_all(page, "//*[@id]"), "id"))
  validate_links <- function(name) {
    references <- xml2::xml_find_all(pages[[name]],
      "//a/@href | //img/@src | //script/@src | //link/@href")
    links <- unique(xml2::xml_text(references))
    local <- links[!grepl("^[[:alpha:]][[:alnum:]+.-]*:|^//", links)]
    for (link in local) {
      parts <- strsplit(link, "#", fixed = TRUE)[[1]]
      path <- sub("[?].*$", "", parts[1])
      page <- if (nzchar(path)) utils::URLdecode(path) else name
      anchor <- if (length(parts) > 1L) utils::URLdecode(parts[2]) else ""
      if (startsWith(page, "/") || !file.exists(file.path(root, page))) {
        stop(name, ": broken relative URL ", link)
      }
      if (nzchar(anchor) && page %in% names(all_ids) && !anchor %in% all_ids[[page]]) {
        stop(name, ": missing anchor ", link)
      }
    }
  }
  invisible(lapply(names(pages), validate_links))
  text <- function(page) xml2::xml_text(xml2::xml_find_first(pages[[page]], "//main"), trim = TRUE)
  contains <- function(page, values) {
    plain <- gsub("[[:space:]]+", " ", text(page))
    for (value in values) if (!grepl(value, plain, fixed = TRUE)) stop(page, ": missing ", value)
  }
  contains("index.html", c("13.15%", "26.37%", "13.22 percentage points", "14.35%", "27.74%", "−14.50 pp",
                           "6,938 observed directional routes"))
  contains("report.html", c("13.15%", "26.37%", "−13.22 pp", "−14.50 pp", "14.35%", "27.74%",
                            "933", "Morning compared with midday and evening", "Four-group denominators"))
  for (page in c("report.html", "weather.html")) {
    contains(page, c("consecutive 14-day blocks ([-0.60, +6.96] pp)", "Four-group denominators"))
  }
  wanted <- c("summary", "data-and-study-definitions", "national-and-monthly-patterns",
              "comparable-routes-carriers-and-months", "airports-and-seasons",
              "cancellations-diversions-and-delays-in-the-scheduled-flight-sample",
              "weather-at-scheduled-departure", "discussion", "team-contributions-and-reproducibility")
  stopifnot(all(wanted %in% all_ids[["report.html"]]),
            "route-map-data" %in% all_ids[["methods.html"]],
            all(c("flight-question", "explore-routes", "route-detail") %in% all_ids[["index.html"]]))

  required_assets <- c("style.css", "assets/flight-globe.js", "assets/route-overview.png",
                       "assets/globe-scene.mjs", "assets/route-data.json",
                       "assets/vendor/three.core-0.183.0.min.mjs",
                       paste0("assets/watched-earth/", c("shaders.mjs", "Watched-MIT.txt",
                                "earth-day-4k.webp", "earth-night-2k.webp",
                                "earth-clouds-2k.webp", "earth-data-4k.webp")),
                       "assets/airports-2025.csv", "assets/airports-sources.csv",
                       "assets/fonts/barlow-condensed-600.woff2", "assets/fonts/source-sans-3.woff2")
  stopifnot(all(file.exists(file.path(root, required_assets))))
  check_hashes(file.path(root, "assets/vendor/globe.gl-2.45.1.min.js"),
               "7c033e295fdd9c32e842fd68849996d13c43cb8e8f6f4b455abf9f3489103027")
  check_hashes(file.path(root, "assets/vendor/three.core-0.183.0.min.mjs"),
               "c5f69a04c70de8c95152040c286a3c8a0489603b019dfd61b34c451e3371c4fd")
  payload <- jsonlite::fromJSON(file.path(root, "assets", "route-data.json"))
  airport <- payload$airports
  jfk <- airport$id[airport$code == "JFK"]
  lax <- airport$id[airport$code == "LAX"]
  route <- payload$routes[[as.character(jfk)]]
  row <- route[route[, 1] == lax, , drop = FALSE]
  counts <- readr::read_csv("outputs/annual/route_carrier_month_counts.csv.gz", show_col_types = FALSE)
  jfk_lax <- counts[counts$origin_id == jfk & counts$dest_id == lax, ]
  morning <- jfk_lax$hour %in% 6:9
  later <- jfk_lax$hour %in% 10:21
  expected <- c(lax, sum(jfk_lax$n_eligible),
                sum(jfk_lax$n_arrival_valid[morning]), sum(jfk_lax$n_late15[morning]),
                sum(jfk_lax$n_arrival_valid[later]), sum(jfk_lax$n_late15[later]), 1)
  route_ids <- function(x) x[, 1]
  stopifnot(nrow(row) == 1L, identical(unname(as.numeric(row)), expected),
            length(unique(c(counts$origin_id, counts$dest_id))) == nrow(airport),
            !anyDuplicated(airport$id), !anyDuplicated(airport$code),
            setequal(airport$id, c(as.numeric(names(payload$routes)), unlist(lapply(payload$routes, route_ids)))),
            sum(vapply(payload$routes, nrow, integer(1))) == nrow(unique(counts[, c("origin_id", "dest_id")])),
            sum(vapply(payload$routes, function(x) sum(x[, 2]), numeric(1))) == sum(counts$n_eligible),
            all(is.finite(airport$lat) & abs(airport$lat) <= 90),
            all(is.finite(airport$lng) & abs(airport$lng) <= 180))
  message("Nine pages, local links, report anchors and headline numbers verified.")
  message("JFK to LAX agrees with the source: ", expected[4], "/", expected[3], " morning, ",
          expected[6], "/", expected[5], " later; ", expected[2], " scheduled.")
  message(nrow(airport), " exported airport IDs; ", sum(vapply(payload$routes, nrow, integer(1))),
          " published directional pairs reconcile to the source counts.")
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
  paths <- git(c("ls-tree", "-r", "--name-only", publication))
  pages <- paths[grepl("^[a-z]+[.]html$", paths)]
  stopifnot(setequal(pages, expected_pages))
  assets <- paths[grepl("^assets/|^style[.]css$", paths)]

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
  stopifnot(!any(grepl("[[:space:]]", assets)))
  for (path in c(pages, assets)) verify_page(path)
  message(length(pages), " public pages and ", length(assets),
          " assets match the release artifacts for source ", source_commit, ".")
}
