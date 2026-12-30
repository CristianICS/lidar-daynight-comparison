---
title: "Day-Night LiDAR Flight Comparison"
keywords:
  - LiDAR
  - DayvsNight
  - Project
---
# Day-Night LiDAR Flight Comparison

This repository contains scripts, notes, and workflow documentation for comparing drone-based LiDAR acquisitions collected during daytime and nighttime flights.

The main objective is to evaluate whether nighttime LiDAR acquisitions produce higher-quality point clouds than daytime acquisitions because of reduced solar interference. The comparison focuses on signal intensity, point density, return structure, and vertical accuracy against GNSS validation points.

## Working hypothesis

Nighttime LiDAR flights are expected to have:

* Higher signal-to-noise ratio due to reduced solar background noise.
* Higher backscatter intensity.
* Increased point density.
* More ground returns, especially under vegetation.
* Potentially improved data quality at higher flight altitudes.

These effects may be especially important for lower-power drone LiDAR systems.

| Hypothesis | Metric used | Why |
| ---------- | --------| -----------------------------------------------------|
|Higher backscatter intensity| intensity_avg | direct measurement |
|Increased point density| (Total number of points − duplicated − negative-height points) / ROI area (mission-level `roi_stats.csv`)| target `n_pnts` is ground-filtered and therefore identical to `n_pnts_last` |
|More ground returns under vegetation| ground detection (`n_pnts_last > 0`), faceted by class| penetration should differ most in shrub / open_treed / dense_treed vs the road control; ground counts saturate at ~12-13 per buffer, so only detection is informative |
|Data quality across altitude| rmse_last| x-axis is already flight height, so the altitude trend is visible directly |
|Higher SNR / less solar noise| prop_last_incoherent (`n_pnts_last_incoherent / n_pnts_last`, NA when `n_pnts_last == 0`)| closest available proxy; the raw count is 0 for undetected targets and grows with density |

## Scientific background

Solar radiation can introduce noise into daytime LiDAR measurements, reducing the quality of the backscatter signal. This effect has been documented in space-based LiDAR studies, where sunlight contamination must be separated from the LiDAR return signal (Sun et al., 2016).

LiDAR intensity is also affected by canopy structure, including canopy density and the orientation of canopy elements (Arnqvist et al., 2020). Therefore, vegetation structure must be considered when interpreting day–night differences in intensity and return density.

A related study evaluated day and night performance differences for a space-based lightning mapping sensor (Sun et al., 2021). Although this is not a drone LiDAR study, it is relevant as an example of day/night effects on optical remote sensing performance.

Atmospheric conditions may also influence LiDAR intensity. Temperature, humidity, mist, and fog can affect laser propagation and signal attenuation. For this reason, meteorological station data should be checked for each flight.

## Study sites and flight inventory

The Python scripts read the flights from `data/metadata/flights.csv` (local times). To add a flight, add a row there (new sites also need an entry in `SITES`, in `Python/flights.py`) and run `compute_met_data.py`, `compute_solar_elevation.py` and `plot_met_dumbbell.py`. Do not edit `missions_meteorological_data.csv` by hand: it is generated.

### Quinces bog

* Coordinate reference system: `EPSG:32620`
* Heights: ellipsoidal
* Flight speed: 3.1 m/s

|   Height | Moment | Date       | Time UTC (start) | Local time (start) | Local time (end) |
| -------: | ------ | ---------- | ---------------: | -----------------: | ---------------: |
|     40 m | Day    | 2025-06-03 |            14:07 |              11:07 |            12:05 |
|     75 m | Day    | 2025-06-03 |            15:45 |              12:45 |            13:14 |
|    100 m | Day    | 2025-06-03 |            15:16 |              12:16 |            12:43 |
|     40 m | Night  | 2025-06-02 |            03:34 |              00:34 |            01:16 |
|     75 m | Night  | 2025-06-02 |            04:48 |              01:48 |            02:17 |
|  75 m v2 | Night  | 2025-08-19 |       01:33 (+1) |              22:33 |                  |
|    100 m | Night  | incorrect  |                - |                  - |                - |
| 100 m v2 | Night  | 2025-08-19 |       00:33 (+1) |              21:33 |            21:50 |

Notes:

* Dates are given in local time; (+1) indicates that the UTC time falls on the following day.
* Start and end times are the start of the first flightline and the end of the last one, read from the LAZ GPS times with `R/check_time.R`. Local time is Atlantic Daylight Time (UTC−3).
* The end time of the 75 m v2 nighttime flight must be checked again.
* The 75 m and 100 m daytime flights at Quinces were flown during the same mission.
* The original 100 m nighttime flight was unavailable for processing and was recollected in August 2025.
* 100 and 75 nighttime flights were reprocessed to obtain ellipsoidal heights.
* The 100 m nighttime point cloud is in NAD83(CSRS), like the targets. The other five are in ITRF/WGS84, about 1.35 m north, 0.31 m west and 1.13 m below. Their target statistics use the layer `quinces_itrf`.

### Alfred bog

* Coordinate reference system: `EPSG:32618`
* Heights: ellipsoidal
* Flight speed: 3.1 m/s

|     Height | Moment    | Date       | Time UTC (start) | Local time (start) | Local time (end) |
| ---------: | --------- | ---------- | ---------------: | -----------------: | ---------------: |
|       40 m | Day       | 2025-06-16 |            16:39 |              12:39 |            14:06 |
|       75 m | Day       | 2025-06-16 |            18:26 |              14:26 |            14:45 |
|      100 m | Afternoon | 2025-06-12 |            23:13 |              19:13 |            19:40 |
|       40 m | Night     | 2025-06-12 |       03:53 (+1) |              23:53 |       00:31 (+1) |
|       75 m | Night     | 2025-06-13 |            04:54 |              00:54 |            01:22 |
|      100 m | Night     | 2025-06-12 |       02:15 (+1) |              22:15 |            22:34 |
| 100 m LOff | Day       | 2026-05-01 |            21:31 |              17:31 |            17:50 |
| 100 m LOff | Night     | 2026-05-01 |       02:01 (+1) |              22:01 |            22:32 |
|  75 m LOff | Day       | 2026-05-01 |            22:57 |              18:57 |            19:28 |

Notes:

* Dates are given in local time; (+1) indicates that the UTC time falls on the following day.
* Start and end times are the start of the first flightline and the end of the last one, read from the LAZ GPS times with `R/check_time.R`. Local time is Eastern Daylight Time (UTC−4). In the end time, (+1) indicates that the flight finished on the following local day.
* The 40 m daytime flight was exported in two batches (`Day40-1` and `Day40-2`).
* The 40 m nighttime flight at Alfred was incomplete.
* The 100 m nighttime flight had orthometric heights. It was reprocessed to obtain ellipsoidal heights.
* LOff means *Leaf Off* condition
* Common overlap AOI for LOff missions is the one computed for the first missions (no LOff).

### Artieda ravine

* Coordinate reference system: `EPSG:32630`
* Heights: ellipsoidal
* Flight speed: 1.9 m/s

| Height | Moment    | Date       | Time UTC | Local time |
| -----: | --------- | ---------- | -------: | ---------: |
|   40 m | Afternoon | 2025-09-09 |    17:30 |      19:30 |
|   75 m | Afternoon | 2025-09-09 |    18:02 |      20:02 |
|  100 m | Afternoon | 2025-09-09 |    17:46 |      19:46 |
|   40 m | Night     | 2025-09-09 |    21:50 |      23:50 |
|   75 m | Night     | 2025-09-10 |    22:17 |      00:17 |
|  100 m | Night     | 2025-09-09\* |    22:06 |      00:06 |

\* The 100m night mission started the day ninth and finished during day tenth.

Notes:

* The 40 m and 100 m day/night flights were completed with one set of batteries.
* The drone did not land between those flights, but recalibration was performed for both.
* The 75 m day/night flight was completed separately.
* Wind speed was approximately 5 m/s.
* Flights were again flown at 1.9 m/s because the speed could not be changed.

### Encinacorba burnt hillside (S1)

* Coordinate reference system: `EPSG:32630` (day) and `EPSG:32630` (night)
* Heights: ellipsoidal
* Flight speed: 3.1 m/s

| Height | Moment    | Date       | Time UTC | Local time |
| -----: | --------- | ---------- | -------: | ---------: |
|   40 m | Night | 2025-09-10 |     19:43 |      21:43 |
|   75 m | Night | 2025-09-10 |     20:03 |      22:03 |
|  100 m | Night | 2025-09-10 |     19:55 |      21:55 |
|  40 m | Day | 2025-09-11 |     14:39 |      16:39 |
|  75 m | Day | 2025-09-11 |     14:49 |      16:49 |
|  100 m | Day | 2025-09-11 |     14:56 |      16:56 |

### Encinacorba burnt hillside (lower speed)

* Coordinate reference system: `EPSG:32630`
* Heights: ellipsoidal
* Flight speed: 1.9 m/s

| Height | Moment    | Date       | Time UTC | Local time |
| -----: | --------- | ---------- | -------: | ---------: |
|   40 m | Night | 2025-09-08 |     21:59 |      23:59 |
|   75 m | Night | 2025-09-09 |     22:54 |      00:54 |
|  100 m | Night | 2025-09-08 |     21:24 |      23:24 |
|   40 m | Day   | 2025-09-11 |     15:20 |      17:20 |
|   75 m | Day   | 2025-09-11 |     15:56 |      17:56 |
|  100 m | Day   | 2025-09-11 |     15:38 |      17:38 |


### Encinacorba scenery (S2)

* Coordinate reference system: `EPSG:32630`
* Heights: ellipsoidal
* Flight speed: 3.1 m/s

| Height | Moment    | Date       | Time UTC | Local time |
| -----: | --------- | ---------- | -------: | ---------: |
|   40 m | Night | 2025-09-10 |     21:11 |      23:11 |
|   75 m | Night | 2025-09-10 |     21:22 |      23:22 |
|  100 m | Night | 2025-09-10 |     21:31 |      23:31 |
|   40 m | Day   | 2025-09-11 |     11:56 |      13:56 |
|   75 m | Day   | 2025-09-11 |     12:18 |      14:18 |
|  100 m | Day   | 2025-09-11 |     12:08 |      14:08 |

## Meteorological data

## GNSS and trajectory processing notes

The LiDAR data were processed with PPP using base station RINEX files recorded for up to 3 hours (Canadian sites) and national NTRIP corrections (Spanish sites).

The base station location was PPP-corrected and then updated during trajectory correction.

A GNSS validation point dataset was collected at each site using a Stonex GNSS station (Canadian sites) and Emlid GNSS (Spanish sites). These validation points are used for evaluating vertical accuracy.

## Setting a common flight mission area

Run the following script to create a common flight mission area:

```bash
Rscript R/common_aoi.R <point_clouds_dir> <area> <pnts_filter>
```

`point_clouds_dir`

Folder containing the processed mission `LAZ` files. There must be one folder per combination of acquisition time and flight altitude. These subfolders must be named using the format `<time>_<height>`.

`area`

Study area. Accepted values are:

`pnts_filter`

Logical value, either `TRUE` or `FALSE`.

If set to `TRUE`, the final common AOI is restricted to polygons that intersect ground reference target points. If set to `FALSE`, the final common AOI is created only from the overlap structure of the flight missions.

### Methods

The overlap between HESAI flightlines is irregular. To ensure that missions are compared over equivalent areas, an area of interest (AOI) was created for each mission site using only zones with common flightline overlap.

For each mission, the `LAZ`/`LAS` tile footprints were extracted from the `lidR` `LAScatalog`. The tile footprints were then intersected to compute the number of overlapping tiles in each polygon. Only polygons with more than four overlapping tiles were retained. These polygons represent areas with sufficient within-mission flightline overlap.

The retained polygons were dissolved within each mission to create one overlap-based AOI per mission. These mission-level AOIs were then intersected across all missions to identify areas consistently covered by all missions. The final common AOI was defined as the polygons where the number of overlapping mission-level AOIs was equal to the total number of missions.

When `pnts_filter = TRUE`, the common AOI is further restricted to the validation area by retaining only common AOI polygons that intersect ground reference target points. The selected polygons are then dissolved into a single final AOI layer.

The script stops if any of the four missions (`day`/`night` at 40 and 100 m) is missing or has no area with more than four overlapping tiles.

The final AOIs are saved in `data/metadata/flights_common_aoi.gpkg`. The intermediate products are saved in `data/metadata/flights_common_aoi_steps.gpkg`, with one layer per step and area:

- `<area>_1_footprints`: tile footprints (bounding boxes from the `LAZ` headers) of each mission.
- `<area>_2_overlap_count`: polygons with the number of overlapping tiles (`n_overlaps`) in each mission.
- `<area>_3_mission_aoi`: dissolved area with more than four overlapping tiles in each mission.
- `<area>_4_mission_overlap`: polygons with the number of overlapping mission AOIs (`n_mission_overlaps`).
- `<area>_5_common`: common AOI before applying `pnts_filter`.

This workflow ensures that downstream point cloud metrics are calculated over the same spatial extent for all missions and only in areas with sufficient flightline overlap.

## Processing workflow

First, install the custom package containing the functions required for the workflow.

```R
pak::pkg_install("CristianICS/lidaynight")
```

The second step is retiling the mission `LAZ` files. Use `R/define_grid_size.R` to find a good size to retile with:

```bash
Rscript R/define_grid_size.R <point_clouds_dir> <time> <height> <area> <chunk_size> [--folder=<name>]
```

Then, use the R script `R/compute_stats.R`. The chunk size selected in the last run of the previous command is used to compute statistics for each flight mission.

```bash
Rscript R/compute_stats.R <point_clouds_dir> <time> <height> <area> <buffer_m> [epsg] [--folder=<name>] [--targets=<layer>] [--targets-only]
```

`point_clouds_dir`

Folder containing the processed mission `LAZ` files. There must be one folder per combination of acquisition time and flight altitude. By default, these subfolders must be named `<time>_<height>`; use `--folder` otherwise.

`time`

Acquisition time of the mission: `day` or `night`.

`height`

Flight altitude: `40`, `75`, or `100`.

`area`

Study area. Current options are `alfred` and `quinces`.

`buffer_m`

Buffer radius in meters to compute target statistics. Several radii can be computed in one run, separated by commas and inside quotes: `"0.25,0.5,0.75,1"`. The radii not included in the run are removed from the results.

`epsg`

Optional, only for `compute_stats.R`. EPSG code of the coordinate reference system in which the statistics are computed, e.g. `32630`. If provided, the retiled point clouds are reprojected to this CRS before computing the statistics; the original files are not modified. If omitted, the CRS of the input files is used. Use it when a mission is stored in a CRS that is not appropriate for the site, so its map units do not match ground metres (e.g. Encinacorba missions stored in UTM 20N instead of UTM 30N).

`chunk_size`

Chunk edge length, in metres, used to retile the mission point cloud.

`--folder=<name>`

Optional. Name of the mission folder inside `point_clouds_dir`, for folders that do not follow the `<time>_<height>` format. If omitted, `<time>_<height>` is used. It only changes where the point clouds are read from: results are still stored under `<time>_<height>`. Use the same value in `define_grid_size.R` and `compute_stats.R`.

`--targets=<layer>`

Optional, only for `compute_stats.R`. Layer of `ground_reference_targets.gpkg` with the targets. If omitted, the layer named `<area>` is used. Use `--targets=quinces_itrf` for all the Quinces missions except `night_100`: their point clouds are in ITRF/WGS84, whereas the `quinces` targets are in NAD83(CSRS). The layer is created with `R/add_quinces_itrf_targets.R`.

`--targets-only`

Optional, only for `compute_stats.R`. Skip the ROI-level statistics and recompute only the target-level ones.

### Workflow steps

For each mission, `compute_stats.R` performs the following steps:

1. Retile the files to create an efficient processing grid.
2. Compute ROI-level metrics.
3. Remove isolated noise points in each chunk with `lidR::ivf(res = 5, n = 2)`.
4. Classify ground points in each chunk using the Progressive TIN Densification (PTD) algorithm.[^1]
5. Compute target-level metrics using ground-classified points and GNSS reference height data.

Low noise points, frequent in daytime flights, can displace the initial PTD surface and leave large areas without ground, so they are always removed before the classification.

The classified files are stored in `retiled/cls_filtered`, inside the mission folder. The file `outlier_filter_done.csv` is written there when the classification ends. A finished classification is reused in the next runs. If a run is interrupted, the next one starts again in a new folder (`cls_filtered_2`, `cls_filtered_3`...), and the incomplete one can be deleted. `create_dsm.R` uses the same classification and stops if there is no complete one.

The comparison with the unfiltered classification (`results/stats_unfiltered`) was computed with the scripts of commit `6ae95eb`, and later converted to the same `stats.gpkg` format.

Target-level statistics are computed using all ground-classified points within a 25, 50, 75 and 100 cm radius of each GNSS reference point.

[^1]: Progressive TIN Densification (PTD). [Axelsson (2000)](https://www.isprs.org/proceedings/xxxiii/congress/part4/111_xxxiii-part4.pdf)

### Output directory

The stat files are stored inside the `results` folder using the following tree:

```
results/
└── stats/
    └── <area>
        └── <time>_<height>
            └── stats.gpkg
```

Each `stats.gpkg` contains three layers:

| Layer | Geometry | Content |
| ----- | -------- | ------- |
| `roi_stats` | Polygon | ROI-level metrics, linked to the AOI used to compute them. |
| `target_stats` | Point | Target-level metrics (see section [Target-level metrics](#target-level-metrics)). |
| `outlier_filter` | None | Number of points before and after the noise filter, and number of points removed. |

`target_stats` has one row per target, buffer radius (`buffer_m`) and point selection (`ground_filter`). The target class is in the column `Code`. The rows with `ground_filter = FALSE` use all the points instead of the ground points: the 50 cm ones identify the targets without any point, which are excluded from the day/night pair because the flight did not cover them. The buffer polygons are not stored, but can be recreated with `sf::st_buffer(x, x$buffer_m)`.

Every run of `compute_stats.R` replaces the whole `target_stats` layer, so all the buffer radii must be computed in the same run.

### Render the reports

The final step is to generate the reports for each area. Once the statistics have been created, run the following command in the terminal:

```bash
Rscript R/render_report.R <area>
```

This will populate the `report.qmd` file with the statistics. Currently, only some statistics are available: percentages from ROI-level statistics, and average intensity and RMSE from target-level statistics.

ROI-level statistics are shown as dodged bar plots, while target-level metrics are shown as violin plots representing the distribution of all available ground reference points.

Reports for currently processed sites can be found in the `results/reports/<area>` folder.

## Comparison metrics

Two groups of statistics are computed: ROI-level LiDAR QA metrics and target-level vertical accuracy metrics. These are stored in the custom R package [lidaynight](https://github.com/CristianICS/lidaynight).

### ROI-level metrics

ROI-level metrics are computed with `globalStats()`. The function reads a folder of LAZ files as a `lidR` catalog, clips the data to a region of interest, computes QA metrics for each ROI, and writes the results to a GeoPackage layer.

The main metrics are:

| Metric                     | Description                                                                   |
| -------------------------- | ----------------------------------------------------------------------------- |
| `n_pnts`                   | Total number of points inside the ROI.                                        |
| `dup_pnts`                 | Number of duplicated points computed based on the `lidR::filter_duplicates` approach.|
| `intensity_avg`            | Mean LiDAR intensity.                                                         |
| `ret_1`, `ret_2`, `ret_3`  | Number of first, second, and third returns.                                   |
| `ret_single`               | Number of points from pulses with only one return.                            |
| `ret_abvone`               | Number of points from pulses with more than one return.                       |
| `pnts_na_height`           | Number of points with missing height values.                                  |
| `pnts_negative_height`     | Number of points with negative height values.                                 |
| `height_q01`, `height_q99` | 1st and 99th height percentiles.                                              |
| `pnts_height_lt_q01`       | Number of points below the 1st height percentile.                             |
| `pnts_height_gt_q99`       | Number of points above the 99th height percentile.                            |

Percentage versions of count-based metrics are added automatically using `add_pct_metrics()`. These columns use the suffix `_pct` and are calculated relative to `n_pnts`.

Since `dup_pnts` is computed on ROIs that merge points from multiple flightline LAZ files, its exact-match duplicate detection is only reliable if every source file shares the same coordinate scale factor. Use `check_scale_factors()` to verify this for a folder of LAZ files before trusting `dup_pnts`. If `dup_pnts` was computed from files with inconsistent scale factors, the reported value is an undercount: duplicated points quantized under different scale factors can decode to slightly different coordinates and go unflagged.

### Target-level metrics

Target-level metrics are computed with `targetStats()`. The function compares LiDAR points against GNSS ground reference targets using a fixed buffer around each target point. Metrics are computed using only ground-classified points by setting `ground_filter = TRUE`.

The buffer radius is set to 50 cm because smaller buffers left some ground reference points with no LiDAR points, especially in densely vegetated areas.

Targets are grouped by vegetation or surface class:

| Class         | Description                                   |
| ------------- | --------------------------------------------- |
| `road`        | Roads or good paths with no vegetation cover. |
| `shrub`       | Areas covered with bushes and shrubs with no or sparse trees. |
| `open_treed`  | Areas with sparse trees and understory.       |
| `dense_treed` | Highly dense vegetated areas.                 |

For each target buffer, the computed metrics are:

| Metric                   | Description                                                                                  |
| ------------------------ | -------------------------------------------------------------------------------------------- |
| `n_pnts`                 | Total number of LiDAR points inside the buffer.                                              |
| `n_pnts_last`            | Number of last-return points inside the buffer.                                              |
| `n_pnts_last_incoherent` | Number of last returns with an absolute height error greater than the incoherency threshold. |
| `intensity_avg`          | Mean LiDAR intensity inside the buffer.                                                      |
| `thickness`              | Difference between maximum and minimum height among last returns.                            |
| `sum_errs_last`          | Sum of last-return height errors relative to the GNSS reference height.                      |
| `sum_errs_last_sq`       | Sum of squared last-return height errors.                                                    |
| `rmse_last`              | RMSE of last-return heights relative to the GNSS reference height.                           |
| `bias_last`              | Mean signed height error of last returns.                                                    |

Per-target RMSE values should not be averaged directly because each target buffer can contain a different number of last returns. To summarise a class, divide the total `sum_errs_last_sq` by the total `n_pnts_last` and take the square root, excluding the targets without reference height (`sum_errs_last` is `NA`).

## Statistics and inference

Once `compute_stats.R` has been run for all missions, test for day-night differences from the repository root:

```bash
Rscript R/compute_inference.R
```

Targets are paired (same point, day vs night) and tested separately for each site, altitude and class, using the 50 cm buffer and only the targets inside the common AOI.

| Metric | Test |
| ------ | ---- |
| Ground detection (`n_pnts_last > 0`) | Exact McNemar |
| `intensity_avg`, `rmse_last`, `prop_last_incoherent` | Paired Wilcoxon signed-rank |

P-values are adjusted with Bonferroni and Benjamini-Hochberg (BH). Results are printed to the console and saved in `results/stats/_tables/` as CSV files plus a combined `paper_tables.md`. In these tables, `**` means significant after Bonferroni and `*` after BH only.

The sites to analyze are listed in the `areas` vector at the top of the script.

## Field notes

The following field notes are retained for traceability.

<details>
<summary>Spanish campaign notes</summary>

September, 2025

### Day 8 — Encinacorba night

#### Burnt hillside site

* Payload was calibrated before starting the 100 m flight.
* Wind speed was approximately 6–9 m/s.
* Flights were accidentally flown at 1.9 m/s.
* The 100 m flight was normal.
* The 40 m flight could not be calibrated at the end.
* Rain started at the end of the 40 m flight.

### Day 9 — Artieda day and night

* The 40 m and 100 m flights were completed with one set of batteries.
* The drone did not land between those flights, but recalibration was performed for both.
* The 75 m flight was completed separately.
* Wind speed was approximately 5 m/s.
* Flights were again flown at 1.9 m/s because the speed could not be changed.

### Day 10 — Encinacorba night

#### Burnt hillside site

* Flights were flown at 3.1 m/s.
* All missions were completed with one set of batteries.
* Calibration was performed at the end of each mission.
* A second calibration was not performed at the start of the next mission because the missions were continuous.
* Wind speed was low, approximately 0–1 m/s.

#### Scenery site

* The 40 m and 100 m flights were completed first.
* The drone then landed and batteries were changed before the 75 m flight.
* Calibrations were performed in the same way as at the burnt hillside site.
* Wind speed was high at times, approximately 7–11 m/s.

### Day 11 — Encinacorba day

#### Burnt hillside site

* The 40 m, 75 m, and 100 m flights were completed with one set of batteries.
* Flights were flown at 3.1 m/s.
* Another set of 40 m and 100 m flights was flown at 1.9 m/s with one set of batteries, followed by the 75 m flight with another battery set.
* Calibrations were performed in the same way as on Day 10.

#### Scenery site

* The first flight failed because the camera was not turned on.
* RTK data were collected.
* The 40 m, 75 m, and 100 m flights were flown at 3.1 m/s.
* The 40 m, 75 m, and 100 m flights were completed with one set of batteries.

### Operational workflow

1. Download RINEX files for the time of flight from Spanish active stations for Encinacorba.
2. Download or retrieve the RINEX file for the Artieda base station.
3. Upload GPS rover validation data from Spanish flights.
4. Process trajectories in POSPac.
5. Process LiDAR data through e-LAS and export individual LAZ files per flightline.
6. Create bounding boxes for evaluation areas where:

   * At least five flightlines overlap.
   * GNSS validation data are available.

</details>

## Known issues and TODOs

* Add peer-reviewed references on atmospheric effects on LiDAR intensity.
* Add met station characteristics
* quinces night_75: clean density it's very low (279 pts/m², against 1599 for day_75 and 1207 for night_100). This may be a partial flight or a processing problem worth checking.

## References

Arnqvist, J., Freier, J., & Dellwik, E. (2020). Robust processing of airborne laser scans to plant area density profiles. *Biogeosciences, 17*(23), 5939–5952. https://doi.org/10.5194/bg-17-5939-2020

Sun, H., Yang, J., Zhang, Q., Song, L., Gao, H., Jing, X., Lin, G., & Yang, K. (2021). Effects of day/night factor on the detection performance of FY4A Lightning Mapping Imager in Hainan, China. *Remote Sensing, 13*(11), 2200. https://doi.org/10.3390/rs13112200

Sun, W., Hu, Y., MacDonnell, D. G., Weimer, C., & Baize, R. R. (2016). Technique to separate LiDAR signal and sunlight. *Optics Express, 24*(12), 12949. https://doi.org/10.1364/OE.24.012949


