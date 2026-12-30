"""
Compute the meteorological statistics of each flight.

Reads the flights from ``flights.csv`` and builds
``missions_meteorological_data.csv`` from scratch, so the output must
not be edited by hand. Flight times are only in ``flights.csv``; join
both tables by site, time and height if needed.

Notes
-----
Canadian flights use the average of the 15-minute records of the site
station between the start and end of the flight. The station times are
in local daylight time, like the flight times.

Spanish flights use the hourly AEMET record (Daroca station, indicativo
9390, in UTC) closest to the start of the flight. Units in the AEMET
files:

    * Wind speed: km/h (converted to m/s).
    * Temperature: tenths of degree Celsius (converted to degree
      Celsius).
    * Relative humidity: %.
"""
from functools import cache
from typing import NamedTuple

import numpy as np
import pandas as pd

from flights import DATA_DIR, FLIGHT_KEY, MISSIONS_PATH, SITES, read_flights

AEMET_DIR = DATA_DIR / "metadata" / "daroca_met_data"

# Selected by position because units differ between headers
STATION_COLUMNS = {
    0: "timestamp",
    6: "wind_speed",  # m/s
    7: "gust_speed",  # m/s
    8: "temperature",  # degree Celsius
    9: "vapor_pressure",  # kPa
}


class AemetVariable(NamedTuple):
    """
    Location and conversion of a variable in the AEMET files.

    Attributes
    ----------
    file_name : str
        File with the hourly records.
    hour_prefix : str
        Prefix of the hourly columns, followed by the two-digit hour.
    output_column : str
        Name of the variable in the missions table.
    unit_factor : float
        Factor that converts the records to the output units.
    """

    file_name: str
    hour_prefix: str
    output_column: str
    unit_factor: float


AEMET_VARIABLES = [
    AemetVariable("viento.csv", "VEL_", "wind_speed_ms", 1 / 3.6),
    AemetVariable("temperatura seco y humedo.csv", "T", "temperature_c", 0.1),
    AemetVariable("humedad relativa.csv", "HU", "relative_humidity_perct", 1),
]

MET_COLUMNS = [
    "utc_met_observation",
    "n_records",
    "wind_speed_ms",
    "temperature_c",
    "relative_humidity_perct",
    "wind_max_gust_ms",
    "n_gust_flagged",
    "absolute_humidity_g_m3",
]

GUST_ERROR = 30  # Value (m/s) recorded by the station for invalid gusts
WATER_VAPOR_GAS_CONSTANT = 461.5  # J/(kg K)


@cache
def read_station(site: str) -> pd.DataFrame:
    """Read the station records of a site, indexed by local time."""
    station_dir = DATA_DIR / "sites" / site / "met_station"
    path = station_dir / f"{site}_met_station.csv"
    df = pd.read_csv(path, usecols=list(STATION_COLUMNS))
    df.columns = list(STATION_COLUMNS.values())
    df["timestamp"] = pd.to_datetime(
        df["timestamp"], format="%m/%d/%Y %I:%M:%S %p"
    )
    return df.set_index("timestamp").sort_index()


@cache
def read_aemet() -> pd.DataFrame:
    """Read the hourly AEMET records, indexed by UTC time."""
    variables = {}
    for variable in AEMET_VARIABLES:
        df = pd.read_csv(
            AEMET_DIR / variable.file_name, sep=";", encoding="latin-1"
        )
        df = df.rename(columns={df.columns[1]: "YEAR"})  # "AÑO" column

        prefix = variable.hour_prefix
        long = df.melt(
            id_vars=["YEAR", "MES", "DIA"],
            value_vars=[f"{prefix}{hour:02d}" for hour in range(24)],
            var_name="hour",
        )
        timestamp = pd.to_datetime({
            "year": long["YEAR"],
            "month": long["MES"],
            "day": long["DIA"],
            "hour": long["hour"].str.removeprefix(prefix).astype(int),
        })
        values = long.set_index(timestamp)["value"]
        variables[variable.output_column] = values * variable.unit_factor
    return pd.DataFrame(variables)


def station_stats(records: pd.DataFrame) -> dict[str, float]:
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
        "absolute_humidity_g_m3": round(absolute_humidity.mean(), 3),
    }


def check_records(records: pd.DataFrame, flight: pd.Series) -> None:
    """Raise an error if a flight has no weather records."""
    if records.empty:
        raise ValueError(
            "No weather records for flight "
            + " ".join(str(flight[column]) for column in FLIGHT_KEY)
        )


def format_stats(stats: dict[str, float]) -> dict[str, str]:
    """Format the statistics as text, without trailing zeros."""
    return {column: f"{value:g}" for column, value in stats.items()}


def compute_station_met(flight: pd.Series) -> dict[str, str]:
    """Compute the weather of a flight from the station at its site."""
    station = read_station(flight["site"])
    records = station.loc[flight["local_start"]:flight["local_end"]]
    check_records(records, flight)
    return format_stats(station_stats(records))


def compute_aemet_met(flight: pd.Series) -> dict[str, str]:
    """Compute the weather of a flight from the closest AEMET record."""
    # Half past rounds up, unlike Timestamp.round (to the even hour)
    closest_hour = (
        flight["utc_start"] + pd.Timedelta(minutes=30)
    ).floor("h")
    records = read_aemet().reindex([closest_hour]).dropna()
    check_records(records, flight)
    stats = {"n_records": 1, **records.iloc[0].round(2)}
    return {
        "utc_met_observation": f"{closest_hour:%Y-%m-%d %H:%M}",
        **format_stats(stats),
    }


def compute_flight_met(flight: pd.Series) -> dict[str, str]:
    """
    Compute the weather of a flight, formatted as text.

    Parameters
    ----------
    flight : pd.Series
        Row of the table returned by ``read_flights``.

    Returns
    -------
    dict[str, str]
        Values named as in ``MET_COLUMNS``. Those not available for the
        weather source of the site are omitted.

    Raises
    ------
    ValueError
        If there are no weather records for the flight.
    """
    if SITES[flight["site"]].weather == "aemet":
        return compute_aemet_met(flight)
    return compute_station_met(flight)


def build_table(flights: pd.DataFrame) -> pd.DataFrame:
    """Build the table with the weather of each flight."""
    met = pd.DataFrame(
        [compute_flight_met(flight) for _, flight in flights.iterrows()],
        index=flights.index,
        columns=MET_COLUMNS,
    )
    return flights[FLIGHT_KEY].join(met).fillna("")


def main() -> None:
    """Build, save and print the weather table."""
    table = build_table(read_flights())
    table.to_csv(MISSIONS_PATH, index=False, lineterminator="\r\n")
    print(table.to_string(index=False))
    print(f"\nSaved table to {MISSIONS_PATH}")


if __name__ == "__main__":
    main()
