all_strata <- counts("route_carrier_month_counts") |>
  mutate(period = departure_period(hour)) |>
  filter(!is.na(carrier), period %in% periods) |>
  summarise(late = sum(n_late15), valid = sum(n_arrival_valid),
            .by = c(origin_id, dest_id, carrier, month, period)) |>
  pivot_wider(names_from = period, values_from = c(late, valid), values_fill = 0)

qualifying_routes <- function(minimum) {
  all_strata |>
    filter(valid_morning >= minimum, valid_later >= minimum) |>
    mutate(gap = p(late_morning, valid_morning) - p(late_later, valid_later),
           weight = valid_morning + valid_later,
           cross_difference = late_morning * valid_later - late_later * valid_morning,
           reversal_at_least_five = 20 * cross_difference >= valid_morning * valid_later)
}

routes <- qualifying_routes(30)
stopifnot(nrow(routes) > 0)
thresholds <- bind_rows(lapply(c(20, 30, 50), function(minimum) {
  qualifying_routes(minimum) |> summarise(minimum = minimum, strata = n(),
    morning = sum(valid_morning), later = sum(valid_later),
    pooled = p(sum(late_morning), morning) - p(sum(late_later), later),
    standardized = weighted.mean(gap, weight))
})) |>
  mutate(morning_coverage = p(morning, main$n_arrival_valid[1]),
         later_coverage = p(later, main$n_arrival_valid[2]))
primary_routes <- filter(thresholds, minimum == 30)
retained <- c(primary_routes$morning, primary_routes$later)
retained_late <- c(sum(routes$late_morning), sum(routes$late_later))
route_coverage <- p(sum(retained), sum(main$n_arrival_valid))
reversed_routes <- sum(routes$cross_difference > 0)
substantial_reversals <- sum(routes$reversal_at_least_five)
reversals_at_five <- with(routes, sum(20 * cross_difference == valid_morning * valid_later))
route_gaps <- tibble(
  Comparison = c("National pooled", "Comparable sample, pooled", "Comparable sample, standardized"),
  Difference = c(overall_gap, primary_routes$pooled, primary_routes$standardized),
  Meaning = c("All eligible daytime arrivals", "Retained strata, observed flight mix",
              "Same retained strata, common weights")
)
