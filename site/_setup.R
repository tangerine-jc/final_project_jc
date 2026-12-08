library(dplyr, warn.conflicts = FALSE)
library(ggplot2)
library(tidyr)

site_dir <- normalizePath(".")

knitr::opts_chunk$set(echo = FALSE, message = FALSE, warning = FALSE, fig.width = 8,
                      fig.height = 4.6, dpi = 120, out.width = "100%", fig.align = "center")
if (!exists("departure_period", mode = "function")) source("../R/flights.R", local = TRUE)
if (!exists("input", inherits = FALSE)) {
  input <- Sys.getenv("FLIGHT_TABLES", unset = "../outputs/annual")
}
input <- normalizePath(input, mustWork = TRUE)
counts <- function(name) {
  readr::read_csv(file.path(input, paste0(name, ".csv.gz")), show_col_types = FALSE)
}
p <- function(n, d) 100 * n / ifelse(d > 0, d, NA_real_)
n_text <- function(x) format(x, big.mark = ",", scientific = FALSE, trim = TRUE)
rate_text <- function(x) sprintf("%.2f%%", x)
gap_text <- function(x) sub("^-", "−", sprintf("%.2f", x))
periods <- c("morning", "later")
period_labels <- c(morning = "Morning", later = "Later")
period_colors <- c(Morning = "#155e75", Later = "#a54829")
season_labels <- c("Winter", "Spring", "Summer", "Fall")

scope <- basename(input)
scope_label <- if (scope == "pilot") "February and August 2025 pilot" else "January–December 2025"
hourly <- counts("hourly_counts") |> mutate(period = departure_period(hour))
main <- hourly |>
  filter(period %in% periods) |>
  summarise(across(starts_with("n_"), sum), .by = period) |>
  arrange(match(period, periods)) |>
  mutate(late_rate = p(n_late15, n_arrival_valid), severe_rate = p(n_severe, n_eligible))
overall_gap <- main$late_rate[1] - main$late_rate[2]
day_windows <- hourly |>
  filter(between(hour, 6L, 21L)) |>
  mutate(window = cut(hour, breaks = c(6, 10, 16, 22), right = FALSE,
    labels = c("Morning, 06:00–09:59", "Midday, 10:00–15:59", "Evening, 16:00–21:59"))) |>
  summarise(late = sum(n_late15), valid = sum(n_arrival_valid), .by = window) |>
  arrange(window) |>
  mutate(rate = p(late, valid))

theme_set(theme_minimal(base_size = 13) +
  theme(panel.grid.minor = element_blank(), legend.position = "bottom"))
