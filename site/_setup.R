library(dplyr, warn.conflicts = FALSE)
library(ggplot2)
library(tidyr)
knitr::opts_chunk$set(echo = FALSE, message = FALSE, warning = FALSE, fig.width = 8, fig.height = 4.6,
                      dpi = 120, out.width = "100%", fig.align = "center")
if (!exists("departure_period", mode = "function")) source("../R/flights.R", local = TRUE)
input <- Sys.getenv("FLIGHT_TABLES", unset = "../outputs/pilot")
counts <- function(name) readr::read_csv(file.path(input,paste0(name,".csv.gz")),show_col_types = FALSE)
scope <- basename(input)
hourly <- counts("hourly_counts") |> mutate(period = departure_period(hour))
totals <- hourly |> summarise(across(starts_with("n_"),sum), .by = period)
main <- totals |> filter(period %in% c("morning","later")) |> arrange(desc(period))
p <- function(n,d) ifelse(d > 0, 100*n/d, NA_real_)
overall_gap <- with(main,p(n_late15[period=="morning"],n_arrival_valid[period=="morning"]) -
  p(n_late15[period=="later"],n_arrival_valid[period=="later"]))
theme_set(theme_minimal(base_size = 13) + theme(panel.grid.minor = element_blank()))
scope_label <- if (scope == "pilot") "February and August 2025 pilot" else "January–December 2025"
