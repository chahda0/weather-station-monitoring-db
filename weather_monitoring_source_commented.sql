-- =================================================================
--  Weather Station Monitoring System - version 2
--  Chahd Ouardi (202453080068), NUIST, Database course project
--
--  One script that builds the whole database:
--    Part 1  the 4 tables (station, sensor, weather_reading, weather_event)
--    Part 2  test data (one summer week, July 2026)
--    Part 3  the 5 main queries
--    Part 4  dashboard views + generate_big_readings
--    Part 5  new in version 2: functions, triggers, procedures,
--            one more view and a winter week of data
--  Run it in MySQL 8.0 (Workbench: File > Open SQL Script, then the lightning icon).
--  The reporting user is in a separate file (users_and_roles.sql)
--  because MySQL does not save user accounts in a database export.
-- =================================================================

SET NAMES utf8mb4;   -- so symbols like °C are stored correctly from any client

DROP DATABASE IF EXISTS weather_monitoring;
CREATE DATABASE weather_monitoring
    CHARACTER SET utf8mb4
    COLLATE utf8mb4_unicode_ci;
USE weather_monitoring;

-- -----------------------------------------------------------------
-- 1. STATION: one physical weather station at a fixed location
-- -----------------------------------------------------------------
CREATE TABLE station (
    station_id         INT            NOT NULL AUTO_INCREMENT,
    name               VARCHAR(100)   NOT NULL,
    city               VARCHAR(50)    NOT NULL,
    latitude           DECIMAL(8,6)   NOT NULL COMMENT 'degrees north, e.g. 32.206000',
    longitude          DECIMAL(9,6)   NOT NULL COMMENT 'degrees east, e.g. 118.717000',
    installation_date  DATE           NOT NULL,
    status             ENUM('active','maintenance','inactive')
                                      NOT NULL DEFAULT 'active'
                                      COMMENT 'inactive stations cannot send readings (trigger)',

    CONSTRAINT pk_station        PRIMARY KEY (station_id),
    CONSTRAINT uq_station_name   UNIQUE (name),
    CONSTRAINT chk_station_lat   CHECK (latitude  BETWEEN -90  AND 90),
    CONSTRAINT chk_station_lon   CHECK (longitude BETWEEN -180 AND 180),
    -- added in v2: no station is older than the year 2000 in our network
    CONSTRAINT chk_station_install CHECK (installation_date >= '2000-01-01'),
    INDEX idx_station_city (city)
) ENGINE = InnoDB COMMENT = 'one physical weather station at a fixed place';

-- -----------------------------------------------------------------
-- 2. SENSOR: one measuring device installed at a station
--    A station has many sensors (1 : N).
-- -----------------------------------------------------------------
CREATE TABLE sensor (
    sensor_id      INT          NOT NULL AUTO_INCREMENT,
    station_id     INT          NOT NULL,
    sensor_type    ENUM('temperature','humidity','pressure',
                        'wind_speed','precipitation') NOT NULL,
    unit           VARCHAR(10)  NOT NULL COMMENT '°C, %, hPa, m/s or mm (must match sensor_type)',
    installed_at   DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT pk_sensor PRIMARY KEY (sensor_id),
    -- each station has at most one sensor of each type
    CONSTRAINT uq_sensor_station_type UNIQUE (station_id, sensor_type),
    -- added in v2: the unit has to fit the sensor type (no 'mm' on a thermometer)
    CONSTRAINT chk_sensor_unit CHECK (
           (sensor_type = 'temperature'   AND unit = '°C')
        OR (sensor_type = 'humidity'      AND unit = '%')
        OR (sensor_type = 'pressure'      AND unit = 'hPa')
        OR (sensor_type = 'wind_speed'    AND unit = 'm/s')
        OR (sensor_type = 'precipitation' AND unit = 'mm')),
    CONSTRAINT fk_sensor_station FOREIGN KEY (station_id)
        REFERENCES station (station_id)
        ON UPDATE CASCADE
        ON DELETE RESTRICT                       -- cannot delete a station that still has sensors
) ENGINE = InnoDB COMMENT = 'one measuring device installed at a station';

-- -----------------------------------------------------------------
-- 3. WEATHER_READING: one measured value from one sensor at one time
--    A sensor produces many readings (1 : N). This is the big table.
-- -----------------------------------------------------------------
CREATE TABLE weather_reading (
    reading_id     BIGINT        NOT NULL AUTO_INCREMENT,
    sensor_id      INT           NOT NULL,
    reading_time   DATETIME      NOT NULL,
    value          DECIMAL(7,2)  NOT NULL COMMENT 'measured value in the unit of the sensor',
    quality_flag   ENUM('good','suspect','bad') NOT NULL DEFAULT 'good'
                 COMMENT 'only good readings are used in averages and alerts',

    CONSTRAINT pk_weather_reading PRIMARY KEY (reading_id),
    -- a sensor cannot send two readings for the same moment;
    -- this index also speeds up "latest reading of sensor X" and time-range queries per sensor
    CONSTRAINT uq_reading_sensor_time UNIQUE (sensor_id, reading_time),
    CONSTRAINT fk_reading_sensor FOREIGN KEY (sensor_id)
        REFERENCES sensor (sensor_id)
        ON UPDATE CASCADE
        ON DELETE CASCADE,                       -- removing a sensor removes its readings
    -- added in v2: rough limits so a typing mistake like 2950 instead of 29.50 is refused
    -- (the exact limit for each sensor type is checked by trigger trg_reading_check)
    CONSTRAINT chk_reading_value CHECK (value BETWEEN -100 AND 1100),
    CONSTRAINT chk_reading_time  CHECK (reading_time >= '2000-01-01'),
    -- speeds up queries that filter on time only (e.g. "all readings this week")
    INDEX idx_reading_time (reading_time)
) ENGINE = InnoDB COMMENT = 'one measured value from one sensor at one time (the big table)';

-- -----------------------------------------------------------------
-- 4. WEATHER_EVENT (alert): a dangerous weather situation detected
--    at a station, e.g. temperature above 35 °C.
--    A station has many events (1 : N).
-- -----------------------------------------------------------------
CREATE TABLE weather_event (
    event_id     INT           NOT NULL AUTO_INCREMENT,
    station_id   INT           NOT NULL,
    event_type   ENUM('high_temperature','low_temperature',
                      'heavy_rain','strong_wind','high_humidity') NOT NULL,
    threshold    DECIMAL(7,2)  NOT NULL COMMENT 'the limit that was crossed',
    created_at   DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
    resolved     BOOLEAN       NOT NULL DEFAULT FALSE COMMENT '0 = still open, 1 = closed',

    CONSTRAINT pk_weather_event PRIMARY KEY (event_id),
    CONSTRAINT fk_event_station FOREIGN KEY (station_id)
        REFERENCES station (station_id)
        ON UPDATE CASCADE
        ON DELETE RESTRICT,
    -- dashboard query: "open alerts, newest first"
    INDEX idx_event_resolved_time (resolved, created_at),
    -- added in v2
    CONSTRAINT chk_event_resolved CHECK (resolved IN (0, 1))
) ENGINE = InnoDB COMMENT = 'alert: dangerous weather detected at a station';

-- =================================================================
--  Weather Station Monitoring System  (Student 1: Basic Design)
--  File 2 of 3: test data. Run after 01_create_tables.sql
--  6 stations (1 not yet equipped), 19 sensors, 1 week of readings every 6 hours
--  (20-26 July 2026). Values are realistic but SIMULATED.
-- =================================================================
USE weather_monitoring;

-- Stations (positions are approximate, for teaching only)
INSERT INTO station (station_id, name, city, latitude, longitude, installation_date, status) VALUES
(1, 'NUIST Pukou Campus', 'Nanjing', 32.206000, 118.717000, '2018-03-15', 'active'),
(2, 'Zijinshan Observatory', 'Nanjing', 32.067000, 118.850000, '2016-06-01', 'active'),
(3, 'Taihu Lakeside', 'Suzhou', 31.250000, 120.400000, '2019-04-20', 'active'),
(4, 'Xuzhou City Centre', 'Xuzhou', 34.260000, 117.180000, '2017-11-05', 'active'),
(5, 'Lianyungang Port', 'Lianyungang', 34.740000, 119.450000, '2018-08-08', 'maintenance'),
(6, 'Wuxi Huishan', 'Wuxi', 31.590000, 120.200000, '2026-07-01', 'inactive');

-- Sensors: each station has temperature, humidity, wind and rain sensors
-- (Lianyungang Port is under maintenance and has no wind sensor right now)
INSERT INTO sensor (sensor_id, station_id, sensor_type, unit, installed_at) VALUES
(1, 1, 'temperature', '°C', '2018-03-15 09:00:00'),
(2, 1, 'humidity', '%', '2018-03-15 09:00:00'),
(3, 1, 'wind_speed', 'm/s', '2018-03-15 09:00:00'),
(4, 1, 'precipitation', 'mm', '2018-03-15 09:00:00'),
(5, 2, 'temperature', '°C', '2016-06-01 09:00:00'),
(6, 2, 'humidity', '%', '2016-06-01 09:00:00'),
(7, 2, 'wind_speed', 'm/s', '2016-06-01 09:00:00'),
(8, 2, 'precipitation', 'mm', '2016-06-01 09:00:00'),
(9, 3, 'temperature', '°C', '2019-04-20 09:00:00'),
(10, 3, 'humidity', '%', '2019-04-20 09:00:00'),
(11, 3, 'wind_speed', 'm/s', '2019-04-20 09:00:00'),
(12, 3, 'precipitation', 'mm', '2019-04-20 09:00:00'),
(13, 4, 'temperature', '°C', '2017-11-05 09:00:00'),
(14, 4, 'humidity', '%', '2017-11-05 09:00:00'),
(15, 4, 'wind_speed', 'm/s', '2017-11-05 09:00:00'),
(16, 4, 'precipitation', 'mm', '2017-11-05 09:00:00'),
(17, 5, 'temperature', '°C', '2018-08-08 09:00:00'),
(18, 5, 'humidity', '%', '2018-08-08 09:00:00'),
(19, 5, 'precipitation', 'mm', '2018-08-08 09:00:00');

-- Readings: 532 rows (sensor_id, time, value, quality)
-- sensor 1: NUIST Pukou Campus / temperature (°C)
INSERT INTO weather_reading (sensor_id, reading_time, value, quality_flag) VALUES
(1, '2026-07-20 00:00:00', 27.09, 'good'),
(1, '2026-07-20 06:00:00', 27.01, 'good'),
(1, '2026-07-20 12:00:00', 36.03, 'good'),
(1, '2026-07-20 18:00:00', 33.36, 'good'),
(1, '2026-07-21 00:00:00', 27.55, 'good'),
(1, '2026-07-21 06:00:00', 26.84, 'suspect'),
(1, '2026-07-21 12:00:00', 36.74, 'good'),
(1, '2026-07-21 18:00:00', 33.14, 'good'),
(1, '2026-07-22 00:00:00', 30.18, 'good'),
(1, '2026-07-22 06:00:00', 28.61, 'good'),
(1, '2026-07-22 12:00:00', 38.05, 'good'),
(1, '2026-07-22 18:00:00', 34.64, 'good'),
(1, '2026-07-23 00:00:00', 31.10, 'good'),
(1, '2026-07-23 06:00:00', 29.71, 'good'),
(1, '2026-07-23 12:00:00', 37.88, 'good'),
(1, '2026-07-23 18:00:00', 35.27, 'good'),
(1, '2026-07-24 00:00:00', 29.07, 'good'),
(1, '2026-07-24 06:00:00', 29.76, 'good'),
(1, '2026-07-24 12:00:00', 37.88, 'good'),
(1, '2026-07-24 18:00:00', 35.26, 'good'),
(1, '2026-07-25 00:00:00', 27.44, 'good'),
(1, '2026-07-25 06:00:00', 26.43, 'good'),
(1, '2026-07-25 12:00:00', 34.30, 'good'),
(1, '2026-07-25 18:00:00', 30.90, 'good'),
(1, '2026-07-26 00:00:00', 27.15, 'good'),
(1, '2026-07-26 06:00:00', 26.03, 'good'),
(1, '2026-07-26 12:00:00', 34.73, 'good'),
(1, '2026-07-26 18:00:00', 31.70, 'good');

-- sensor 2: NUIST Pukou Campus / humidity (%)
INSERT INTO weather_reading (sensor_id, reading_time, value, quality_flag) VALUES
(2, '2026-07-20 00:00:00', 74.86, 'good'),
(2, '2026-07-20 06:00:00', 84.20, 'good'),
(2, '2026-07-20 12:00:00', 54.77, 'good'),
(2, '2026-07-20 18:00:00', 63.95, 'good'),
(2, '2026-07-21 00:00:00', 72.25, 'good'),
(2, '2026-07-21 06:00:00', 77.82, 'good'),
(2, '2026-07-21 12:00:00', 51.59, 'good'),
(2, '2026-07-21 18:00:00', 62.53, 'good'),
(2, '2026-07-22 00:00:00', 77.41, 'good'),
(2, '2026-07-22 06:00:00', 76.68, 'good'),
(2, '2026-07-22 12:00:00', 53.04, 'good'),
(2, '2026-07-22 18:00:00', 61.05, 'good'),
(2, '2026-07-23 00:00:00', 67.72, 'good'),
(2, '2026-07-23 06:00:00', 69.52, 'good'),
(2, '2026-07-23 12:00:00', 44.01, 'good'),
(2, '2026-07-23 18:00:00', 62.31, 'good'),
(2, '2026-07-24 00:00:00', 65.85, 'good'),
(2, '2026-07-24 06:00:00', 74.76, 'good'),
(2, '2026-07-24 12:00:00', 44.63, 'good'),
(2, '2026-07-24 18:00:00', 56.70, 'good'),
(2, '2026-07-25 00:00:00', 82.43, 'good'),
(2, '2026-07-25 06:00:00', 87.17, 'good'),
(2, '2026-07-25 12:00:00', 57.05, 'good'),
(2, '2026-07-25 18:00:00', 64.77, 'good'),
(2, '2026-07-26 00:00:00', 83.32, 'good'),
(2, '2026-07-26 06:00:00', 92.81, 'good'),
(2, '2026-07-26 12:00:00', 58.46, 'good'),
(2, '2026-07-26 18:00:00', 68.30, 'good');

-- sensor 3: NUIST Pukou Campus / wind_speed (m/s)
INSERT INTO weather_reading (sensor_id, reading_time, value, quality_flag) VALUES
(3, '2026-07-20 00:00:00', 3.61, 'good'),
(3, '2026-07-20 06:00:00', 3.26, 'good'),
(3, '2026-07-20 12:00:00', 5.13, 'good'),
(3, '2026-07-20 18:00:00', 3.08, 'good'),
(3, '2026-07-21 00:00:00', 4.68, 'good'),
(3, '2026-07-21 06:00:00', 3.42, 'good'),
(3, '2026-07-21 12:00:00', 4.71, 'good'),
(3, '2026-07-21 18:00:00', 5.11, 'good'),
(3, '2026-07-22 00:00:00', 4.04, 'good'),
(3, '2026-07-22 06:00:00', 3.22, 'good'),
(3, '2026-07-22 12:00:00', 5.34, 'good'),
(3, '2026-07-22 18:00:00', 4.76, 'good'),
(3, '2026-07-23 00:00:00', 1.10, 'good'),
(3, '2026-07-23 06:00:00', 3.14, 'good'),
(3, '2026-07-23 12:00:00', 4.31, 'good'),
(3, '2026-07-23 18:00:00', 2.91, 'good'),
(3, '2026-07-24 00:00:00', 0.80, 'good'),
(3, '2026-07-24 06:00:00', 5.18, 'good'),
(3, '2026-07-24 12:00:00', 4.53, 'good'),
(3, '2026-07-24 18:00:00', 3.72, 'good'),
(3, '2026-07-25 00:00:00', 5.29, 'good'),
(3, '2026-07-25 06:00:00', 3.79, 'good'),
(3, '2026-07-25 12:00:00', 2.27, 'good'),
(3, '2026-07-25 18:00:00', 4.42, 'good'),
(3, '2026-07-26 00:00:00', 3.11, 'good'),
(3, '2026-07-26 06:00:00', 1.43, 'good'),
(3, '2026-07-26 12:00:00', 3.56, 'good'),
(3, '2026-07-26 18:00:00', 4.92, 'good');

-- sensor 4: NUIST Pukou Campus / precipitation (mm)
INSERT INTO weather_reading (sensor_id, reading_time, value, quality_flag) VALUES
(4, '2026-07-20 00:00:00', 0.00, 'good'),
(4, '2026-07-20 06:00:00', 0.00, 'good'),
(4, '2026-07-20 12:00:00', 0.00, 'good'),
(4, '2026-07-20 18:00:00', 0.00, 'good'),
(4, '2026-07-21 00:00:00', 0.00, 'good'),
(4, '2026-07-21 06:00:00', 0.00, 'good'),
(4, '2026-07-21 12:00:00', 0.00, 'good'),
(4, '2026-07-21 18:00:00', 0.00, 'good'),
(4, '2026-07-22 00:00:00', 0.00, 'good'),
(4, '2026-07-22 06:00:00', 0.00, 'good'),
(4, '2026-07-22 12:00:00', 0.00, 'good'),
(4, '2026-07-22 18:00:00', 0.00, 'good'),
(4, '2026-07-23 00:00:00', 0.00, 'good'),
(4, '2026-07-23 06:00:00', 0.00, 'good'),
(4, '2026-07-23 12:00:00', 0.00, 'good'),
(4, '2026-07-23 18:00:00', 0.00, 'good'),
(4, '2026-07-24 00:00:00', 0.00, 'good'),
(4, '2026-07-24 06:00:00', 0.00, 'good'),
(4, '2026-07-24 12:00:00', 0.00, 'good'),
(4, '2026-07-24 18:00:00', 0.00, 'good'),
(4, '2026-07-25 00:00:00', 0.00, 'good'),
(4, '2026-07-25 06:00:00', 0.00, 'good'),
(4, '2026-07-25 12:00:00', 0.00, 'good'),
(4, '2026-07-25 18:00:00', 0.00, 'good'),
(4, '2026-07-26 00:00:00', 0.00, 'good'),
(4, '2026-07-26 06:00:00', 0.00, 'good'),
(4, '2026-07-26 12:00:00', 0.00, 'good'),
(4, '2026-07-26 18:00:00', 0.00, 'good');

-- sensor 5: Zijinshan Observatory / temperature (°C)
INSERT INTO weather_reading (sensor_id, reading_time, value, quality_flag) VALUES
(5, '2026-07-20 00:00:00', 25.55, 'good'),
(5, '2026-07-20 06:00:00', 24.34, 'good'),
(5, '2026-07-20 12:00:00', 33.11, 'good'),
(5, '2026-07-20 18:00:00', 30.24, 'good'),
(5, '2026-07-21 00:00:00', 26.43, 'good'),
(5, '2026-07-21 06:00:00', 23.97, 'good'),
(5, '2026-07-21 12:00:00', 33.76, 'good'),
(5, '2026-07-21 18:00:00', 29.77, 'good'),
(5, '2026-07-22 00:00:00', 28.01, 'good'),
(5, '2026-07-22 06:00:00', 24.91, 'good'),
(5, '2026-07-22 12:00:00', 35.11, 'good'),
(5, '2026-07-22 18:00:00', 32.31, 'good'),
(5, '2026-07-23 00:00:00', 27.88, 'good'),
(5, '2026-07-23 06:00:00', 27.61, 'good'),
(5, '2026-07-23 12:00:00', 35.25, 'good'),
(5, '2026-07-23 18:00:00', 33.01, 'good'),
(5, '2026-07-24 00:00:00', 28.41, 'good'),
(5, '2026-07-24 06:00:00', 25.61, 'good'),
(5, '2026-07-24 12:00:00', 35.57, 'good'),
(5, '2026-07-24 18:00:00', 32.68, 'good'),
(5, '2026-07-25 00:00:00', 24.54, 'good'),
(5, '2026-07-25 06:00:00', 24.60, 'good'),
(5, '2026-07-25 12:00:00', 31.68, 'good'),
(5, '2026-07-25 18:00:00', 29.83, 'good'),
(5, '2026-07-26 00:00:00', 23.24, 'good'),
(5, '2026-07-26 06:00:00', 22.32, 'good'),
(5, '2026-07-26 12:00:00', 31.29, 'good'),
(5, '2026-07-26 18:00:00', 26.99, 'good');

-- sensor 6: Zijinshan Observatory / humidity (%)
INSERT INTO weather_reading (sensor_id, reading_time, value, quality_flag) VALUES
(6, '2026-07-20 00:00:00', 87.14, 'good'),
(6, '2026-07-20 06:00:00', 92.19, 'good'),
(6, '2026-07-20 12:00:00', 58.61, 'good'),
(6, '2026-07-20 18:00:00', 71.31, 'good'),
(6, '2026-07-21 00:00:00', 81.94, 'good'),
(6, '2026-07-21 06:00:00', 89.49, 'good'),
(6, '2026-07-21 12:00:00', 61.05, 'good'),
(6, '2026-07-21 18:00:00', 77.80, 'good'),
(6, '2026-07-22 00:00:00', 80.95, 'good'),
(6, '2026-07-22 06:00:00', 89.14, 'good'),
(6, '2026-07-22 12:00:00', 55.82, 'good'),
(6, '2026-07-22 18:00:00', 62.98, 'good'),
(6, '2026-07-23 00:00:00', 82.46, 'good'),
(6, '2026-07-23 06:00:00', 82.23, 'good'),
(6, '2026-07-23 12:00:00', 58.76, 'good'),
(6, '2026-07-23 18:00:00', 65.05, 'good'),
(6, '2026-07-24 00:00:00', 80.94, 'good'),
(6, '2026-07-24 06:00:00', 86.34, 'good'),
(6, '2026-07-24 12:00:00', 55.90, 'good'),
(6, '2026-07-24 18:00:00', 59.62, 'good'),
(6, '2026-07-25 00:00:00', 91.57, 'good'),
(6, '2026-07-25 06:00:00', 88.75, 'good'),
(6, '2026-07-25 12:00:00', 63.87, 'good'),
(6, '2026-07-25 18:00:00', 81.09, 'good'),
(6, '2026-07-26 00:00:00', 93.35, 'good'),
(6, '2026-07-26 06:00:00', 94.27, 'good'),
(6, '2026-07-26 12:00:00', 72.66, 'good'),
(6, '2026-07-26 18:00:00', 76.22, 'good');

-- sensor 7: Zijinshan Observatory / wind_speed (m/s)
INSERT INTO weather_reading (sensor_id, reading_time, value, quality_flag) VALUES
(7, '2026-07-20 00:00:00', 1.25, 'good'),
(7, '2026-07-20 06:00:00', 1.38, 'good'),
(7, '2026-07-20 12:00:00', 3.51, 'good'),
(7, '2026-07-20 18:00:00', 2.45, 'good'),
(7, '2026-07-21 00:00:00', 3.65, 'good'),
(7, '2026-07-21 06:00:00', 3.69, 'good'),
(7, '2026-07-21 12:00:00', 2.29, 'good'),
(7, '2026-07-21 18:00:00', 2.97, 'good'),
(7, '2026-07-22 00:00:00', 4.93, 'good'),
(7, '2026-07-22 06:00:00', 4.85, 'good'),
(7, '2026-07-22 12:00:00', 5.14, 'bad'),
(7, '2026-07-22 18:00:00', 5.25, 'good'),
(7, '2026-07-23 00:00:00', 4.26, 'good'),
(7, '2026-07-23 06:00:00', 0.91, 'good'),
(7, '2026-07-23 12:00:00', 2.16, 'good'),
(7, '2026-07-23 18:00:00', 4.56, 'good'),
(7, '2026-07-24 00:00:00', 4.41, 'good'),
(7, '2026-07-24 06:00:00', 5.04, 'good'),
(7, '2026-07-24 12:00:00', 2.41, 'good'),
(7, '2026-07-24 18:00:00', 4.19, 'good'),
(7, '2026-07-25 00:00:00', 3.71, 'good'),
(7, '2026-07-25 06:00:00', 1.39, 'good'),
(7, '2026-07-25 12:00:00', 17.28, 'good'),
(7, '2026-07-25 18:00:00', 3.52, 'good'),
(7, '2026-07-26 00:00:00', 2.61, 'good'),
(7, '2026-07-26 06:00:00', 2.78, 'good'),
(7, '2026-07-26 12:00:00', 1.39, 'good'),
(7, '2026-07-26 18:00:00', 3.91, 'good');

-- sensor 8: Zijinshan Observatory / precipitation (mm)
INSERT INTO weather_reading (sensor_id, reading_time, value, quality_flag) VALUES
(8, '2026-07-20 00:00:00', 0.00, 'good'),
(8, '2026-07-20 06:00:00', 0.00, 'good'),
(8, '2026-07-20 12:00:00', 0.00, 'good'),
(8, '2026-07-20 18:00:00', 0.00, 'good'),
(8, '2026-07-21 00:00:00', 0.00, 'good'),
(8, '2026-07-21 06:00:00', 0.00, 'good'),
(8, '2026-07-21 12:00:00', 0.00, 'good'),
(8, '2026-07-21 18:00:00', 0.00, 'good'),
(8, '2026-07-22 00:00:00', 0.00, 'good'),
(8, '2026-07-22 06:00:00', 0.00, 'good'),
(8, '2026-07-22 12:00:00', 0.00, 'good'),
(8, '2026-07-22 18:00:00', 0.00, 'good'),
(8, '2026-07-23 00:00:00', 0.00, 'good'),
(8, '2026-07-23 06:00:00', 0.00, 'good'),
(8, '2026-07-23 12:00:00', 0.00, 'good'),
(8, '2026-07-23 18:00:00', 0.00, 'good'),
(8, '2026-07-24 00:00:00', 0.00, 'good'),
(8, '2026-07-24 06:00:00', 0.00, 'good'),
(8, '2026-07-24 12:00:00', 0.00, 'good'),
(8, '2026-07-24 18:00:00', 0.00, 'good'),
(8, '2026-07-25 00:00:00', 0.00, 'good'),
(8, '2026-07-25 06:00:00', 8.34, 'good'),
(8, '2026-07-25 12:00:00', 22.12, 'good'),
(8, '2026-07-25 18:00:00', 0.00, 'good'),
(8, '2026-07-26 00:00:00', 0.00, 'good'),
(8, '2026-07-26 06:00:00', 0.00, 'good'),
(8, '2026-07-26 12:00:00', 0.00, 'good'),
(8, '2026-07-26 18:00:00', 0.00, 'good');

-- sensor 9: Taihu Lakeside / temperature (°C)
INSERT INTO weather_reading (sensor_id, reading_time, value, quality_flag) VALUES
(9, '2026-07-20 00:00:00', 26.26, 'good'),
(9, '2026-07-20 06:00:00', 26.64, 'good'),
(9, '2026-07-20 12:00:00', 35.58, 'good'),
(9, '2026-07-20 18:00:00', 30.36, 'good'),
(9, '2026-07-21 00:00:00', 27.79, 'good'),
(9, '2026-07-21 06:00:00', 25.62, 'good'),
(9, '2026-07-21 12:00:00', 34.28, 'good'),
(9, '2026-07-21 18:00:00', 31.16, 'good'),
(9, '2026-07-22 00:00:00', 28.33, 'good'),
(9, '2026-07-22 06:00:00', 27.12, 'good'),
(9, '2026-07-22 12:00:00', 35.94, 'good'),
(9, '2026-07-22 18:00:00', 33.19, 'good'),
(9, '2026-07-23 00:00:00', 29.19, 'good'),
(9, '2026-07-23 06:00:00', 27.25, 'good'),
(9, '2026-07-23 12:00:00', 37.31, 'good'),
(9, '2026-07-23 18:00:00', 32.67, 'good'),
(9, '2026-07-24 00:00:00', 29.45, 'good'),
(9, '2026-07-24 06:00:00', 28.58, 'good'),
(9, '2026-07-24 12:00:00', 37.25, 'good'),
(9, '2026-07-24 18:00:00', 33.80, 'good'),
(9, '2026-07-25 00:00:00', 25.99, 'good'),
(9, '2026-07-25 06:00:00', 25.21, 'good'),
(9, '2026-07-25 12:00:00', 33.83, 'good'),
(9, '2026-07-25 18:00:00', 29.00, 'good'),
(9, '2026-07-26 00:00:00', 24.19, 'good'),
(9, '2026-07-26 06:00:00', 24.05, 'good'),
(9, '2026-07-26 12:00:00', 31.63, 'good'),
(9, '2026-07-26 18:00:00', 29.57, 'good');

-- sensor 10: Taihu Lakeside / humidity (%)
INSERT INTO weather_reading (sensor_id, reading_time, value, quality_flag) VALUES
(10, '2026-07-20 00:00:00', 75.35, 'good'),
(10, '2026-07-20 06:00:00', 92.86, 'good'),
(10, '2026-07-20 12:00:00', 58.49, 'good'),
(10, '2026-07-20 18:00:00', 64.91, 'good'),
(10, '2026-07-21 00:00:00', 79.01, 'good'),
(10, '2026-07-21 06:00:00', 81.07, 'good'),
(10, '2026-07-21 12:00:00', 52.59, 'good'),
(10, '2026-07-21 18:00:00', 64.55, 'good'),
(10, '2026-07-22 00:00:00', 76.45, 'good'),
(10, '2026-07-22 06:00:00', 84.56, 'good'),
(10, '2026-07-22 12:00:00', 54.12, 'good'),
(10, '2026-07-22 18:00:00', 63.06, 'good'),
(10, '2026-07-23 00:00:00', 69.26, 'good'),
(10, '2026-07-23 06:00:00', 72.40, 'good'),
(10, '2026-07-23 12:00:00', 49.39, 'good'),
(10, '2026-07-23 18:00:00', 65.32, 'good'),
(10, '2026-07-24 00:00:00', 79.30, 'good'),
(10, '2026-07-24 06:00:00', 73.69, 'good'),
(10, '2026-07-24 12:00:00', 48.67, 'good'),
(10, '2026-07-24 18:00:00', 59.54, 'good'),
(10, '2026-07-25 00:00:00', 84.38, 'good'),
(10, '2026-07-25 06:00:00', 88.90, 'good'),
(10, '2026-07-25 12:00:00', 64.17, 'good'),
(10, '2026-07-25 18:00:00', 70.98, 'good'),
(10, '2026-07-26 00:00:00', 94.16, 'good'),
(10, '2026-07-26 06:00:00', 99.00, 'good'),
(10, '2026-07-26 12:00:00', 68.66, 'good'),
(10, '2026-07-26 18:00:00', 73.07, 'good');

-- sensor 11: Taihu Lakeside / wind_speed (m/s)
INSERT INTO weather_reading (sensor_id, reading_time, value, quality_flag) VALUES
(11, '2026-07-20 00:00:00', 3.84, 'good'),
(11, '2026-07-20 06:00:00', 5.07, 'good'),
(11, '2026-07-20 12:00:00', 3.24, 'good'),
(11, '2026-07-20 18:00:00', 4.01, 'good'),
(11, '2026-07-21 00:00:00', 3.55, 'good'),
(11, '2026-07-21 06:00:00', 4.46, 'good'),
(11, '2026-07-21 12:00:00', 3.13, 'good'),
(11, '2026-07-21 18:00:00', 4.34, 'good'),
(11, '2026-07-22 00:00:00', 2.33, 'good'),
(11, '2026-07-22 06:00:00', 2.36, 'good'),
(11, '2026-07-22 12:00:00', 18.29, 'good'),
(11, '2026-07-22 18:00:00', 1.63, 'good'),
(11, '2026-07-23 00:00:00', 1.83, 'good'),
(11, '2026-07-23 06:00:00', 2.44, 'good'),
(11, '2026-07-23 12:00:00', 18.02, 'good'),
(11, '2026-07-23 18:00:00', 1.53, 'good'),
(11, '2026-07-24 00:00:00', 3.89, 'good'),
(11, '2026-07-24 06:00:00', 2.06, 'good'),
(11, '2026-07-24 12:00:00', 2.30, 'good'),
(11, '2026-07-24 18:00:00', 2.89, 'good'),
(11, '2026-07-25 00:00:00', 3.75, 'good'),
(11, '2026-07-25 06:00:00', 5.37, 'good'),
(11, '2026-07-25 12:00:00', 1.38, 'good'),
(11, '2026-07-25 18:00:00', 2.95, 'good'),
(11, '2026-07-26 00:00:00', 0.90, 'good'),
(11, '2026-07-26 06:00:00', 3.97, 'good'),
(11, '2026-07-26 12:00:00', 3.99, 'good'),
(11, '2026-07-26 18:00:00', 5.07, 'good');

-- sensor 12: Taihu Lakeside / precipitation (mm)
INSERT INTO weather_reading (sensor_id, reading_time, value, quality_flag) VALUES
(12, '2026-07-20 00:00:00', 0.00, 'good'),
(12, '2026-07-20 06:00:00', 0.00, 'good'),
(12, '2026-07-20 12:00:00', 0.00, 'good'),
(12, '2026-07-20 18:00:00', 0.00, 'good'),
(12, '2026-07-21 00:00:00', 0.00, 'good'),
(12, '2026-07-21 06:00:00', 0.00, 'good'),
(12, '2026-07-21 12:00:00', 0.00, 'good'),
(12, '2026-07-21 18:00:00', 0.00, 'good'),
(12, '2026-07-22 00:00:00', 0.00, 'good'),
(12, '2026-07-22 06:00:00', 24.77, 'good'),
(12, '2026-07-22 12:00:00', 18.02, 'good'),
(12, '2026-07-22 18:00:00', 0.00, 'good'),
(12, '2026-07-23 00:00:00', 0.00, 'good'),
(12, '2026-07-23 06:00:00', 22.28, 'good'),
(12, '2026-07-23 12:00:00', 18.16, 'good'),
(12, '2026-07-23 18:00:00', 0.00, 'good'),
(12, '2026-07-24 00:00:00', 0.00, 'good'),
(12, '2026-07-24 06:00:00', 0.00, 'good'),
(12, '2026-07-24 12:00:00', 0.00, 'good'),
(12, '2026-07-24 18:00:00', 0.00, 'good'),
(12, '2026-07-25 00:00:00', 0.00, 'good'),
(12, '2026-07-25 06:00:00', 0.00, 'good'),
(12, '2026-07-25 12:00:00', 0.00, 'good'),
(12, '2026-07-25 18:00:00', 0.00, 'good'),
(12, '2026-07-26 00:00:00', 0.00, 'good'),
(12, '2026-07-26 06:00:00', 0.00, 'good'),
(12, '2026-07-26 12:00:00', 0.00, 'good'),
(12, '2026-07-26 18:00:00', 0.00, 'good');

-- sensor 13: Xuzhou City Centre / temperature (°C)
INSERT INTO weather_reading (sensor_id, reading_time, value, quality_flag) VALUES
(13, '2026-07-20 00:00:00', 26.33, 'good'),
(13, '2026-07-20 06:00:00', 25.53, 'good'),
(13, '2026-07-20 12:00:00', 35.09, 'good'),
(13, '2026-07-20 18:00:00', 31.33, 'good'),
(13, '2026-07-21 00:00:00', 27.91, 'good'),
(13, '2026-07-21 06:00:00', 27.25, 'good'),
(13, '2026-07-21 12:00:00', 35.21, 'good'),
(13, '2026-07-21 18:00:00', 32.04, 'good'),
(13, '2026-07-22 00:00:00', 29.16, 'good'),
(13, '2026-07-22 06:00:00', 28.51, 'good'),
(13, '2026-07-22 12:00:00', 37.43, 'good'),
(13, '2026-07-22 18:00:00', 33.64, 'good'),
(13, '2026-07-23 00:00:00', 29.06, 'good'),
(13, '2026-07-23 06:00:00', 28.45, 'good'),
(13, '2026-07-23 12:00:00', 37.81, 'good'),
(13, '2026-07-23 18:00:00', 33.74, 'good'),
(13, '2026-07-24 00:00:00', 30.06, 'good'),
(13, '2026-07-24 06:00:00', 29.67, 'good'),
(13, '2026-07-24 12:00:00', 38.67, 'good'),
(13, '2026-07-24 18:00:00', 34.99, 'good'),
(13, '2026-07-25 00:00:00', 26.88, 'good'),
(13, '2026-07-25 06:00:00', 25.12, 'good'),
(13, '2026-07-25 12:00:00', 34.13, 'good'),
(13, '2026-07-25 18:00:00', 31.26, 'good'),
(13, '2026-07-26 00:00:00', 24.91, 'good'),
(13, '2026-07-26 06:00:00', 25.42, 'good'),
(13, '2026-07-26 12:00:00', 34.31, 'good'),
(13, '2026-07-26 18:00:00', 28.89, 'good');

-- sensor 14: Xuzhou City Centre / humidity (%)
INSERT INTO weather_reading (sensor_id, reading_time, value, quality_flag) VALUES
(14, '2026-07-20 00:00:00', 76.09, 'good'),
(14, '2026-07-20 06:00:00', 79.17, 'good'),
(14, '2026-07-20 12:00:00', 50.23, 'good'),
(14, '2026-07-20 18:00:00', 71.56, 'good'),
(14, '2026-07-21 00:00:00', 77.15, 'good'),
(14, '2026-07-21 06:00:00', 84.93, 'good'),
(14, '2026-07-21 12:00:00', 59.16, 'good'),
(14, '2026-07-21 18:00:00', 65.38, 'good'),
(14, '2026-07-22 00:00:00', 71.94, 'good'),
(14, '2026-07-22 06:00:00', 75.24, 'good'),
(14, '2026-07-22 12:00:00', 50.55, 'good'),
(14, '2026-07-22 18:00:00', 61.12, 'good'),
(14, '2026-07-23 00:00:00', 70.84, 'good'),
(14, '2026-07-23 06:00:00', 75.88, 'good'),
(14, '2026-07-23 12:00:00', 47.28, 'good'),
(14, '2026-07-23 18:00:00', 58.68, 'good'),
(14, '2026-07-24 00:00:00', 73.07, 'good'),
(14, '2026-07-24 06:00:00', 81.72, 'good'),
(14, '2026-07-24 12:00:00', 50.63, 'good'),
(14, '2026-07-24 18:00:00', 62.31, 'good'),
(14, '2026-07-25 00:00:00', 83.93, 'good'),
(14, '2026-07-25 06:00:00', 82.67, 'good'),
(14, '2026-07-25 12:00:00', 55.41, 'good'),
(14, '2026-07-25 18:00:00', 72.55, 'good'),
(14, '2026-07-26 00:00:00', 93.51, 'good'),
(14, '2026-07-26 06:00:00', 92.38, 'good'),
(14, '2026-07-26 12:00:00', 57.82, 'good'),
(14, '2026-07-26 18:00:00', 77.20, 'good');

-- sensor 15: Xuzhou City Centre / wind_speed (m/s)
INSERT INTO weather_reading (sensor_id, reading_time, value, quality_flag) VALUES
(15, '2026-07-20 00:00:00', 1.42, 'good'),
(15, '2026-07-20 06:00:00', 3.89, 'good'),
(15, '2026-07-20 12:00:00', 3.93, 'good'),
(15, '2026-07-20 18:00:00', 4.51, 'good'),
(15, '2026-07-21 00:00:00', 1.64, 'good'),
(15, '2026-07-21 06:00:00', 3.34, 'good'),
(15, '2026-07-21 12:00:00', 2.95, 'good'),
(15, '2026-07-21 18:00:00', 1.05, 'good'),
(15, '2026-07-22 00:00:00', 1.52, 'good'),
(15, '2026-07-22 06:00:00', 3.10, 'good'),
(15, '2026-07-22 12:00:00', 0.94, 'good'),
(15, '2026-07-22 18:00:00', 2.51, 'good'),
(15, '2026-07-23 00:00:00', 2.99, 'good'),
(15, '2026-07-23 06:00:00', 1.53, 'good'),
(15, '2026-07-23 12:00:00', 4.16, 'good'),
(15, '2026-07-23 18:00:00', 0.84, 'good'),
(15, '2026-07-24 00:00:00', 3.55, 'good'),
(15, '2026-07-24 06:00:00', 4.62, 'good'),
(15, '2026-07-24 12:00:00', 4.36, 'good'),
(15, '2026-07-24 18:00:00', 1.70, 'good'),
(15, '2026-07-25 00:00:00', 2.79, 'good'),
(15, '2026-07-25 06:00:00', 4.72, 'good'),
(15, '2026-07-25 12:00:00', 18.84, 'good'),
(15, '2026-07-25 18:00:00', 1.55, 'good'),
(15, '2026-07-26 00:00:00', 2.78, 'good'),
(15, '2026-07-26 06:00:00', 4.82, 'good'),
(15, '2026-07-26 12:00:00', 5.35, 'good'),
(15, '2026-07-26 18:00:00', 2.87, 'good');

-- sensor 16: Xuzhou City Centre / precipitation (mm)
INSERT INTO weather_reading (sensor_id, reading_time, value, quality_flag) VALUES
(16, '2026-07-20 00:00:00', 0.00, 'good'),
(16, '2026-07-20 06:00:00', 0.00, 'good'),
(16, '2026-07-20 12:00:00', 0.00, 'good'),
(16, '2026-07-20 18:00:00', 0.00, 'good'),
(16, '2026-07-21 00:00:00', 0.00, 'good'),
(16, '2026-07-21 06:00:00', 0.00, 'good'),
(16, '2026-07-21 12:00:00', 0.00, 'good'),
(16, '2026-07-21 18:00:00', 0.00, 'good'),
(16, '2026-07-22 00:00:00', 0.00, 'good'),
(16, '2026-07-22 06:00:00', 0.00, 'good'),
(16, '2026-07-22 12:00:00', 0.00, 'good'),
(16, '2026-07-22 18:00:00', 0.00, 'good'),
(16, '2026-07-23 00:00:00', 0.00, 'good'),
(16, '2026-07-23 06:00:00', 0.00, 'good'),
(16, '2026-07-23 12:00:00', 0.00, 'good'),
(16, '2026-07-23 18:00:00', 0.00, 'good'),
(16, '2026-07-24 00:00:00', 0.00, 'good'),
(16, '2026-07-24 06:00:00', 0.00, 'good'),
(16, '2026-07-24 12:00:00', 0.00, 'good'),
(16, '2026-07-24 18:00:00', 0.00, 'good'),
(16, '2026-07-25 00:00:00', 0.00, 'good'),
(16, '2026-07-25 06:00:00', 8.29, 'good'),
(16, '2026-07-25 12:00:00', 34.60, 'good'),
(16, '2026-07-25 18:00:00', 0.00, 'good'),
(16, '2026-07-26 00:00:00', 0.00, 'good'),
(16, '2026-07-26 06:00:00', 0.00, 'good'),
(16, '2026-07-26 12:00:00', 0.00, 'good'),
(16, '2026-07-26 18:00:00', 0.00, 'good');

-- sensor 17: Lianyungang Port / temperature (°C)
INSERT INTO weather_reading (sensor_id, reading_time, value, quality_flag) VALUES
(17, '2026-07-20 00:00:00', 25.63, 'good'),
(17, '2026-07-20 06:00:00', 23.39, 'good'),
(17, '2026-07-20 12:00:00', 32.76, 'good'),
(17, '2026-07-20 18:00:00', 29.22, 'good'),
(17, '2026-07-21 00:00:00', 26.03, 'good'),
(17, '2026-07-21 06:00:00', 24.41, 'good'),
(17, '2026-07-21 12:00:00', 32.58, 'good'),
(17, '2026-07-21 18:00:00', 28.91, 'good'),
(17, '2026-07-22 00:00:00', 26.44, 'good'),
(17, '2026-07-22 06:00:00', 24.91, 'good'),
(17, '2026-07-22 12:00:00', 33.63, 'good'),
(17, '2026-07-22 18:00:00', 31.28, 'good'),
(17, '2026-07-23 00:00:00', 27.06, 'good'),
(17, '2026-07-23 06:00:00', 26.07, 'good'),
(17, '2026-07-23 12:00:00', 34.04, 'good'),
(17, '2026-07-23 18:00:00', 30.96, 'good'),
(17, '2026-07-24 00:00:00', 25.39, 'good'),
(17, '2026-07-24 06:00:00', 25.72, 'good'),
(17, '2026-07-24 12:00:00', 33.47, 'good'),
(17, '2026-07-24 18:00:00', 32.01, 'good'),
(17, '2026-07-25 00:00:00', 23.65, 'good'),
(17, '2026-07-25 06:00:00', 22.23, 'good'),
(17, '2026-07-25 12:00:00', 31.85, 'good'),
(17, '2026-07-25 18:00:00', 28.18, 'good'),
(17, '2026-07-26 00:00:00', 22.40, 'good'),
(17, '2026-07-26 06:00:00', 21.45, 'good'),
(17, '2026-07-26 12:00:00', 29.35, 'good'),
(17, '2026-07-26 18:00:00', 27.96, 'good');

-- sensor 18: Lianyungang Port / humidity (%)
INSERT INTO weather_reading (sensor_id, reading_time, value, quality_flag) VALUES
(18, '2026-07-20 00:00:00', 89.26, 'good'),
(18, '2026-07-20 06:00:00', 97.08, 'good'),
(18, '2026-07-20 12:00:00', 71.40, 'good'),
(18, '2026-07-20 18:00:00', 69.80, 'good'),
(18, '2026-07-21 00:00:00', 84.21, 'good'),
(18, '2026-07-21 06:00:00', 92.49, 'good'),
(18, '2026-07-21 12:00:00', 59.60, 'good'),
(18, '2026-07-21 18:00:00', 72.85, 'good'),
(18, '2026-07-22 00:00:00', 84.46, 'good'),
(18, '2026-07-22 06:00:00', 89.71, 'good'),
(18, '2026-07-22 12:00:00', 56.51, 'good'),
(18, '2026-07-22 18:00:00', 72.24, 'good'),
(18, '2026-07-23 00:00:00', 85.56, 'good'),
(18, '2026-07-23 06:00:00', 85.83, 'good'),
(18, '2026-07-23 12:00:00', 52.10, 'good'),
(18, '2026-07-23 18:00:00', 63.43, 'good'),
(18, '2026-07-24 00:00:00', 87.23, 'good'),
(18, '2026-07-24 06:00:00', 87.37, 'good'),
(18, '2026-07-24 12:00:00', 55.91, 'good'),
(18, '2026-07-24 18:00:00', 72.48, 'good'),
(18, '2026-07-25 00:00:00', 98.26, 'good'),
(18, '2026-07-25 06:00:00', 99.00, 'good'),
(18, '2026-07-25 12:00:00', 69.59, 'good'),
(18, '2026-07-25 18:00:00', 77.13, 'good'),
(18, '2026-07-26 00:00:00', 98.39, 'good'),
(18, '2026-07-26 06:00:00', 99.00, 'good'),
(18, '2026-07-26 12:00:00', 66.45, 'good'),
(18, '2026-07-26 18:00:00', 83.16, 'good');

-- sensor 19: Lianyungang Port / precipitation (mm)
INSERT INTO weather_reading (sensor_id, reading_time, value, quality_flag) VALUES
(19, '2026-07-20 00:00:00', 0.00, 'good'),
(19, '2026-07-20 06:00:00', 0.00, 'good'),
(19, '2026-07-20 12:00:00', 0.00, 'good'),
(19, '2026-07-20 18:00:00', 0.00, 'good'),
(19, '2026-07-21 00:00:00', 0.00, 'good'),
(19, '2026-07-21 06:00:00', 0.00, 'good'),
(19, '2026-07-21 12:00:00', 0.00, 'good'),
(19, '2026-07-21 18:00:00', 0.00, 'good'),
(19, '2026-07-22 00:00:00', 0.00, 'good'),
(19, '2026-07-22 06:00:00', 24.87, 'good'),
(19, '2026-07-22 12:00:00', 24.49, 'good'),
(19, '2026-07-22 18:00:00', 0.00, 'good'),
(19, '2026-07-23 00:00:00', 0.00, 'good'),
(19, '2026-07-23 06:00:00', 0.00, 'good'),
(19, '2026-07-23 12:00:00', 0.00, 'good'),
(19, '2026-07-23 18:00:00', 0.00, 'good'),
(19, '2026-07-24 00:00:00', 0.00, 'good'),
(19, '2026-07-24 06:00:00', 0.00, 'good'),
(19, '2026-07-24 12:00:00', 0.00, 'good'),
(19, '2026-07-24 18:00:00', 0.00, 'good'),
(19, '2026-07-25 00:00:00', 0.00, 'good'),
(19, '2026-07-25 06:00:00', 0.00, 'good'),
(19, '2026-07-25 12:00:00', 0.00, 'good'),
(19, '2026-07-25 18:00:00', 0.00, 'good'),
(19, '2026-07-26 00:00:00', 0.00, 'good'),
(19, '2026-07-26 06:00:00', 0.00, 'good'),
(19, '2026-07-26 12:00:00', 0.00, 'good'),
(19, '2026-07-26 18:00:00', 0.00, 'good');

-- Weather events / alerts created when a reading crossed a limit:
--   high_temperature > 35 °C, heavy_rain > 25 mm in 6 h, strong_wind > 13.9 m/s (Beaufort 7)
--   The last events of the week are still open (resolved = FALSE).
INSERT INTO weather_event (station_id, event_type, threshold, created_at, resolved) VALUES
(1, 'high_temperature', 35.00, '2026-07-20 12:00:00', TRUE),
(3, 'high_temperature', 35.00, '2026-07-20 12:00:00', TRUE),
(4, 'high_temperature', 35.00, '2026-07-20 12:00:00', TRUE),
(1, 'high_temperature', 35.00, '2026-07-21 12:00:00', TRUE),
(4, 'high_temperature', 35.00, '2026-07-21 12:00:00', TRUE),
(1, 'high_temperature', 35.00, '2026-07-22 12:00:00', TRUE),
(2, 'high_temperature', 35.00, '2026-07-22 12:00:00', TRUE),
(3, 'high_temperature', 35.00, '2026-07-22 12:00:00', TRUE),
(3, 'strong_wind', 13.90, '2026-07-22 12:00:00', TRUE),
(4, 'high_temperature', 35.00, '2026-07-22 12:00:00', TRUE),
(1, 'high_temperature', 35.00, '2026-07-23 12:00:00', TRUE),
(2, 'high_temperature', 35.00, '2026-07-23 12:00:00', TRUE),
(3, 'high_temperature', 35.00, '2026-07-23 12:00:00', TRUE),
(3, 'strong_wind', 13.90, '2026-07-23 12:00:00', TRUE),
(4, 'high_temperature', 35.00, '2026-07-23 12:00:00', TRUE),
(1, 'high_temperature', 35.00, '2026-07-24 12:00:00', TRUE),
(2, 'high_temperature', 35.00, '2026-07-24 12:00:00', TRUE),
(3, 'high_temperature', 35.00, '2026-07-24 12:00:00', TRUE),
(4, 'high_temperature', 35.00, '2026-07-24 12:00:00', TRUE),
(2, 'strong_wind', 13.90, '2026-07-25 12:00:00', FALSE),
(4, 'strong_wind', 13.90, '2026-07-25 12:00:00', FALSE),
(4, 'heavy_rain', 25.00, '2026-07-25 12:00:00', FALSE);

-- =================================================================
--  Weather Station Monitoring System  (Student 1: Basic Design)
--  File 3 of 3: the 5 main queries. Run after files 01 and 02.
-- =================================================================
USE weather_monitoring;

-- -----------------------------------------------------------------
-- Q1. Show the latest reading
-- (a) the single newest reading in the whole system
-- -----------------------------------------------------------------
SELECT st.name AS station, se.sensor_type, r.value, se.unit, r.reading_time
FROM weather_reading r
JOIN sensor  se ON se.sensor_id  = r.sensor_id
JOIN station st ON st.station_id = se.station_id
ORDER BY r.reading_time DESC, r.reading_id DESC
LIMIT 1;

-- (b) the latest reading of EVERY sensor (what a dashboard shows)
SELECT st.name AS station, se.sensor_type, r.value, se.unit, r.reading_time
FROM weather_reading r
JOIN sensor  se ON se.sensor_id  = r.sensor_id
JOIN station st ON st.station_id = se.station_id
WHERE r.reading_time = (SELECT MAX(r2.reading_time)
                        FROM weather_reading r2
                        WHERE r2.sensor_id = r.sensor_id)
ORDER BY st.station_id, se.sensor_type;

-- -----------------------------------------------------------------
-- Q2. Average temperature for one day or one week
-- (a) one day (22 July 2026), per station
-- -----------------------------------------------------------------
SELECT st.name AS station,
       ROUND(AVG(r.value), 2) AS avg_temp_c
FROM weather_reading r
JOIN sensor  se ON se.sensor_id  = r.sensor_id
JOIN station st ON st.station_id = se.station_id
WHERE se.sensor_type = 'temperature'
  AND r.quality_flag = 'good'
  AND r.reading_time >= '2026-07-22'
  AND r.reading_time <  '2026-07-23'          -- range, not DATE(), so the index can be used
GROUP BY st.station_id, st.name
ORDER BY avg_temp_c DESC;

-- (b) one week (20-26 July 2026), daily average for each day
SELECT DATE(r.reading_time) AS day,
       ROUND(AVG(r.value), 2) AS avg_temp_c,
       MIN(r.value) AS min_temp_c,
       MAX(r.value) AS max_temp_c
FROM weather_reading r
JOIN sensor se ON se.sensor_id = r.sensor_id
WHERE se.sensor_type = 'temperature'
  AND r.quality_flag = 'good'
  AND r.reading_time >= '2026-07-20'
  AND r.reading_time <  '2026-07-27'
GROUP BY DATE(r.reading_time)
ORDER BY day;

-- -----------------------------------------------------------------
-- Q3. Station with the highest temperature
-- (a) the single hottest reading and where it happened
-- -----------------------------------------------------------------
SELECT st.name AS station, st.city, r.value AS max_temp_c, r.reading_time
FROM weather_reading r
JOIN sensor  se ON se.sensor_id  = r.sensor_id
JOIN station st ON st.station_id = se.station_id
WHERE se.sensor_type = 'temperature'
  AND r.quality_flag = 'good'
ORDER BY r.value DESC
LIMIT 1;

-- (b) ranking: highest temperature reached at every station
SELECT st.name AS station, st.city, MAX(r.value) AS max_temp_c
FROM weather_reading r
JOIN sensor  se ON se.sensor_id  = r.sensor_id
JOIN station st ON st.station_id = se.station_id
WHERE se.sensor_type = 'temperature'
  AND r.quality_flag = 'good'
GROUP BY st.station_id, st.name, st.city
ORDER BY max_temp_c DESC;

-- -----------------------------------------------------------------
-- Q4. Readings that exceed the threshold
-- (a) a fixed threshold chosen by the user, here 35 °C
-- -----------------------------------------------------------------
SET @temp_threshold = 35.00;

SELECT st.name AS station, r.reading_time, r.value AS temp_c,
       ROUND(r.value - @temp_threshold, 2) AS above_by
FROM weather_reading r
JOIN sensor  se ON se.sensor_id  = r.sensor_id
JOIN station st ON st.station_id = se.station_id
WHERE se.sensor_type = 'temperature'
  AND r.value > @temp_threshold
ORDER BY r.value DESC;

-- (b) every reading above the threshold stored in weather_event
--     (each event type is matched to the sensor type it watches)
SELECT DISTINCT st.name AS station, e.event_type, e.threshold,
       se.sensor_type, r.value, se.unit, r.reading_time
FROM weather_event e
JOIN station st ON st.station_id = e.station_id
JOIN sensor  se ON se.station_id = e.station_id
               AND se.sensor_type = CASE e.event_type
                                        WHEN 'high_temperature' THEN 'temperature'
                                        WHEN 'heavy_rain'       THEN 'precipitation'
                                        WHEN 'strong_wind'      THEN 'wind_speed'
                                        WHEN 'high_humidity'    THEN 'humidity'
                                    END
JOIN weather_reading r ON r.sensor_id = se.sensor_id
                      AND r.value > e.threshold
                      AND DATE(r.reading_time) = DATE(e.created_at)
ORDER BY r.reading_time, station;

-- -----------------------------------------------------------------
-- Q5. Number of readings for each station
--     LEFT JOIN so a station with no readings still appears with 0
-- -----------------------------------------------------------------
SELECT st.station_id, st.name AS station, st.city, st.status,
       COUNT(DISTINCT se.sensor_id) AS sensors,
       COUNT(r.reading_id)          AS readings
FROM station st
LEFT JOIN sensor se          ON se.station_id = st.station_id
LEFT JOIN weather_reading r  ON r.sensor_id   = se.sensor_id
GROUP BY st.station_id, st.name, st.city, st.status
ORDER BY readings DESC;

-- =================================================================
--  Part 4: dashboard views and a test-data procedure
--  Adapted from Abduvohid Rustamov's weather_station.sql
--  (his stations / readings / alerts queries rewritten for our
--   4 tables: station, sensor, weather_reading, weather_event)
-- =================================================================
USE weather_monitoring;

-- Every reading with its station and sensor (used by the charts)
CREATE OR REPLACE VIEW v_reading_detail AS
SELECT st.station_id, st.name AS station, st.city,
       se.sensor_id, se.sensor_type, se.unit,
       r.reading_id, r.reading_time, r.value, r.quality_flag
FROM weather_reading r
JOIN sensor  se ON se.sensor_id  = r.sensor_id
JOIN station st ON st.station_id = se.station_id;

-- Station list: status, time of the last reading, latest temperature and humidity
CREATE OR REPLACE VIEW v_station_latest AS
SELECT st.station_id, st.name AS station, st.city, st.status,
       (SELECT MAX(r.reading_time)
          FROM weather_reading r JOIN sensor se ON se.sensor_id = r.sensor_id
         WHERE se.station_id = st.station_id) AS last_reading,
       (SELECT r.value
          FROM weather_reading r JOIN sensor se ON se.sensor_id = r.sensor_id
         WHERE se.station_id = st.station_id AND se.sensor_type = 'temperature'
         ORDER BY r.reading_time DESC LIMIT 1) AS temperature_c,
       (SELECT r.value
          FROM weather_reading r JOIN sensor se ON se.sensor_id = r.sensor_id
         WHERE se.station_id = st.station_id AND se.sensor_type = 'humidity'
         ORDER BY r.reading_time DESC LIMIT 1) AS humidity_pct,
       (SELECT COUNT(*) FROM weather_event e
         WHERE e.station_id = st.station_id AND e.resolved = FALSE) AS open_alerts
FROM station st;

-- Alert panel: open alerts, newest first
CREATE OR REPLACE VIEW v_open_alerts AS
SELECT e.event_id, st.name AS station, st.city,
       e.event_type, e.threshold, e.created_at
FROM weather_event e
JOIN station st ON st.station_id = e.station_id
WHERE e.resolved = FALSE
ORDER BY e.created_at DESC;

-- Chart data: averages per station and hour (good readings only)
CREATE OR REPLACE VIEW v_hourly_summary AS
SELECT st.station_id, st.name AS station,
       DATE_FORMAT(r.reading_time, '%Y-%m-%d %H:00') AS hour,
       ROUND(AVG(CASE WHEN se.sensor_type = 'temperature'   THEN r.value END), 2) AS avg_temp_c,
       ROUND(AVG(CASE WHEN se.sensor_type = 'humidity'      THEN r.value END), 2) AS avg_humidity_pct,
       ROUND(SUM(CASE WHEN se.sensor_type = 'precipitation' THEN r.value END), 2) AS total_rain_mm,
       ROUND(AVG(CASE WHEN se.sensor_type = 'wind_speed'    THEN r.value END), 2) AS avg_wind_ms
FROM weather_reading r
JOIN sensor  se ON se.sensor_id  = r.sensor_id
JOIN station st ON st.station_id = se.station_id
WHERE r.quality_flag = 'good'
GROUP BY st.station_id, st.name, DATE_FORMAT(r.reading_time, '%Y-%m-%d %H:00');

-- Quick check of how many rows each table has
CREATE OR REPLACE VIEW v_table_counts AS
SELECT 'station' AS table_name, COUNT(*) AS row_count FROM station
UNION ALL SELECT 'sensor', COUNT(*) FROM sensor
UNION ALL SELECT 'weather_reading', COUNT(*) FROM weather_reading
UNION ALL SELECT 'weather_event', COUNT(*) FROM weather_event;

-- Test-data generator for the performance tests (Chapter 4).
-- Fills a separate table big_reading so the real data is not touched.
-- Example: CALL generate_big_readings(365);  -- 19 sensors x 365 days x 144 = 998,640 rows
DROP PROCEDURE IF EXISTS generate_big_readings;
DELIMITER //
CREATE PROCEDURE generate_big_readings(IN p_days INT)
BEGIN
    SET SESSION cte_max_recursion_depth = 1000000;
    CREATE TABLE IF NOT EXISTS big_reading LIKE weather_reading;
    TRUNCATE TABLE big_reading;
    INSERT INTO big_reading (sensor_id, reading_time, value, quality_flag)
    WITH RECURSIVE t(n) AS (SELECT 0 UNION ALL SELECT n + 1 FROM t WHERE n < p_days * 144 - 1)
    SELECT s.sensor_id,
           '2026-01-01' + INTERVAL t.n * 10 MINUTE,
           CASE s.sensor_type
             WHEN 'temperature' THEN ROUND(16 + 12*SIN((t.n/52560)*2*PI() - 1.6)
                                            + 5*SIN((t.n % 144)/144*2*PI() - 1.8) + RAND()*2, 2)
             WHEN 'humidity'    THEN ROUND(55 + RAND()*40, 2)
             WHEN 'wind_speed'  THEN ROUND(RAND()*12, 2)
             ELSE ROUND(IF(RAND() < 0.08, RAND()*6, 0), 2)
           END,
           IF(RAND() < 0.01, 'suspect', 'good')
    FROM sensor s CROSS JOIN t;
END //
DELIMITER ;

-- Examples
SELECT * FROM v_station_latest;
SELECT * FROM v_open_alerts;
SELECT * FROM v_hourly_summary WHERE station_id = 1 AND hour LIKE '2026-07-22%';
SELECT * FROM v_table_counts;

-- =================================================================
--  Part 5 (version 2): functions, triggers, procedures, one more
--  view and a second week of test data (winter, January 2026).
--  The 4 tables, the old views and idx_reading_time are not changed.
-- =================================================================
USE weather_monitoring;

-- -----------------------------------------------------------------
-- 5.1 Functions
-- -----------------------------------------------------------------

-- Alert limit for each event type. If the limits change, only this
-- function has to be edited (the trigger and the procedures call it).
--   high_temperature  35 °C    (CMA high temperature warning starts at 35 °C)
--   low_temperature   -5 °C
--   heavy_rain        25 mm in one 6-hour reading
--   strong_wind       13.9 m/s (Beaufort level 7)
--   high_humidity     95 %
DROP FUNCTION IF EXISTS fn_alert_threshold;
DELIMITER //
CREATE FUNCTION fn_alert_threshold(p_event_type VARCHAR(20))
RETURNS DECIMAL(7,2)
DETERMINISTIC
COMMENT 'alert limit for an event type'
BEGIN
    RETURN CASE p_event_type
        WHEN 'high_temperature' THEN 35.00
        WHEN 'low_temperature'  THEN -5.00
        WHEN 'heavy_rain'       THEN 25.00
        WHEN 'strong_wind'      THEN 13.90
        WHEN 'high_humidity'    THEN 95.00
        ELSE NULL
    END;
END //
DELIMITER ;

-- Wind speed (m/s) to the Beaufort scale name, for the dashboard
DROP FUNCTION IF EXISTS fn_wind_level;
DELIMITER //
CREATE FUNCTION fn_wind_level(p_speed DECIMAL(7,2))
RETURNS VARCHAR(20)
DETERMINISTIC
COMMENT 'Beaufort name of a wind speed in m/s'
BEGIN
    IF p_speed IS NULL THEN RETURN NULL;
    ELSEIF p_speed < 0.3  THEN RETURN 'calm';
    ELSEIF p_speed < 1.6  THEN RETURN 'light air';
    ELSEIF p_speed < 3.4  THEN RETURN 'light breeze';
    ELSEIF p_speed < 5.5  THEN RETURN 'gentle breeze';
    ELSEIF p_speed < 8.0  THEN RETURN 'moderate breeze';
    ELSEIF p_speed < 10.8 THEN RETURN 'fresh breeze';
    ELSEIF p_speed < 13.9 THEN RETURN 'strong breeze';
    ELSEIF p_speed < 17.2 THEN RETURN 'near gale';
    ELSEIF p_speed < 20.8 THEN RETURN 'gale';
    ELSEIF p_speed < 24.5 THEN RETURN 'strong gale';
    ELSE RETURN 'storm';
    END IF;
END //
DELIMITER ;

-- Average of the good readings of one station and sensor type
-- between two times. Returns NULL if there is no data.
-- Example: SELECT fn_station_avg(1, 'temperature', '2026-07-22', '2026-07-23');
DROP FUNCTION IF EXISTS fn_station_avg;
DELIMITER //
CREATE FUNCTION fn_station_avg(p_station_id INT, p_sensor_type VARCHAR(20),
                               p_from DATETIME, p_to DATETIME)
RETURNS DECIMAL(7,2)
READS SQL DATA
COMMENT 'average good value of one station and sensor type in a time range'
BEGIN
    DECLARE v_avg DECIMAL(7,2);
    SELECT ROUND(AVG(r.value), 2) INTO v_avg
      FROM weather_reading r
      JOIN sensor se ON se.sensor_id = r.sensor_id
     WHERE se.station_id  = p_station_id
       AND se.sensor_type = p_sensor_type
       AND r.quality_flag = 'good'
       AND r.reading_time >= p_from
       AND r.reading_time <  p_to;
    RETURN v_avg;
END //
DELIMITER ;

-- -----------------------------------------------------------------
-- 5.2 Checking a reading before it is saved
-- One procedure is used by both the INSERT and the UPDATE trigger,
-- so the rules are only written once.
-- -----------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_check_reading;
DELIMITER //
CREATE PROCEDURE sp_check_reading(IN p_sensor_id INT, IN p_value DECIMAL(7,2),
                                  IN p_time DATETIME)
COMMENT 'raises an error if a reading is not possible (used by triggers)'
BEGIN
    DECLARE v_type   VARCHAR(20);
    DECLARE v_status VARCHAR(20);
    DECLARE v_msg    VARCHAR(200);

    SELECT se.sensor_type, st.status INTO v_type, v_status
      FROM sensor se
      JOIN station st ON st.station_id = se.station_id
     WHERE se.sensor_id = p_sensor_id;

    -- a station that is switched off should not send data
    IF v_status = 'inactive' THEN
        SET v_msg = CONCAT('Sensor ', p_sensor_id, ' belongs to an inactive station');
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;

    -- readings from the future are a clock error on the device
    IF p_time > NOW() + INTERVAL 1 DAY THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Reading time is in the future';
    END IF;

    -- physical limits for each sensor type
    IF (v_type = 'temperature'   AND p_value NOT BETWEEN -50  AND 60)
    OR (v_type = 'humidity'      AND p_value NOT BETWEEN 0    AND 100)
    OR (v_type = 'pressure'      AND p_value NOT BETWEEN 870  AND 1085)
    OR (v_type = 'wind_speed'    AND p_value NOT BETWEEN 0    AND 75)
    OR (v_type = 'precipitation' AND p_value NOT BETWEEN 0    AND 300) THEN
        SET v_msg = CONCAT('Value ', p_value, ' is not possible for a ', v_type, ' sensor');
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;
END //
DELIMITER ;

-- -----------------------------------------------------------------
-- 5.3 Triggers
-- -----------------------------------------------------------------

-- (a) check every new reading
DROP TRIGGER IF EXISTS trg_reading_check;
DELIMITER //
CREATE TRIGGER trg_reading_check
BEFORE INSERT ON weather_reading
FOR EACH ROW
BEGIN
    CALL sp_check_reading(NEW.sensor_id, NEW.value, NEW.reading_time);
END //
DELIMITER ;

-- (b) the same check when a reading is corrected later
DROP TRIGGER IF EXISTS trg_reading_check_update;
DELIMITER //
CREATE TRIGGER trg_reading_check_update
BEFORE UPDATE ON weather_reading
FOR EACH ROW
BEGIN
    IF NEW.value <> OLD.value OR NEW.sensor_id <> OLD.sensor_id
       OR NEW.reading_time <> OLD.reading_time THEN
        CALL sp_check_reading(NEW.sensor_id, NEW.value, NEW.reading_time);
    END IF;
END //
DELIMITER ;

-- (c) create an alert automatically when a good reading crosses a limit.
--     Only one alert of the same type per station and day, otherwise a
--     hot afternoon would give an alert every few minutes.
DROP TRIGGER IF EXISTS trg_reading_alert;
DELIMITER //
CREATE TRIGGER trg_reading_alert
AFTER INSERT ON weather_reading
FOR EACH ROW
BEGIN
    DECLARE v_type    VARCHAR(20);
    DECLARE v_station INT;
    DECLARE v_event   VARCHAR(20) DEFAULT NULL;

    IF NEW.quality_flag = 'good' THEN
        SELECT sensor_type, station_id INTO v_type, v_station
          FROM sensor WHERE sensor_id = NEW.sensor_id;

        IF v_type = 'temperature' AND NEW.value > fn_alert_threshold('high_temperature') THEN
            SET v_event = 'high_temperature';
        ELSEIF v_type = 'temperature' AND NEW.value < fn_alert_threshold('low_temperature') THEN
            SET v_event = 'low_temperature';
        ELSEIF v_type = 'precipitation' AND NEW.value > fn_alert_threshold('heavy_rain') THEN
            SET v_event = 'heavy_rain';
        ELSEIF v_type = 'wind_speed' AND NEW.value > fn_alert_threshold('strong_wind') THEN
            SET v_event = 'strong_wind';
        ELSEIF v_type = 'humidity' AND NEW.value > fn_alert_threshold('high_humidity') THEN
            SET v_event = 'high_humidity';
        END IF;

        IF v_event IS NOT NULL AND NOT EXISTS (
               SELECT 1 FROM weather_event
                WHERE station_id = v_station
                  AND event_type = v_event
                  AND created_at >= DATE(NEW.reading_time)
                  AND created_at <  DATE(NEW.reading_time) + INTERVAL 1 DAY) THEN
            INSERT INTO weather_event (station_id, event_type, threshold, created_at, resolved)
            VALUES (v_station, v_event, fn_alert_threshold(v_event), NEW.reading_time, FALSE);
        END IF;
    END IF;
END //
DELIMITER ;

-- (d) an alert added by hand without a threshold gets the default one
DROP TRIGGER IF EXISTS trg_event_default_threshold;
DELIMITER //
CREATE TRIGGER trg_event_default_threshold
BEFORE INSERT ON weather_event
FOR EACH ROW
BEGIN
    IF NEW.threshold IS NULL THEN
        SET NEW.threshold = fn_alert_threshold(NEW.event_type);
    END IF;
END //
DELIMITER ;

-- (e) when a station is switched off, its open alerts are closed
DROP TRIGGER IF EXISTS trg_station_inactive;
DELIMITER //
CREATE TRIGGER trg_station_inactive
AFTER UPDATE ON station
FOR EACH ROW
BEGIN
    IF NEW.status = 'inactive' AND OLD.status <> 'inactive' THEN
        UPDATE weather_event
           SET resolved = TRUE
         WHERE station_id = NEW.station_id AND resolved = FALSE;
    END IF;
END //
DELIMITER ;

-- -----------------------------------------------------------------
-- 5.4 Procedures
-- -----------------------------------------------------------------

-- Save one reading by station and sensor type, the way the ESP32 board
-- would send it. The triggers above check it and make the alerts.
-- Example: CALL sp_add_reading(1, 'temperature', '2026-07-27 00:00:00', 27.40);
DROP PROCEDURE IF EXISTS sp_add_reading;
DELIMITER //
CREATE PROCEDURE sp_add_reading(IN p_station_id INT, IN p_sensor_type VARCHAR(20),
                                IN p_time DATETIME, IN p_value DECIMAL(7,2))
COMMENT 'insert one reading using station id and sensor type'
BEGIN
    DECLARE v_sensor INT DEFAULT NULL;

    SELECT sensor_id INTO v_sensor
      FROM sensor
     WHERE station_id = p_station_id AND sensor_type = p_sensor_type;

    IF v_sensor IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'This station has no sensor of that type';
    END IF;

    INSERT INTO weather_reading (sensor_id, reading_time, value, quality_flag)
    VALUES (v_sensor, p_time, p_value, 'good');
END //
DELIMITER ;

-- Close one alert. Gives an error if it does not exist or is already closed.
-- Example: CALL sp_resolve_alert(20);
DROP PROCEDURE IF EXISTS sp_resolve_alert;
DELIMITER //
CREATE PROCEDURE sp_resolve_alert(IN p_event_id INT)
COMMENT 'mark one alert as resolved'
BEGIN
    DECLARE v_resolved BOOLEAN DEFAULT NULL;

    SELECT resolved INTO v_resolved FROM weather_event WHERE event_id = p_event_id;

    IF v_resolved IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'No alert with this id';
    ELSEIF v_resolved = TRUE THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'This alert is already resolved';
    END IF;

    UPDATE weather_event SET resolved = TRUE WHERE event_id = p_event_id;
END //
DELIMITER ;

-- Daily report for one station: min / max / average of each sensor
-- (good readings only), then the alerts of that day.
-- Example: CALL sp_daily_report(4, '2026-01-16');
DROP PROCEDURE IF EXISTS sp_daily_report;
DELIMITER //
CREATE PROCEDURE sp_daily_report(IN p_station_id INT, IN p_day DATE)
COMMENT 'min, max, average per sensor and the alerts of one station and day'
BEGIN
    SELECT st.name AS station, p_day AS day, se.sensor_type, se.unit,
           COUNT(r.reading_id)    AS readings,
           MIN(r.value)           AS min_value,
           MAX(r.value)           AS max_value,
           ROUND(AVG(r.value), 2) AS avg_value
      FROM station st
      JOIN sensor se ON se.station_id = st.station_id
      LEFT JOIN weather_reading r
             ON r.sensor_id = se.sensor_id
            AND r.quality_flag = 'good'
            AND r.reading_time >= p_day
            AND r.reading_time <  p_day + INTERVAL 1 DAY
     WHERE st.station_id = p_station_id
     GROUP BY st.name, se.sensor_type, se.unit
     ORDER BY se.sensor_type;

    SELECT event_id, event_type, threshold, created_at, resolved
      FROM weather_event
     WHERE station_id = p_station_id
       AND created_at >= p_day
       AND created_at <  p_day + INTERVAL 1 DAY
     ORDER BY created_at;
END //
DELIMITER ;

-- -----------------------------------------------------------------
-- 5.5 One more view: daily summary per station (good readings only)
-- -----------------------------------------------------------------
CREATE OR REPLACE VIEW v_daily_summary AS
SELECT st.station_id, st.name AS station,
       DATE(r.reading_time) AS day,
       MIN(CASE WHEN se.sensor_type = 'temperature'   THEN r.value END) AS min_temp_c,
       MAX(CASE WHEN se.sensor_type = 'temperature'   THEN r.value END) AS max_temp_c,
       ROUND(AVG(CASE WHEN se.sensor_type = 'humidity' THEN r.value END), 2) AS avg_humidity_pct,
       ROUND(SUM(CASE WHEN se.sensor_type = 'precipitation' THEN r.value END), 2) AS rain_mm,
       MAX(CASE WHEN se.sensor_type = 'wind_speed'    THEN r.value END) AS max_wind_ms,
       fn_wind_level(MAX(CASE WHEN se.sensor_type = 'wind_speed' THEN r.value END)) AS wind_level
FROM weather_reading r
JOIN sensor  se ON se.sensor_id  = r.sensor_id
JOIN station st ON st.station_id = se.station_id
WHERE r.quality_flag = 'good'
GROUP BY st.station_id, st.name, DATE(r.reading_time);

-- -----------------------------------------------------------------
-- 5.6 Winter test data: 12-18 January 2026, every 6 hours
-- A cold wave reaches Jiangsu on 15 January (north wind, light snow,
-- then -10 °C mornings in Xuzhou). These rows go in AFTER the triggers,
-- so the low_temperature / strong_wind / high_humidity alerts below are
-- made by trg_reading_alert, not typed by hand.
-- Values are realistic but SIMULATED.
-- -----------------------------------------------------------------
-- sensor 1: NUIST Pukou Campus / temperature (°C)
INSERT INTO weather_reading (sensor_id, reading_time, value, quality_flag) VALUES
(1, '2026-01-12 00:00:00', 0.79, 'good'),
(1, '2026-01-12 06:00:00', 0.38, 'good'),
(1, '2026-01-12 12:00:00', 7.26, 'good'),
(1, '2026-01-12 18:00:00', 3.98, 'good'),
(1, '2026-01-13 00:00:00', 1.80, 'good'),
(1, '2026-01-13 06:00:00', -0.02, 'good'),
(1, '2026-01-13 12:00:00', 7.60, 'good'),
(1, '2026-01-13 18:00:00', 3.44, 'good'),
(1, '2026-01-14 00:00:00', 2.09, 'good'),
(1, '2026-01-14 06:00:00', -0.18, 'good'),
(1, '2026-01-14 12:00:00', 7.19, 'good'),
(1, '2026-01-14 18:00:00', 4.50, 'good'),
(1, '2026-01-15 00:00:00', 0.64, 'good'),
(1, '2026-01-15 06:00:00', -0.32, 'good'),
(1, '2026-01-15 12:00:00', 2.50, 'good'),
(1, '2026-01-15 18:00:00', -2.21, 'good'),
(1, '2026-01-16 00:00:00', -6.23, 'good'),
(1, '2026-01-16 06:00:00', -10.29, 'good'),
(1, '2026-01-16 12:00:00', -1.78, 'good'),
(1, '2026-01-16 18:00:00', -5.65, 'good'),
(1, '2026-01-17 00:00:00', -7.48, 'good'),
(1, '2026-01-17 06:00:00', -9.75, 'good'),
(1, '2026-01-17 12:00:00', -2.33, 'good'),
(1, '2026-01-17 18:00:00', -4.86, 'good'),
(1, '2026-01-18 00:00:00', -5.33, 'good'),
(1, '2026-01-18 06:00:00', -5.48, 'good'),
(1, '2026-01-18 12:00:00', 4.15, 'good'),
(1, '2026-01-18 18:00:00', 2.49, 'good');

-- sensor 2: NUIST Pukou Campus / humidity (%)
INSERT INTO weather_reading (sensor_id, reading_time, value, quality_flag) VALUES
(2, '2026-01-12 00:00:00', 69.76, 'good'),
(2, '2026-01-12 06:00:00', 63.76, 'good'),
(2, '2026-01-12 12:00:00', 59.60, 'good'),
(2, '2026-01-12 18:00:00', 70.00, 'good'),
(2, '2026-01-13 00:00:00', 71.69, 'good'),
(2, '2026-01-13 06:00:00', 63.95, 'good'),
(2, '2026-01-13 12:00:00', 62.56, 'good'),
(2, '2026-01-13 18:00:00', 58.98, 'good'),
(2, '2026-01-14 00:00:00', 76.72, 'good'),
(2, '2026-01-14 06:00:00', 63.16, 'good'),
(2, '2026-01-14 12:00:00', 53.52, 'good'),
(2, '2026-01-14 18:00:00', 69.39, 'good'),
(2, '2026-01-15 00:00:00', 74.55, 'good'),
(2, '2026-01-15 06:00:00', 70.57, 'good'),
(2, '2026-01-15 12:00:00', 63.48, 'good'),
(2, '2026-01-15 18:00:00', 88.29, 'good'),
(2, '2026-01-16 00:00:00', 55.11, 'good'),
(2, '2026-01-16 06:00:00', 47.52, 'good'),
(2, '2026-01-16 12:00:00', 34.16, 'good'),
(2, '2026-01-16 18:00:00', 49.29, 'good'),
(2, '2026-01-17 00:00:00', 57.61, 'good'),
(2, '2026-01-17 06:00:00', 67.78, 'good'),
(2, '2026-01-17 12:00:00', 44.68, 'good'),
(2, '2026-01-17 18:00:00', 56.60, 'good'),
(2, '2026-01-18 00:00:00', 78.54, 'good'),
(2, '2026-01-18 06:00:00', 67.59, 'good'),
(2, '2026-01-18 12:00:00', 60.54, 'good'),
(2, '2026-01-18 18:00:00', 64.46, 'good');

-- sensor 3: NUIST Pukou Campus / wind_speed (m/s)
INSERT INTO weather_reading (sensor_id, reading_time, value, quality_flag) VALUES
(3, '2026-01-12 00:00:00', 2.79, 'good'),
(3, '2026-01-12 06:00:00', 1.78, 'good'),
(3, '2026-01-12 12:00:00', 3.74, 'good'),
(3, '2026-01-12 18:00:00', 3.69, 'good'),
(3, '2026-01-13 00:00:00', 1.84, 'good'),
(3, '2026-01-13 06:00:00', 3.86, 'good'),
(3, '2026-01-13 12:00:00', 3.38, 'good'),
(3, '2026-01-13 18:00:00', 4.43, 'good'),
(3, '2026-01-14 00:00:00', 4.50, 'good'),
(3, '2026-01-14 06:00:00', 2.19, 'good'),
(3, '2026-01-14 12:00:00', 2.60, 'good'),
(3, '2026-01-14 18:00:00', 3.02, 'good'),
(3, '2026-01-15 00:00:00', 2.27, 'good'),
(3, '2026-01-15 06:00:00', 3.05, 'good'),
(3, '2026-01-15 12:00:00', 11.63, 'good'),
(3, '2026-01-15 18:00:00', 10.47, 'good'),
(3, '2026-01-16 00:00:00', 7.67, 'good'),
(3, '2026-01-16 06:00:00', 3.47, 'good'),
(3, '2026-01-16 12:00:00', 3.18, 'good'),
(3, '2026-01-16 18:00:00', 1.80, 'good'),
(3, '2026-01-17 00:00:00', 2.60, 'good'),
(3, '2026-01-17 06:00:00', 4.46, 'good'),
(3, '2026-01-17 12:00:00', 3.34, 'good'),
(3, '2026-01-17 18:00:00', 2.76, 'good'),
(3, '2026-01-18 00:00:00', 2.52, 'good'),
(3, '2026-01-18 06:00:00', 1.12, 'good'),
(3, '2026-01-18 12:00:00', 2.60, 'good'),
(3, '2026-01-18 18:00:00', 4.23, 'good');

-- sensor 4: NUIST Pukou Campus / precipitation (mm)
INSERT INTO weather_reading (sensor_id, reading_time, value, quality_flag) VALUES
(4, '2026-01-12 00:00:00', 0.00, 'good'),
(4, '2026-01-12 06:00:00', 0.00, 'good'),
(4, '2026-01-12 12:00:00', 0.00, 'good'),
(4, '2026-01-12 18:00:00', 0.00, 'good'),
(4, '2026-01-13 00:00:00', 0.00, 'good'),
(4, '2026-01-13 06:00:00', 1.21, 'good'),
(4, '2026-01-13 12:00:00', 0.00, 'good'),
(4, '2026-01-13 18:00:00', 0.00, 'good'),
(4, '2026-01-14 00:00:00', 0.00, 'good'),
(4, '2026-01-14 06:00:00', 0.00, 'good'),
(4, '2026-01-14 12:00:00', 0.00, 'good'),
(4, '2026-01-14 18:00:00', 0.00, 'good'),
(4, '2026-01-15 00:00:00', 0.00, 'good'),
(4, '2026-01-15 06:00:00', 0.00, 'good'),
(4, '2026-01-15 12:00:00', 4.20, 'good'),
(4, '2026-01-15 18:00:00', 5.67, 'good'),
(4, '2026-01-16 00:00:00', 0.00, 'good'),
(4, '2026-01-16 06:00:00', 0.00, 'good'),
(4, '2026-01-16 12:00:00', 0.00, 'good'),
(4, '2026-01-16 18:00:00', 0.00, 'good'),
(4, '2026-01-17 00:00:00', 0.00, 'good'),
(4, '2026-01-17 06:00:00', 0.00, 'good'),
(4, '2026-01-17 12:00:00', 0.00, 'good'),
(4, '2026-01-17 18:00:00', 0.00, 'good'),
(4, '2026-01-18 00:00:00', 0.00, 'good'),
(4, '2026-01-18 06:00:00', 0.00, 'good'),
(4, '2026-01-18 12:00:00', 0.00, 'good'),
(4, '2026-01-18 18:00:00', 0.00, 'good');

-- sensor 5: Zijinshan Observatory / temperature (°C)
INSERT INTO weather_reading (sensor_id, reading_time, value, quality_flag) VALUES
(5, '2026-01-12 00:00:00', -0.18, 'good'),
(5, '2026-01-12 06:00:00', -0.88, 'good'),
(5, '2026-01-12 12:00:00', 6.55, 'good'),
(5, '2026-01-12 18:00:00', 3.37, 'good'),
(5, '2026-01-13 00:00:00', 0.66, 'good'),
(5, '2026-01-13 06:00:00', -0.66, 'good'),
(5, '2026-01-13 12:00:00', 5.20, 'good'),
(5, '2026-01-13 18:00:00', 2.05, 'good'),
(5, '2026-01-14 00:00:00', 0.12, 'good'),
(5, '2026-01-14 06:00:00', -1.27, 'good'),
(5, '2026-01-14 12:00:00', 6.37, 'good'),
(5, '2026-01-14 18:00:00', 3.10, 'good'),
(5, '2026-01-15 00:00:00', 0.42, 'good'),
(5, '2026-01-15 06:00:00', -1.27, 'good'),
(5, '2026-01-15 12:00:00', 1.29, 'good'),
(5, '2026-01-15 18:00:00', -2.67, 'good'),
(5, '2026-01-16 00:00:00', -6.70, 'good'),
(5, '2026-01-16 06:00:00', -11.04, 'good'),
(5, '2026-01-16 12:00:00', -4.09, 'good'),
(5, '2026-01-16 18:00:00', -6.18, 'good'),
(5, '2026-01-17 00:00:00', -9.53, 'good'),
(5, '2026-01-17 06:00:00', -10.88, 'good'),
(5, '2026-01-17 12:00:00', -3.88, 'good'),
(5, '2026-01-17 18:00:00', -5.64, 'good'),
(5, '2026-01-18 00:00:00', -6.47, 'good'),
(5, '2026-01-18 06:00:00', -6.19, 'good'),
(5, '2026-01-18 12:00:00', 2.54, 'good'),
(5, '2026-01-18 18:00:00', 0.52, 'good');

-- sensor 6: Zijinshan Observatory / humidity (%)
INSERT INTO weather_reading (sensor_id, reading_time, value, quality_flag) VALUES
(6, '2026-01-12 00:00:00', 69.37, 'good'),
(6, '2026-01-12 06:00:00', 79.98, 'good'),
(6, '2026-01-12 12:00:00', 65.92, 'good'),
(6, '2026-01-12 18:00:00', 55.46, 'good'),
(6, '2026-01-13 00:00:00', 70.05, 'good'),
(6, '2026-01-13 06:00:00', 83.65, 'good'),
(6, '2026-01-13 12:00:00', 52.93, 'good'),
(6, '2026-01-13 18:00:00', 70.39, 'good'),
(6, '2026-01-14 00:00:00', 58.52, 'good'),
(6, '2026-01-14 06:00:00', 82.84, 'good'),
(6, '2026-01-14 12:00:00', 52.50, 'good'),
(6, '2026-01-14 18:00:00', 75.20, 'good'),
(6, '2026-01-15 00:00:00', 61.76, 'good'),
(6, '2026-01-15 06:00:00', 79.10, 'good'),
(6, '2026-01-15 12:00:00', 77.37, 'good'),
(6, '2026-01-15 18:00:00', 87.35, 'good'),
(6, '2026-01-16 00:00:00', 61.22, 'good'),
(6, '2026-01-16 06:00:00', 64.98, 'good'),
(6, '2026-01-16 12:00:00', 32.13, 'good'),
(6, '2026-01-16 18:00:00', 39.38, 'good'),
(6, '2026-01-17 00:00:00', 60.90, 'good'),
(6, '2026-01-17 06:00:00', 53.94, 'good'),
(6, '2026-01-17 12:00:00', 34.59, 'good'),
(6, '2026-01-17 18:00:00', 56.71, 'good'),
(6, '2026-01-18 00:00:00', 68.17, 'good'),
(6, '2026-01-18 06:00:00', 77.01, 'good'),
(6, '2026-01-18 12:00:00', 51.30, 'good'),
(6, '2026-01-18 18:00:00', 65.73, 'good');

-- sensor 7: Zijinshan Observatory / wind_speed (m/s)
INSERT INTO weather_reading (sensor_id, reading_time, value, quality_flag) VALUES
(7, '2026-01-12 00:00:00', 2.79, 'good'),
(7, '2026-01-12 06:00:00', 2.95, 'good'),
(7, '2026-01-12 12:00:00', 2.11, 'good'),
(7, '2026-01-12 18:00:00', 3.41, 'good'),
(7, '2026-01-13 00:00:00', 2.59, 'good'),
(7, '2026-01-13 06:00:00', 3.95, 'good'),
(7, '2026-01-13 12:00:00', 2.74, 'good'),
(7, '2026-01-13 18:00:00', 2.44, 'good'),
(7, '2026-01-14 00:00:00', 1.00, 'good'),
(7, '2026-01-14 06:00:00', 1.29, 'good'),
(7, '2026-01-14 12:00:00', 3.17, 'good'),
(7, '2026-01-14 18:00:00', 3.34, 'good'),
(7, '2026-01-15 00:00:00', 2.10, 'good'),
(7, '2026-01-15 06:00:00', 4.32, 'good'),
(7, '2026-01-15 12:00:00', 9.78, 'good'),
(7, '2026-01-15 18:00:00', 14.60, 'good'),
(7, '2026-01-16 00:00:00', 7.92, 'good'),
(7, '2026-01-16 06:00:00', 2.82, 'good'),
(7, '2026-01-16 12:00:00', 1.37, 'good'),
(7, '2026-01-16 18:00:00', 2.21, 'good'),
(7, '2026-01-17 00:00:00', 1.09, 'good'),
(7, '2026-01-17 06:00:00', 2.06, 'good'),
(7, '2026-01-17 12:00:00', 4.32, 'good'),
(7, '2026-01-17 18:00:00', 1.54, 'good'),
(7, '2026-01-18 00:00:00', 2.18, 'good'),
(7, '2026-01-18 06:00:00', 1.24, 'good'),
(7, '2026-01-18 12:00:00', 4.23, 'good'),
(7, '2026-01-18 18:00:00', 3.94, 'good');

-- sensor 8: Zijinshan Observatory / precipitation (mm)
INSERT INTO weather_reading (sensor_id, reading_time, value, quality_flag) VALUES
(8, '2026-01-12 00:00:00', 0.00, 'good'),
(8, '2026-01-12 06:00:00', 0.00, 'good'),
(8, '2026-01-12 12:00:00', 0.00, 'good'),
(8, '2026-01-12 18:00:00', 0.00, 'good'),
(8, '2026-01-13 00:00:00', 0.00, 'good'),
(8, '2026-01-13 06:00:00', 1.26, 'good'),
(8, '2026-01-13 12:00:00', 0.00, 'good'),
(8, '2026-01-13 18:00:00', 0.00, 'good'),
(8, '2026-01-14 00:00:00', 0.00, 'good'),
(8, '2026-01-14 06:00:00', 0.00, 'good'),
(8, '2026-01-14 12:00:00', 0.00, 'good'),
(8, '2026-01-14 18:00:00', 0.00, 'good'),
(8, '2026-01-15 00:00:00', 0.00, 'good'),
(8, '2026-01-15 06:00:00', 0.00, 'good'),
(8, '2026-01-15 12:00:00', 4.15, 'good'),
(8, '2026-01-15 18:00:00', 4.51, 'good'),
(8, '2026-01-16 00:00:00', 0.00, 'good'),
(8, '2026-01-16 06:00:00', 0.00, 'good'),
(8, '2026-01-16 12:00:00', 0.00, 'good'),
(8, '2026-01-16 18:00:00', 0.00, 'good'),
(8, '2026-01-17 00:00:00', 0.00, 'good'),
(8, '2026-01-17 06:00:00', 0.00, 'good'),
(8, '2026-01-17 12:00:00', 0.00, 'good'),
(8, '2026-01-17 18:00:00', 0.00, 'good'),
(8, '2026-01-18 00:00:00', 0.00, 'good'),
(8, '2026-01-18 06:00:00', 0.00, 'good'),
(8, '2026-01-18 12:00:00', 0.00, 'good'),
(8, '2026-01-18 18:00:00', 0.00, 'good');

-- sensor 9: Taihu Lakeside / temperature (°C)
INSERT INTO weather_reading (sensor_id, reading_time, value, quality_flag) VALUES
(9, '2026-01-12 00:00:00', 2.52, 'good'),
(9, '2026-01-12 06:00:00', 1.34, 'good'),
(9, '2026-01-12 12:00:00', 8.35, 'good'),
(9, '2026-01-12 18:00:00', 5.83, 'good'),
(9, '2026-01-13 00:00:00', 2.42, 'good'),
(9, '2026-01-13 06:00:00', 0.33, 'good'),
(9, '2026-01-13 12:00:00', 8.30, 'good'),
(9, '2026-01-13 18:00:00', 5.05, 'good'),
(9, '2026-01-14 00:00:00', 1.99, 'good'),
(9, '2026-01-14 06:00:00', 1.51, 'suspect'),
(9, '2026-01-14 12:00:00', 9.03, 'good'),
(9, '2026-01-14 18:00:00', 4.95, 'good'),
(9, '2026-01-15 00:00:00', 2.87, 'good'),
(9, '2026-01-15 06:00:00', 0.45, 'good'),
(9, '2026-01-15 12:00:00', 4.68, 'good'),
(9, '2026-01-15 18:00:00', -0.24, 'good'),
(9, '2026-01-16 00:00:00', -3.86, 'good'),
(9, '2026-01-16 06:00:00', -6.19, 'good'),
(9, '2026-01-16 12:00:00', 0.91, 'good'),
(9, '2026-01-16 18:00:00', -1.96, 'good'),
(9, '2026-01-17 00:00:00', -5.38, 'good'),
(9, '2026-01-17 06:00:00', -5.96, 'good'),
(9, '2026-01-17 12:00:00', -0.08, 'good'),
(9, '2026-01-17 18:00:00', -2.26, 'good'),
(9, '2026-01-18 00:00:00', -2.06, 'good'),
(9, '2026-01-18 06:00:00', -2.79, 'good'),
(9, '2026-01-18 12:00:00', 6.42, 'good'),
(9, '2026-01-18 18:00:00', 3.88, 'good');

-- sensor 10: Taihu Lakeside / humidity (%)
INSERT INTO weather_reading (sensor_id, reading_time, value, quality_flag) VALUES
(10, '2026-01-12 00:00:00', 75.56, 'good'),
(10, '2026-01-12 06:00:00', 81.59, 'good'),
(10, '2026-01-12 12:00:00', 64.86, 'good'),
(10, '2026-01-12 18:00:00', 56.89, 'good'),
(10, '2026-01-13 00:00:00', 67.98, 'good'),
(10, '2026-01-13 06:00:00', 68.41, 'good'),
(10, '2026-01-13 12:00:00', 64.75, 'good'),
(10, '2026-01-13 18:00:00', 60.69, 'good'),
(10, '2026-01-14 00:00:00', 76.52, 'good'),
(10, '2026-01-14 06:00:00', 80.90, 'good'),
(10, '2026-01-14 12:00:00', 67.01, 'good'),
(10, '2026-01-14 18:00:00', 71.22, 'good'),
(10, '2026-01-15 00:00:00', 80.31, 'good'),
(10, '2026-01-15 06:00:00', 74.33, 'good'),
(10, '2026-01-15 12:00:00', 63.32, 'good'),
(10, '2026-01-15 18:00:00', 96.40, 'good'),
(10, '2026-01-16 00:00:00', 65.16, 'good'),
(10, '2026-01-16 06:00:00', 63.01, 'good'),
(10, '2026-01-16 12:00:00', 43.45, 'good'),
(10, '2026-01-16 18:00:00', 44.89, 'good'),
(10, '2026-01-17 00:00:00', 44.65, 'good'),
(10, '2026-01-17 06:00:00', 64.27, 'good'),
(10, '2026-01-17 12:00:00', 34.02, 'good'),
(10, '2026-01-17 18:00:00', 53.97, 'good'),
(10, '2026-01-18 00:00:00', 66.26, 'good'),
(10, '2026-01-18 06:00:00', 76.46, 'good'),
(10, '2026-01-18 12:00:00', 54.07, 'good'),
(10, '2026-01-18 18:00:00', 75.72, 'good');

-- sensor 11: Taihu Lakeside / wind_speed (m/s)
INSERT INTO weather_reading (sensor_id, reading_time, value, quality_flag) VALUES
(11, '2026-01-12 00:00:00', 1.66, 'good'),
(11, '2026-01-12 06:00:00', 1.45, 'good'),
(11, '2026-01-12 12:00:00', 2.81, 'good'),
(11, '2026-01-12 18:00:00', 3.96, 'good'),
(11, '2026-01-13 00:00:00', 2.45, 'good'),
(11, '2026-01-13 06:00:00', 2.20, 'good'),
(11, '2026-01-13 12:00:00', 2.46, 'good'),
(11, '2026-01-13 18:00:00', 2.69, 'good'),
(11, '2026-01-14 00:00:00', 3.79, 'good'),
(11, '2026-01-14 06:00:00', 1.81, 'good'),
(11, '2026-01-14 12:00:00', 3.26, 'good'),
(11, '2026-01-14 18:00:00', 3.97, 'good'),
(11, '2026-01-15 00:00:00', 2.23, 'good'),
(11, '2026-01-15 06:00:00', 3.00, 'good'),
(11, '2026-01-15 12:00:00', 10.95, 'good'),
(11, '2026-01-15 18:00:00', 10.95, 'good'),
(11, '2026-01-16 00:00:00', 9.05, 'good'),
(11, '2026-01-16 06:00:00', 1.65, 'good'),
(11, '2026-01-16 12:00:00', 1.97, 'good'),
(11, '2026-01-16 18:00:00', 2.10, 'good'),
(11, '2026-01-17 00:00:00', 2.44, 'good'),
(11, '2026-01-17 06:00:00', 2.45, 'good'),
(11, '2026-01-17 12:00:00', 1.08, 'good'),
(11, '2026-01-17 18:00:00', 3.02, 'good'),
(11, '2026-01-18 00:00:00', 3.73, 'good'),
(11, '2026-01-18 06:00:00', 3.15, 'good'),
(11, '2026-01-18 12:00:00', 1.75, 'good'),
(11, '2026-01-18 18:00:00', 4.07, 'good');

-- sensor 12: Taihu Lakeside / precipitation (mm)
INSERT INTO weather_reading (sensor_id, reading_time, value, quality_flag) VALUES
(12, '2026-01-12 00:00:00', 0.00, 'good'),
(12, '2026-01-12 06:00:00', 0.00, 'good'),
(12, '2026-01-12 12:00:00', 0.00, 'good'),
(12, '2026-01-12 18:00:00', 0.00, 'good'),
(12, '2026-01-13 00:00:00', 0.00, 'good'),
(12, '2026-01-13 06:00:00', 0.87, 'good'),
(12, '2026-01-13 12:00:00', 0.00, 'good'),
(12, '2026-01-13 18:00:00', 0.00, 'good'),
(12, '2026-01-14 00:00:00', 0.00, 'good'),
(12, '2026-01-14 06:00:00', 0.00, 'good'),
(12, '2026-01-14 12:00:00', 0.00, 'good'),
(12, '2026-01-14 18:00:00', 0.00, 'good'),
(12, '2026-01-15 00:00:00', 0.00, 'good'),
(12, '2026-01-15 06:00:00', 0.00, 'good'),
(12, '2026-01-15 12:00:00', 4.06, 'good'),
(12, '2026-01-15 18:00:00', 1.96, 'good'),
(12, '2026-01-16 00:00:00', 0.00, 'good'),
(12, '2026-01-16 06:00:00', 0.00, 'good'),
(12, '2026-01-16 12:00:00', 0.00, 'good'),
(12, '2026-01-16 18:00:00', 0.00, 'good'),
(12, '2026-01-17 00:00:00', 0.00, 'good'),
(12, '2026-01-17 06:00:00', 0.00, 'good'),
(12, '2026-01-17 12:00:00', 0.00, 'good'),
(12, '2026-01-17 18:00:00', 0.00, 'good'),
(12, '2026-01-18 00:00:00', 0.00, 'good'),
(12, '2026-01-18 06:00:00', 0.00, 'good'),
(12, '2026-01-18 12:00:00', 0.00, 'good'),
(12, '2026-01-18 18:00:00', 0.00, 'good');

-- sensor 13: Xuzhou City Centre / temperature (°C)
INSERT INTO weather_reading (sensor_id, reading_time, value, quality_flag) VALUES
(13, '2026-01-12 00:00:00', -0.50, 'good'),
(13, '2026-01-12 06:00:00', -1.72, 'good'),
(13, '2026-01-12 12:00:00', 4.67, 'good'),
(13, '2026-01-12 18:00:00', 0.94, 'good'),
(13, '2026-01-13 00:00:00', -0.07, 'good'),
(13, '2026-01-13 06:00:00', -1.97, 'good'),
(13, '2026-01-13 12:00:00', 4.97, 'good'),
(13, '2026-01-13 18:00:00', 2.05, 'good'),
(13, '2026-01-14 00:00:00', -1.41, 'good'),
(13, '2026-01-14 06:00:00', -2.16, 'good'),
(13, '2026-01-14 12:00:00', 5.03, 'good'),
(13, '2026-01-14 18:00:00', 1.28, 'good'),
(13, '2026-01-15 00:00:00', -1.40, 'good'),
(13, '2026-01-15 06:00:00', -1.70, 'good'),
(13, '2026-01-15 12:00:00', -0.09, 'good'),
(13, '2026-01-15 18:00:00', -4.78, 'good'),
(13, '2026-01-16 00:00:00', -8.32, 'good'),
(13, '2026-01-16 06:00:00', -12.28, 'good'),
(13, '2026-01-16 12:00:00', -4.89, 'good'),
(13, '2026-01-16 18:00:00', -7.03, 'good'),
(13, '2026-01-17 00:00:00', -10.01, 'good'),
(13, '2026-01-17 06:00:00', -11.25, 'good'),
(13, '2026-01-17 12:00:00', -3.88, 'good'),
(13, '2026-01-17 18:00:00', -7.00, 'good'),
(13, '2026-01-18 00:00:00', -7.28, 'good'),
(13, '2026-01-18 06:00:00', -6.89, 'good'),
(13, '2026-01-18 12:00:00', 1.90, 'good'),
(13, '2026-01-18 18:00:00', 0.97, 'good');

-- sensor 14: Xuzhou City Centre / humidity (%)
INSERT INTO weather_reading (sensor_id, reading_time, value, quality_flag) VALUES
(14, '2026-01-12 00:00:00', 78.01, 'good'),
(14, '2026-01-12 06:00:00', 70.35, 'good'),
(14, '2026-01-12 12:00:00', 63.71, 'good'),
(14, '2026-01-12 18:00:00', 69.19, 'good'),
(14, '2026-01-13 00:00:00', 76.60, 'good'),
(14, '2026-01-13 06:00:00', 68.73, 'good'),
(14, '2026-01-13 12:00:00', 54.68, 'good'),
(14, '2026-01-13 18:00:00', 55.79, 'good'),
(14, '2026-01-14 00:00:00', 61.09, 'good'),
(14, '2026-01-14 06:00:00', 76.48, 'good'),
(14, '2026-01-14 12:00:00', 54.99, 'good'),
(14, '2026-01-14 18:00:00', 62.88, 'good'),
(14, '2026-01-15 00:00:00', 70.69, 'good'),
(14, '2026-01-15 06:00:00', 77.13, 'good'),
(14, '2026-01-15 12:00:00', 64.20, 'good'),
(14, '2026-01-15 18:00:00', 74.44, 'good'),
(14, '2026-01-16 00:00:00', 58.15, 'good'),
(14, '2026-01-16 06:00:00', 60.96, 'good'),
(14, '2026-01-16 12:00:00', 46.93, 'good'),
(14, '2026-01-16 18:00:00', 49.02, 'good'),
(14, '2026-01-17 00:00:00', 63.03, 'good'),
(14, '2026-01-17 06:00:00', 55.58, 'good'),
(14, '2026-01-17 12:00:00', 37.15, 'good'),
(14, '2026-01-17 18:00:00', 42.82, 'good'),
(14, '2026-01-18 00:00:00', 70.82, 'good'),
(14, '2026-01-18 06:00:00', 74.75, 'good'),
(14, '2026-01-18 12:00:00', 50.34, 'good'),
(14, '2026-01-18 18:00:00', 71.92, 'good');

-- sensor 15: Xuzhou City Centre / wind_speed (m/s)
INSERT INTO weather_reading (sensor_id, reading_time, value, quality_flag) VALUES
(15, '2026-01-12 00:00:00', 3.38, 'good'),
(15, '2026-01-12 06:00:00', 4.31, 'good'),
(15, '2026-01-12 12:00:00', 2.53, 'good'),
(15, '2026-01-12 18:00:00', 2.01, 'good'),
(15, '2026-01-13 00:00:00', 1.43, 'good'),
(15, '2026-01-13 06:00:00', 4.16, 'good'),
(15, '2026-01-13 12:00:00', 2.96, 'good'),
(15, '2026-01-13 18:00:00', 3.17, 'good'),
(15, '2026-01-14 00:00:00', 2.24, 'good'),
(15, '2026-01-14 06:00:00', 1.10, 'good'),
(15, '2026-01-14 12:00:00', 2.34, 'good'),
(15, '2026-01-14 18:00:00', 1.77, 'good'),
(15, '2026-01-15 00:00:00', 3.32, 'good'),
(15, '2026-01-15 06:00:00', 2.39, 'good'),
(15, '2026-01-15 12:00:00', 16.30, 'good'),
(15, '2026-01-15 18:00:00', 11.08, 'good'),
(15, '2026-01-16 00:00:00', 8.54, 'good'),
(15, '2026-01-16 06:00:00', 3.64, 'good'),
(15, '2026-01-16 12:00:00', 1.04, 'good'),
(15, '2026-01-16 18:00:00', 4.40, 'good'),
(15, '2026-01-17 00:00:00', 4.25, 'good'),
(15, '2026-01-17 06:00:00', 4.42, 'good'),
(15, '2026-01-17 12:00:00', 3.90, 'good'),
(15, '2026-01-17 18:00:00', 2.26, 'good'),
(15, '2026-01-18 00:00:00', 2.66, 'good'),
(15, '2026-01-18 06:00:00', 1.66, 'good'),
(15, '2026-01-18 12:00:00', 4.13, 'good'),
(15, '2026-01-18 18:00:00', 3.92, 'good');

-- sensor 16: Xuzhou City Centre / precipitation (mm)
INSERT INTO weather_reading (sensor_id, reading_time, value, quality_flag) VALUES
(16, '2026-01-12 00:00:00', 0.00, 'good'),
(16, '2026-01-12 06:00:00', 0.00, 'good'),
(16, '2026-01-12 12:00:00', 0.00, 'good'),
(16, '2026-01-12 18:00:00', 0.00, 'good'),
(16, '2026-01-13 00:00:00', 0.00, 'good'),
(16, '2026-01-13 06:00:00', 0.00, 'good'),
(16, '2026-01-13 12:00:00', 0.00, 'good'),
(16, '2026-01-13 18:00:00', 0.00, 'good'),
(16, '2026-01-14 00:00:00', 0.00, 'good'),
(16, '2026-01-14 06:00:00', 0.00, 'good'),
(16, '2026-01-14 12:00:00', 0.00, 'good'),
(16, '2026-01-14 18:00:00', 0.00, 'good'),
(16, '2026-01-15 00:00:00', 0.00, 'good'),
(16, '2026-01-15 06:00:00', 0.00, 'good'),
(16, '2026-01-15 12:00:00', 3.65, 'good'),
(16, '2026-01-15 18:00:00', 5.28, 'good'),
(16, '2026-01-16 00:00:00', 0.00, 'good'),
(16, '2026-01-16 06:00:00', 0.00, 'good'),
(16, '2026-01-16 12:00:00', 0.00, 'good'),
(16, '2026-01-16 18:00:00', 0.00, 'good'),
(16, '2026-01-17 00:00:00', 0.00, 'good'),
(16, '2026-01-17 06:00:00', 0.00, 'good'),
(16, '2026-01-17 12:00:00', 0.00, 'good'),
(16, '2026-01-17 18:00:00', 0.00, 'good'),
(16, '2026-01-18 00:00:00', 0.00, 'good'),
(16, '2026-01-18 06:00:00', 0.00, 'good'),
(16, '2026-01-18 12:00:00', 0.00, 'good'),
(16, '2026-01-18 18:00:00', 0.00, 'good');

-- sensor 17: Lianyungang Port / temperature (°C)
INSERT INTO weather_reading (sensor_id, reading_time, value, quality_flag) VALUES
(17, '2026-01-12 00:00:00', -0.28, 'good'),
(17, '2026-01-12 06:00:00', -2.87, 'good'),
(17, '2026-01-12 12:00:00', 4.52, 'good'),
(17, '2026-01-12 18:00:00', 1.13, 'good'),
(17, '2026-01-13 00:00:00', -0.47, 'good'),
(17, '2026-01-13 06:00:00', -2.39, 'good'),
(17, '2026-01-13 12:00:00', 5.33, 'good'),
(17, '2026-01-13 18:00:00', 1.24, 'good'),
(17, '2026-01-14 00:00:00', -0.98, 'good'),
(17, '2026-01-14 06:00:00', -1.74, 'good'),
(17, '2026-01-14 12:00:00', 5.17, 'good'),
(17, '2026-01-14 18:00:00', 1.40, 'good'),
(17, '2026-01-15 00:00:00', -0.43, 'good'),
(17, '2026-01-15 06:00:00', -1.70, 'good'),
(17, '2026-01-15 12:00:00', 1.29, 'good'),
(17, '2026-01-15 18:00:00', -4.74, 'good'),
(17, '2026-01-16 00:00:00', -9.00, 'good'),
(17, '2026-01-16 06:00:00', -12.25, 'good'),
(17, '2026-01-16 12:00:00', -3.62, 'good'),
(17, '2026-01-16 18:00:00', -7.24, 'good'),
(17, '2026-01-17 00:00:00', -9.86, 'good'),
(17, '2026-01-17 06:00:00', -12.31, 'good'),
(17, '2026-01-17 12:00:00', -4.11, 'good'),
(17, '2026-01-17 18:00:00', -7.22, 'good'),
(17, '2026-01-18 00:00:00', -7.31, 'good'),
(17, '2026-01-18 06:00:00', -7.59, 'good'),
(17, '2026-01-18 12:00:00', 1.63, 'good'),
(17, '2026-01-18 18:00:00', 1.02, 'good');

-- sensor 18: Lianyungang Port / humidity (%)
INSERT INTO weather_reading (sensor_id, reading_time, value, quality_flag) VALUES
(18, '2026-01-12 00:00:00', 76.49, 'good'),
(18, '2026-01-12 06:00:00', 69.97, 'good'),
(18, '2026-01-12 12:00:00', 63.81, 'good'),
(18, '2026-01-12 18:00:00', 58.19, 'good'),
(18, '2026-01-13 00:00:00', 71.37, 'good'),
(18, '2026-01-13 06:00:00', 83.55, 'good'),
(18, '2026-01-13 12:00:00', 50.44, 'good'),
(18, '2026-01-13 18:00:00', 70.05, 'good'),
(18, '2026-01-14 00:00:00', 59.16, 'good'),
(18, '2026-01-14 06:00:00', 65.13, 'good'),
(18, '2026-01-14 12:00:00', 55.02, 'good'),
(18, '2026-01-14 18:00:00', 70.38, 'good'),
(18, '2026-01-15 00:00:00', 69.24, 'good'),
(18, '2026-01-15 06:00:00', 82.15, 'good'),
(18, '2026-01-15 12:00:00', 64.73, 'good'),
(18, '2026-01-15 18:00:00', 87.61, 'good'),
(18, '2026-01-16 00:00:00', 51.81, 'good'),
(18, '2026-01-16 06:00:00', 60.43, 'good'),
(18, '2026-01-16 12:00:00', 42.94, 'good'),
(18, '2026-01-16 18:00:00', 46.97, 'good'),
(18, '2026-01-17 00:00:00', 51.20, 'good'),
(18, '2026-01-17 06:00:00', 58.34, 'good'),
(18, '2026-01-17 12:00:00', 0.00, 'bad'),
(18, '2026-01-17 18:00:00', 56.12, 'good'),
(18, '2026-01-18 00:00:00', 65.38, 'good'),
(18, '2026-01-18 06:00:00', 68.88, 'good'),
(18, '2026-01-18 12:00:00', 67.66, 'good'),
(18, '2026-01-18 18:00:00', 62.47, 'good');

-- sensor 19: Lianyungang Port / precipitation (mm)
INSERT INTO weather_reading (sensor_id, reading_time, value, quality_flag) VALUES
(19, '2026-01-12 00:00:00', 0.00, 'good'),
(19, '2026-01-12 06:00:00', 0.00, 'good'),
(19, '2026-01-12 12:00:00', 0.00, 'good'),
(19, '2026-01-12 18:00:00', 0.00, 'good'),
(19, '2026-01-13 00:00:00', 0.00, 'good'),
(19, '2026-01-13 06:00:00', 0.00, 'good'),
(19, '2026-01-13 12:00:00', 0.00, 'good'),
(19, '2026-01-13 18:00:00', 0.00, 'good'),
(19, '2026-01-14 00:00:00', 0.00, 'good'),
(19, '2026-01-14 06:00:00', 0.00, 'good'),
(19, '2026-01-14 12:00:00', 0.00, 'good'),
(19, '2026-01-14 18:00:00', 0.00, 'good'),
(19, '2026-01-15 00:00:00', 0.00, 'good'),
(19, '2026-01-15 06:00:00', 0.00, 'good'),
(19, '2026-01-15 12:00:00', 3.93, 'good'),
(19, '2026-01-15 18:00:00', 4.40, 'good'),
(19, '2026-01-16 00:00:00', 0.00, 'good'),
(19, '2026-01-16 06:00:00', 0.00, 'good'),
(19, '2026-01-16 12:00:00', 0.00, 'good'),
(19, '2026-01-16 18:00:00', 0.00, 'good'),
(19, '2026-01-17 00:00:00', 0.00, 'good'),
(19, '2026-01-17 06:00:00', 0.00, 'good'),
(19, '2026-01-17 12:00:00', 0.00, 'good'),
(19, '2026-01-17 18:00:00', 0.00, 'good'),
(19, '2026-01-18 00:00:00', 0.00, 'good'),
(19, '2026-01-18 06:00:00', 0.00, 'good'),
(19, '2026-01-18 12:00:00', 0.00, 'good'),
(19, '2026-01-18 18:00:00', 0.00, 'good');

-- The cold wave was over on 19 January and the staff closed its alerts
-- (the July alerts that are still open are not touched)
UPDATE weather_event
   SET resolved = TRUE
 WHERE resolved = FALSE AND created_at < '2026-02-01';

-- -----------------------------------------------------------------
-- 5.7 Tests (run one line at a time). The first five must FAIL with
-- the error message shown, that is the point of the test.
-- -----------------------------------------------------------------
-- INSERT INTO weather_reading (sensor_id, reading_time, value) VALUES (1, '2026-07-27 00:00:00', 75.00);   -- Value 75.00 is not possible for a temperature sensor
-- CALL sp_add_reading(5, 'wind_speed', '2026-07-27 00:00:00', 3.20);                                       -- This station has no sensor of that type
-- INSERT INTO sensor (station_id, sensor_type, unit) VALUES (6, 'pressure', 'mm');                         -- Check constraint 'chk_sensor_unit' is violated
-- INSERT INTO sensor (station_id, sensor_type, unit) VALUES (6, 'pressure', 'hPa');
-- INSERT INTO weather_reading (sensor_id, reading_time, value) VALUES (LAST_INSERT_ID(), '2026-07-27 00:00:00', 1009.5);  -- Sensor .. belongs to an inactive station
-- CALL sp_resolve_alert(1);                                                                               -- This alert is already resolved
--
-- These work:
-- CALL sp_daily_report(4, '2026-01-16');
-- SELECT * FROM v_daily_summary WHERE station_id = 4;
-- SELECT fn_station_avg(1, 'temperature', '2026-01-12', '2026-01-19') AS jan_avg,
--        fn_station_avg(1, 'temperature', '2026-07-20', '2026-07-27') AS jul_avg;

-- Examples
SELECT * FROM v_station_latest;
SELECT * FROM v_table_counts;
SELECT event_id, station_id, event_type, threshold, created_at, resolved
  FROM weather_event WHERE created_at < '2026-02-01' ORDER BY created_at;
