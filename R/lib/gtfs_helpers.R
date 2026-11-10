# GTFS hours can exceed 24 for trips after midnight.
to_sec <- function(x) {
  blank <- is.na(x) | trimws(x) == ""
  valid <- !blank & grepl("^[0-9]+:[0-5][0-9]:[0-5][0-9]$", x)
  if (any(!blank & !valid)) stop("Malformed GTFS time: ", x[which(!blank & !valid)[1]])
  result <- rep(NA_real_, length(x))
  result[valid] <- vapply(strsplit(x[valid], ":", fixed = TRUE),
    function(v) sum(as.numeric(v) * c(3600, 60, 1)), numeric(1))
  result
}

# Date exceptions override the weekly calendar.
active_services <- function(cal, cal_dates, day) {
  d <- format(day, "%Y%m%d")
  svc <- character(0)
  if (!is.null(cal)) {
    col <- c("sunday", "monday", "tuesday", "wednesday",
             "thursday", "friday", "saturday")[as.POSIXlt(day)$wday + 1]
    ok <- cal[[col]] == "1" & cal$start_date <= d & cal$end_date >= d
    svc <- cal$service_id[ok]
  }
  if (!is.null(cal_dates)) {
    ex <- cal_dates[cal_dates$date == d, ]
    svc <- union(svc, ex$service_id[ex$exception_type == "1"])
    svc <- setdiff(svc, ex$service_id[ex$exception_type == "2"])
  }
  svc
}
