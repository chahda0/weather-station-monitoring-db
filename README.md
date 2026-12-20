# Weather Station Monitoring System – MySQL Database

Course project for **Database Fundamentals & Systems**, Nanjing University of Information Science & Technology (tutor: Ling Tan).

Student 1 (basic design + SQL backend): Chahd Ouardi, 202453080068
Student 2 (report, analysis, dashboard idea): Abduvohid Rustamov, 202453080063

## What the database does

It stores readings from six automatic weather stations in Jiangsu Province, checks every reading,
and creates alerts automatically when a limit is crossed (heat above 35 °C, frost below −5 °C,
heavy rain, strong wind, high humidity).

- 4 tables: `station`, `sensor`, `weather_reading`, `weather_event` (third normal form)
- Keys, foreign keys, UNIQUE and CHECK constraints
- 6 views for the dashboard (`v_station_latest`, `v_open_alerts`, `v_daily_summary`, ...)
- 5 triggers, 3 functions, 5 procedures (`sp_add_reading`, `sp_daily_report`, `sp_resolve_alert`, ...)
- Test data: a summer week (20–26 Jul 2026) and a winter week (12–18 Jan 2026),
  6 stations, 19 sensors, 1,064 readings, 39 alerts

## Files

| File | Content |
|---|---|
| `weather_monitoring.sql` | Full export from MySQL Workbench (tables, data, views, triggers, functions, procedures) |
| `weather_monitoring_source_commented.sql` | The same database as a readable, commented script |
| `users_and_roles.sql` | Read-only dashboard user and device user (change the passwords before use) |
| `ER_Diagram.pdf` | EER diagram (MySQL Workbench) and ER diagram (Chen notation) |
| `ER_Diagram_EER_Workbench.png` | EER diagram as an image |
| `ER_Diagram_Chen.png` | ER diagram (Chen notation) as an image |
| `202453080068_Chahd_CourseReport.pdf` | Course report |

## How to load it

MySQL 8.0 is required.

```
mysql -u root -p < weather_monitoring.sql
```

or in MySQL Workbench: *Server > Data Import > Import from Self-Contained File*, then choose `weather_monitoring.sql`.

Then try:

```sql
USE weather_monitoring;
SELECT * FROM v_station_latest;
CALL sp_daily_report(4, '2026-01-16');
```# Weather Station Monitoring System – MySQL Database

Course project for **Database Fundamentals & Systems**, Nanjing University of Information Science & Technology (tutor: Ling Tan).

Student 1 (basic design + SQL backend): Chahd Ouardi, 202453080068
Student 2 (report, analysis, dashboard idea): Abduvohid Rustamov, 202453080063

## What the database does

It stores readings from six automatic weather stations in Jiangsu Province, checks every reading,
and creates alerts automatically when a limit is crossed (heat above 35 °C, frost below −5 °C,
heavy rain, strong wind, high humidity).

- 4 tables: `station`, `sensor`, `weather_reading`, `weather_event` (third normal form)
- Keys, foreign keys, UNIQUE and CHECK constraints
- 6 views for the dashboard (`v_station_latest`, `v_open_alerts`, `v_daily_summary`, ...)
- 5 triggers, 3 functions, 5 procedures (`sp_add_reading`, `sp_daily_report`, `sp_resolve_alert`, ...)
- Test data: a summer week (20–26 Jul 2026) and a winter week (12–18 Jan 2026),
  6 stations, 19 sensors, 1,064 readings, 39 alerts

## Files

| File | Content |
|---|---|
| `weather_monitoring.sql` | Full export from MySQL Workbench (tables, data, views, triggers, functions, procedures) |
| `weather_monitoring_source_commented.sql` | The same database as a readable, commented script |
| `users_and_roles.sql` | Read-only dashboard user and device user (change the passwords before use) |
| `ER_Diagram.pdf` | EER diagram (MySQL Workbench) and ER diagram (Chen notation) |
| `ER_Diagram_EER_Workbench.png` | EER diagram as an image |
| `ER_Diagram_Chen.png` | ER diagram (Chen notation) as an image |
| `202453080068_Chahd_CourseReport.pdf` | Course report |

## How to load it

MySQL 8.0 is required.

```
mysql -u root -p < weather_monitoring.sql
```

or in MySQL Workbench: *Server > Data Import > Import from Self-Contained File*, then choose `weather_monitoring.sql`.

Then try:

```sql
USE weather_monitoring;
SELECT * FROM v_station_latest;
CALL sp_daily_report(4, '2026-01-16');
```
