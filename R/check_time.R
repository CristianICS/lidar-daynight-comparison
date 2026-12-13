library(lidR)

root         <- "//Pangolin/workingdata/koreen/Koreen_DayNight_LiDAR_Quinces/corrected LAS"
utc_offset   <- 0    # hours; set to the site's local offset on the flight date
leap_seconds <- 18   # valid from 2017 onwards

#' Get the first and last segment of each batch of a mission.
#' 
#' One mission folder contains several LAZ files by segment. Sort them by
#' number (not alphabetically, where "segment_10" sorts before "segment_2").
#' A mission can be exported in several batches (e.g. "Day40-1_segment_1" and
#' "Day40-2_segment_1"), whose numbers do not follow the flight order. Files
#' with the same name before "segment" belong to the same batch.
first_last <- function(files) {
  name <- basename(files)
  pattern <- ".*segment_?([0-9]+).*"
  has_number <- grepl(pattern, name, ignore.case = TRUE)

  if (!all(has_number)) {
    warning("Files without segment number in ", basename(dirname(files[1])),
            ": using alphabetical order", call. = FALSE)
    files <- sort(files)
    return(unique(files[c(1, length(files))]))
  }

  number <- as.integer(sub(pattern, "\\1", name, ignore.case = TRUE))
  batch <- sub("segment_?[0-9]+.*", "", name, ignore.case = TRUE)
  sorted <- order(batch, number)
  batches <- split(files[sorted], batch[sorted])

  unlist(lapply(batches, function(x) unique(x[c(1, length(x))])),
         use.names = FALSE)
}

get_times <- function(path) {
  las <- readLAS(path, select = "t")
  if (is.null(las) || is.empty(las)) return(NULL)

  adjusted <- isTRUE(las@header@PHB[["Global Encoding"]][["GPS Time Type"]])

  # Reference date: GPS epoch, or an arbitrary Sunday for week time
  ref <- as.POSIXct(if (adjusted) "1980-01-06" else "1970-01-04", tz = "UTC")
  sec <- range(las$gpstime) + if (adjusted) 1e9 else 0

  x <- ref + sec - leap_seconds + utc_offset * 3600
  days <- c("Sunday", "Monday", "Tuesday", "Wednesday",
            "Thursday", "Friday", "Saturday")

  data.frame(
    folder  = basename(dirname(path)),
    file    = basename(path),
    point   = c("start", "end"),
    date    = if (adjusted) format(x, "%Y-%m-%d") else NA_character_,
    weekday = days[as.integer(format(x, "%w")) + 1],
    time    = format(x, "%H:%M:%S")
  )
}

folders <- list.dirs(root, recursive = FALSE)
results <- list()

for (folder in folders) {
  files <- list.files(folder, pattern = "\\.la[sz]$",
                      ignore.case = TRUE, full.names = TRUE)

  if (length(files) == 0) {
    message("No LAS/LAZ files in ", basename(folder))
    next
  }

  # Work only with the first and last segments of each batch, to avoid reading the full mission
  for (file in first_last(files)) {
    message("Reading ", basename(folder), "/", basename(file))
    results[[file]] <- get_times(file)
  }
}

summary_table <- do.call(rbind, results)
print(summary_table, row.names = FALSE)
