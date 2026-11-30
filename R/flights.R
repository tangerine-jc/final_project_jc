library(dplyr, warn.conflicts = FALSE)
library(readr)

flight_files <- function() {
  paths <- list.files("data/bts/2025", pattern = "_2025_[0-9]+\\.zip$", full.names = TRUE)
  months <- as.integer(sub(".*_([0-9]+)\\.zip$", "\\1", paths))
  stopifnot(identical(sort(months), 1:12))
  paths[order(months)]
}

read_month <- function(path, fields) {
  members <- unzip(path, list = TRUE)$Name
  member <- members[grepl("\\.csv$", members, ignore.case = TRUE)]
  stopifnot(length(member) == 1L)
  scratch <- tempfile("bts-")
  dir.create(scratch)
  on.exit(unlink(scratch, recursive = TRUE))
  csv <- unzip(path, files = member, exdir = scratch)
  # Select named columns and preserve leading zeros in flight numbers and times.
  data <- read_csv(csv, col_select = all_of(fields), col_types = cols(.default = col_character()),
                   name_repair = "minimal", progress = FALSE, num_threads = 2)
  stopifnot(nrow(problems(data)) == 0L)
  data
}

scheduled_hour <- function(time) {
  value <- suppressWarnings(as.integer(time))
  valid <- !is.na(time) & grepl("^[0-9]{1,4}$", time) &
    value <= 2359 & value %% 100 < 60
  case_when(time == "2400" ~ 0L, valid ~ value %/% 100L, TRUE ~ NA_integer_)
}

departure_period <- function(hour, end = 9L) {
  case_when(is.na(hour) ~ "unknown", between(hour, 6L, end) ~ "morning",
            between(hour, end + 1L, 21L) ~ "later", TRUE ~ "overnight")
}

classify_outcomes <- function(cancel, divert, delay) {
  complete <- cancel == 0 & divert == 0 & !is.na(delay)
  late <- complete & delay >= 15
  severe <- cancel == 1 | divert == 1 | (complete & delay >= 60)
  # A completed flight with no delay value has an unknown disruption outcome.
  severe[!is.na(cancel) & cancel == 0 & !is.na(divert) & divert == 0 & is.na(delay)] <- NA
  tibble(n_eligible = 1L, n_arrival_valid = complete %in% TRUE,
         n_late15 = late %in% TRUE, n_cancelled = cancel %in% 1,
         n_diverted = divert %in% 1, n_severe = severe %in% TRUE,
         n_cancel_unknown = is.na(cancel), n_divert_unknown = is.na(divert),
         n_severe_unknown = is.na(severe))
}

count_by <- function(data, keys) {
  groups <- group_by(data, across(all_of(keys)))
  totals <- rowsum(as.matrix(select(data, starts_with("n_"))) * 1L, group_indices(groups))
  bind_cols(group_keys(groups), as_tibble(totals))
}

process_month <- function(path, m) {
  fields <- c("Year","Month","FlightDate","Reporting_Airline","Flight_Number_Reporting_Airline",
              "OriginAirportID","DestAirportID","Origin","Dest","CRSDepTime","ArrDelay",
              "ArrDel15","Cancelled","Diverted")
  x <- read_month(path, fields)
  date <- as.Date(x$FlightDate)
  month <- sprintf("2025-%02d", m)
  stopifnot(all(x$Year == "2025"), all(as.integer(x$Month) == m),
            all(is.na(date) | format(date, "%Y-%m") == month))
  cancel <- as.integer(x$Cancelled)
  divert <- as.integer(x$Diverted)
  stopifnot(all(na.omit(x$Cancelled) %in% c("0","1","0.00","1.00")),
            all(na.omit(x$Diverted) %in% c("0","1","0.00","1.00")))
  delay <- parse_double(x$ArrDelay)
  basic <- complete.cases(date, x$OriginAirportID, x$DestAirportID, x$Origin, x$Dest)
  hour <- scheduled_hour(x$CRSDepTime)
  data <- bind_cols(tibble(month, date, hour, period = departure_period(hour),
                   origin_id = x$OriginAirportID, dest_id = x$DestAirportID, origin = x$Origin,
                   carrier = x$Reporting_Airline), classify_outcomes(cancel, divert, delay))
  discrepancy <- data$n_arrival_valid & !is.na(x$ArrDel15) &
    (data$n_late15 != as.numeric(x$ArrDel15))
  business_key <- x[c("FlightDate","Reporting_Airline","Flight_Number_Reporting_Airline",
                       "OriginAirportID","DestAirportID","CRSDepTime")]
  qa <- tibble(month, raw = nrow(x), basic_excluded = sum(!basic),
               unknown_hour = sum(basic & is.na(hour)), eligible = sum(basic & !is.na(hour)),
               duplicate_key_extra = sum(duplicated(business_key)),
               repeated_selected_row_extra = sum(duplicated(x)),
               missing_carrier = sum(basic & is.na(x$Reporting_Airline)),
               late_flag_disagreements = sum(discrepancy))
  eligible <- data[basic & !is.na(hour), ]
  stopifnot(qa$raw == qa$basic_excluded + qa$unknown_hour + qa$eligible,
            qa$late_flag_disagreements == 0)
  list(monthly_qa = qa, hourly_counts = count_by(eligible, c("month","hour")),
       route_carrier_month_counts = count_by(eligible, c("origin_id","dest_id","carrier","month","hour")),
       airport_month_counts = count_by(eligible, c("origin_id","origin","month","hour")),
       daily_period_counts = count_by(eligible, c("date","period")))
}
