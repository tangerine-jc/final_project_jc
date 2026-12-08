# Shared regional estimates and the scheduled-flight composite from the 2025 BTS snapshot.
regional_analysis <- function(data_dir) {
  reg <- c(
    "Northeast", "Southeast", "South",
    "Ohio Valley", "Upper Midwest",
    "Southwest", "West", "Northwest",
    "Hawaii", "Alaska"
  )

  ports <- list(
    c("BOS", "EWR", "JFK", "LGA"),
    c("ATL", "CLT", "DCA", "MCO", "MIA"),
    c("DFW", "IAH"),
    "ORD",
    c("DTW", "MSP"),
    c("DEN", "PHX", "SLC"),
    c("LAS", "LAX", "SFO"),
    "SEA",
    c("HNL", "ITO", "KOA", "LIH", "OGG"),
    c("ADQ", "ANC", "FAI", "JNU", "KTN", "SCC", "SIT")
  )

  mapping <- data.table::data.table(
    Origin = unlist(ports),
    region = rep(reg, lengths(ports))
  )
  reasons <- c("CarrierDelay","WeatherDelay","NASDelay","SecurityDelay","LateAircraftDelay")
  cause_names <- c("Air carrier","Extreme weather","National Airspace System","Security","Late-arriving aircraft","Unallocated")
  labels <- setNames(cause_names,c(reasons,"Unknown"))
  events <- data.table::data.table(Origin=c("DFW","ORD","PHX","SEA"),
                       date=data.table::as.IDate(c("2025-05-06","2025-07-06","2025-08-25","2025-09-15")))

  base_dir <- path.expand(data_dir)
  if (!dir.exists(base_dir)) {
    stop("BTS data folder not found: ", base_dir,
         ". Check the data_dir parameter and the 12 BTS monthly files.",
         call. = FALSE)
  }

  files <- list.files(base_dir, pattern = "[.](zip|csv)$",
                      recursive = TRUE, full.names = TRUE, ignore.case = TRUE)
  if (!length(files)) {
    stop("No BTS ZIP or CSV files found in ", base_dir, ".", call. = FALSE)
  }

  read_bts <- function(file, columns) {
    if (!grepl("[.]zip$", file, ignore.case = TRUE)) {
      return(data.table::fread(file, select = columns, showProgress = FALSE))
    }

    members <- unzip(file, list = TRUE)$Name
    csv <- members[grepl("[.]csv$", members, ignore.case = TRUE) &
                     !grepl("(^|/)__MACOSX/|(^|/)[.]", members)]
    if (length(csv) != 1L) {
      stop("Expected one CSV inside ", basename(file), call. = FALSE)
    }
    extract_dir <- tempfile("bts-")
    dir.create(extract_dir)
    on.exit(unlink(extract_dir, recursive = TRUE), add = TRUE)
    extracted <- unzip(file, files = csv, exdir = extract_dir, junkpaths = TRUE)
    data.table::fread(extracted, select = columns, showProgress = FALSE)
  }
  cols <- c("Month","Origin","CRSDepTime","ArrDelay","FlightDate","Cancelled","Diverted",
              "OriginAirportID","DestAirportID","Dest",reasons)
  month_parts <- cause_parts <- event_parts <- trip_parts <- vector("list", 12L)
  month_files <- rep(NA_character_, 12L)
  raw_n <- 0
  for (file in files) {
    x <- read_bts(file, cols)
    i <- unique(x$Month)
    if (length(i) != 1L || !i %in% 1:12) {
      stop("Expected a single valid Month value in ", basename(file), call. = FALSE)
    }
    if (!is.na(month_files[i])) {
      stop("Two files for month ", i, ": ", month_files[i], " and ",
           basename(file), ".", call. = FALSE)
    }
    month_files[i] <- basename(file)
    raw_n <- raw_n+nrow(x)
    x[, period := departure_period(scheduled_hour(as.character(CRSDepTime)))]
    eligible <- complete.cases(x[, .(FlightDate, Origin, Dest, OriginAirportID, DestAirportID)])
    daytime <- x[eligible & period %in% c("morning", "later")]
    daytime[, disrupted := trip_disruption(Cancelled, Diverted, ArrDelay, 15L)]
    trip_parts[[i]] <- daytime[, {
      cancelled <- Cancelled %in% 1
      diverted <- Diverted %in% 1
      .(scheduled = .N, events = sum(disrupted %in% TRUE), unknown = sum(is.na(disrupted)),
        cancelled = sum(cancelled), diverted = sum(!cancelled & diverted),
        missing_status = sum(!cancelled & !diverted & (is.na(Cancelled) | is.na(Diverted))),
        missing_delay = sum(Cancelled %in% 0 & Diverted %in% 0 & is.na(ArrDelay)))
    }, by = period]
    x <- daytime[Origin %in% mapping$Origin & Cancelled == 0 & Diverted == 0 & !is.na(ArrDelay)]
    x[mapping, on = "Origin", region := i.region]
    x[, period := data.table::fifelse(period == "morning", "Morning", "Later")]
    x[,late:=ArrDelay>=15]
    month_parts[[i]] <- x[,.(n=.N, late=sum(late), minutes=sum(pmax(ArrDelay,0))),
                          by=.(region,Origin,Month,period)]
    ev <- events[as.integer(format(date,"%m"))==i]
    if (nrow(ev)) {
      z <- x[Origin==ev$Origin]
      z[,FlightDate:=data.table::as.IDate(FlightDate)]
      event_parts[[i]] <- z[weekdays(FlightDate)==weekdays(ev$date),
        .(n=.N,late=sum(late)),by=.(Origin,period,group=data.table::fifelse(FlightDate==ev$date,"Event day","Other matching weekdays"))]
    }
    z <- x[late==TRUE]
    z[, total:=rowSums(.SD,na.rm=TRUE),.SDcols=reasons]
    cause_parts[[i]] <- data.table::rbindlist(lapply(c(reasons,"Unknown"),function(k){
      v <- if (k=="Unknown") as.numeric(z$total==0) else data.table::fcoalesce(as.numeric(z[[k]]),0)
      shares <- if(k=="Unknown") v else data.table::fifelse(z$total>0,v/pmax(1,z$total),0)
      z[,.(minutes=if(k=="Unknown") 0 else sum(v[.I]), involved=sum(v[.I]>0),
           allocated=sum(shares[.I])),by=.(region,Month,period)][,cause:=k]
    }))
  }
  if (anyNA(month_files)) {
    stop("Missing BTS files for months ", paste(which(is.na(month_files)), collapse = ", "),
         " in ", base_dir, ".", call. = FALSE)
  }
  air <- data.table::rbindlist(month_parts)
  causes <- data.table::rbindlist(cause_parts)
  event <- data.table::rbindlist(event_parts)
  season_of <- function(m) c("Winter","Winter","Spring","Spring","Spring","Summer","Summer","Summer","Fall","Fall","Fall","Winter")[m]
  air[,season:=season_of(Month)]
  causes[,season:=season_of(Month)]
  # This report uses the fixed January–December 2025 BTS data snapshot.
  # The expected row count helps detect incomplete or different input files.
  stopifnot(
    raw_n == 7001619,
    setequal(air$Origin, mapping$Origin),
    setequal(air$region, reg),
    sum(air$n) > 0,
    sum(air$late) <= sum(air$n),
    abs(sum(causes$allocated) - sum(air$late)) < 1e-6
  )
  compare <- function(keys) {
    g <- air[,.(Eligible=sum(n),Late=sum(late),Mean_delay=sum(minutes)/sum(n)),by=c(keys,"period")]
    g[,Rate:=100*Late/Eligible]
    wide <- data.table::dcast(g,as.formula(paste(paste(keys,collapse="+"),"~ period")),
                  value.var=c("Eligible","Late","Rate","Mean_delay"))
    wide[,Gap:=data.table::fifelse(pmin(Eligible_Morning,Eligible_Later)>=30,
                       Rate_Morning-Rate_Later,NA_real_)]
    wide
  }
  am <- compare(c("region","Origin","Month"))
  rmth <- compare(c("region","Month"))
  ss <- compare(c("region","season"))
  annual <- compare("region")
  stopifnot(
    all(am$Eligible_Morning[!is.na(am$Gap)] >= 30),
    all(am$Eligible_Later[!is.na(am$Gap)] >= 30),
    setequal(am$Origin, mapping$Origin)
  )
  daytime_trips <- data.table::rbindlist(trip_parts)[, lapply(.SD, sum), by = period]
  list(reg = reg, mapping = mapping, labels = labels, cause_names = cause_names,
       raw_n = raw_n, air = air, causes = causes, event = event, am = am, rmth = rmth,
       ss = ss, annual = annual, compare = compare, daytime_trips = daytime_trips)
}

regional_cause_gaps <- function(air, causes, keys) {
  d <- causes[,.(allocated=sum(allocated)),by=c(keys,"period","cause")]
  n <- air[,.(n=sum(n)),by=c(keys,"period")]
  d <- merge(d,n,by=c(keys,"period")); d[,rate:=100*allocated/n]
  wide <- data.table::dcast(d, as.formula(paste(paste(c(keys,"cause"),collapse="+"),"~period")),value.var="rate")
  wide[,part:=Morning-Later]
  wide
}
