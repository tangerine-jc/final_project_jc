Hawaii Alaska Analysis
================

``` r
library(tidyverse)
library(janitor)

knitr::opts_chunk$set(
  fig.width = 9,
  fig.height = 5,
  warning = FALSE,
  message = FALSE
)

theme_set(theme_minimal())
```

``` r
file_paths <- list.files(
  path = "data/bts/2025",
  pattern = "\\.zip$",
  full.names = TRUE
)

stopifnot(length(file_paths) == 12)

read_flight_data <- function(file_path) {
  
  read_csv(
    file_path,
    col_select = c(
      Month, Origin, OriginState,
      CRSDepTime, ArrDelay, Cancelled, Diverted
    ),
    show_col_types = FALSE
  ) |>
    clean_names() |>
    filter(
      origin_state %in% state.abb,
      cancelled == 0,
      diverted == 0,
      !is.na(arr_delay)
    ) |>
    mutate(
      crs_dep_time = as.numeric(crs_dep_time),
      region = case_when(
        origin_state == "HI" ~ "Hawaii",
        origin_state == "AK" ~ "Alaska",
        TRUE ~ "Mainland US"
      ),
      departure_group = case_when(
        crs_dep_time >= 600 & crs_dep_time < 1000 ~ "Morning",
        crs_dep_time >= 1000 & crs_dep_time < 2200 ~ "Non-morning",
        TRUE ~ "Overnight"
      ),
      season = case_when(
        month %in% c(12, 1, 2) ~ "Winter",
        month %in% c(3, 4, 5) ~ "Spring",
        month %in% c(6, 7, 8) ~ "Summer",
        month %in% c(9, 10, 11) ~ "Fall"
      ),
      delayed = arr_delay >= 15
    ) |>
    filter(departure_group != "Overnight") |>
    group_by(region, origin, month, season, departure_group) |>
    summarize(
      total_flights = n(),
      delayed_flights = sum(delayed),
      .groups = "drop"
    )
}

flight_df <- file_paths |>
  map(read_flight_data) |>
  list_rbind() |>
  mutate(
    region = factor(
      region,
      levels = c("Hawaii", "Alaska", "Mainland US")
    ),
    departure_group = factor(
      departure_group,
      levels = c("Morning", "Non-morning")
    ),
    season = factor(
      season,
      levels = c("Spring", "Summer", "Fall", "Winter")
    )
  )

head(flight_df)
```

    ## # A tibble: 6 × 7
    ##   region origin month season departure_group total_flights delayed_flights
    ##   <fct>  <chr>  <dbl> <fct>  <fct>                   <int>           <int>
    ## 1 Alaska ADK        1 Winter Non-morning                 9               1
    ## 2 Alaska ADQ        1 Winter Morning                    28               4
    ## 3 Alaska ADQ        1 Winter Non-morning                30               5
    ## 4 Alaska ANC        1 Winter Morning                   192              17
    ## 5 Alaska ANC        1 Winter Non-morning               593             103
    ## 6 Alaska BET        1 Winter Non-morning                57              21

``` r
dim(flight_df)
```

    ## [1] 7177    7

``` r
flight_df |>
  count(region)
```

    ## # A tibble: 3 × 2
    ##   region          n
    ##   <fct>       <int>
    ## 1 Hawaii        120
    ## 2 Alaska        294
    ## 3 Mainland US  6763

``` r
flight_df |>
  count(month)
```

    ## # A tibble: 12 × 2
    ##    month     n
    ##    <dbl> <int>
    ##  1     1   583
    ##  2     2   581
    ##  3     3   586
    ##  4     4   583
    ##  5     5   592
    ##  6     6   604
    ##  7     7   598
    ##  8     8   614
    ##  9     9   602
    ## 10    10   614
    ## 11    11   608
    ## 12    12   612

``` r
flight_df |>
  count(departure_group)
```

    ## # A tibble: 2 × 2
    ##   departure_group     n
    ##   <fct>           <int>
    ## 1 Morning          3244
    ## 2 Non-morning      3933

``` r
flight_df |>
  group_by(region, departure_group) |>
  summarize(
    total_flights = sum(total_flights),
    delayed_flights = sum(delayed_flights),
    .groups = "drop"
  )
```

    ## # A tibble: 6 × 4
    ##   region      departure_group total_flights delayed_flights
    ##   <fct>       <fct>                   <int>           <int>
    ## 1 Hawaii      Morning                 24937            1636
    ## 2 Hawaii      Non-morning             88420           13592
    ## 3 Alaska      Morning                  7590             920
    ## 4 Alaska      Non-morning             22000            4119
    ## 5 Mainland US Morning               1803420          239087
    ## 6 Mainland US Non-morning           4472464         1191726

## Overall Regional Comparison

``` r
regional_summary <- flight_df |>
  group_by(region, departure_group) |>
  summarize(
    total_flights = sum(total_flights),
    delayed_flights = sum(delayed_flights),
    delay_rate = delayed_flights / total_flights,
    .groups = "drop"
  )

regional_summary |>
  mutate(
    delay_rate = scales::percent(delay_rate, accuracy = 0.01)
  ) |>
  knitr::kable()
```

| region      | departure_group | total_flights | delayed_flights | delay_rate |
|:------------|:----------------|--------------:|----------------:|:-----------|
| Hawaii      | Morning         |         24937 |            1636 | 6.56%      |
| Hawaii      | Non-morning     |         88420 |           13592 | 15.37%     |
| Alaska      | Morning         |          7590 |             920 | 12.12%     |
| Alaska      | Non-morning     |         22000 |            4119 | 18.72%     |
| Mainland US | Morning         |       1803420 |          239087 | 13.26%     |
| Mainland US | Non-morning     |       4472464 |         1191726 | 26.65%     |

``` r
regional_summary |>
  ggplot(
    aes(x = region, y = delay_rate, fill = departure_group)
  ) +
  geom_col(position = "dodge", width = 0.7) +
  geom_text(
    aes(label = scales::percent(delay_rate, accuracy = 0.01)),
    position = position_dodge(width = 0.7),
    vjust = -0.5,
    size = 3.5
  ) +
  scale_y_continuous(
    labels = scales::percent,
    expand = expansion(mult = c(0, 0.15))
  ) +
  scale_fill_manual(
    values = c(
      "Morning" = "#4C91C7",
      "Non-morning" = "#E49A51"
    )
  ) +
  labs(
    title = "Arrival Delay Rates by Region",
    subtitle = "Morning vs. non-morning flights in 2025",
    x = NULL,
    y = "Arrival Delay Rate",
    fill = "Departure Time"
  ) +
  theme(legend.position = "bottom")
```

![](Hawaii_Alaska_Analysis_files/figure-gfm/regional_plot-1.png)<!-- -->

``` r
regional_advantage <- regional_summary |>
  select(region, departure_group, delay_rate) |>
  pivot_wider(
    names_from = departure_group,
    values_from = delay_rate
  ) |>
  mutate(
    morning_advantage = (`Non-morning` - Morning) * 100
  )

regional_advantage |>
  knitr::kable(digits = 4)
```

| region      | Morning | Non-morning | morning_advantage |
|:------------|--------:|------------:|------------------:|
| Hawaii      |  0.0656 |      0.1537 |            8.8116 |
| Alaska      |  0.1212 |      0.1872 |            6.6015 |
| Mainland US |  0.1326 |      0.2665 |           13.3884 |

Across all three regions, morning flights exhibited lower arrival delay
rates than non-morning flights in 2025. Hawaii had the lowest delay
rates for both morning (6.56%) and non-morning flights (15.37%). The
mainland United States showed the largest morning-flight advantage at
13.39 percentage points, followed by Hawaii (8.81 percentage points) and
Alaska (6.60 percentage points). These results suggest that the
magnitude of the morning-flight advantage varies across geographic
regions.

## Monthly Analysis

``` r
monthly_summary <- flight_df |>
  group_by(region, month, departure_group) |>
  summarize(
    total_flights = sum(total_flights),
    delayed_flights = sum(delayed_flights),
    delay_rate = delayed_flights / total_flights,
    .groups = "drop"
  )

monthly_summary
```

    ## # A tibble: 72 × 6
    ##    region month departure_group total_flights delayed_flights delay_rate
    ##    <fct>  <dbl> <fct>                   <int>           <int>      <dbl>
    ##  1 Hawaii     1 Morning                  2309             197     0.0853
    ##  2 Hawaii     1 Non-morning              7469            1098     0.147 
    ##  3 Hawaii     2 Morning                  2070             119     0.0575
    ##  4 Hawaii     2 Non-morning              6831            1083     0.159 
    ##  5 Hawaii     3 Morning                  2311             122     0.0528
    ##  6 Hawaii     3 Non-morning              7934            1241     0.156 
    ##  7 Hawaii     4 Morning                  2037             119     0.0584
    ##  8 Hawaii     4 Non-morning              7234            1207     0.167 
    ##  9 Hawaii     5 Morning                  2135              97     0.0454
    ## 10 Hawaii     5 Non-morning              7435             874     0.118 
    ## # ℹ 62 more rows

``` r
monthly_summary |>
  ggplot(
    aes(
      x = month,
      y = delay_rate,
      color = departure_group
    )
  ) +
  geom_line(linewidth = 1) +
  geom_point(size = 2) +
  facet_wrap(~ region, ncol = 1) +
  scale_x_continuous(
    breaks = 1:12,
    labels = month.abb
  ) +
  scale_y_continuous(
    labels = scales::percent
  ) +
  scale_color_manual(
    values = c(
      "Morning" = "#4C91C7",
      "Non-morning" = "#E49A51"
    )
  ) +
  labs(
    title = "Monthly Arrival Delay Rates by Region",
    subtitle = "Morning vs. non-morning flights in 2025",
    x = "Month",
    y = "Arrival Delay Rate",
    color = "Departure Time"
  ) +
  theme(legend.position = "bottom")
```

![](Hawaii_Alaska_Analysis_files/figure-gfm/monthly_plot-1.png)<!-- -->

Morning flights exhibited lower arrival delay rates than non-morning
flights across all three regions throughout 2025. Hawaii maintained
relatively stable morning delay rates, while Alaska experienced higher
non-morning delay rates during the summer months and December. In the
mainland United States, the non-morning delay rate peaked in July at
36.08%, while morning delay rates remained relatively stable during the
summer. All three regions experienced an increase in arrival delay rates
in December compared with November.

## Seasonal Analysis

``` r
seasonal_summary <- flight_df |>
  group_by(region, season, departure_group) |>
  summarize(
    total_flights = sum(total_flights),
    delayed_flights = sum(delayed_flights),
    delay_rate = delayed_flights / total_flights,
    .groups = "drop"
  )

seasonal_advantage <- seasonal_summary |>
  select(region, season, departure_group, delay_rate) |>
  pivot_wider(
    names_from = departure_group,
    values_from = delay_rate
  ) |>
  mutate(
    morning_advantage = (`Non-morning` - Morning) * 100
  )

seasonal_advantage |>
  knitr::kable(digits = 4)
```

| region      | season | Morning | Non-morning | morning_advantage |
|:------------|:-------|--------:|------------:|------------------:|
| Hawaii      | Spring |  0.0521 |      0.1470 |            9.4835 |
| Hawaii      | Summer |  0.0599 |      0.1451 |            8.5171 |
| Hawaii      | Fall   |  0.0631 |      0.1328 |            6.9661 |
| Hawaii      | Winter |  0.0870 |      0.1897 |           10.2737 |
| Alaska      | Spring |  0.1014 |      0.1510 |            4.9646 |
| Alaska      | Summer |  0.1250 |      0.2371 |           11.2129 |
| Alaska      | Fall   |  0.1179 |      0.1509 |            3.3042 |
| Alaska      | Winter |  0.1403 |      0.1900 |            4.9730 |
| Mainland US | Spring |  0.1250 |      0.2507 |           12.5626 |
| Mainland US | Summer |  0.1318 |      0.3293 |           19.7493 |
| Mainland US | Fall   |  0.1121 |      0.2309 |           11.8766 |
| Mainland US | Winter |  0.1640 |      0.2519 |            8.7885 |

``` r
seasonal_advantage |>
  ggplot(
    aes(
      x = season,
      y = morning_advantage,
      color = region,
      group = region
    )
  ) +
  geom_hline(
    yintercept = 0,
    linetype = "dashed",
    color = "gray50"
  ) +
  geom_line(linewidth = 1.2) +
  geom_point(size = 3) +
  geom_text(
    aes(label = round(morning_advantage, 1)),
    vjust = -0.8,
    show.legend = FALSE,
    size = 3.5
  ) +
  scale_color_manual(
    values = c(
      "Hawaii" = "#E69F00",
      "Alaska" = "#0072B2",
      "Mainland US" = "#009E73"
    )
  ) +
  scale_y_continuous(
    expand = expansion(mult = c(0.1, 0.2))
  ) +
  labs(
    title = "Morning Flight Advantage Across Seasons",
    subtitle = "Comparison of three geographic regions in 2025",
    x = "Season",
    y = "Morning Advantage (Percentage Points)",
    color = "Region"
  ) +
  theme(legend.position = "bottom")
```

![](Hawaii_Alaska_Analysis_files/figure-gfm/seasonal_plot-1.png)<!-- -->

``` r
seasonal_variation <- seasonal_advantage |>
  group_by(region) |>
  summarize(
    min_advantage = min(morning_advantage),
    max_advantage = max(morning_advantage),
    range_advantage = max_advantage - min_advantage,
    sd_advantage = sd(morning_advantage),
    .groups = "drop"
  ) |>
  arrange(desc(range_advantage))

seasonal_variation |>
  knitr::kable(
    digits = 2,
    col.names = c(
      "Region",
      "Minimum Advantage (pp)",
      "Maximum Advantage (pp)",
      "Range (pp)",
      "SD (pp)"
    )
  )
```

| Region      | Minimum Advantage (pp) | Maximum Advantage (pp) | Range (pp) | SD (pp) |
|:------------|-----------------------:|-----------------------:|-----------:|--------:|
| Mainland US |                   8.79 |                  19.75 |      10.96 |    4.64 |
| Alaska      |                   3.30 |                  11.21 |       7.91 |    3.49 |
| Hawaii      |                   6.97 |                  10.27 |       3.31 |    1.42 |

The morning-flight advantage remained positive across all three regions
and all four seasons, although its magnitude varied considerably.

Hawaii exhibited the most stable seasonal pattern, with a range of 3.31
percentage points and a standard deviation of 1.42 percentage points.

Alaska showed its largest morning-flight advantage in summer (11.21
percentage points) rather than winter (4.97 percentage points).

The mainland United States exhibited the greatest seasonal variation,
with a range of 10.96 percentage points. Its morning-flight advantage
peaked in summer at 19.75 percentage points.

These findings suggest that the relationship between scheduled departure
time and arrival delays varies across geographic regions and seasons.
However, these differences cannot be attributed solely to climatic
conditions, as flight volume, airline operations, and airport
characteristics may also contribute.

## Airport–Season Analysis

``` r
airport_season_summary <- flight_df |>
  filter(region %in% c("Hawaii", "Alaska")) |>
  group_by(region, origin, season, departure_group) |>
  summarize(
    total_flights = sum(total_flights),
    delayed_flights = sum(delayed_flights),
    delay_rate = delayed_flights / total_flights,
    .groups = "drop"
  ) |>
  filter(total_flights >= 30) |>
  group_by(region, origin, season) |>
  filter(n_distinct(departure_group) == 2) |>
  ungroup()

airport_season_advantage <- airport_season_summary |>
  select(region, origin, season, departure_group, delay_rate) |>
  pivot_wider(
    names_from = departure_group,
    values_from = delay_rate
  ) |>
  mutate(
    morning_advantage = (`Non-morning` - Morning) * 100
  )

airport_season_advantage |>
  knitr::kable(digits = 4)
```

| region | origin | season | Morning | Non-morning | morning_advantage |
|:-------|:-------|:-------|--------:|------------:|------------------:|
| Hawaii | HNL    | Spring |  0.0595 |      0.1553 |            9.5780 |
| Hawaii | HNL    | Summer |  0.0688 |      0.1497 |            8.0851 |
| Hawaii | HNL    | Fall   |  0.0718 |      0.1352 |            6.3382 |
| Hawaii | HNL    | Winter |  0.0924 |      0.1976 |           10.5245 |
| Hawaii | ITO    | Spring |  0.0397 |      0.1179 |            7.8194 |
| Hawaii | ITO    | Summer |  0.0338 |      0.1326 |            9.8748 |
| Hawaii | ITO    | Fall   |  0.0474 |      0.1258 |            7.8482 |
| Hawaii | ITO    | Winter |  0.0601 |      0.1751 |           11.5023 |
| Hawaii | KOA    | Spring |  0.0427 |      0.1457 |           10.2951 |
| Hawaii | KOA    | Summer |  0.0542 |      0.1430 |            8.8888 |
| Hawaii | KOA    | Fall   |  0.0599 |      0.1186 |            5.8712 |
| Hawaii | KOA    | Winter |  0.0702 |      0.1626 |            9.2345 |
| Hawaii | LIH    | Spring |  0.0562 |      0.1370 |            8.0786 |
| Hawaii | LIH    | Summer |  0.0586 |      0.1441 |            8.5505 |
| Hawaii | LIH    | Fall   |  0.0494 |      0.1258 |            7.6394 |
| Hawaii | LIH    | Winter |  0.0907 |      0.2013 |           11.0638 |
| Hawaii | OGG    | Spring |  0.0400 |      0.1425 |           10.2507 |
| Hawaii | OGG    | Summer |  0.0503 |      0.1404 |            9.0063 |
| Hawaii | OGG    | Fall   |  0.0558 |      0.1424 |            8.6568 |
| Hawaii | OGG    | Winter |  0.0944 |      0.1866 |            9.2189 |
| Alaska | ADQ    | Spring |  0.1111 |      0.1236 |            1.2484 |
| Alaska | ADQ    | Summer |  0.1387 |      0.2747 |           13.5997 |
| Alaska | ADQ    | Fall   |  0.1441 |      0.1818 |            3.7750 |
| Alaska | ADQ    | Winter |  0.2000 |      0.1529 |           -4.7059 |
| Alaska | ANC    | Spring |  0.1145 |      0.1692 |            5.4708 |
| Alaska | ANC    | Summer |  0.1169 |      0.2449 |           12.8060 |
| Alaska | ANC    | Fall   |  0.1080 |      0.1547 |            4.6704 |
| Alaska | ANC    | Winter |  0.0998 |      0.1818 |            8.1917 |
| Alaska | FAI    | Spring |  0.1111 |      0.1200 |            0.8889 |
| Alaska | FAI    | Fall   |  0.1574 |      0.1281 |           -2.9329 |
| Alaska | FAI    | Winter |  0.0900 |      0.2183 |           12.8329 |
| Alaska | JNU    | Spring |  0.0846 |      0.1522 |            6.7541 |
| Alaska | JNU    | Summer |  0.0955 |      0.2500 |           15.4494 |
| Alaska | JNU    | Fall   |  0.1323 |      0.1457 |            1.3484 |
| Alaska | JNU    | Winter |  0.1794 |      0.2085 |            2.9117 |
| Alaska | KTN    | Spring |  0.1321 |      0.1531 |            2.1011 |
| Alaska | KTN    | Summer |  0.2637 |      0.2567 |           -0.7031 |
| Alaska | KTN    | Fall   |  0.1279 |      0.1384 |            1.0474 |
| Alaska | KTN    | Winter |  0.2440 |      0.1796 |           -6.4407 |
| Alaska | SCC    | Spring |  0.0769 |      0.1406 |            6.3702 |
| Alaska | SCC    | Summer |  0.0897 |      0.1887 |            9.8936 |
| Alaska | SCC    | Fall   |  0.1029 |      0.0893 |           -1.3655 |
| Alaska | SCC    | Winter |  0.0833 |      0.1746 |            9.1270 |
| Alaska | SIT    | Spring |  0.0467 |      0.1558 |           10.9050 |
| Alaska | SIT    | Summer |  0.1420 |      0.3223 |           18.0332 |
| Alaska | SIT    | Fall   |  0.0581 |      0.1706 |           11.2477 |
| Alaska | SIT    | Winter |  0.0930 |      0.2317 |           13.8684 |

``` r
airport_season_advantage |>
  ggplot(
    aes(
      x = season,
      y = origin,
      fill = morning_advantage
    )
  ) +
  geom_tile(color = "white") +
  geom_text(
    aes(label = sprintf("%.1f", morning_advantage)),
    size = 3
  ) +
  facet_grid(
    region ~ .,
    scales = "free_y",
    space = "free_y"
  ) +
  scale_fill_gradient2(
    low = "#D73027",
    mid = "white",
    high = "#4575B4",
    midpoint = 0
  ) +
  labs(
    title = "Morning Flight Advantage by Airport and Season",
    subtitle = "Hawaii and Alaska in 2025",
    x = "Season",
    y = "Origin Airport",
    fill = "Advantage (pp)",
    caption = "Minimum of 30 completed flights per departure group."
  ) +
  theme(
    panel.grid = element_blank(),
    legend.position = "right"
  )
```

![](Hawaii_Alaska_Analysis_files/figure-gfm/airport_season_heatmap-1.png)<!-- -->

``` r
airport_season_comparison <- airport_season_advantage |>
  group_by(region) |>
  summarize(
    n_airports = n_distinct(origin),
    n_combinations = n(),
    positive_advantage = sum(morning_advantage > 0),
    negative_advantage = sum(morning_advantage < 0),
    prop_positive = mean(morning_advantage > 0),
    .groups = "drop"
  )

airport_season_comparison |>
  mutate(
    prop_positive = scales::percent(
      prop_positive, accuracy = 0.01
    )
  ) |>
  knitr::kable()
```

| region | n_airports | n_combinations | positive_advantage | negative_advantage | prop_positive |
|:---|---:|---:|---:|---:|:---|
| Hawaii | 5 | 20 | 20 | 0 | 100.00% |
| Alaska | 7 | 27 | 22 | 5 | 81.48% |

The airport-level analysis further reveals differences in the
consistency of the morning-flight advantage across Hawaii and Alaska.

In Hawaii, all 20 eligible airport-season combinations exhibited a
positive morning-flight advantage (100.00%), ranging from 5.87 to 11.50
percentage points.

In contrast, only 81.48% of eligible airport-season combinations in
Alaska exhibited a positive morning-flight advantage, with 5
combinations showing a reversal. The most pronounced reversal occurred
at KTN in winter, with a morning-flight advantage of -6.44 percentage
points. Meanwhile, SIT exhibited the largest morning-flight advantage in
summer, reaching 18.03 percentage points.

These findings suggest that regional averages may mask important
airport-specific differences and that the punctuality advantage of
morning flights is not universal across all airports and seasons.

## Discussion and Limitations

Our analysis demonstrates that morning flights generally exhibited lower
arrival delay rates across Hawaii, Alaska, and the mainland United
States in 2025. However, the magnitude and consistency of this advantage
varied across geographic regions, seasons, and individual airports.

Hawaii exhibited the most stable seasonal pattern, while the mainland
United States showed the greatest seasonal variation. Alaska displayed
substantial airport-level heterogeneity, with several airport-season
combinations showing higher delay rates for morning flights.

Although these findings highlight geographic and seasonal differences,
several limitations should be acknowledged. First, geographic regions
and seasons serve as proxies for climatic conditions rather than direct
measures of weather. Second, differences in airline operations, route
composition, and airport traffic may contribute to the observed
patterns. Third, the exclusion of cancelled and diverted flights may
affect the interpretation of overall flight reliability. Finally, the
analysis is limited to 2025 and is descriptive rather than causal.

Overall, booking a morning flight appears to be a reasonable strategy
for reducing arrival delay risk, although its advantage may depend on
the departure airport and season.
