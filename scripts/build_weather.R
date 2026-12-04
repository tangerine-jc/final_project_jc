source("R/flights.R")
source("R/weather.R")
library(data.table)
setDTthreads(2L)

args <- commandArgs(trailingOnly = TRUE)
stopifnot(length(args) == 0L || identical(args, "jfk"))
jfk_only <- length(args) == 1L
cache <- "data/weather_cache"
destination <- if (jfk_only) "outputs/weather_jfk" else "outputs/weather"
dir.create(cache, recursive = TRUE, showWarnings = FALSE)
stage <- tempfile("weather-", tmpdir = "outputs")
dir.create(stage)

get_flight_files <- function() {
  manifest <- fread("outputs/annual/data_manifest.csv")
  setorder(manifest, month)
  stopifnot(identical(manifest$month, 1:12))
  paths <- file.path("data/bts/2025", manifest$file)
  dir.create(dirname(paths[1]), recursive = TRUE, showWarnings = FALSE)
  for (i in seq_along(paths)) {
    fetch_weather_file(manifest$source_url[i], paths[i])
    stopifnot(identical(digest::digest(file = paths[i], algo = "sha256"), manifest$sha256[i]))
  }
  list(paths = flight_files(), manifest = manifest)
}

read_flights <- function(path, m, airport_codes, expected_rows) {
  x <- read_month(path, c("FlightDate","Origin","Dest","OriginAirportID","DestAirportID",
    "Reporting_Airline","CRSDepTime","Cancelled","Diverted","ArrDelay","ArrDel15"))
  stopifnot(nrow(x) == expected_rows,
            all(is.na(x$FlightDate) | substr(x$FlightDate, 1, 7) == sprintf("2025-%02d", m)))
  source_rows <- which(x$Origin %in% airport_codes)
  x <- x[source_rows, ]
  day <- as.Date(x$FlightDate)
  hour <- scheduled_hour(x$CRSDepTime)
  basic <- complete.cases(day, x$Origin, x$Dest, x$OriginAirportID, x$DestAirportID)
  valid <- basic & !is.na(hour)
  outcomes <- classify_outcomes(as.integer(x$Cancelled), as.integer(x$Diverted),
                                parse_double(x$ArrDelay))
  stopifnot(all(na.omit(x$Cancelled) %in% c("0","1","0.00","1.00")),
            all(na.omit(x$Diverted) %in% c("0","1","0.00","1.00")),
            !any(outcomes$n_arrival_valid & !is.na(x$ArrDel15) &
                   outcomes$n_late15 != as.numeric(x$ArrDel15)))
  exclusions <- data.table(origin = x$Origin, month = m, basic, valid)[,
    .(raw = .N, invalid_basic = sum(!basic), invalid_time = sum(basic & !valid),
      eligible = sum(valid)), by = .(origin, month)]
  flights <- as.data.table(bind_cols(tibble(bts_row = source_rows, date = day, month = m, hour,
    period = departure_period(hour), origin = x$Origin, origin_id = x$OriginAirportID,
    dest_id = x$DestAirportID, carrier = x$Reporting_Airline, time = x$CRSDepTime), outcomes))
  list(flights = flights[valid], exclusions = exclusions)
}

sum_outcomes <- function(x, keys) {
  x[, lapply(.SD, sum), by = keys, .SDcols = patterns("^n_")]
}

collect_matches <- function(flights, weather, validate = FALSE) {
  matches <- rbindlist(lapply(names(weather), function(airport) {
    weather_match(flights[origin == airport], weather[[airport]], validate)
  }))
  stopifnot(nrow(matches) == nrow(flights))
  matches
}

run <- function() {
  on.exit(unlink(stage, recursive = TRUE))
  inventory <- get_flight_files()
  ranking <- fread("outputs/annual/airport_ranking.csv")[study_airport == TRUE, Origin]
  networks <- c(ORD = "IL", DEN = "CO", DFW = "TX", ATL = "GA", PHX = "AZ", CLT = "NC",
    LAX = "CA", LAS = "NV", SEA = "WA", MCO = "FL", SFO = "CA", BOS = "MA", DCA = "VA/DC",
    LGA = "NY", DTW = "MI", EWR = "NJ", IAH = "TX", SLC = "UT", MSP = "MN", MIA = "FL", JFK = "NY")
  stopifnot(length(ranking) == 21L, setequal(ranking, names(networks)))

  message("Downloading and validating JFK before expanding")
  jfk <- list(JFK = load_weather("JFK", networks[["JFK"]], cache))
  test <- function(date, time) {
    as.numeric(scheduled_utc(as.Date(date), time, scheduled_hour(time), jfk$JFK$zone))
  }
  stopifnot(identical(test(c("2025-01-01","2025-06-01","2025-12-31","2025-03-09","2025-11-02"),
                            c("0600","0600","2400","0230","0130")),
    as.numeric(as.POSIXct(c("2025-01-01 11:00","2025-06-01 10:00","2026-01-01 05:00", NA, NA),
                         tz = "UTC", format = "%Y-%m-%d %H:%M"))))
  pilot <- lapply(c(1L, 3L, 7L, 11L, 12L), function(m) {
    f <- read_flights(inventory$paths[m], m, "JFK", inventory$manifest$rows[m])
    sum_outcomes(collect_matches(f$flights, jfk, validate = TRUE),
                 c("month","origin","period","match_status"))
  })
  fwrite(rbindlist(pilot), file.path(stage, "jfk_validation.csv"))
  message("JFK rolling join agrees with independent lookup across five months")
  weather <- jfk
  if (!jfk_only) {
    for (airport in setdiff(ranking, "JFK")) {
      message("Downloading and verifying ", airport)
      weather[[airport]] <- load_weather(airport, networks[[airport]], cache)
    }
  }
  coverage <- rbindlist(lapply(weather, "[[", "coverage"))
  fwrite(coverage, file.path(stage, "station_coverage.csv"))
  fwrite(rbindlist(lapply(weather, "[[", "cleaned")), file.path(stage, "observations.csv.gz"))
  baseline <- as.data.table(read_csv("outputs/annual/airport_month_counts.csv.gz",
    show_col_types = FALSE, col_types = cols(.default = col_integer(),
      origin = col_character(), month = col_character())))[origin %in% names(weather)]
  baseline[, month := as.integer(substring(month, 6L))]
  keys <- c("origin","month","hour")
  measured <- c("n_eligible","n_arrival_valid","n_late15","n_cancelled","n_diverted","n_severe",
                "n_cancel_unknown","n_divert_unknown","n_severe_unknown")
  linked_dir <- file.path(stage, "linked_flights")
  dir.create(linked_dir)
  batches <- lapply(1:12, function(m) {
    message("Joining flights for 2025-", sprintf("%02d", m))
    f <- read_flights(inventory$paths[m], m, names(weather), inventory$manifest$rows[m])
    joined <- collect_matches(f$flights, weather, validate = jfk_only)
    stopifnot(sum(f$exclusions$eligible) == nrow(joined),
              all(f$exclusions$raw == f$exclusions$invalid_basic + f$exclusions$invalid_time +
                    f$exclusions$eligible))
    observed <- sum_outcomes(joined, keys)
    expected <- sum_outcomes(baseline[month == m], keys)
    setorderv(observed, keys)
    setorderv(expected, keys)
    keys_check <- all.equal(as.data.frame(observed[, ..keys]), as.data.frame(expected[, ..keys]))
    counts_check <- all.equal(as.data.frame(observed[, ..measured]), as.data.frame(expected[, ..measured]))
    if (!isTRUE(keys_check) || !isTRUE(counts_check)) {
      stop("Reconciliation failed for month ", m, ": ", paste(c(keys_check, counts_check), collapse = "; "))
    }
    stopifnot(!anyDuplicated(joined$bts_row))
    setorder(joined, bts_row)
    fwrite(joined, file.path(linked_dir, sprintf("2025-%02d.csv.gz", m)))
    classified <- joined[match_status == "Matched" & period %in% c("morning","later")]
    stopifnot(!anyNA(classified$weather_category))
    list(weather_period_counts = sum_outcomes(classified,
           c("date","origin","period","weather_category","potential_deicing")),
         match_counts = sum_outcomes(joined, c("origin","month","period","match_status")),
         match_age = joined[!is.na(age_minutes), .(flights = .N), by = .(origin, age_minutes)],
         flight_exclusions = f$exclusions,
         model_counts = classified[n_arrival_valid == TRUE & !is.na(carrier),
           .(n_arrival_valid = .N, n_late15 = sum(n_late15)),
           by = .(date, origin_id, dest_id, carrier, month, period, weather_category)])
  })
  for (name in names(batches[[1]])) {
    fwrite(rbindlist(lapply(batches, "[[", name)), file.path(stage, paste0(name, ".csv.gz")))
  }
  backup <- tempfile("weather-previous-", tmpdir = "outputs")
  if (dir.exists(destination)) stopifnot(file.rename(destination, backup))
  if (!file.rename(stage, destination)) {
    if (dir.exists(backup)) file.rename(backup, destination)
    stop("Could not install generated weather tables")
  }
  unlink(backup, recursive = TRUE)
}
run()
