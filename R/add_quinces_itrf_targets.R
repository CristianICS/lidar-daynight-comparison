# Add the layer `quinces_itrf` to ground_reference_targets.gpkg: the Quinces
# targets expressed in ITRF2014 instead of NAD83(CSRS).
#
# All the Quinces point clouds except night_100 are in ITRF/WGS84, whereas the
# targets are in NAD83(CSRS). Run compute_stats.R with --targets=quinces_itrf
# for those five missions.
library(sf)

GRPATH <- file.path(getwd(), "data", "metadata", "ground_reference_targets.gpkg")

# NAD83(CSRS)v6 to ITRF2014 at epoch 2025.42, in UTM 20N grid metres, computed
# with PROJ (EPSG:8251 to EPSG:7912). It varies by less than 1 mm between targets.
# These are theoretical values, not fitted to the LiDAR errors.
shift <- c(E = -0.307, N = 1.353, h = -1.129)

targets <- st_read(GRPATH, layer = "quinces", quiet = TRUE)

targets$Easting <- targets$Easting + shift[["E"]]
targets$Northing <- targets$Northing + shift[["N"]]
targets$Height <- targets$Height + shift[["h"]]

# Same CRS as the point clouds, so no further transformation is applied.
# The row order must not change: `pnt_id` depends on it.
st_geometry(targets) <- st_sfc(
  Map(function(x, y) st_point(c(x, y)), targets$Easting, targets$Northing),
  crs = 32620
)

st_write(targets, GRPATH, layer = "quinces_itrf", delete_layer = TRUE, quiet = TRUE)
