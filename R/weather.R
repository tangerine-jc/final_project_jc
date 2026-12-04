weather_levels <- c("Normal", "Rain", "Freezing", "Thunderstorm", "Low Visibility")

fetch_weather_file <- function(url, path) {
  if (file.exists(path)) return(invisible(path))
  temporary <- tempfile(tmpdir = dirname(path))
  on.exit(unlink(temporary))
  handle <- curl::new_handle(connecttimeout = 20, timeout = 120)
  ca_bundle <- Sys.getenv("CURL_CA_BUNDLE")
  if (nzchar(ca_bundle)) curl::handle_setopt(handle, cainfo = ca_bundle)
  for (attempt in 1:3) {
    result <- try(curl::curl_download(url, temporary, quiet = TRUE,
      handle = handle), silent = TRUE)
    if (!inherits(result, "try-error")) {
      stopifnot(file.rename(temporary, path))
      return(invisible(path))
    }
    if (attempt < 3) Sys.sleep(2^attempt)
  }
  stop("Download failed for ", url, "\n", as.character(result))
}

load_weather <- function(airport, network, cache) {
  for (candidate in strsplit(network, "/")[[1]]) {
    # Only one of the candidate networks needs to list the station.
    path <- file.path(cache, paste0(candidate, "_ASOS.geojson"))
    stations <- tryCatch({
      fetch_weather_file(paste0("https://mesonet.agron.iastate.edu/geojson/network/",
                                 candidate, "_ASOS.geojson"), path)
      jsonlite::fromJSON(path, simplifyVector = FALSE)$features
    }, error = function(e) {
      if (!grepl("404", conditionMessage(e), fixed = TRUE)) stop(e)
      list()
    })
    station_info <- Filter(function(station) identical(station$id, airport), stations)
    if (length(station_info)) break
  }
  stopifnot(length(station_info) == 1L)
  info <- station_info[[1]]$properties
  coords <- unlist(station_info[[1]]$geometry$coordinates)
  stopifnot(info$country == "US", info$tzname %in% OlsonNames(),
            info$archive_begin <= "2025-01-01",
            is.null(info$archive_end) || info$archive_end >= "2026-01-01")
  endpoint <- "https://mesonet.agron.iastate.edu/cgi-bin/request/asos.py?"
  url <- paste0(endpoint, "station=", airport,
    "&data=tmpf&data=dwpf&data=vsby&data=sknt&data=p01i&data=wxcodes&data=metar",
    "&year1=2024&month1=12&day1=31&year2=2026&month2=1&day2=3&tz=Etc%2FUTC",
    "&format=onlycomma&latlon=yes&missing=M&trace=T&report_type=3&report_type=4")
  path <- file.path(cache, paste0(airport, "-2025.csv"))
  fetch_weather_file(url, path)
  x <- fread(path, na.strings = c("M", ""), colClasses = list(character = c("valid", "p01i")))
  stopifnot(identical(names(x), c("station","valid","lon","lat","tmpf","dwpf","vsby","sknt",
                                "p01i","wxcodes","metar")),
            nrow(x) > 0L, all(x$station == airport),
            all(abs(x$lon - coords[1]) < .02), all(abs(x$lat - coords[2]) < .02))
  icao <- grepl(paste0("^((METAR|SPECI|COR) +)*K?", airport, " +[0-9]{6}Z"),
                 coalesce(x$metar, ""))
  stopifnot(any(icao), all(icao | is.na(x$metar)))
  x[, observed_utc := as.POSIXct(valid, tz = "UTC", format = "%Y-%m-%d %H:%M")]
  stopifnot(!anyNA(x$observed_utc))
  x[, precipitation_trace := p01i %in% "T"]
  x[, precipitation_in := as.numeric(ifelse(precipitation_trace, "0", p01i))]
  stopifnot(all(is.na(x$p01i) == is.na(x$precipitation_in)))
  x[, weather_codes_used := wxcodes]
  # A blank structured code usually means no present weather. Consult the
  # original report body before treating it that way. Remarks are excluded.
  missing_code <- is.na(x$wxcodes) & icao
  if (any(missing_code)) {
    body <- sub(" RMK.*$", "", x$metar[missing_code])
    token <- paste0("(?<!\\S)(?:VCTS|TS|VCSH|NSW|(?:[+-]|VC)?(?:MI|PR|BC|DR|BL|SH|TS|FZ)?",
      "(?:DZ|RA|SN|SG|IC|PL|GR|GS|UP|BR|FG|FU|VA|DU|SA|HZ|PY|PO|SQ|FC|SS|DS)+)(?!\\S)")
    recovered <- vapply(regmatches(body, gregexpr(token, body, perl = TRUE)),
                         paste, character(1), collapse = " ")
    x[missing_code, weather_codes_used := na_if(recovered, "")]
  }
  x[, c("weather_category", "potential_deicing") :=
      classify_weather(weather_codes_used, vsby, tmpf, dwpf, icao)]
  # IEM may return multiple reports in one minute. Prefer a classifiable
  # corrected report, then the most complete report, then stable source order.
  x[, fields_present := rowSums(!is.na(.SD)),
    .SDcols = c("tmpf","dwpf","vsby","sknt","p01i","wxcodes","metar")]
  x[, corrected := grepl("(^| )COR( |$)", sub(" RMK.*$", "", metar))]
  setorder(x, observed_utc, -corrected, -fields_present)
  core <- x[format(observed_utc, "%Y", tz = info$tzname) == "2025"]
  x[, report_row := .I]
  available <- x[!is.na(weather_category)]
  available <- available[!duplicated(observed_utc)]
  stopifnot(nrow(available) > 0L)
  x[, selected_for_matching := report_row %in% available$report_row]
  coverage <- core[, .(reports = .N, dates = uniqueN(format(observed_utc, "%Y-%m-%d",
    tz = info$tzname)), first_utc = min(observed_utc), last_utc = max(observed_utc),
    duplicate_minutes = sum(duplicated(observed_utc)), missing_temperature = sum(is.na(tmpf)),
    missing_dew_point = sum(is.na(dwpf)), missing_visibility = sum(is.na(vsby)),
    missing_wind = sum(is.na(sknt)), missing_precipitation = sum(is.na(p01i)),
    blank_weather_codes = sum(is.na(wxcodes)),
    codes_recovered_from_metar = sum(is.na(wxcodes) & !is.na(weather_codes_used)),
    missing_metar = sum(is.na(metar)),
    unclassified = sum(is.na(weather_category)), deicing_unknown = sum(is.na(potential_deicing)),
    longest_valid_gap_minutes = max(diff(as.numeric(sort(unique(observed_utc[!is.na(weather_category)]))))) / 60)]
  coverage[, `:=`(airport = airport, station = info$sname, icao = paste0("K", airport),
                   network = info$network, timezone = info$tzname, longitude = coords[1],
                   latitude = coords[2], source_url = url, sha256 = digest::digest(file = path, algo = "sha256"))]
  x[, c("valid", "fields_present", "corrected", "report_row") := NULL]
  list(observations = available, cleaned = x, coverage = coverage, zone = info$tzname)
}

classify_weather <- function(code, visibility, temperature, dew_point, has_report) {
  code <- toupper(coalesce(code, ""))
  freezing <- grepl("FZ(RA|DZ|UP)|SN|SG|PL|IC|GR|GS", code)
  thunder <- grepl("TS", code)
  rain <- grepl("RA|DZ", code)
  low <- grepl("FG|BR", code) | (!is.na(visibility) & visibility < 1)
  category <- case_when(thunder ~ "Thunderstorm", freezing ~ "Freezing", low ~ "Low Visibility",
    rain ~ "Rain", has_report & !is.na(visibility) & code %in% c("", "NSW") ~ "Normal",
    TRUE ~ NA_character_)
  # 3 C or colder with a dew-point spread at most 3 C, or reported
  # frozen/freezing precipitation, regardless of the reported temperature.
  deicing <- case_when(freezing ~ TRUE, !has_report ~ NA,
    !is.na(temperature) & temperature > 37.4 ~ FALSE,
    !is.na(temperature) & !is.na(dew_point) ~ temperature - dew_point <= 5.4,
    TRUE ~ NA)
  list(category, deicing)
}

scheduled_utc <- function(date, time, hour, zone) {
  hhmm <- as.integer(time)
  local <- sprintf("%s %02d:%02d", date + as.integer(hhmm == 2400L), hour, hhmm %% 100L)
  clock::date_time_parse(local, zone = zone, format = "%Y-%m-%d %H:%M",
                         nonexistent = "NA", ambiguous = "NA")
}

weather_match <- function(flights, weather, validate = FALSE) {
  flights[, scheduled_utc := scheduled_utc(date, time, hour, weather$zone)]
  obs <- weather$observations
  index <- obs[flights, on = .(observed_utc = scheduled_utc), roll = 3600, which = TRUE]
  age <- as.numeric(difftime(flights$scheduled_utc, obs$observed_utc[index], units = "mins"))
  stopifnot(length(index) == nrow(flights), all(is.na(age) | (age >= 0 & age <= 60)),
            identical(is.na(index), is.na(age)))
  if (validate) {
    scheduled <- as.numeric(flights$scheduled_utc)
    observed <- as.numeric(obs$observed_utc)
    expected <- rep(NA_integer_, length(scheduled))
    valid <- !is.na(scheduled)
    before <- findInterval(scheduled[valid], observed)
    in_window <- before > 0L & scheduled[valid] - observed[pmax(before, 1L)] <= 3600
    expected[valid] <- ifelse(in_window, before, NA_integer_)
    stopifnot(identical(index, expected), mean(!is.na(index)) >= .95)
  }
  flights[, `:=`(weather_category = obs$weather_category[index],
    potential_deicing = obs$potential_deicing[index], observed_utc = obs$observed_utc[index],
    age_minutes = age,
    match_status = fcase(is.na(scheduled_utc), "DST ambiguous or nonexistent",
                         is.na(index), "No valid report within 60 min", default = "Matched"))]
  flights
}
