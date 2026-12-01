library(dplyr, warn.conflicts = FALSE)
library(readr)
input <- "outputs/annual"
read_counts <- function(name) read_csv(file.path(input, paste0(name, ".csv.gz")), show_col_types = FALSE)
qa <- read_counts("monthly_qa") |> arrange(month)
manifest <- read_csv(file.path(input, "data_manifest.csv"), show_col_types = FALSE) |> arrange(month)
stopifnot(identical(qa$month, sprintf("2025-%02d", 1:12)), all(qa$raw == manifest$rows),
          sum(qa$raw) == 7001619, all(qa$raw == qa$eligible + qa$basic_excluded + qa$unknown_hour),
          all(qa$late_flag_disagreements == 0))
keys <- list(hourly_counts = c("month","hour"), airport_month_counts = c("origin_id","origin","month","hour"),
             route_carrier_month_counts = c("origin_id","dest_id","carrier","month","hour"),
             daily_period_counts = c("date","period"))
monthly <- lapply(names(keys), function(name) {
  x <- read_counts(name)
  stopifnot(!anyDuplicated(x[keys[[name]]]), all(x$n_late15 <= x$n_arrival_valid),
            all(x$n_arrival_valid <= x$n_eligible),
            all(x$n_cancelled + x$n_cancel_unknown <= x$n_eligible),
            all(x$n_diverted + x$n_divert_unknown <= x$n_eligible),
            all(x$n_severe + x$n_severe_unknown <= x$n_eligible),
            all(x$n_cancelled <= x$n_severe), all(x$n_diverted <= x$n_severe))
  if ("date" %in% names(x)) x$month <- format(x$date, "%Y-%m")
  x |> summarise(across(starts_with("n_"), sum), .by = month) |> arrange(month)
})
for (x in monthly) stopifnot(identical(x, monthly[[1]]), all(x$n_eligible == qa$eligible))
print(qa, width = Inf)
message("12 months reconciled across QA, source inventory and four count tables.")

# Spot-check the NYC case with the original BTS late indicator and clock times.
source("R/flights.R")
paths <- flight_files()
nyc_from_source <- lapply(6:8, function(m) {
  x <- read_month(paths[m], c("Origin","Dest","OriginAirportID","DestAirportID","FlightDate",
                             "CRSDepTime","ArrDelay","ArrDel15","Cancelled","Diverted"))
  x |> filter(Origin %in% c("JFK","LGA","EWR"), if_all(c(Dest, OriginAirportID, DestAirportID, FlightDate), ~ !is.na(.x)),
              as.numeric(Cancelled)==0, as.numeric(Diverted)==0, !is.na(ArrDelay)) |>
    mutate(time = as.integer(CRSDepTime)) |> filter(between(time,600,2159), time %% 100 < 60) |>
    mutate(origin = Origin, period = if_else(time < 1000, "morning", "later")) |>
    summarise(late = sum(as.numeric(ArrDel15)), valid = n(), .by=c(origin, period))
})
direct <- bind_rows(nyc_from_source) |>
  summarise(late = sum(late), valid = sum(valid), .by=c(origin, period)) |> arrange(origin, period)
from_tables <- read_counts("airport_month_counts") |>
  filter(origin %in% c("JFK","LGA","EWR"), month %in% sprintf("2025-%02d",6:8), between(hour,6,21)) |>
  mutate(period = departure_period(hour)) |>
  summarise(late = sum(n_late15), valid = sum(n_arrival_valid), .by=c(origin, period)) |> arrange(origin, period)
stopifnot(nrow(direct)==6, isTRUE(all.equal(direct, from_tables)))
message("All six NYC summer numerator/denominator pairs agree with the original ZIP files.")
