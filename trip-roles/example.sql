PRAGMA foreign_keys = ON;

CREATE TABLE stations (
  station_id INTEGER PRIMARY KEY,
  name VARCHAR NOT NULL
);
CREATE TABLE trips (
  trip_id INTEGER PRIMARY KEY,
  pickup_id INTEGER NOT NULL REFERENCES stations(station_id),
  dropoff_id INTEGER NOT NULL REFERENCES stations(station_id)
);

INSERT INTO stations VALUES (1, 'Harbor'), (2, 'Museum');
INSERT INTO trips VALUES (11, 1, 2), (12, 2, 1), (13, 1, 1);

-- Answer
SELECT t.trip_id, p.name AS pickup, d.name AS dropoff
FROM trips AS t
JOIN stations AS p ON p.station_id = t.pickup_id
JOIN stations AS d ON d.station_id = t.dropoff_id
ORDER BY t.trip_id;
