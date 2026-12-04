source("R/flights.R")
source("R/weather.R")
library(data.table)

classification <- classify_weather(
  c("TSRASN BR", "-SN BR", "RA BR", "-DZ", NA, NA, NA, "HZ", "FZUP", "VCTS"),
  c(0.5, 0.5, 3, 10, 10, .75, NA, 5, NA, 10),
  c(37, 24, 48, 50, 36, 36, NA, 45, NA, 75),
  c(36, 23, NA, 48, 31, 27, NA, 44, NA, 70),
  c(TRUE, TRUE, TRUE, TRUE, TRUE, TRUE, FALSE, TRUE, TRUE, TRUE))
stopifnot(identical(classification[[1]], c("Thunderstorm","Freezing","Low Visibility","Rain",
  "Normal","Low Visibility", NA, NA, "Freezing","Thunderstorm")),
  identical(classification[[2]], c(TRUE, TRUE, FALSE, FALSE, TRUE, FALSE, NA, FALSE, TRUE, FALSE)))

observations <- data.table(observed_utc = as.POSIXct(c("2025-01-01 06:00", "2025-01-01 07:05"),
  format = "%Y-%m-%d %H:%M", tz = "UTC"), weather_category = c("Normal", "Rain"),
  potential_deicing = FALSE)
flights <- data.table(date = as.Date("2025-01-01"),
  time = c("0559", "0600", "0700", "0701", "0705"), hour = c(5L, 6L, 7L, 7L, 7L))
matched <- weather_match(flights, list(observations = observations, zone = "UTC"))
stopifnot(identical(matched$age_minutes, c(NA_real_, 0, 60, NA_real_, 0)),
          identical(matched$weather_category, c(NA,"Normal","Normal",NA,"Rain")))

out <- "outputs/weather"
coverage <- fread(file.path(out, "station_coverage.csv"))
rates <- fread(file.path(out, "period_rates.csv"))
risk <- fread(file.path(out, "risk_differences.csv"))
audit <- as.data.table(readr::read_csv(file.path(out, "match_counts.csv.gz"), show_col_types = FALSE))
stopifnot(nrow(coverage) == 21L, uniqueN(coverage$airport) == 21L,
          all(coverage$dates == 365L), nrow(rates) == 10L,
          all(rates$delay_rate == rates$n_late15 / rates$n_arrival_valid |
                abs(rates$delay_rate - rates$n_late15 / rates$n_arrival_valid) < 1e-12),
          all(abs(risk$risk_difference - (risk$morning - risk$later)) < 1e-12),
          all(abs(risk$relative_risk - risk$morning / risk$later) < 1e-12),
          sum(rates$n_eligible) == audit[period %in% c("morning", "later") &
            match_status == "Matched", sum(n_eligible)])
read_selected <- function(path, fields) {
  data <- readr::read_csv(path, col_select = all_of(fields), show_col_types = FALSE, num_threads = 2)
  stopifnot(nrow(readr::problems(data)) == 0L)
  as.data.table(data)
}
observations <- read_selected(file.path(out, "observations.csv.gz"),
  c("station","observed_utc","weather_category","potential_deicing","selected_for_matching"))
observations <- observations[selected_for_matching == TRUE]
stopifnot(!anyDuplicated(observations, by = c("station","observed_utc")))
fields <- c("bts_row","origin","scheduled_utc","observed_utc","age_minutes","match_status",
            "weather_category","potential_deicing")
for (m in 1:12) {
  flights <- read_selected(file.path(out, "linked_flights", sprintf("2025-%02d.csv.gz", m)), fields)
  stopifnot(!anyDuplicated(flights$bts_row), nrow(flights) == audit[month == m, sum(n_eligible)])
  matched <- flights$match_status == "Matched"
  age <- as.numeric(difftime(flights$scheduled_utc, flights$observed_utc, units = "mins"))
  stopifnot(identical(matched, !is.na(flights$observed_utc)),
    identical(age, flights$age_minutes), all(age[matched] >= 0 & age[matched] <= 60),
    sum(matched) == audit[month == m & match_status == "Matched", sum(n_eligible)])
  selected <- observations[flights, on = .(station = origin, observed_utc), which = TRUE]
  stopifnot(identical(!is.na(selected), matched),
    identical(observations$weather_category[selected], flights$weather_category),
    identical(observations$potential_deicing[selected], flights$potential_deicing))
}
message("Weather classification, rolling join edges, linked records, coverage and denominators verified.")
