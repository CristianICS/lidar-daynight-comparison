"""
Compute the meteorological statistics for the Canadian flights.

For each flight, averages the 15-minute weather station records between
its start and end times, and updates the Canadian rows of
``missions_meteorological_data.csv``.

Notes
-----
Flight and station times are both in local daylight time (UTC-4 at
Alfred, UTC-3 at Quinces). Flight times come from the README tables.
"""
from pathlib import Path

import numpy as np
import pandas as pd

DATA_DIR = Path(__file__).resolve().parent.parent / "data"
MISSIONS_PATH = DATA_DIR / "metadata" / "missions_meteorological_data.csv"

# Site, time, height (m), start and end of the flight (local time)
FLIGHTS = [
    ("alfred", "day", "40", "2025-06-16 12:39", "2025-06-16 14:06"),
    ("alfred", "day", "75", "2025-06-16 14:26", "2025-06-16 14:45"),
    ("alfred", "day", "100", "2025-06-12 19:13", "2025-06-12 19:40"),
    ("alfred", "night", "40", "2025-06-12 23:53", "2025-06-13 00:31"),
    ("alfred", "night", "75", "2025-06-13 00:54", "2025-06-13 01:22"),
    ("alfred", "night", "100", "2025-06-12 22:15", "2025-06-12 22:34"),
    ("quinces", "day", "40", "2025-06-03 11:07", "2025-06-03 12:05"),
    ("quinces", "day", "75", "2025-06-03 12:45", "2025-06-03 13:14"),
    ("quinces", "day", "100", "2025-06-03 12:16", "2025-06-03 12:43"),
    ("quinces", "night", "40", "2025-06-02 00:34", "2025-06-02 01:16"),
    ("quinces", "night", "75", "2025-06-02 01:48", "2025-06-02 02:17"),
    ("quinces", "night", "100", "2025-08-19 21:33", "2025-08-19 21:50"),
]

# Position and name of the station columns (units differ between headers)
STATION_COLUMNS = {
    0: "timestamp",
    6: "wind_speed",  # m/s
    7: "gust_speed",  # m/s
    8: "temperature",  # degree Celsius
    9: "vapor_pressure",  # kPa
}

GUST_ERROR = 30  # Value (m/s) recorded by the station for invalid gusts
WATER_VAPOR_GAS_CONSTANT = 461.5  # J/(kg K)


def read_station(site: str) -> pd.DataFrame:
    """Read the weather station records of a site, indexed by local time."""
    station_dir = DATA_DIR / "sites" / site / "met_station"
    path = station_dir / f"{site}_met_station.csv"
    df = pd.read_csv(path, usecols=list(STATION_COLUMNS))
    df.columns = list(STATION_COLUMNS.values())
    df["timestamp"] = pd.to_datetime(
        df["timestamp"], format="%m/%d/%Y %I:%M:%S %p"
    )
    return df.set_index("timestamp").sort_index()


def compute_stats(records: pd.DataFrame) -> dict[str, float]:
    """
    Compute the meteorological statistics of a set of station records.

    Parameters
    ----------
    records : pd.DataFrame
        Station records, as returned by ``read_station``.

    Returns
    -------
    dict[str, float]
        Statistics, named as the columns of the missions table.

    Notes
    -----
    Relative humidity uses the Tetens saturation vapor pressure and is
    capped at 100 %. Absolute humidity uses the ideal gas law. Invalid
    gusts are excluded from the maximum, which is ``GUST_ERROR`` if
    there are no valid gusts.
    """
    temperature = records["temperature"]
    vapor_pressure = records["vapor_pressure"]

    saturation = 0.6108 * np.exp(17.27 * temperature / (temperature + 237.3))
    relative_humidity = (100 * vapor_pressure / saturation).clip(upper=100)

    # kPa to Pa and kg to g: factor of 1e6
    absolute_humidity = (
        1e6 * vapor_pressure
        / (WATER_VAPOR_GAS_CONSTANT * (temperature + 273.15))
    )
    absolute_humidity = round(absolute_humidity.mean(), 3)

    gusts = records["gust_speed"]
    flagged = gusts >= GUST_ERROR
    max_gust = GUST_ERROR if flagged.all() else gusts[~flagged].max()

    return {
        "n_records": len(records),
        "wind_speed_ms": round(records["wind_speed"].mean(), 3),
        "temperature_c": round(temperature.mean(), 2),
        "relative_humidity_perct": round(relative_humidity.mean(), 2),
        "wind_max_gust_ms": max_gust,
        "n_gust_flagged": flagged.sum(),
        "water_content_kg_m3": absolute_humidity / 1000,
        "absolute_humidity_g_m3": absolute_humidity,
    }


def main() -> None:
    """Update the Canadian rows of the missions table."""
    stations = {site: read_station(site) for site in ("alfred", "quinces")}

    # Read as text to keep the remaining rows unchanged
    missions = pd.read_csv(MISSIONS_PATH, dtype=str, keep_default_na=False)

    for site, time, height, start, end in FLIGHTS:
        start, end = pd.Timestamp(start), pd.Timestamp(end)
        row = (
            (missions["site"] == site)
            & (missions["time"] == time)
            & (missions["height"] == height)
        )
        missions.loc[row, "local_time_start"] = f"{start.hour}:{start:%M}"
        missions.loc[row, "local_time_end"] = f"{end.hour}:{end:%M}"

        stats = compute_stats(stations[site].loc[start:end])
        for column, value in stats.items():
            missions.loc[row, column] = f"{value:g}"

    missions.to_csv(MISSIONS_PATH, index=False, lineterminator="\r\n")
    print(missions[missions["site"].isin(stations)].to_string(index=False))


if __name__ == "__main__":
    main()
