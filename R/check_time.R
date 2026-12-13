library(lidR)

root         <- "//Pangolin/workingdata/koreen/Koreen_DayNight_LiDAR_Quinces/corrected LAS"
utc_offset   <- 0    # hours; set to the site's local offset on the flight date
leap_seconds <- 18   # valid from 2017 onwards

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

  # Work only with the first valid file in the folder
  file <- files[1]
  message("Reading ", basename(folder), "/", basename(file))
  results[[file]] <- get_times(file)
}

summary_table <- do.call(rbind, results)
print(summary_table, row.names = FALSE)
