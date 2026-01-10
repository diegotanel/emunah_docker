# Guía de Configuración de Alertas - Sistema de Monitoreo de Backups

## Introducción

Este documento describe cómo configurar, modificar y mantener las alertas del sistema de monitoreo de backups. Las alertas están diseñadas para notificar proactivamente sobre problemas en el sistema de backup antes de que afecten las operaciones críticas.

## Arquitectura de Alertas

### Componentes del Sistema de Alertas
- **Grafana Alert Manager**: Motor de alertas y evaluación de reglas
- **Loki**: Fuente de datos para queries de alertas
- **Notification Channels**: Canales de entrega (Email, Webhook, Slack, etc.)
- **Alert Rules**: Reglas de evaluación y condiciones

### Flujo de Alertas
```mermaid
graph LR
    A[Loki Logs] --> B[Grafana Alert Rules]
    B --> C[Alert Manager]
    C --> D[Notification Channels]
    D --> E[Email/Slack/Webhook]
```

## Alertas Predefinidas

### 1. Backup Failed Alert
**Propósito**: Detectar fallos inmediatos en backups
**Condición**: Logs de ERROR en los últimos 5 minutos
**Severidad**: Critical

#### Configuración JSON
```json
{
  "alert": {
    "uid": "backup-failed-alert",
    "title": "Backup Failed",
    "condition": "A",
    "data": [
      {
        "refId": "A",
        "queryType": "loki",
        "model": {
          "expr": "count_over_time({service=\"mssql-backup\"} |= \"ERROR\" [5m]) > 0",
          "intervalMs": 60000,
          "maxDataPoints": 43200
        }
      }
    ],
    "intervalSeconds": 60,
    "noDataState": "NoData",
    "execErrState": "Alerting",
    "for": "1m",
    "annotations": {
      "description": "Backup process failed for SQL Server instance. Check logs immediately.",
      "summary": "SQL Server backup failure detected"
    },
    "labels": {
      "severity": "critical",
      "team": "dba"
    }
  }
}
```

### 2. Missing Backup Alert
**Propósito**: Detectar cuando no se ejecutan backups programados
**Condición**: Sin backups exitosos en 25 horas
**Severidad**: Warning

#### Configuración JSON
```json
{
  "alert": {
    "uid": "missing-backup-alert",
    "title": "Missing Backup",
    "condition": "A",
    "data": [
      {
        "refId": "A",
        "queryType": "loki",
        "model": {
          "expr": "count_over_time({service=\"mssql-backup\"} |= \"completed successfully\" [25h]) == 0",
          "intervalMs": 3600000,
          "maxDataPoints": 43200
        }
      }
    ],
    "intervalSeconds": 3600,
    "noDataState": "NoData",
    "execErrState": "Alerting",
    "for": "5m",
    "annotations": {
      "description": "No successful backup detected in the last 25 hours. Backup system may be down.",
      "summary": "Missing backup detected"
    },
    "labels": {
      "severity": "warning",
      "team": "dba"
    }
  }
}
```

### 3. Backup Size Anomaly Alert
**Propósito**: Detectar cambios significativos en tamaño de backups
**Condición**: Variación >50% respecto al promedio semanal
**Severidad**: Warning

#### Configuración JSON
```json
{
  "alert": {
    "uid": "size-anomaly-alert",
    "title": "Backup Size Anomaly",
    "condition": "A",
    "data": [
      {
        "refId": "A",
        "queryType": "loki",
        "model": {
          "expr": "abs(avg_over_time({service=\"mssql-backup\"} |= \"size of\" | regexp \"size of (?P<size>\\\\d+) bytes\" [24h]) - avg_over_time({service=\"mssql-backup\"} |= \"size of\" | regexp \"size of (?P<size>\\\\d+) bytes\" [7d])) / avg_over_time({service=\"mssql-backup\"} |= \"size of\" | regexp \"size of (?P<size>\\\\d+) bytes\" [7d]) > 0.5",
          "intervalMs": 3600000,
          "maxDataPoints": 43200
        }
      }
    ],
    "intervalSeconds": 3600,
    "noDataState": "NoData",
    "execErrState": "OK",
    "for": "10m",
    "annotations": {
      "description": "Backup size has changed significantly compared to the weekly average. This may indicate database changes or backup issues.",
      "summary": "Backup size anomaly detected"
    },
    "labels": {
      "severity": "warning",
      "team": "dba"
    }
  }
}
```

### 4. Monitoring System Failure Alert
**Propósito**: Detectar fallos en el sistema de monitoreo
**Condición**: Loki o Promtail no funcionan
**Severidad**: Critical

#### Configuración JSON
```json
{
  "alert": {
    "uid": "monitoring-failure-alert",
    "title": "Monitoring System Failure",
    "condition": "A",
    "data": [
      {
        "refId": "A",
        "queryType": "loki",
        "model": {
          "expr": "count_over_time({job=\"promtail\"}[10m]) == 0",
          "intervalMs": 300000,
          "maxDataPoints": 43200
        }
      }
    ],
    "intervalSeconds": 300,
    "noDataState": "Alerting",
    "execErrState": "Alerting",
    "for": "5m",
    "annotations": {
      "description": "The monitoring system (Loki/Promtail) appears to be down. No logs are being collected.",
      "summary": "Monitoring system failure"
    },
    "labels": {
      "severity": "critical",
      "team": "infrastructure"
    }
  }
}
```

## Configuración de Canales de Notificación

### 1. Email Notifications

#### Configuración Básica
```json
{
  "id": 1,
  "uid": "email-notifications",
  "name": "Email Notifications",
  "type": "email",
  "settings": {
    "addresses": "dba@company.com;admin@company.com",
    "singleEmail": false,
    "subject": "[ALERT] SQL Server Backup - {{ .GroupLabels.alertname }}",
    "body": "Alert: {{ .GroupLabels.alertname }}\nSeverity: {{ .GroupLabels.severity }}\nDescription: {{ .CommonAnnotations.description }}\nTime: {{ .CommonAnnotations.timestamp }}"
  }
}
```

#### Configuración SMTP (en grafana.ini)
```ini
[smtp]
enabled = true
host = smtp.company.com:587
user = alerts@company.com
password = smtp_password
from_address = alerts@company.com
from_name = SQL Backup Alerts
skip_verify = false
```

### 2. Slack Notifications

#### Configuración del Canal
```json
{
  "id": 2,
  "uid": "slack-notifications",
  "name": "Slack Notifications",
  "type": "slack",
  "settings": {
    "url": "https://hooks.slack.com/services/YOUR/SLACK/WEBHOOK",
    "channel": "#database-alerts",
    "username": "Grafana",
    "title": "SQL Server Backup Alert",
    "text": "{{ range .Alerts }}{{ .Annotations.summary }}\n{{ .Annotations.description }}{{ end }}"
  }
}
```

### 3. Webhook Notifications

#### Configuración para Integración Personalizada
```json
{
  "id": 3,
  "uid": "webhook-notifications",
  "name": "Custom Webhook",
  "type": "webhook",
  "settings": {
    "url": "https://your-system.com/api/alerts",
    "httpMethod": "POST",
    "maxAlerts": 0,
    "title": "SQL Backup Alert",
    "body": "{\n  \"alert\": \"{{ .GroupLabels.alertname }}\",\n  \"severity\": \"{{ .GroupLabels.severity }}\",\n  \"description\": \"{{ .CommonAnnotations.description }}\",\n  \"timestamp\": \"{{ .CommonAnnotations.timestamp }}\"\n}"
  }
}
```

## Creación de Nuevas Alertas

### Paso 1: Acceder a la Configuración de Alertas
1. Abrir Grafana: `http://localhost:3000`
2. Ir a **Alerting** > **Alert Rules**
3. Hacer clic en **New Rule**

### Paso 2: Configurar la Query
```logql
# Ejemplo: Detectar backups que toman más de 30 minutos
{service="mssql-backup"} |= "time taken" 
| regexp "Hours: (?P<hours>\\d+) Minutes: (?P<minutes>\\d+) Seconds: (?P<seconds>\\d+)"
| label_format total_minutes="{{add (mul .hours 60) .minutes}}"
| total_minutes > 30
```

### Paso 3: Definir Condiciones
- **Condition**: `IS ABOVE` para valores numéricos
- **Threshold**: Valor límite (ej: 30 para minutos)
- **Evaluation**: Frecuencia de evaluación (ej: cada 5 minutos)
- **For**: Duración antes de disparar (ej: 2 minutos)

### Paso 4: Configurar Anotaciones
```yaml
Summary: "Backup taking too long"
Description: "Backup for {{ $labels.instance }} is taking {{ $value }} minutes, which exceeds the 30-minute threshold"
Runbook URL: "https://wiki.company.com/backup-troubleshooting"
```

### Paso 5: Asignar Labels
```yaml
severity: warning
team: dba
service: backup
environment: production
```

### Paso 6: Configurar Notificaciones
- Seleccionar canales de notificación apropiados
- Configurar horarios de silencio si es necesario
- Probar la alerta con datos de prueba

## Modificación de Alertas Existentes

### Cambiar Umbrales
1. Ir a **Alerting** > **Alert Rules**
2. Buscar la alerta a modificar
3. Hacer clic en **Edit**
4. Modificar el valor en **Threshold**
5. Guardar cambios

### Modificar Frecuencia de Evaluación
```yaml
# En la configuración de la alerta
intervalSeconds: 300  # Evaluar cada 5 minutos
for: "2m"            # Disparar después de 2 minutos
```

### Actualizar Canales de Notificación
1. Editar la alerta
2. Ir a la sección **Notifications**
3. Agregar/remover canales según necesidad
4. Configurar horarios de silencio

## Gestión de Silenciamientos

### Crear Silenciamiento Temporal
```bash
# Usando API de Grafana
curl -X POST http://admin:admin@localhost:3000/api/alertmanager/grafana/api/v1/silences \
  -H "Content-Type: application/json" \
  -d '{
    "matchers": [
      {
        "name": "alertname",
        "value": "Backup Failed",
        "isRegex": false
      }
    ],
    "startsAt": "2024-01-01T10:00:00Z",
    "endsAt": "2024-01-01T18:00:00Z",
    "comment": "Maintenance window - backup system upgrade"
  }'
```

### Silenciamiento por Horario
```yaml
# Configuración en alert rule
time_intervals:
  - name: "business_hours"
    time_intervals:
      - times:
          - start_time: "09:00"
            end_time: "17:00"
        weekdays: ["monday:friday"]
```

## Testing y Validación de Alertas

### Probar Alertas Manualmente

#### 1. Generar Condición de Alerta
```bash
# Generar log de error para probar "Backup Failed"
docker exec mssql-backup-full echo "$(date) GMT [ERROR] Test backup failure" >> /logs/test-error.log
```

#### 2. Verificar Evaluación
```bash
# Verificar que la query detecte el error
curl -G -s "http://localhost:3100/loki/api/v1/query" \
  --data-urlencode 'query={service="mssql-backup"} |= "ERROR" [5m]'
```

#### 3. Confirmar Disparo de Alerta
1. Ir a **Alerting** > **Alert Rules**
2. Verificar estado de la alerta (debería cambiar a "Alerting")
3. Confirmar recepción de notificación

### Validar Canales de Notificación

#### Test de Email
```bash
# Enviar notificación de prueba
curl -X POST http://admin:admin@localhost:3000/api/alert-notifications/1/test \
  -H "Content-Type: application/json" \
  -d '{}'
```

#### Test de Webhook
```bash
# Verificar endpoint de webhook
curl -X POST https://your-webhook-url.com/test \
  -H "Content-Type: application/json" \
  -d '{"test": "alert notification"}'
```

## Mejores Prácticas

### Diseño de Alertas
1. **Evitar Alert Fatigue**: No crear demasiadas alertas
2. **Umbrales Realistas**: Basados en datos históricos
3. **Contexto Suficiente**: Incluir información útil en mensajes
4. **Escalación Apropiada**: Diferentes severidades para diferentes equipos

### Gestión de Notificaciones
1. **Horarios de Trabajo**: Configurar silenciamientos fuera de horario laboral
2. **Canales Múltiples**: Email para alertas críticas, Slack para warnings
3. **Agrupación**: Agrupar alertas relacionadas para evitar spam
4. **Documentación**: Incluir enlaces a runbooks en alertas

### Mantenimiento Regular
1. **Revisar Umbrales**: Ajustar basado en tendencias
2. **Limpiar Alertas**: Eliminar alertas obsoletas
3. **Probar Regularmente**: Verificar que las alertas funcionen
4. **Actualizar Contactos**: Mantener lista de notificaciones actualizada

## Troubleshooting de Alertas

### Alertas No Se Disparan

#### Verificar Query
```logql
# Probar query manualmente en Explore
{service="mssql-backup"} |= "ERROR" [5m]
```

#### Verificar Configuración
```bash
# Verificar configuración de alert rules
curl -u admin:admin http://localhost:3000/api/ruler/grafana/api/v1/rules
```

### Notificaciones No Llegan

#### Verificar Canal
```bash
# Probar canal de notificación
curl -X POST http://admin:admin@localhost:3000/api/alert-notifications/test
```

#### Revisar Logs de Grafana
```bash
# Verificar logs de Grafana para errores de notificación
docker-compose logs grafana | grep -i "notification\|alert"
```

### Alertas Falsas

#### Ajustar Umbrales
- Revisar datos históricos
- Aumentar período de evaluación (`for` duration)
- Ajustar condiciones de query

#### Configurar Filtros
```logql
# Filtrar logs irrelevantes
{service="mssql-backup"} |= "ERROR" != "test" != "debug"
```

## Configuración Avanzada

### Alertas Basadas en Métricas Calculadas
```logql
# Alerta por tasa de crecimiento de backup
rate(
  count_over_time({service="mssql-backup"} |= "size of" | regexp "(?P<size>\\d+)" [1h])
) > 0.1
```

### Alertas Condicionales
```yaml
# Alerta solo en horario laboral
condition: A AND time() > 09:00 AND time() < 17:00
```

### Integración con Sistemas Externos
```json
{
  "webhook_config": {
    "url": "https://api.pagerduty.com/integration/v1/enqueue",
    "http_config": {
      "bearer_token": "your-pagerduty-token"
    }
  }
}
```

## Plantillas de Alertas Comunes

### Alerta de Disco Lleno
```logql
# Detectar cuando el espacio de backup está por agotarse
{service="mssql-backup"} |= "disk space" | regexp "(?P<usage>\\d+)% used" | usage > 85
```

### Alerta de Backup Lento
```logql
# Detectar backups que toman más tiempo del normal
{service="mssql-backup"} |= "time taken" 
| regexp "Minutes: (?P<minutes>\\d+)" 
| minutes > 45
```

### Alerta de Conexión Perdida
```logql
# Detectar problemas de conectividad con SQL Server
{service="mssql-backup"} |= "connection" |= "failed\|timeout\|refused"
```

Esta guía proporciona una base completa para la configuración y gestión de alertas en el sistema de monitoreo de backups. Para configuraciones específicas o casos de uso particulares, consulte la documentación oficial de Grafana o contacte al equipo de infraestructura.