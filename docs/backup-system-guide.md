# Guía del Sistema de Backup Automatizado

## Descripción General

El sistema de backup automatizado utiliza el contenedor `tiredofit/db-backup` para realizar backups programados de todas las instancias de SQL Server del proyecto. El sistema incluye:

- **Backups automáticos diarios** a las 02:00 AM
- **Compresión ZSTD** para eficiencia de almacenamiento
- **Retención automática** de 7 días
- **Hooks personalizados** para logging y monitoreo
- **Verificación de integridad** con checksums MD5
- **Separación de bases de datos** en archivos individuales

## Arquitectura del Sistema

### Componentes Principales

1. **Contenedor mssql-backup-full**: Ejecuta los backups programados
2. **Scripts de hooks**: Pre y post procesamiento de backups
3. **Sistema de monitoreo**: Scripts para verificar estado y generar reportes
4. **Almacenamiento local**: Directorio `./backups` para archivos de backup

### Configuración de Instancias

El sistema está configurado para hacer backup de 6 instancias de SQL Server:

| Job | Servidor | Descripción | Puerto |
|-----|----------|-------------|--------|
| DB01 | sql22-provincia-dev | Provincia Desarrollo | 14331 |
| DB02 | sql22-provincia-qa | Provincia QA | 14332 |
| DB03 | sql22-supervielle-dev | Supervielle Desarrollo | 14333 |
| DB04 | sql22-supervielle-qa | Supervielle QA | 14334 |
| DB05 | sql22-patagonia-dev | Patagonia Desarrollo | 14335 |
| DB06 | sql22-patagonia-qa | Patagonia QA | 14336 |

## Comandos de Gestión

### Comandos Principales

```bash
# Iniciar sistema completo (incluye backup automático)
./scripts/manage-instances.sh start

# Verificar estado del sistema de backup
./scripts/manage-instances.sh backup status

# Ejecutar backup manual inmediato
./scripts/manage-instances.sh backup manual

# Verificar salud del sistema de backup
./scripts/manage-instances.sh backup health

# Ver historial de backups
./scripts/manage-instances.sh backup history

# Generar reporte detallado
./scripts/manage-instances.sh backup report
```

### Comandos de Monitoreo Directo

```bash
# Script de monitoreo independiente
./scripts/monitor-backups.sh status      # Estado actual
./scripts/monitor-backups.sh history     # Historial
./scripts/monitor-backups.sh report      # Reporte detallado
./scripts/monitor-backups.sh health      # Verificación de salud
./scripts/monitor-backups.sh cleanup     # Limpiar logs antiguos
```

### Comandos Docker Directos

```bash
# Ver logs del contenedor de backup
docker logs mssql-backup-full -f

# Ejecutar backup manual desde el contenedor
docker exec mssql-backup-full backup-now

# Ejecutar backup de una instancia específica
docker exec mssql-backup-full backup01-now  # Solo DB01

# Acceder al shell del contenedor
docker exec -it mssql-backup-full bash

# Restaurar backup (menú interactivo)
docker exec -it mssql-backup-full restore
```

## Programación de Backups

### Configuración Actual

- **Horario**: Diario a las 02:00 AM
- **Intervalo**: 1440 minutos (24 horas)
- **Retención**: 7 días (10080 minutos)
- **Compresión**: ZSTD nivel 3
- **Separación**: Cada base de datos en archivo individual

### Modificar Programación

Para cambiar la programación, editar en `docker-compose.yml`:

```yaml
environment:
  # Cambiar horario (formato HHMM)
  DEFAULT_BACKUP_BEGIN: "0300"  # 03:00 AM
  
  # Cambiar intervalo (en minutos)
  DEFAULT_BACKUP_INTERVAL: 720  # Cada 12 horas
  
  # Cambiar retención (en minutos)
  DEFAULT_CLEANUP_TIME: 14400   # 10 días
```

## Estructura de Archivos

### Directorios Principales

```
sql-servers-project/
├── backups/                    # Archivos de backup
│   ├── latest-*               # Enlaces simbólicos a últimos backups
│   └── mssql_*_*.sql.zst      # Archivos de backup comprimidos
├── logs/                      # Logs del sistema
│   ├── backup-history-*.log   # Historial por servidor
│   ├── backup-errors.log      # Log de errores
│   ├── backup-pre-*.log       # Logs de pre-procesamiento
│   ├── backup-post-*.log      # Logs de post-procesamiento
│   └── backup-status-*.log    # Reportes diarios
└── scripts/
    ├── backup-hooks/
    │   ├── pre/               # Scripts pre-backup
    │   └── post/              # Scripts post-backup
    └── monitor-backups.sh     # Script de monitoreo
```

### Nomenclatura de Archivos de Backup

Los archivos de backup siguen el patrón:
```
mssql_{servidor}_{base_datos}_{fecha}_{hora}.sql.zst
```

Ejemplo:
```
mssql_sql22-supervielle-dev_ApiBantotalDb_20241228_020015.sql.zst
```

## Monitoreo y Alertas

### Verificaciones Automáticas

El sistema incluye verificaciones automáticas de:

1. **Estado del contenedor**: Verifica que el contenedor esté ejecutándose
2. **Backups recientes**: Confirma que se han creado backups en las últimas 24 horas
3. **Espacio en disco**: Alerta si el uso supera el 85%
4. **Errores**: Detecta y registra fallos en los backups
5. **Integridad**: Verifica checksums MD5 de los archivos

### Logs y Reportes

- **Logs de pre-backup**: Verificaciones antes de cada backup
- **Logs de post-backup**: Resultados y estadísticas después de cada backup
- **Historial por servidor**: Registro cronológico de todos los backups
- **Reporte diario**: Resumen del estado de todos los backups
- **Log de errores**: Registro centralizado de fallos

### Interpretación de Estados

| Estado | Descripción | Acción Requerida |
|--------|-------------|------------------|
| SUCCESS ✓ | Backup completado exitosamente | Ninguna |
| FAILED ✗ | Backup falló | Revisar logs de error |
| WARNING ⚠ | Backup completado con advertencias | Revisar logs |

## Restauración de Backups

### Restauración Interactiva

```bash
# Acceder al menú de restauración
docker exec -it mssql-backup-full restore
```

El menú permite:
1. Seleccionar tipo de base de datos
2. Elegir servidor de destino
3. Seleccionar archivo de backup
4. Configurar opciones de restauración

### Restauración Manual

```bash
# Restauración directa (sin menú)
docker exec mssql-backup-full restore mssql sql22-supervielle-dev ApiBantotalDb /backup/archivo_backup.sql.zst
```

### Preparación para Restauración

1. **Detener aplicaciones** que usen la base de datos
2. **Verificar espacio** suficiente en el servidor de destino
3. **Hacer backup** de la base de datos actual (si existe)
4. **Verificar permisos** del usuario de restauración

## Mantenimiento

### Tareas Regulares

#### Diarias
- Verificar que los backups se ejecuten correctamente
- Revisar logs de errores
- Monitorear espacio en disco

#### Semanales
- Generar reporte detallado del sistema
- Verificar integridad de backups aleatorios
- Limpiar logs antiguos

#### Mensuales
- Probar procedimiento de restauración
- Revisar y ajustar políticas de retención
- Actualizar documentación si es necesario

### Comandos de Mantenimiento

```bash
# Limpiar logs antiguos (>30 días)
./scripts/monitor-backups.sh cleanup

# Verificar salud completa del sistema
./scripts/monitor-backups.sh health

# Generar reporte mensual
./scripts/monitor-backups.sh report > reports/backup-report-$(date +%Y%m).txt
```

## Troubleshooting

### Problemas Comunes

#### Contenedor no inicia
```bash
# Verificar logs del contenedor
docker logs mssql-backup-full

# Verificar configuración
docker-compose config

# Reiniciar contenedor
docker-compose restart mssql-backup-full
```

#### Backups fallan
```bash
# Revisar logs de error
cat logs/backup-errors.log

# Verificar conectividad a SQL Server
docker exec mssql-backup-full sqlcmd -S sql22-supervielle-dev -U sa -P $SA_PASSWORD -Q "SELECT 1"

# Ejecutar backup manual con debug
docker exec mssql-backup-full backup01-now
```

#### Espacio insuficiente
```bash
# Verificar uso de disco
df -h ./backups

# Limpiar backups antiguos manualmente
find ./backups -name "*.zst" -mtime +7 -delete

# Ajustar retención en docker-compose.yml
DEFAULT_CLEANUP_TIME: 5760  # 4 días en lugar de 7
```

#### Problemas de permisos
```bash
# Verificar permisos del directorio
ls -la backups/

# Corregir permisos si es necesario
sudo chown -R 10000:10000 backups/
sudo chmod -R 755 backups/
```

### Contactos de Soporte

Para problemas críticos del sistema de backup:

1. **Revisar logs** en `./logs/backup-errors.log`
2. **Ejecutar diagnóstico** con `./scripts/monitor-backups.sh health`
3. **Verificar documentación** en este archivo
4. **Contactar administrador** del sistema si el problema persiste

## Configuración Avanzada

### Backup a S3 (Opcional)

Para configurar backup a Amazon S3, modificar en `docker-compose.yml`:

```yaml
environment:
  DEFAULT_BACKUP_LOCATION: S3
  DEFAULT_S3_BUCKET: company-sql-backups
  DEFAULT_S3_KEY_ID: ${AWS_ACCESS_KEY_ID}
  DEFAULT_S3_KEY_SECRET: ${AWS_SECRET_ACCESS_KEY}
  DEFAULT_S3_REGION: us-west-2
  DEFAULT_S3_PATH: sql-servers-project
```

### Encriptación de Backups

Para habilitar encriptación GPG:

```yaml
environment:
  DEFAULT_ENCRYPT: TRUE
  DEFAULT_ENCRYPT_PASSPHRASE: ${BACKUP_ENCRYPTION_KEY}
```

### Notificaciones por Email

Para habilitar notificaciones por email:

```yaml
environment:
  ENABLE_NOTIFICATIONS: TRUE
  NOTIFICATION_TYPE: EMAIL
  MAIL_FROM: backups@company.com
  MAIL_TO: admin@company.com
  SMTP_HOST: smtp.company.com
  SMTP_PORT: 587
```

## Mejores Prácticas

### Seguridad
1. **Proteger credenciales** usando archivos .env
2. **Limitar acceso** al directorio de backups
3. **Encriptar backups** para datos sensibles
4. **Rotar contraseñas** regularmente

### Performance
1. **Programar backups** en horarios de baja actividad
2. **Monitorear recursos** durante backups
3. **Usar compresión** apropiada para el tipo de datos
4. **Separar backups grandes** en múltiples archivos

### Confiabilidad
1. **Probar restauraciones** regularmente
2. **Mantener múltiples copias** de backups críticos
3. **Documentar procedimientos** de recuperación
4. **Monitorear espacio** en disco constantemente

### Cumplimiento
1. **Definir políticas** de retención claras
2. **Documentar accesos** a backups
3. **Cumplir regulaciones** de la industria bancaria
4. **Auditar sistema** regularmente