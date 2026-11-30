source("R/flights.R")
args <- commandArgs(trailingOnly = TRUE)
scope <- match.arg(if (length(args)) args[1] else "pilot", c("pilot","annual"))
months <- if (scope == "pilot") c(8L, 2L) else 1:12
paths <- flight_files()
dir.create("outputs", showWarnings = FALSE)
stage <- tempfile(paste0(scope, "-"), tmpdir = "outputs")
dir.create(stage)
run <- function() {
  on.exit(unlink(stage, recursive = TRUE))
  batches <- lapply(months, function(m) {
    message("Processing 2025-", sprintf("%02d", m))
    process_month(paths[m], m)
  })
  for (name in names(batches[[1]])) {
    tbl <- bind_rows(lapply(batches, "[[", name))
    write_csv(tbl, file.path(stage, paste0(name, ".csv.gz")))
  }
  # Rank airports using the full calendar year's scheduled records even in pilot mode.
  manifest <- vector("list", 12)
  airports <- vector("list", 12)
  for (m in seq_along(paths)) {
    x <- read_month(paths[m], c("Year","Month","FlightDate","Origin","Dest","OriginAirportID","DestAirportID"))
    stopifnot(all(x$Year == "2025"), all(as.integer(x$Month) == m))
    manifest[[m]] <- tibble(month = m, file = basename(paths[m]), bytes = file.size(paths[m]),
                            sha256 = digest::digest(file = paths[m], algo = "sha256"),
                            rows = nrow(x), origin_airports = n_distinct(x$Origin),
                            source_url = paste0("https://transtats.bts.gov/PREZIP/", basename(paths[m])))
    airports[[m]] <- x |> filter(if_all(everything(), ~ !is.na(.x))) |> count(Origin, name = "departures")
  }
  inventory <- bind_rows(manifest)
  ranking <- bind_rows(airports) |> group_by(Origin) |> summarise(departures = sum(departures)) |>
    arrange(desc(departures), Origin) |> mutate(rank = row_number(), study_airport = rank <= 20 | Origin %in% c("JFK","LGA","EWR"))
  stopifnot(sum(inventory$rows) == 7001619L, nrow(ranking) == 352L)
  write_csv(inventory, file.path(stage, "data_manifest.csv"))
  write_csv(ranking, file.path(stage, "airport_ranking.csv"))
  destination <- file.path("outputs", scope)
  backup <- tempfile("previous-", tmpdir = "outputs")
  if (dir.exists(destination)) stopifnot(file.rename(destination, backup))
  if (!file.rename(stage, destination)) {
    if (dir.exists(backup)) file.rename(backup, destination)
    stop("Could not install generated tables.")
  }
  unlink(backup, recursive = TRUE)
}
run()
