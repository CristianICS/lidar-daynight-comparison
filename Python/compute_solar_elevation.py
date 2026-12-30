"""
Compute the solar elevation at the start and end of each flight.

Reads the flights from ``flights.csv`` and saves one row per flight.

Notes
-----
The solar elevation h is obtained from the standard solar geometry
equation

    sin(h) = sin(lat) sin(decl) + cos(lat) cos(decl) cos(H)

where H is the hour angle, derived from UTC time, longitude and the
equation of time. The declination and the equation of time are
approximated with the Fourier series of Spencer (1971).

Elevations are geometric: atmospheric refraction is not corrected.
Negative values mean that the sun is below the horizon.
"""
import math

import pandas as pd

from flights import DATA_DIR, FLIGHT_KEY, SITES, read_flights

OUTPUT_PATH = DATA_DIR / "metadata" / "solar_elevation.csv"


def solar_elevation(utc: pd.Timestamp, lon: float, lat: float) -> float:
    """
    Compute the solar elevation for a given time and location.

    Parameters
    ----------
    utc : pd.Timestamp
        Time in UTC.
    lon, lat : float
        Longitude (positive east) and latitude in decimal degrees.

    Returns
    -------
    float
        Solar elevation in degrees.
    """
    utc_minutes = utc.hour * 60 + utc.minute + utc.second / 60

    year_angle = 2 * math.pi / 365 * (
        utc.day_of_year - 1 + (utc_minutes / 60 - 12) / 24
    )
    declination = (
        0.006918
        - 0.399912 * math.cos(year_angle)
        + 0.070257 * math.sin(year_angle)
        - 0.006758 * math.cos(2 * year_angle)
        + 0.000907 * math.sin(2 * year_angle)
        - 0.002697 * math.cos(3 * year_angle)
        + 0.001480 * math.sin(3 * year_angle)
    )
    equation_of_time_minutes = 229.18 * (
        0.000075
        + 0.001868 * math.cos(year_angle)
        - 0.032077 * math.sin(year_angle)
        - 0.014615 * math.cos(2 * year_angle)
        - 0.040849 * math.sin(2 * year_angle)
    )

    # The sun moves one degree every 4 minutes; zero is solar noon
    solar_minutes = utc_minutes + equation_of_time_minutes + 4 * lon
    hour_angle = math.radians(solar_minutes / 4 - 180)

    lat_rad = math.radians(lat)
    sin_elevation = (
        math.sin(lat_rad) * math.sin(declination)
        + math.cos(lat_rad) * math.cos(declination) * math.cos(hour_angle)
    )
    return math.degrees(math.asin(sin_elevation))


def build_table(flights: pd.DataFrame) -> pd.DataFrame:
    """Build the table with the solar elevation (degrees) per flight."""
    table = flights[[*FLIGHT_KEY, "utc_start", "utc_end"]].copy()
    for moment in ("start", "end"):
        table[f"solar_elevation_{moment}"] = [
            round(solar_elevation(utc, SITES[site].lon, SITES[site].lat), 1)
            for site, utc in zip(table["site"], table[f"utc_{moment}"])
        ]
    return table


def main() -> None:
    """Build, save and print the solar elevation table."""
    table = build_table(read_flights())
    table.to_csv(OUTPUT_PATH, index=False, date_format="%Y-%m-%d %H:%M")
    print(table.to_string(index=False))

    elevation_cols = ["solar_elevation_start", "solar_elevation_end"]
    night = table.loc[table["time"] == "night", elevation_cols]
    print(
        f"\nHighest sun during night flights: {night.max().max():.1f} degrees"
    )
    print(f"Saved table to {OUTPUT_PATH}")


if __name__ == "__main__":
    main()
