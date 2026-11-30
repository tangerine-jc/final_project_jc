source("R/flights.R")
# Fixed expected classifications, including boundary and malformed values.
times <- c("559","0600","0959","1000","2159","2200","2400","0000","0001","1260","2500","-1","9x",NA)
stopifnot(identical(departure_period(scheduled_hour(times)),
  c("overnight","morning","morning","later","later","overnight","overnight","overnight","overnight",rep("unknown",5))))
cancel <- c(0,0,0,0,0,1,0,0,NA,0,1,1)
divert <- c(0,0,0,0,0,0,1,0,0,NA,NA,1)
delay <- c(-10,14,15,59,60,NA,NA,NA,NA,NA,NA,NA)
check <- classify_outcomes(cancel, divert, delay)
stopifnot(identical(check$n_arrival_valid, seq_along(delay) <= 5),
          identical(which(check$n_late15), 3:5),
          identical(which(check$n_severe), c(5L,6L,7L,11L,12L)),
          identical(which(check$n_severe_unknown), 8:10))
load_table <- function(name) read_csv(file.path("outputs/pilot", paste0(name, ".csv.gz")),
   col_types = cols(.default = col_guess(), month = col_character()), show_col_types = FALSE)
qa <- load_table("monthly_qa")
stopifnot(identical(qa$raw[match(c("2025-08","2025-02"),qa$month)], c(602378,504884)),
          all(qa$late_flag_disagreements == 0), all(qa$duplicate_key_extra == 0))
tables <- lapply(c("hourly_counts","route_carrier_month_counts","airport_month_counts","daily_period_counts"),
                 function(name) read_csv(file.path("outputs/pilot", paste0(name,".csv.gz")), show_col_types = FALSE))
totals <- lapply(tables, function(x) {
  stopifnot(all(x$n_late15 <= x$n_arrival_valid), all(x$n_arrival_valid <= x$n_eligible))
  if ("date" %in% names(x)) x$month <- format(x$date, "%Y-%m")
  x |> summarise(across(starts_with("n_"), sum), .by = month) |> arrange(month)
})
stopifnot(all(vapply(totals, function(x) isTRUE(all.equal(totals[[1]],x)), logical(1))))
stopifnot(identical(totals[[1]]$n_eligible,qa$eligible[match(totals[[1]]$month,qa$month)]))
message("26 boundary/outcome examples and all four monthly count reconciliations passed.")

# Re-read each source independently of process_month and verify the exact source rows.
examples <- read_csv("qa/pilot_examples.csv", show_col_types = FALSE)
for (m in c(2,8)) {
  raw <- read_month(flight_files()[m], c("Origin","Dest","Reporting_Airline","CRSDepTime",
                                        "Cancelled","Diverted","ArrDelay","ArrDel15"))
  e <- filter(examples, month == m)
  selected <- raw[e$source_row, ]
  cancel <- as.numeric(selected$Cancelled)
  divert <- as.numeric(selected$Diverted)
  delay <- as.numeric(selected$ArrDelay)
  truth <- classify_outcomes(cancel,divert,delay)
  stopifnot(identical(as.numeric(selected$CRSDepTime),e$hhmm), identical(delay,e$delay),
            identical(cancel,e$cancel), identical(divert,e$divert),
            all(departure_period(scheduled_hour(selected$CRSDepTime)) == e$period),
            all(truth$n_arrival_valid == e$arrival_valid), all(truth$n_late15 == e$late15),
            all(truth$n_severe == e$severe))
  # Direct ranges and the supplied BTS ArrDel15 indicator give independent totals.
  hhmm <- as.integer(raw$CRSDepTime)
  scheduled <- list(morning = hhmm >= 600 & hhmm < 1000, later = hhmm >= 1000 & hhmm < 2200)
  completed <- as.numeric(raw$Cancelled) == 0 & as.numeric(raw$Diverted) == 0 & !is.na(raw$ArrDelay)
  late <- as.numeric(raw$ArrDel15) == 1
  for (level in c("airport","route")) {
    month_key <- sprintf("2025-%02d",m)
    raw_keep <- raw$Origin == "JFK"
    if (level == "airport") {
      cells <- filter(tables[[3]], month == month_key, origin == "JFK")
    } else {
      raw_keep <- raw_keep & raw$Dest == "LAX" & raw$Reporting_Airline == "AA"
      cells <- filter(tables[[2]], month == month_key, origin_id == 12478,
                      dest_id == 12892, carrier == "AA")
    }
    for (period_name in names(scheduled)) {
      include <- raw_keep & scheduled[[period_name]]
      aggregate <- cells[departure_period(cells$hour) == period_name,]
      stopifnot(sum(include) > 0, sum(include) == sum(aggregate$n_eligible),
                sum(include & completed) == sum(aggregate$n_arrival_valid),
                sum(include & completed & late, na.rm = TRUE) == sum(aggregate$n_late15))
    }
  }
}
message(nrow(examples)," source examples plus JFK and JFK–LAX (AA) count checks passed.")
