# Guía de Troubleshooting - Sistema de Monitoreo de Backups

## Índice de Problemas Comunes

1. [Backup Fallido](#backup-fallido)
2. [Backup No Ejecutado](#backup-no-ejecutado)
3. [Dashboard Sin Datos](#dashboard-sin-datos)
4. [Alertas No Funcionan](#alertas-no-funcionan)
5. [Performance Degradada](#performance-degradada)
6. [Problemas de Conectividad](#problemas-de-conectividad)
7. [Logs Faltantes](#logs-faltantes)
8. [Métricas Incorrectas](#métricas-incorrectas)

---

## Backup Fallido

### Síntomas
- Panel de estado muestra rojo para una instancia
- Logs muestran mensajes de ERROR
- Archivos de backup no se generan

### Investigación Paso a Paso

#### 1. Identificar el Error Específico
```logql
# Query en Grafana Explore
{service="mssql-backup"} |~ "ERROR|WARN" | line_format "{{.timestamp}} [{{.level}}] {{.message}}"
```

#### 2. Filtrar por Instancia Específica
```logql
# Reemplazar 'supervielle-dev' con la instancia problemática
{service="mssql-backup"} |~ "sql22-supervielle-dev" |~ "ERROR"
```

#### 3. Revisar Logs de Conexión
```bash
# Verificar conectividad desde el contenedor de backup
docker exec mssql-backup-full sqlcmd -S sql22-supervielle-dev -U sa -P $SA_PASSWORD -Q "SELECT @@VERSION"
```

#### 4. Verificar Espacio en Disco
```bash
# Verificar espacio disponible
docker exec mssql-backup-full df -h /backup
docker exec mssql-backup-full df -h /tmp/backups
```

### Soluciones Comunes

#### Error de Conectividad
```bash
# Verificar que la instancia SQL esté ejecutándose
docker-compose ps | grep sql22-supervielle-dev

# Reiniciar la instancia si es necesario
docker-compose restart sql22-supervielle-dev
```

#### Error de Permisos
```bash
# Verificar permisos del usuario de backup
docker exec sql22-supervielle-dev sqlcmd -S localhost -U sa -P $SA_PASSWORD -Q "
SELECT name, type_desc, is_disabled 
FROM sys.server_principals 
WHERE name = 'sa'"
```

#### Error de Espacio Insuficiente
```bash
# Limpiar backups antiguos manualmente
docker exec mssql-backup-full find /backup -name "*.bak*" -mtime +7 -delete

# Verificar configuración de retención
docker exec mssql-backup-full env | grep CLEANUP_TIME
```

---

## Backup No Ejecutado

### Síntomas
- No hay logs de backup en las últimas 24+ horas
- Panel de estado muestra "Missing" o timestamp antiguo
- Alerta de "Missing Backup" activada

### Investigación Paso a Paso

#### 1. Verificar Estado del Contenedor de Backup
```bash
# Verificar que el contenedor esté ejecutándose
docker-compose ps mssql-backup-full

# Revisar logs del contenedor
docker-compose logs --tail=50 mssql-backup-full
```

#### 2. Verificar Programación de Backups
```bash
# Verificar variables de programación
docker exec mssql-backup-full env | grep -E "(BACKUP_INTERVAL|BACKUP_BEGIN)"
```

#### 3. Revisar Logs de Cron/Scheduler
```logql
# Query para logs de programación
{service="mssql-backup"} |= "cron" or |= "schedule" or |= "interval"
```

### Soluciones Comunes

#### Contenedor Detenido
```bash
# Reiniciar el contenedor de backup
docker-compose restart mssql-backup-full

# Verificar que inicie correctamente
docker-compose logs -f mssql-backup-full
```

#### Configuración de Horario Incorrecta
```bash
# Ejecutar backup manual para probar
docker exec mssql-backup-full backup-now

# Verificar configuración en docker-compose.yml
grep -A 10 -B 5 "BACKUP_BEGIN\|BACKUP_INTERVAL" docker-compose.yml
```

---

## Dashboard Sin Datos

### Síntomas
- Paneles de Grafana muestran "No data"
- Queries no retornan resultados
- Dashboard aparece vacío

### Investigación Paso a Paso

#### 1. Verificar Conectividad Loki-Grafana
```bash
# Probar conexión desde Grafana a Loki
curl -f http://localhost:3100/ready

# Verificar datasource en Grafana
curl -u admin:admin http://localhost:3000/api/datasources
```

#### 2. Verificar Flujo de Logs
```bash
# Probar query directa a Loki
curl -G -s "http://localhost:3100/loki/api/v1/query" \
  --data-urlencode 'query={service="mssql-backup"}' \
  --data-urlencode 'limit=10'
```

#### 3. Verificar Promtail
```bash
# Verificar estado de Promtail
docker-compose logs --tail=20 promtail

# Verificar configuración de Promtail
docker exec promtail cat /etc/promtail/config.yml
```

### Soluciones Comunes

#### Loki No Recibe Logs
```bash
# Reiniciar stack de monitoreo
docker-compose restart loki promtail grafana

# Verificar configuración de logging en docker-compose.yml
grep -A 5 "logging:" docker-compose.yml
```

#### Datasource Mal Configurado
1. Acceder a Grafana: http://localhost:3000
2. Ir a Configuration > Data Sources
3. Verificar URL de Loki: `http://loki:3100`
4. Probar conexión con "Save & Test"

#### Queries Incorrectas
```logql
# Query básica para probar
{service="mssql-backup"}

# Query con filtro de tiempo
{service="mssql-backup"}[24h]
```

---

## Alertas No Funcionan

### Síntomas
- No se reciben notificaciones de fallos
- Alertas no se disparan cuando deberían
- Estado de alertas siempre "OK"

### Investigación Paso a Paso

#### 1. Verificar Configuración de Alertas
```bash
# Revisar reglas de alerta en Grafana
curl -u admin:admin http://localhost:3000/api/ruler/grafana/api/v1/rules
```

#### 2. Probar Condiciones de Alerta Manualmente
```logql
# Query para detectar errores (debería disparar alerta)
count_over_time({service="mssql-backup"} |= "ERROR" [5m]) > 0
```

#### 3. Verificar Canales de Notificación
```bash
# Verificar configuración de notificaciones
curl -u admin:admin http://localhost:3000/api/alert-notifications
```

### Soluciones Comunes

#### Reconfigurar Alertas
1. Acceder a Grafana > Alerting > Alert Rules
2. Verificar que las reglas estén habilitadas
3. Probar notificaciones manualmente

#### Configurar Canal de Email
1. Ir a Alerting > Notification Channels
2. Crear nuevo canal tipo "Email"
3. Configurar SMTP settings
4. Probar envío

---

## Performance Degradada

### Síntomas
- Backups toman más tiempo del normal
- Dashboard responde lentamente
- Queries tardan en ejecutarse

### Investigación Paso a Paso

#### 1. Analizar Tendencias de Tiempo
```logql
# Query para extraer tiempos de backup
{service="mssql-backup"} |= "time taken" 
| regexp "Hours: (?P<hours>\\d+) Minutes: (?P<minutes>\\d+) Seconds: (?P<seconds>\\d+)"
```

#### 2. Verificar Recursos del Sistema
```bash
# Verificar uso de CPU y memoria
docker stats --no-stream

# Verificar espacio en disco
df -h
```

#### 3. Analizar Logs de Performance
```logql
# Buscar logs relacionados con performance
{service="mssql-backup"} |~ "slow|timeout|performance|memory"
```

### Soluciones Comunes

#### Optimizar Configuración de Backup
```bash
# Verificar configuración de compresión
docker exec mssql-backup-full env | grep COMPRESSION

# Ajustar nivel de compresión si es necesario
# En docker-compose.yml: DEFAULT_COMPRESSION_LEVEL: 3
```

#### Limpiar Datos Antiguos
```bash
# Limpiar logs antiguos de Loki
docker exec loki rm -rf /loki/chunks/*

# Reiniciar Loki para aplicar cambios
docker-compose restart loki
```

---

## Problemas de Conectividad

### Síntomas
- Servicios no se comunican entre sí
- Timeouts en conexiones
- Errores de red en logs

### Investigación Paso a Paso

#### 1. Verificar Red Docker
```bash
# Listar redes Docker
docker network ls

# Inspeccionar red del proyecto
docker network inspect sql-servers-project_default
```

#### 2. Probar Conectividad Entre Servicios
```bash
# Desde Grafana a Loki
docker exec grafana curl -f http://loki:3100/ready

# Desde Promtail a Loki
docker exec promtail curl -f http://loki:3100/ready

# Desde backup a SQL Server
docker exec mssql-backup-full telnet sql22-supervielle-dev 1433
```

#### 3. Verificar Puertos y Servicios
```bash
# Verificar puertos expuestos
docker-compose ps

# Verificar servicios escuchando
netstat -tlnp | grep -E "(3000|3100|1433)"
```

### Soluciones Comunes

#### Recrear Red Docker
```bash
# Detener servicios
docker-compose down

# Limpiar redes
docker network prune

# Reiniciar servicios
docker-compose up -d
```

#### Verificar Configuración de Puertos
```yaml
# En docker-compose.yml, verificar mapeo de puertos
ports:
  - "3000:3000"  # Grafana
  - "3100:3100"  # Loki
```

---

## Logs Faltantes

### Síntomas
- Gaps en la recolección de logs
- Logs no aparecen en Loki
- Promtail no está enviando datos

### Investigación Paso a Paso

#### 1. Verificar Configuración de Promtail
```bash
# Revisar configuración
docker exec promtail cat /etc/promtail/config.yml

# Verificar logs de Promtail
docker-compose logs promtail | grep -E "(error|warn|failed)"
```

#### 2. Verificar Fuentes de Logs
```bash
# Verificar que el contenedor genere logs
docker-compose logs --tail=10 mssql-backup-full

# Verificar archivos de log en disco
docker exec mssql-backup-full ls -la /logs/
```

#### 3. Probar Envío Manual
```bash
# Generar log de prueba
docker exec mssql-backup-full echo "Test log entry $(date)" >> /logs/test.log

# Verificar que aparezca en Loki
curl -G -s "http://localhost:3100/loki/api/v1/query" \
  --data-urlencode 'query={filename="/logs/test.log"}'
```

### Soluciones Comunes

#### Reconfigurar Promtail
```bash
# Reiniciar Promtail
docker-compose restart promtail

# Verificar configuración de scraping
grep -A 10 "scrape_configs:" promtail/promtail-config.yaml
```

#### Verificar Permisos de Archivos
```bash
# Verificar permisos de logs
docker exec promtail ls -la /var/log/

# Ajustar permisos si es necesario
docker exec promtail chmod 644 /var/log/*.log
```

---

## Métricas Incorrectas

### Síntomas
- Valores de métricas no coinciden con la realidad
- Cálculos incorrectos en dashboard
- Inconsistencias en datos

### Investigación Paso a Paso

#### 1. Verificar Parsing de Logs
```logql
# Verificar extracción de métricas de tiempo
{service="mssql-backup"} |= "time taken" 
| regexp "Hours: (?P<hours>\\d+) Minutes: (?P<minutes>\\d+) Seconds: (?P<seconds>\\d+)"
| line_format "H:{{.hours}} M:{{.minutes}} S:{{.seconds}}"
```

#### 2. Comparar con Logs Originales
```bash
# Revisar logs originales
docker exec mssql-backup-full tail -20 /logs/backup-status-$(date +%Y%m%d).log
```

#### 3. Verificar Queries de Dashboard
1. Ir a Grafana > Dashboard > Edit Panel
2. Revisar queries LogQL
3. Probar queries en Explore

### Soluciones Comunes

#### Corregir Regex Patterns
```yaml
# En promtail-config.yaml, ajustar regex
pipeline_stages:
- regex:
    expression: '(?P<timestamp>\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}) GMT \[(?P<level>\w+)\] (?P<message>.*)'
```

#### Actualizar Queries de Dashboard
```logql
# Query corregida para métricas de tiempo
{service="mssql-backup"} |= "time taken" 
| regexp "DB Backup for '(?P<database>\\w+)' time taken: Hours: (?P<hours>\\d+) Minutes: (?P<minutes>\\d+) Seconds: (?P<seconds>\\d+)"
| label_format total_seconds="{{mul (mul .hours 3600) (add (mul .minutes 60) .seconds)}}"
```

---

## Herramientas de Diagnóstico

### Scripts de Verificación Rápida

#### Verificar Estado General
```bash
#!/bin/bash
# health-check.sh

echo "=== Estado de Servicios ==="
docker-compose ps

echo -e "\n=== Conectividad ==="
curl -f http://localhost:3000/api/health && echo " ✓ Grafana OK" || echo " ✗ Grafana FAIL"
curl -f http://localhost:3100/ready && echo " ✓ Loki OK" || echo " ✗ Loki FAIL"

echo -e "\n=== Logs Recientes ==="
docker-compose logs --tail=5 mssql-backup-full
```

#### Verificar Flujo de Logs
```bash
#!/bin/bash
# log-flow-test.sh

echo "Generando log de prueba..."
docker exec mssql-backup-full echo "TEST LOG $(date)" >> /logs/test.log

echo "Esperando 10 segundos..."
sleep 10

echo "Verificando en Loki..."
curl -G -s "http://localhost:3100/loki/api/v1/query" \
  --data-urlencode 'query={filename="/logs/test.log"}' \
  --data-urlencode 'limit=1' | jq '.data.result[0].values[0][1]'
```

### Queries de Diagnóstico Útiles

#### Verificar Volumen de Logs
```logql
# Contar logs por hora
sum(count_over_time({service="mssql-backup"}[1h])) by (hour)
```

#### Detectar Patrones de Error
```logql
# Top errores más comunes
topk(10, count by (message) (
  {service="mssql-backup"} |= "ERROR" | json | line_format "{{.message}}"
))
```

#### Analizar Performance por Instancia
```logql
# Tiempo promedio por instancia
avg by (instance) (
  {service="mssql-backup"} |= "time taken" 
  | regexp "sql22-(?P<instance>\\w+-\\w+)" 
  | regexp "Seconds: (?P<seconds>\\d+)"
)
```

---

## Contacto y Escalación

### Niveles de Escalación

1. **Nivel 1**: Problemas menores, usar esta guía
2. **Nivel 2**: Problemas persistentes, contactar administrador de sistemas
3. **Nivel 3**: Problemas críticos, contactar equipo de base de datos

### Información a Recopilar Antes de Escalar

- Descripción detallada del problema
- Logs relevantes (últimas 24 horas)
- Pasos ya intentados
- Impacto en el negocio
- Timestamp de cuando comenzó el problema

### Comandos para Recopilar Información
```bash
# Generar reporte completo
./scripts/generate-diagnostic-report.sh > diagnostic-$(date +%Y%m%d-%H%M).txt
```

Esta guía cubre los problemas más comunes del sistema de monitoreo. Para situaciones no cubiertas, consulte la documentación técnica o contacte al equipo de soporte.