library(data.table)
source("R/weather.R")
setDTthreads(2L)
fixest::setFixest_nthreads(2L)

out <- "outputs/weather"
read_counts <- function(name) {
  as.data.table(readr::read_csv(file.path(out, name), show_col_types = FALSE, num_threads = 2))
}
daily <- read_counts("weather_period_counts.csv.gz")
join <- read_counts("match_counts.csv.gz")
model_data <- read_counts("model_counts.csv.gz")
periods <- c("morning", "later")
stopifnot(setequal(daily$weather_category, weather_levels), identical(sort(unique(daily$period)),
  sort(periods)), all(daily$n_late15 <= daily$n_arrival_valid),
  all(daily$n_arrival_valid <= daily$n_eligible),
  all(daily$n_cancelled <= daily$n_severe), all(daily$n_diverted <= daily$n_severe),
  all(daily$n_severe + daily$n_severe_unknown <= daily$n_eligible))

count_rates <- function(data, keys) {
  totals <- data[, lapply(.SD, sum), by = keys, .SDcols = patterns("^n_")]
  totals[, `:=`(delay_rate = n_late15 / n_arrival_valid,
                cancellation_rate = n_cancelled / n_eligible,
                severe_rate = n_severe / n_eligible)]
  totals
}

period_rates <- count_rates(daily, c("weather_category","period"))
stopifnot(sum(period_rates$n_eligible) ==
            join[match_status == "Matched" & period %in% periods, sum(n_eligible)])
differences <- dcast(period_rates, weather_category ~ period, value.var = "delay_rate")
differences[, `:=`(risk_difference = morning - later, relative_risk = morning / later)]

# Resample local flight dates, including each selected date's records from all airports
# and both periods. Use the same resamples for all weather categories and contrasts.
dates <- seq(as.IDate("2025-01-01"), as.IDate("2025-12-31"), by = "day")
stopifnot(all(daily$date %in% dates))
set.seed(2025)
replicates <- 2000L
weights <- replicate(replicates, tabulate(sample.int(length(dates), replace = TRUE), length(dates)))
by_date <- daily[, .(late = sum(n_late15), valid = sum(n_arrival_valid)),
                 by = .(date, weather_category, period)]
weather_draws <- sapply(weather_levels, function(category) {
  rates <- sapply(periods, function(group) {
    rows <- by_date[weather_category == category & period == group]
    idx <- match(rows$date, dates)
    drop(crossprod(rows$late, weights[idx, , drop = FALSE]) /
         crossprod(rows$valid, weights[idx, , drop = FALSE]))
  })
  rates[, "morning"] - rates[, "later"]
})
stopifnot(all(is.finite(weather_draws)))
interval <- function(draws) t(apply(draws, 2, quantile, probs = c(.025, .975)))
bounds <- interval(weather_draws)
contrast_bounds <- interval(weather_draws - weather_draws[, "Normal"])
differences[, `:=`(ci_low = bounds[weather_category, 1], ci_high = bounds[weather_category, 2],
  difference_vs_normal = risk_difference - risk_difference[weather_category == "Normal"],
  contrast_low = contrast_bounds[weather_category, 1], contrast_high = contrast_bounds[weather_category, 2],
  bootstrap_replicates = replicates)]

# Weighted group means give the flight-level linear probability coefficients.
# The grouping retains date so cluster score sums also agree with flight-level sums.
model_data[, `:=`(rate = n_late15 / n_arrival_valid, morning = as.integer(period == "morning"),
                  weather = factor(weather_category, levels = weather_levels),
                  route = interaction(origin_id, dest_id, drop = TRUE))]
model <- fixest::feols(rate ~ morning * weather | route + carrier + month, data = model_data,
  weights = ~ n_arrival_valid, vcov = ~ date, ssc = fixest::ssc(K.adj = FALSE), fixef.rm = "none")
b <- coef(model)
v <- vcov(model)
interaction_terms <- paste0("morning:weather", weather_levels[-1])
stopifnot(all(c("morning", interaction_terms) %in% names(b)), nobs(model) == nrow(model_data))
critical <- qt(.975, uniqueN(model_data$date) - 1)
adjusted <- rbindlist(lapply(weather_levels, function(category) {
  contrast <- setNames(rep(0, length(b)), names(b))
  contrast["morning"] <- 1
  if (category != "Normal") contrast[paste0("morning:weather", category)] <- 1
  estimate <- sum(contrast * b)
  se <- sqrt(drop(t(contrast) %*% v %*% contrast))
  term <- paste0("morning:weather", category)
  interaction <- if (category == "Normal") 0 else b[[term]]
  interaction_se <- if (category == "Normal") 0 else sqrt(v[term, term])
  data.table(weather_category = category, risk_difference = estimate,
    ci_low = estimate - critical * se, ci_high = estimate + critical * se,
    difference_vs_normal = interaction, contrast_low = interaction - critical * interaction_se,
    contrast_high = interaction + critical * interaction_se)
}))
test <- fixest::wald(model, keep = "^morning:weather", print = FALSE)
model_summary <- data.table(flights = sum(model_data$n_arrival_valid), cells = nobs(model),
  dates = uniqueN(model_data$date), routes = uniqueN(model_data$route),
  carriers = uniqueN(model_data$carrier), excluded_missing_carrier =
    sum(daily$n_arrival_valid) - sum(model_data$n_arrival_valid),
  statistic = test$stat, p_value = test$p, df1 = test$df1, df2 = test$df2)
stopifnot(model_summary$excluded_missing_carrier >= 0, model_summary$df1 == 4L)

airport_rates <- count_rates(daily, c("origin","weather_category","period"))
winter <- copy(daily[format(date, "%m") %in% c("01","02","12")])
winter[, deicing := fcase(potential_deicing %in% TRUE, "Proxy positive",
                          potential_deicing %in% FALSE, "Proxy negative", default = "Unknown")]
winter_rates <- count_rates(winter, c("deicing","period"))

results <- list(period_rates = period_rates, risk_differences = differences, adjusted = adjusted,
                model_summary = model_summary, airport_rates = airport_rates, winter_rates = winter_rates)
for (name in names(results)) fwrite(results[[name]], file.path(out, paste0(name, ".csv")))
print(differences)
print(adjusted)
print(model_summary)
print(winter_rates[, .(deicing, period, n_eligible, n_arrival_valid, delay_rate)])
