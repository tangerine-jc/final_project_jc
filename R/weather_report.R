library(dplyr, warn.conflicts = FALSE)
library(ggplot2)
library(tidyr)

weather_table <- function(name) {
  readr::read_csv(file.path("../outputs/weather", name), show_col_types = FALSE)
}
source("../R/weather.R", local = TRUE)
ordered_weather <- function(x) factor(x, levels = weather_levels)
ordered_period <- function(x) factor(x, levels = c("morning","later"), labels = c("Morning","Later"))
number <- function(x) format(x, big.mark = ",", scientific = FALSE, trim = TRUE)
percent <- function(x) scales::percent(x, accuracy = .01)
points <- function(x) sprintf("%+.2f", 100 * x)
interval_text <- function(low, high) sprintf("[%s, %s]", points(low), points(high))
table_html <- function(x, caption) knitr::kable(x, caption = caption, format = "html")
theme_set(theme_minimal(base_size = 13) +
  theme(panel.grid.minor = element_blank(), legend.position = "top", plot.title.position = "plot"))
palette_period <- c(Morning = "#155e75", Later = "#a54829")

coverage <- weather_table("station_coverage.csv")
ages <- weather_table("match_age.csv.gz")
matches <- weather_table("match_counts.csv.gz")
exclusions <- weather_table("flight_exclusions.csv.gz")
rates <- weather_table("period_rates.csv") |>
  mutate(weather_category = ordered_weather(weather_category), period = ordered_period(period)) |>
  arrange(weather_category, period)
gaps <- weather_table("risk_differences.csv") |>
  mutate(weather_category = ordered_weather(weather_category)) |> arrange(weather_category)
adjusted <- weather_table("adjusted.csv") |>
  mutate(weather_category = ordered_weather(weather_category)) |> arrange(weather_category)
model_summary <- weather_table("model_summary.csv")
airport_rates <- weather_table("airport_rates.csv")
winter_rates <- weather_table("winter_rates.csv") |>
  mutate(period = ordered_period(period))
n_matched <- sum(matches$n_eligible[matches$match_status == "Matched"])
primary <- matches |> filter(period %in% c("morning","later"))
audit <- primary |> mutate(status = if_else(match_status == "Matched", "Matched", "Unmatched")) |>
  summarise(across(starts_with("n_"), sum), .by = c(period, status)) |>
  mutate(period = ordered_period(period)) |> arrange(period, status)
airport_audit <- matches |>
  summarise(scheduled = sum(n_eligible), matched = sum(n_eligible[match_status == "Matched"]),
            .by = origin) |> mutate(rate = matched / scheduled) |> arrange(rate)
lag_table <- ages |> summarise(flights = sum(flights), .by = age_minutes) |> arrange(age_minutes) |>
  mutate(cumulative = cumsum(flights) / sum(flights))
stopifnot(sum(ages$flights) == n_matched, sum(rates$n_eligible) ==
            sum(primary$n_eligible[primary$match_status == "Matched"]))
lag_quantile <- function(q) lag_table$age_minutes[which(lag_table$cumulative >= q)[1]]
freezing_rates <- rates |> filter(weather_category == "Freezing")
adjusted_normal <- adjusted |> filter(weather_category == "Normal")
adjusted_rain <- adjusted |> filter(weather_category == "Rain")
adjusted_low_visibility <- adjusted |> filter(weather_category == "Low Visibility")
adjusted_non_normal <- adjusted |> filter(weather_category != "Normal",
                                          contrast_low > 0 | contrast_high < 0)
winter_morning <- winter_rates |> filter(period == "Morning")
proxy_positive <- winter_morning |> filter(deicing == "Proxy positive")
proxy_negative <- winter_morning |> filter(deicing == "Proxy negative")

delay_plot <- ggplot(rates, aes(weather_category, delay_rate, fill = period)) +
  geom_col(position = position_dodge(width = .79), width = .73) +
  scale_fill_manual(values = palette_period) +
  scale_y_continuous(labels = scales::label_percent(), expand = expansion(mult = c(0, .05))) +
  labs(x = NULL, y = "Arrivals ≥15 min late", fill = NULL,
       title = "Arrival delays by departure weather and period")

heat <- airport_rates |>
  mutate(weather_category = ordered_weather(weather_category), period = ordered_period(period)) |>
  complete(origin, weather_category, period) |>
  mutate(display_rate = if_else(n_arrival_valid >= 30, delay_rate, NA_real_),
         hover = paste0(origin, " · ", weather_category, " · ", period, "<br>",
           if_else(is.na(display_rate), "Fewer than 30 valid arrivals or no flights",
             paste0(percent(delay_rate), " late (", number(n_late15), "/", number(n_arrival_valid), ")"))))
heat_plot <- ggplot(heat, aes(weather_category, origin, fill = display_rate)) +
  geom_tile(colour = "white", linewidth = .45) +
  facet_wrap(~ period, nrow = 1) +
  scale_fill_gradient(low = "#e7f2f3", high = "#155e75", labels = scales::label_percent(),
                      na.value = "grey88") +
  scale_x_discrete(labels = c("Normal", "Rain", "Freezing", "Thunder\nstorm", "Low\nvisibility")) +
  labs(x = NULL, y = "Origin airport", fill = "Late arrivals",
       title = "Arrival delay rates by airport and weather",
       subtitle = "Grey cells have fewer than 30 valid arrivals") +
  theme(panel.grid = element_blank(), axis.text.x = element_text(size = 9))

winter_plot <- ggplot(filter(winter_rates, deicing != "Unknown"),
                      aes(deicing, delay_rate, fill = period)) +
  geom_col(position = position_dodge(width = .76), width = .7) +
  scale_fill_manual(values = palette_period) +
  scale_y_continuous(labels = scales::label_percent(), expand = expansion(mult = c(0, .06))) +
  labs(x = "Potential de-icing conditions", y = "Arrivals ≥15 min late", fill = NULL,
       title = "Winter arrival delays by potential de-icing conditions",
       subtitle = "January, February and December 2025")

save_weather_plots <- function(path) {
  dir.create(path, recursive = TRUE, showWarnings = FALSE)
  figures <- list(delay_rates = delay_plot, risk_difference = gap_plot,
                  airport_heatmap = heat_plot, winter_deicing = winter_plot)
  for (name in names(figures)) {
    ggsave(file.path(path, paste0(name, ".png")), figures[[name]], width = 9,
           height = if (name == "airport_heatmap") 8 else 4.8, dpi = 300, bg = "white")
  }
}

weather_overlap <- function() {
  counts <- weather_table("weather_period_counts.csv.gz") |>
    summarise(late = sum(n_late15), valid = sum(n_arrival_valid),
              .by = c(date, origin, weather_category, period)) |>
    pivot_wider(names_from = period, values_from = c(late, valid), values_fill = 0)
  totals <- counts |>
    summarise(morning_total = sum(valid_morning), later_total = sum(valid_later),
              .by = weather_category)
  stopifnot(sum(totals$morning_total) + sum(totals$later_total) == sum(rates$n_arrival_valid))

  common <- counts |>
    filter(valid_morning > 0, valid_later > 0) |>
    mutate(weight = valid_morning + valid_later,
           gap = late_morning / valid_morning - late_later / valid_later)
  results <- common |>
    summarise(airport_days = n(), dates = n_distinct(date),
              morning_valid = sum(valid_morning), later_valid = sum(valid_later),
              pooled_gap = sum(late_morning) / morning_valid - sum(late_later) / later_valid,
              standardized_gap = weighted.mean(gap, weight), .by = weather_category)

  # One draw resamples whole local dates across all airports and exposure groups.
  dates <- seq(as.Date("2025-01-01"), as.Date("2025-12-31"), by = "day")
  stopifnot(all(common$date %in% dates), setequal(results$weather_category, weather_levels))
  draws <- withr::with_seed(2025, replicate(
    2000L, tabulate(sample.int(length(dates), replace = TRUE), length(dates))
  ))
  # Moving-block sensitivity: draw overlapping 14-day spans from the 2025
  # calendar, concatenate them and trim to a year. Keep all airport cells
  # together within each sampled date, including days with no qualifying cells.
  block_length <- 14L
  n_dates <- length(dates)
  block_draws <- withr::with_seed(2025, replicate(2000L, {
    starts <- sample.int(n_dates - block_length + 1L,
                         ceiling(n_dates / block_length), replace = TRUE)
    indices <- as.vector(outer(seq_len(block_length) - 1L, starts, `+`))
    tabulate(head(indices, n_dates), n_dates)
  }))
  date_intervals <- function(cells, weights = draws) {
    cells |>
      summarise(weighted_gap = sum(weight * gap), weight = sum(weight),
                .by = c(weather_category, date)) |>
      reframe({
        date_weights <- weights[match(date, dates), , drop = FALSE]
        totals <- drop(crossprod(weight, date_weights))
        gaps <- drop(crossprod(weighted_gap, date_weights)) / totals
        stopifnot(all(is.finite(gaps)))
        bounds <- quantile(gaps, c(.025, .975))
        tibble(low = unname(bounds[1]), high = unname(bounds[2]))
      }, .by = weather_category)
  }

  within <- results |>
    left_join(totals, by = "weather_category") |>
    left_join(date_intervals(common), by = "weather_category") |>
    mutate(morning_coverage = morning_valid / morning_total,
           later_coverage = later_valid / later_total,
           weather_category = ordered_weather(weather_category)) |>
    arrange(weather_category)

  normal_days <- common |>
    filter(weather_category == "Normal") |>
    transmute(date, origin, normal_gap = gap,
              normal_morning = valid_morning, normal_later = valid_later)
  paired_days <- common |>
    filter(weather_category != "Normal") |>
    inner_join(normal_days, by = c("date", "origin"), relationship = "many-to-one") |>
    mutate(weight = weight + normal_morning + normal_later,
           target_gap = gap, gap = target_gap - normal_gap)
  paired <- paired_days |>
    summarise(airport_days = n(), dates = n_distinct(date),
              target_morning = sum(valid_morning), target_later = sum(valid_later),
              normal_morning = sum(normal_morning), normal_later = sum(normal_later),
              target_gap = weighted.mean(target_gap, weight),
              normal_gap = weighted.mean(normal_gap, weight), contrast = weighted.mean(gap, weight),
              .by = weather_category) |>
    left_join(date_intervals(paired_days), by = "weather_category") |>
    left_join(rename(date_intervals(paired_days, block_draws),
                     block_low = low, block_high = high), by = "weather_category") |>
    mutate(weather_category = ordered_weather(weather_category)) |>
    arrange(weather_category)
  stopifnot(all(abs(within$low) <= 1), all(abs(within$high) <= 1),
            setequal(paired$weather_category, weather_levels[-1]),
            isTRUE(all.equal(paired$contrast, paired$target_gap - paired$normal_gap)))
  list(within = within, paired = paired)
}

weather_comparisons <- weather_overlap()
gap_estimates <- bind_rows(
  gaps |> transmute(weather_category, estimate = risk_difference, low = ci_low, high = ci_high,
                    Sample = "All matched arrivals"),
  weather_comparisons$within |>
    transmute(weather_category, estimate = standardized_gap, low, high, Sample = "Common airport days")
)
thunder_days <- weather_comparisons$within$airport_days[
  weather_comparisons$within$weather_category == "Thunderstorm"
]
gap_labels <- c(Normal = "Normal", Rain = "Rain", Freezing = "Freezing",
                Thunderstorm = paste0("Thunderstorm\n", thunder_days, " common airport days"),
                "Low Visibility" = "Low visibility")
gap_dodge <- position_dodge(width = .46, orientation = "y")
gap_plot <- ggplot(gap_estimates, aes(100 * estimate, weather_category, colour = Sample, shape = Sample)) +
  geom_vline(xintercept = 0, colour = "grey60", linetype = "dashed") +
  geom_errorbar(aes(xmin = 100 * low, xmax = 100 * high), width = .16,
                orientation = "y", position = gap_dodge) +
  geom_point(size = 2.8, position = gap_dodge) +
  scale_y_discrete(limits = rev(weather_levels), labels = gap_labels) +
  scale_colour_manual(values = c("All matched arrivals" = "#155e75", "Common airport days" = "#a54829")) +
  labs(x = "Morning minus later (percentage points)", y = NULL, colour = NULL, shape = NULL,
       title = "How the morning gap changes with coverage",
       subtitle = "Pooled and common-weight gaps with 95% intervals") +
  theme(legend.position = "bottom")
