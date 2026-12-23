#!/usr/bin/env python3
"""Writes PitBoard/Core/CircuitShapes.swift from the outlines in https://github.com/bacinger/f1-circuits (MIT).

    curl -O https://raw.githubusercontent.com/bacinger/f1-circuits/master/f1-circuits.geojson
    python3 Scripts/circuits.py f1-circuits.geojson

The outlines start somewhere near the start line and one of them runs the wrong way round. The table below says where
the line really is (as a part of the lap) and which way the cars go; both were found by laying the telemetry of a
qualifying lap over the outline. The rotation is the one the official maps use.
"""
import json
import math
import sys

# Jolpica circuitId: outline, OpenF1 circuit_key, direction, start line, rotation, place, country, name, time zone
CIRCUITS = {
    "albert_park": ("au-1953", 10, 1, .9967, 44, "Melbourne", "Australia", "Albert Park Grand Prix Circuit",
                    "Australia/Melbourne"),
    "americas": ("us-2012", 9, 1, .9433, 0, "Austin", "USA", "Circuit of the Americas",
                 "America/Chicago"),
    "bahrain": ("bh-2002", 63, 1, .9767, 92, "Sakhir", "Bahrain", "Bahrain International Circuit",
                "Asia/Bahrain"),
    "baku": ("az-2016", 144, 1, .9833, 357, "Baku", "Azerbaijan", "Baku City Circuit",
             "Asia/Baku"),
    "catalunya": ("es-1991", 15, 1, .9783, 303, "Barcelona", "Spain", "Circuit de Barcelona-Catalunya",
                  "Europe/Madrid"),
    "hungaroring": ("hu-1986", 4, 1, .9367, 40, "Budapest", "Hungary", "Hungaroring",
                    "Europe/Budapest"),
    "imola": ("it-1953", 6, 1, .9583, 0, "Imola", "Italy", "Autodromo Enzo e Dino Ferrari",
              "Europe/Rome"),
    "interlagos": ("br-1940", 14, 1, .9950, 258, "São Paulo", "Brazil", "Autódromo José Carlos Pace",
                   "America/Sao_Paulo"),
    "istanbul": ("tr-2005", 59, 1, .9633, 336, "Istanbul", "Turkey", "Istanbul Park",
                 "Europe/Istanbul"),
    "jeddah": ("sa-2021", 149, 1, .9933, 104, "Jeddah", "Saudi Arabia", "Jeddah Corniche Circuit",
               "Asia/Riyadh"),
    "losail": ("qa-2004", 150, 1, .9533, 61, "Lusail", "Qatar", "Lusail International Circuit",
               "Asia/Qatar"),
    "madring": ("es-2026", 153, 1, .9567, 270, "Madrid", "Spain", "Madring",
                "Europe/Madrid"),
    "marina_bay": ("sg-2008", 61, -1, .0217, 335, "Marina Bay", "Singapore", "Marina Bay Street Circuit",
                   "Asia/Singapore"),
    "miami": ("us-2022", 151, 1, .9750, 2, "Miami", "USA", "Miami International Autodrome",
              "America/New_York"),
    "monaco": ("mc-1929", 22, 1, .7367, 315, "Monte Carlo", "Monaco", "Circuit de Monaco",
               "Europe/Monaco"),
    "monza": ("it-1922", 39, 1, .9483, 95, "Monza", "Italy", "Autodromo Nazionale di Monza",
              "Europe/Rome"),
    "portimao": ("pt-2008", 147, 1, .9483, 74, "Portimão", "Portugal", "Autódromo Internacional do Algarve",
                 "Europe/Lisbon"),
    "red_bull_ring": ("at-1969", 19, 1, .9750, 1, "Spielberg", "Austria", "Red Bull Ring",
                      "Europe/Vienna"),
    "rodriguez": ("mx-1962", 65, 1, .9867, 36, "Mexico City", "Mexico", "Autódromo Hermanos Rodríguez",
                  "America/Mexico_City"),
    "sepang": ("my-1999", 12, 1, .9683, 355, "Kuala Lumpur", "Malaysia", "Sepang International Circuit",
               "Asia/Kuala_Lumpur"),
    "shanghai": ("cn-2004", 49, 1, .9267, 237, "Shanghai", "China", "Shanghai International Circuit",
                 "Asia/Shanghai"),
    "silverstone": ("gb-1948", 2, 1, .5200, 92, "Silverstone", "UK", "Silverstone Circuit",
                    "Europe/London"),
    "spa": ("be-1925", 7, 1, .9800, 91, "Spa", "Belgium", "Circuit de Spa-Francorchamps",
            "Europe/Brussels"),
    "suzuka": ("jp-1962", 46, 1, .9633, 49, "Suzuka", "Japan", "Suzuka Circuit",
               "Asia/Tokyo"),
    "vegas": ("us-2023", 152, 1, .9767, 90, "Las Vegas", "USA", "Las Vegas Strip Street Circuit",
              "America/Los_Angeles"),
    "villeneuve": ("ca-1978", 23, 1, .0533, 62, "Montreal", "Canada", "Circuit Gilles Villeneuve",
                   "America/Toronto"),
    "yas_marina": ("ae-2009", 70, 1, .9767, 280, "Abu Dhabi", "UAE", "Yas Marina Circuit",
                   "Asia/Dubai"),
    "zandvoort": ("nl-1948", 55, 1, .0200, 0, "Zandvoort", "Netherlands", "Circuit Park Zandvoort",
                  "Europe/Amsterdam"),
}


def metres(coordinates):
    """Longitude and latitude → metres east and north of the middle."""
    points = [tuple(p[:2]) for p in coordinates]
    if points[0] == points[-1]:
        points.pop()
    latitude = sum(p[1] for p in points) / len(points)
    longitude = sum(p[0] for p in points) / len(points)
    east = 111320 * math.cos(math.radians(latitude))
    return [((p[0] - longitude) * east, (p[1] - latitude) * 110574) for p in points], latitude, longitude


def from_start_line(points, direction, start):
    n = len(points)
    distance = [0]
    for i in range(n):
        distance.append(distance[-1] + math.dist(points[i], points[(i + 1) % n]))
    wanted = start * distance[-1]
    i = max(k for k in range(n) if distance[k] <= wanted)
    part = (wanted - distance[i]) / (distance[i + 1] - distance[i])
    a, b = points[i], points[(i + 1) % n]
    result = [(a[0] + (b[0] - a[0]) * part, a[1] + (b[1] - a[1]) * part)]
    order = [(i + 1 + k) % n for k in range(n)] if direction > 0 else [(i - k) % n for k in range(n)]
    for k in order:
        if math.dist(points[k], result[-1]) > 2:
            result.append(points[k])
    if math.dist(result[-1], result[0]) < 2:
        result.pop()
    return result


def main():
    features = {f["properties"]["id"]: f for f in json.load(open(sys.argv[1]))["features"]}
    out = ["// Written by Scripts/circuits.py. Outlines: https://github.com/bacinger/f1-circuits,",
           "// Copyright (c) 2019-2025 Tomislav Bacinger, MIT License (see NOTICE.md).",
           "", "extension Circuits {",
           "    /// \"x,y x,y …\" in metres, x to the east and y to the north, from the start line on in racing direction",
           "    static let table: [CircuitInfo] = ["]
    for key, (shape, openf1, direction, start, rotation, place, country, name, zone) in CIRCUITS.items():
        points, latitude, longitude = metres(features[shape]["geometry"]["coordinates"])
        line = from_start_line(points, direction, start)
        text = " ".join(f"{round(x)},{round(y)}" for x, y in line)
        out += [f'        CircuitInfo(id: "{key}", openF1Key: {openf1}, name: "{name}", locality: "{place}",',
                f'                    country: "{country}", latitude: {latitude:.4f}, longitude: {longitude:.4f},',
                f'                    timeZone: "{zone}", rotation: {rotation},',
                f'                    shape: "{text}"),']
    out += ["    ]", "}", ""]
    open("PitBoard/Core/CircuitShapes.swift", "w").write("\n".join(out))


main()
