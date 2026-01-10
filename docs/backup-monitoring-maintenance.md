# Procedimientos de Mantenimiento - Sistema de Monitoreo de Backups

## Introducción

Este documento describe los procedimientos de mantenimiento necesarios para mantener el sistema de monitoreo de backups funcionando de manera óptima. Incluye tareas rutinarias, limpieza de datos, optimización y resolución de problemas comunes.

## Cronograma de Mantenimiento

### Tareas Diarias
- [x] Verificar estado de servicios
- [x] Revisar alertas activas
- [x] Validar backups nocturnos

### Tareas Semanales
- [x] Limpiar logs antiguos
- [x] Verificar espacio en disco
- [x] Revisar performance de queries

### Tareas Mensuales
- [x] Optimizar índices de Loki
- [x] Actualizar configuraciones
- [x] Revisar y ajustar alertas
- [x] Backup de configuraciones

### Tareas Trimestrales
- [x] Actualizar componentes
- [x] Revisar capacidad del sistema
- [x] Auditoría de seguridad

---

## Mantenimiento de Loki

### Limpieza de Datos Antiguos

#### Configuración de Retención
```yaml
# En loki-config.yaml
limits_config:
  retention_period: 720h  # 30 días
  
table_manager:
  retention_deletes_enabled: true
  retention_period: 720h
```

#### Limpieza Manual
```bash
#!/bin/bash
# cleanup-loki-data.sh

echo "=== Limpieza de Datos de Loki ==="

# Detener Loki temporalmente
docker-compose stop loki

# Limpiar chunks antiguos (más de 30 días)
find ./loki/chunks -name "*.gz" -mtime +30 -delete

# Limpiar índices antiguos
find ./loki/index -name "*.gz" -mtime +30 -delete

# Limpiar cache
rm -rf ./loki/boltdb-shipper-cache/*

# Reiniciar Loki
docker-compose start loki

echo "Limpieza completada. Verificando estado..."
sleep 10
curl -f http://localhost:3100/ready && echo "✓ Loki OK" || echo "✗ Loki FAIL"
```

### Optimización de Performance

#### Verificar Uso de Recursos
```bash
#!/bin/bash
# check-loki-resources.sh

echo "=== Uso de Recursos de Loki ==="

# Memoria y CPU
docker stats loki --no-stream --format "table {{.Name}}\t{{.CPUPerc}}\t{{.MemUsage}}\t{{.MemPerc}}"

# Espacio en disco
echo -e "\n=== Espacio en Disco ==="
du -sh ./loki/
df -h ./loki/

# Número de chunks
echo -e "\n=== Estadísticas de Chunks ==="
find ./loki/chunks -name "*.gz" | wc -l
find ./loki/index -name "*.gz" | wc -l
```

#### Compactación de Datos
```bash
#!/bin/bash
# compact-loki-data.sh

echo "Iniciando compactación de datos de Loki..."

# Ejecutar compactación
docker exec loki /usr/bin/loki -config.file=/etc/loki/local-config.yaml -target=compactor -compactor.working-directory=/tmp/compactor

echo "Compactación completada."
```

### Backup de Configuración de Loki
```bash
#!/bin/bash
# backup-loki-config.sh

BACKUP_DIR="./backups/config/$(date +%Y%m%d)"
mkdir -p "$BACKUP_DIR"

# Backup de configuración
cp ./loki-config/loki-config.yaml "$BACKUP_DIR/"
cp -r ./loki/local-config.yaml "$BACKUP_DIR/" 2>/dev/null || true

# Backup de datos críticos (solo metadatos)
tar -czf "$BACKUP_DIR/loki-metadata.tar.gz" ./loki/index/

echo "Backup de configuración guardado en: $BACKUP_DIR"
```

---

## Mantenimiento de Promtail

### Verificación de Estado
```bash
#!/bin/bash
# check-promtail-health.sh

echo "=== Estado de Promtail ==="

# Verificar que el contenedor esté ejecutándose
docker-compose ps promtail

# Verificar logs recientes
echo -e "\n=== Logs Recientes ==="
docker-compose logs --tail=20 promtail

# Verificar conectividad con Loki
echo -e "\n=== Conectividad con Loki ==="
docker exec promtail curl -f http://loki:3100/ready && echo "✓ Conectividad OK" || echo "✗ Conectividad FAIL"

# Verificar archivos siendo monitoreados
echo -e "\n=== Archivos Monitoreados ==="
docker exec promtail ls -la /var/log/ | head -10
```

### Limpieza de Logs de Promtail
```bash
#!/bin/bash
# cleanup-promtail-logs.sh

echo "=== Limpieza de Logs de Promtail ==="

# Limpiar logs de Promtail (más de 7 días)
docker exec promtail find /var/log -name "*.log" -mtime +7 -delete

# Limpiar posiciones guardadas antiguas
docker exec promtail find /tmp -name "positions.yaml*" -mtime +1 -delete

# Reiniciar Promtail para aplicar cambios
docker-compose restart promtail

echo "Limpieza de Promtail completada."
```

### Actualización de Configuración
```bash
#!/bin/bash
# update-promtail-config.sh

echo "Actualizando configuración de Promtail..."

# Backup de configuración actual
cp ./promtail/promtail-config.yaml ./promtail/promtail-config.yaml.backup.$(date +%Y%m%d)

# Validar nueva configuración (si existe)
if [ -f "./promtail/promtail-config.yaml.new" ]; then
    # Probar configuración
    docker run --rm -v $(pwd)/promtail:/etc/promtail grafana/promtail:latest -config.file=/etc/promtail/promtail-config.yaml.new -dry-run
    
    if [ $? -eq 0 ]; then
        mv ./promtail/promtail-config.yaml.new ./promtail/promtail-config.yaml
        docker-compose restart promtail
        echo "✓ Configuración actualizada exitosamente"
    else
        echo "✗ Error en nueva configuración"
        exit 1
    fi
else
    echo "No hay nueva configuración para aplicar"
fi
```

---

## Mantenimiento de Grafana

### Backup de Dashboards y Configuración
```bash
#!/bin/bash
# backup-grafana-config.sh

BACKUP_DIR="./backups/grafana/$(date +%Y%m%d)"
mkdir -p "$BACKUP_DIR"

echo "=== Backup de Grafana ==="

# Backup de dashboards
curl -u admin:admin http://localhost:3000/api/search | jq -r '.[] | select(.type=="dash-db") | .uid' | while read uid; do
    curl -u admin:admin "http://localhost:3000/api/dashboards/uid/$uid" | jq '.dashboard' > "$BACKUP_DIR/dashboard-$uid.json"
done

# Backup de datasources
curl -u admin:admin http://localhost:3000/api/datasources > "$BACKUP_DIR/datasources.json"

# Backup de alertas
curl -u admin:admin http://localhost:3000/api/ruler/grafana/api/v1/rules > "$BACKUP_DIR/alert-rules.json"

# Backup de notification channels
curl -u admin:admin http://localhost:3000/api/alert-notifications > "$BACKUP_DIR/notifications.json"

echo "Backup de Grafana guardado en: $BACKUP_DIR"
```

### Limpieza de Datos de Grafana
```bash
#!/bin/bash
# cleanup-grafana-data.sh

echo "=== Limpieza de Datos de Grafana ==="

# Limpiar sesiones antiguas (más de 7 días)
docker exec grafana sqlite3 /var/lib/grafana/grafana.db "DELETE FROM session WHERE created_at < datetime('now', '-7 days');"

# Limpiar logs de auditoría antiguos (más de 30 días)
docker exec grafana sqlite3 /var/lib/grafana/grafana.db "DELETE FROM login_attempt WHERE created < datetime('now', '-30 days');"

# Optimizar base de datos
docker exec grafana sqlite3 /var/lib/grafana/grafana.db "VACUUM;"

echo "Limpieza de Grafana completada."
```

### Actualización de Plugins
```bash
#!/bin/bash
# update-grafana-plugins.sh

echo "=== Actualización de Plugins de Grafana ==="

# Listar plugins instalados
docker exec grafana grafana-cli plugins ls

# Actualizar todos los plugins
docker exec grafana grafana-cli plugins update-all

# Reiniciar Grafana para aplicar cambios
docker-compose restart grafana

echo "Plugins actualizados. Verificando estado..."
sleep 15
curl -f http://localhost:3000/api/health && echo "✓ Grafana OK" || echo "✗ Grafana FAIL"
```

---

## Mantenimiento del Sistema de Backup

### Verificación de Integridad de Backups
```bash
#!/bin/bash
# verify-backup-integrity.sh

echo "=== Verificación de Integridad de Backups ==="

BACKUP_DIR="./backups"
ERRORS=0

# Verificar archivos de backup recientes (últimas 24 horas)
find "$BACKUP_DIR" -name "*.bak*" -mtime -1 | while read backup_file; do
    echo "Verificando: $backup_file"
    
    # Verificar que el archivo no esté corrupto
    if [ -f "$backup_file" ]; then
        # Para archivos comprimidos, verificar integridad
        if [[ "$backup_file" == *.zst ]]; then
            zstd -t "$backup_file" >/dev/null 2>&1
            if [ $? -ne 0 ]; then
                echo "✗ ERROR: $backup_file está corrupto"
                ERRORS=$((ERRORS + 1))
            else
                echo "✓ $backup_file OK"
            fi
        fi
        
        # Verificar tamaño mínimo (debe ser > 1MB)
        size=$(stat -f%z "$backup_file" 2>/dev/null || stat -c%s "$backup_file" 2>/dev/null)
        if [ "$size" -lt 1048576 ]; then
            echo "✗ WARNING: $backup_file es muy pequeño ($size bytes)"
        fi
    else
        echo "✗ ERROR: $backup_file no existe"
        ERRORS=$((ERRORS + 1))
    fi
done

if [ $ERRORS -eq 0 ]; then
    echo "✓ Todos los backups verificados correctamente"
else
    echo "✗ Se encontraron $ERRORS errores en los backups"
    exit 1
fi
```

### Limpieza de Backups Antiguos
```bash
#!/bin/bash
# cleanup-old-backups.sh

echo "=== Limpieza de Backups Antiguos ==="

BACKUP_DIR="./backups"
RETENTION_DAYS=30

# Limpiar backups más antiguos que la retención configurada
find "$BACKUP_DIR" -name "*.bak*" -mtime +$RETENTION_DAYS -delete

# Limpiar logs de backup antiguos
find "./logs" -name "*.log" -mtime +$RETENTION_DAYS -delete

# Limpiar archivos temporales
find "./tmp" -type f -mtime +1 -delete

echo "Limpieza de backups completada."
```

---

## Monitoreo de Recursos del Sistema

### Script de Monitoreo Completo
```bash
#!/bin/bash
# system-health-check.sh

echo "=== Verificación de Salud del Sistema ==="
echo "Fecha: $(date)"
echo

# Verificar servicios Docker
echo "=== Estado de Servicios ==="
docker-compose ps

# Verificar uso de recursos
echo -e "\n=== Uso de Recursos ==="
docker stats --no-stream --format "table {{.Name}}\t{{.CPUPerc}}\t{{.MemUsage}}\t{{.MemPerc}}"

# Verificar espacio en disco
echo -e "\n=== Espacio en Disco ==="
df -h | grep -E "(/$|/var|/tmp)"

# Verificar conectividad de servicios
echo -e "\n=== Conectividad de Servicios ==="
curl -f http://localhost:3000/api/health >/dev/null 2>&1 && echo "✓ Grafana OK" || echo "✗ Grafana FAIL"
curl -f http://localhost:3100/ready >/dev/null 2>&1 && echo "✓ Loki OK" || echo "✗ Loki FAIL"

# Verificar logs recientes
echo -e "\n=== Logs Recientes de Backup ==="
docker-compose logs --tail=5 mssql-backup-full

# Verificar alertas activas
echo -e "\n=== Alertas Activas ==="
curl -s -u admin:admin http://localhost:3000/api/alertmanager/grafana/api/v1/alerts | jq -r '.data[] | select(.status.state=="active") | .labels.alertname' 2>/dev/null || echo "No hay alertas activas"
```

### Monitoreo de Performance
```bash
#!/bin/bash
# performance-monitoring.sh

echo "=== Monitoreo de Performance ==="

# Verificar tiempo de respuesta de Grafana
echo "Tiempo de respuesta de Grafana:"
time curl -s http://localhost:3000/api/health >/dev/null

# Verificar tiempo de respuesta de Loki
echo "Tiempo de respuesta de Loki:"
time curl -s http://localhost:3100/ready >/dev/null

# Verificar tamaño de datos de Loki
echo -e "\nTamaño de datos de Loki:"
du -sh ./loki/

# Verificar número de logs por día
echo -e "\nLogs por día (últimos 7 días):"
for i in {0..6}; do
    date_str=$(date -d "$i days ago" +%Y-%m-%d)
    count=$(curl -s -G "http://localhost:3100/loki/api/v1/query" \
        --data-urlencode "query=count_over_time({service=\"mssql-backup\"}[24h])" \
        --data-urlencode "time=$(date -d "$i days ago" +%s)" | jq -r '.data.result[0].value[1]' 2>/dev/null || echo "0")
    echo "$date_str: $count logs"
done
```

---

## Procedimientos de Emergencia

### Restauración Completa del Sistema
```bash
#!/bin/bash
# emergency-restore.sh

echo "=== Restauración de Emergencia ==="

# Detener todos los servicios
docker-compose down

# Restaurar desde backup más reciente
LATEST_BACKUP=$(ls -t ./backups/config/ | head -1)
echo "Restaurando desde: $LATEST_BACKUP"

# Restaurar configuraciones
cp "./backups/config/$LATEST_BACKUP/loki-config.yaml" ./loki-config/
cp "./backups/config/$LATEST_BACKUP/promtail-config.yaml" ./promtail/

# Reiniciar servicios
docker-compose up -d

# Esperar a que los servicios estén listos
echo "Esperando a que los servicios estén listos..."
sleep 30

# Verificar estado
./scripts/system-health-check.sh
```

### Recuperación de Datos de Loki
```bash
#!/bin/bash
# recover-loki-data.sh

echo "=== Recuperación de Datos de Loki ==="

# Detener Loki
docker-compose stop loki

# Restaurar índices desde backup
if [ -f "./backups/loki-metadata.tar.gz" ]; then
    tar -xzf "./backups/loki-metadata.tar.gz" -C ./
    echo "Índices restaurados"
else
    echo "No se encontró backup de metadatos"
fi

# Reiniciar Loki
docker-compose start loki

# Verificar recuperación
sleep 15
curl -f http://localhost:3100/ready && echo "✓ Loki recuperado exitosamente" || echo "✗ Error en recuperación"
```

---

## Automatización de Mantenimiento

### Cron Jobs Recomendados
```bash
# Agregar al crontab del sistema
# crontab -e

# Verificación diaria de salud del sistema (8:00 AM)
0 8 * * * /path/to/sql-servers-project/scripts/system-health-check.sh >> /var/log/backup-monitoring-health.log 2>&1

# Limpieza semanal de logs (domingos a las 2:00 AM)
0 2 * * 0 /path/to/sql-servers-project/scripts/cleanup-loki-data.sh >> /var/log/backup-monitoring-cleanup.log 2>&1

# Backup mensual de configuraciones (primer día del mes a las 3:00 AM)
0 3 1 * * /path/to/sql-servers-project/scripts/backup-grafana-config.sh >> /var/log/backup-monitoring-backup.log 2>&1

# Verificación de integridad de backups (diaria a las 6:00 AM)
0 6 * * * /path/to/sql-servers-project/scripts/verify-backup-integrity.sh >> /var/log/backup-integrity.log 2>&1
```

### Script Maestro de Mantenimiento
```bash
#!/bin/bash
# maintenance-master.sh

echo "=== Mantenimiento Automático del Sistema de Monitoreo ==="
echo "Iniciado: $(date)"

# Verificar salud del sistema
./scripts/system-health-check.sh

# Limpiar datos antiguos
./scripts/cleanup-loki-data.sh
./scripts/cleanup-promtail-logs.sh
./scripts/cleanup-old-backups.sh

# Verificar integridad
./scripts/verify-backup-integrity.sh

# Backup de configuraciones
./scripts/backup-grafana-config.sh

# Optimizar performance
./scripts/compact-loki-data.sh

echo "Mantenimiento completado: $(date)"
```

---

## Checklist de Mantenimiento

### Diario
- [ ] Verificar estado de todos los servicios Docker
- [ ] Revisar alertas activas en Grafana
- [ ] Confirmar que los backups nocturnos fueron exitosos
- [ ] Verificar espacio en disco disponible

### Semanal
- [ ] Ejecutar limpieza de logs antiguos
- [ ] Revisar performance de queries en Grafana
- [ ] Verificar integridad de backups recientes
- [ ] Actualizar documentación si hay cambios

### Mensual
- [ ] Backup completo de configuraciones de Grafana
- [ ] Optimizar base de datos de Loki
- [ ] Revisar y ajustar umbrales de alertas
- [ ] Verificar y actualizar canales de notificación
- [ ] Revisar logs de errores y patrones

### Trimestral
- [ ] Actualizar versiones de Grafana, Loki, Promtail
- [ ] Revisar capacidad del sistema y planificar escalamiento
- [ ] Auditoría de seguridad de accesos y permisos
- [ ] Probar procedimientos de recuperación de desastres
- [ ] Revisar y actualizar documentación completa

---

## Contactos y Escalación

### Responsabilidades por Componente
- **Loki/Promtail**: Equipo de Infraestructura
- **Grafana/Dashboards**: Equipo de Monitoreo
- **Backups SQL**: Equipo de Base de Datos
- **Alertas**: Equipo de Operaciones

### Procedimiento de Escalación
1. **Nivel 1**: Administrador de sistemas local
2. **Nivel 2**: Equipo de infraestructura
3. **Nivel 3**: Arquitecto de sistemas
4. **Nivel 4**: Gerencia técnica

### Información de Contacto de Emergencia
```yaml
# Actualizar con información real
contacts:
  infrastructure_team: "infra@company.com"
  dba_team: "dba@company.com"
  monitoring_team: "monitoring@company.com"
  emergency_phone: "+1-555-EMERGENCY"
```

Este documento proporciona una guía completa para el mantenimiento del sistema de monitoreo de backups. Debe revisarse y actualizarse regularmente para reflejar cambios en el entorno y mejores prácticas.