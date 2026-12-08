# Refresh the small map coordinate snapshot from official archives and the
# identities actually reported in the project's twelve monthly BTS ZIPs.
source("R/flights.R")
library(data.table)

master_url <- "https://rosap.ntl.bts.gov/view/dot/58890/dot_58890_DS2.zip"
faa_url <- "https://nfdc.faa.gov/webContent/28DaySub/extra/25_Dec_2025_APT_CSV.zip"
args <- commandArgs(trailingOnly = TRUE)
stopifnot(length(args) %in% c(0L, 2L))

read_archive <- function(url, pattern, local = NULL) {
  archive <- tempfile(fileext = ".zip")
  folder <- tempfile()
  dir.create(folder)
  on.exit(unlink(c(archive, folder), recursive = TRUE))
  if (is.null(local)) {
    status <- system2("curl", c("--fail", "--silent", "--show-error", "--location",
                               "--output", shQuote(archive), shQuote(url)))
    stopifnot(status == 0L)
  } else {
    stopifnot(file.copy(local, archive))
  }
  member <- grep(pattern, unzip(archive, list = TRUE)$Name, value = TRUE)
  stopifnot(length(member) == 1L)
  csv <- unzip(archive, files = member, exdir = folder, junkpaths = TRUE)
  list(rows = fread(csv), sha256 = digest::digest(file = archive, algo = "sha256"))
}

columns <- c("OriginAirportID", "OriginAirportSeqID", "Origin", "DestAirportID",
             "DestAirportSeqID", "Dest")
manifest <- fread("outputs/annual/data_manifest.csv")
identities <- unique(rbindlist(lapply(file.path("data/bts/2025", manifest$file), function(zip) {
  folder <- tempfile()
  dir.create(folder)
  on.exit(unlink(folder, recursive = TRUE))
  member <- grep("[.]csv$", unzip(zip, list = TRUE)$Name, value = TRUE, ignore.case = TRUE)
  member <- member[!grepl("(^|/)__MACOSX/|(^|/)[.]", member)]
  stopifnot(length(member) == 1L)
  path <- unzip(zip, files = member, exdir = folder, junkpaths = TRUE)
  rows <- fread(path, select = columns, showProgress = FALSE)
  rbind(unique(rows[, .(id = OriginAirportID, seq = OriginAirportSeqID, code = Origin)]),
        unique(rows[, .(id = DestAirportID, seq = DestAirportSeqID, code = Dest)]))
})))
stopifnot(!anyNA(identities))
identities <- identities[order(-seq), .(seq = first(seq), code = first(code),
                                        observed_seqs = paste(sort(unique(seq)), collapse = ";"),
                                        codes = uniqueN(code)), by = id]
stopifnot(all(identities$codes == 1L), !anyDuplicated(identities$code))

master <- read_archive(master_url, "T_MASTER_CORD.*[.]csv$", if (length(args)) args[1])
faa <- read_archive(faa_url, "(^|/)APT_BASE[.]csv$", if (length(args)) args[2])
valid <- function(lat, lon) is.finite(lat) & is.finite(lon) & abs(lat) <= 90 &
  abs(lon) <= 180 & !(lat == 0 & lon == 0)

master_rows <- unique(master$rows[
  AIRPORT_START_DATE <= "2025-12-31" &
    (is.na(AIRPORT_THRU_DATE) | AIRPORT_THRU_DATE >= "2025-01-01") &
    valid(LATITUDE, LONGITUDE),
  .(id = AIRPORT_ID, seq = AIRPORT_SEQ_ID, code = AIRPORT,
    name = DISPLAY_AIRPORT_NAME, city = DISPLAY_AIRPORT_CITY_NAME_FULL,
    lat = LATITUDE, lon = LONGITUDE, start = AIRPORT_START_DATE, end = AIRPORT_THRU_DATE)])
setkey(master_rows, id, seq, code)
stopifnot(!anyDuplicated(master_rows, by = key(master_rows)))
points <- master_rows[identities, on = .(id, seq, code), nomatch = 0L][
  , source := "BTS Master Coordinate (2021 archive)"]

remaining <- identities[!points, on = .(id)]
# BTS and FAA codes differ at these five facilities. Cross-check the current
# BTS AirportID descriptions and that both sources locate the same facility.
faa_codes <- c(AZA = "IWA", FCA = "GPI", MQT = "SAW", SCE = "UNV", GUF = "JKA")
faa_rows <- faa$rows[
  SITE_TYPE_CODE == "A" & ARPT_STATUS == "O" & valid(LAT_DECIMAL, LONG_DECIMAL),
  .(faa_id = ARPT_ID, faa_name = ARPT_NAME,
    faa_city = CITY, state = STATE_CODE, lat = LAT_DECIMAL, lon = LONG_DECIMAL)]
resolve_faa <- function(airport) {
  # The 2025 FAA snapshot uses FAA location identifiers. Apply only an
  # unambiguous exact code match to the ID/code seen in the BTS flight files.
  facility <- airport$code
  if (facility %in% names(faa_codes)) facility <- faa_codes[[facility]]
  candidates <- faa_rows[faa_id == facility]
  if (nrow(candidates) != 1L) return(NULL)
  if (facility != airport$code) {
    historical <- master$rows[AIRPORT_ID == airport$id & AIRPORT == airport$code &
                                AIRPORT_IS_LATEST == 1L]
    stopifnot(nrow(historical) == 1L, abs(historical$LATITUDE - candidates$lat) < .01,
              abs(historical$LONGITUDE - candidates$lon) < .01)
  }
  candidates[, .(id = airport$id, seq = airport$seq, code = airport$code,
                 observed_seqs = airport$observed_seqs, faa_id,
                 name = tools::toTitleCase(tolower(faa_name)),
                 city = paste(tools::toTitleCase(tolower(faa_city)), state, sep = ", "), lat, lon,
                 start = as.IDate("2025-12-25"), end = as.IDate(NA),
                 source = "FAA NASR (2025-12-25)")]
}
points <- rbindlist(list(points, rbindlist(lapply(seq_len(nrow(remaining)), function(i) {
  resolve_faa(remaining[i])
}))), use.names = TRUE, fill = TRUE)
unmapped <- identities[!points, on = .(id)]
if (nrow(unmapped)) print(unmapped[, .(id, seq, code)])
stopifnot(nrow(unmapped) == 0L, !anyDuplicated(points$id), !anyDuplicated(points$code),
          all(valid(points$lat, points$lon)))
setorder(points, id)
fwrite(points[, .(id, seq, observed_seqs, code, name, city, lat, lon, start, end, source, faa_id)],
       "data/reference/airports-2025.csv")
fwrite(data.table(url = c(master_url, faa_url), sha256 = c(master$sha256, faa$sha256)),
       "data/reference/airports-sources.csv")
print(points[, .N, by = source])
message(nrow(points), " of ", nrow(identities), " BTS airport IDs mapped.")
