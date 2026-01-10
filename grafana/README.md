# Grafana Dashboard Setup

## Dashboard Import Instructions

### 1. Access Grafana
- URL: http://localhost:3000
- Username: admin
- Password: admin

### 2. Configure Loki Data Source (if not already configured)
1. Go to Configuration > Data Sources
2. Click "Add data source"
3. Select "Loki"
4. Set URL to: `http://loki:3100`
5. Click "Save & Test"

### 3. Import Backup Monitoring Dashboard
1. Go to Dashboards > Import
2. Click "Upload JSON file"
3. Select `dashboards/backup-monitoring-dashboard.json`
4. Configure:
   - Name: SQL Server Backup Monitoring
   - Folder: General (or create a new folder)
   - UID: backup-monitoring
5. Select Loki data source
6. Click "Import"

### 4. Dashboard Panels

The dashboard includes:

#### Panel 1: Backup Status Overview (Table)
- Shows current backup status for each SQL Server instance
- Green/Red indicators for success/failure
- Displays last backup timestamp

#### Panel 2: Backup Success/Failure Timeline (Time Series)
- Historical view of backup success/failure trends
- Shows patterns over time by instance
- Color-coded: Green for success, Red for errors

#### Panel 3: Backup Metrics by Instance (Table)
- Execution time and file size metrics per instance
- Comparison between different SQL Server instances
- Average duration and backup sizes

### 5. Dashboard Features

- **Auto-refresh**: 30 seconds
- **Time range**: Last 24 hours (configurable)
- **Responsive**: Adapts to different screen sizes
- **Interactive**: Click on panels to drill down

### 6. Troubleshooting

If panels show "No data":
1. Verify Loki data source is working
2. Check that backup logs are being collected by Promtail
3. Ensure backup container is running and generating logs
4. Verify log labels match the queries (service="mssql-backup")

### 7. Customization

To modify queries or add new panels:
1. Edit the dashboard in Grafana UI
2. Export the updated JSON
3. Replace the file in `dashboards/backup-monitoring-dashboard.json`

## LogQL Query Examples

The dashboard uses these main query patterns:

```logql
# Success status
{service="mssql-backup"} |= "completed successfully" | regexp "(?P<instance>sql22-[a-z]+-[a-z]+)"

# Error detection  
{service="mssql-backup"} |~ "(ERROR|error)" | regexp "(?P<instance>sql22-[a-z]+-[a-z]+)"

# Execution time metrics
{service="mssql-backup"} |= "time taken" | regexp "(?P<instance>sql22-[a-z]+-[a-z]+).*Hours: (?P<hours>\\d+) Minutes: (?P<minutes>\\d+) Seconds: (?P<seconds>\\d+)"

# File size metrics
{service="mssql-backup"} |= "created with the size of" | regexp "(?P<instance>sql22-[a-z]+-[a-z]+).*size of (?P<size_bytes>\\d+) bytes"
```