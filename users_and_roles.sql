-- =================================================================
--  Weather Station Monitoring System - users and roles
--  Run AFTER the database has been loaded, logged in as root.
--  (MySQL keeps accounts in the mysql system database, so they are
--   not part of the weather_monitoring export and need this file.)
-- =================================================================

-- Role 1: read only, for the web dashboard and for reports
CREATE ROLE IF NOT EXISTS 'weather_reader';
GRANT SELECT ON weather_monitoring.* TO 'weather_reader';
GRANT EXECUTE ON FUNCTION weather_monitoring.fn_station_avg     TO 'weather_reader';
GRANT EXECUTE ON FUNCTION weather_monitoring.fn_wind_level      TO 'weather_reader';
GRANT EXECUTE ON FUNCTION weather_monitoring.fn_alert_threshold TO 'weather_reader';
GRANT EXECUTE ON PROCEDURE weather_monitoring.sp_daily_report   TO 'weather_reader';

-- Role 2: for the ESP32 boards. They may only call sp_add_reading.
-- They have no INSERT right on the tables, so the only way in is the
-- procedure, and the triggers always check the values.
CREATE ROLE IF NOT EXISTS 'weather_device';
GRANT EXECUTE ON PROCEDURE weather_monitoring.sp_add_reading TO 'weather_device';

-- Accounts (change the passwords on a real server)
CREATE USER IF NOT EXISTS 'dashboard'@'localhost' IDENTIFIED BY 'change_this_password';
GRANT 'weather_reader' TO 'dashboard'@'localhost';
SET DEFAULT ROLE 'weather_reader' TO 'dashboard'@'localhost';

CREATE USER IF NOT EXISTS 'esp32_device'@'%' IDENTIFIED BY 'change_this_password';
GRANT 'weather_device' TO 'esp32_device'@'%';
SET DEFAULT ROLE 'weather_device' TO 'esp32_device'@'%';

-- Check
SHOW GRANTS FOR 'dashboard'@'localhost' USING 'weather_reader';
SHOW GRANTS FOR 'esp32_device'@'%' USING 'weather_device';

-- Test idea: log in as dashboard and try
--   SELECT * FROM weather_monitoring.v_station_latest;      -- works
--   DELETE FROM weather_monitoring.weather_event;            -- ERROR 1142: DELETE command denied
