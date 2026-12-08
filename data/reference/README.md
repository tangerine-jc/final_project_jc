# Route map reference data

## Airport coordinates

[`airports-2025.csv`](airports-2025.csv) contains one row per BTS AirportID observed in the January–December 2025 on-time records. The row retains its three-character BTS code, all observed AirportSeqIDs, the highest observed current sequence, source, dates and coordinates. All 352 IDs and 6,938 directional pairs in the annual route counts have coordinates.

The official [BTS Master Coordinate definitions](https://www.transtats.bts.gov/Fields.asp?gnoyr_VQ=FLL) explain why AirportID is the stable join key. The [BTS archive](https://rosap.ntl.bts.gov/view/dot/58890) supplies 163 coordinates. Its rows must match an observed ID, sequence and code and overlap the study year according to their recorded dates. The [FAA NASR Airports and Other Landing Facilities release effective December 25, 2025](https://www.faa.gov/air_traffic/flight_info/aeronav/aero_data/NASR_Subscription/2025-12-25/) supplies 189 coordinates where the archived sequence was unavailable. The FAA coordinates use a year-end snapshot. Some airport names may have changed during the year.

The five different FAA identifiers were checked against the [BTS AirportID directory](https://www.transtats.bts.gov/Download_Lookup.asp?Y11x72=Y_NV42146_VQ) and the archived location for the same BTS ID. Both coordinates in each pair agree within 0.01 degrees. Those pairs are AZA/IWA, FCA/GPI, MQT/SAW, SCE/UNV and GUF/JKA. An ambiguous match, missing coordinate, duplicate code or out-of-range coordinate stops the snapshot refresh so it can be investigated. The `faa_id` column records the matched FAA facility. [Download URLs and SHA-256 of the source ZIPs](airports-sources.csv).

Run `Rscript --vanilla scripts/prepare_airport_reference.R` from the repository root to refresh the snapshot. You can pass paths to the same two ZIPs, BTS first and FAA second, to use local copies. Standard site rendering uses the committed snapshot and requires no coordinate download.

## Route counts and imagery

The globe and static overview use the [annual route–carrier–month–hour counts](../../outputs/annual/route_carrier_month_counts.csv.gz). For example, JFK → LAX pools 476 delayed arrivals out of 3,386 valid morning arrivals and 1,578 out of 6,651 later arrivals. Its volume is 10,268 eligible schedules across all hours. The route-detail rates are 14.06% and 23.73%, a morning-minus-later difference of −9.67 pp.

The 720 px North America PNG was rendered from the site's Watched-derived surface, cloud and atmosphere shaders without route overlays. The fixed perspective is centered at 37° N, 100° W. The R build overlays every drawable directional pair on this base. Earth textures © [Solar System Scope](https://www.solarsystemscope.com/textures/) under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/), derived from NASA imagery and resized, re-encoded and channel-repacked by [Watched](https://github.com/dev-Armaan/satellites/blob/2da3000fd62e3d9702155ffa9156ba00d9886133/THIRD_PARTY_NOTICES.md).
