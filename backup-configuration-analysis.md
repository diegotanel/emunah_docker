# Análisis de Configuración del Sistema de Backup

## Problemas Críticos Identificados

### 1. Variables de Entorno Mal Configuradas

#### Problemas con Variables DEFAULT_*
- **Falta MODE=AUTO**: No está configurado el modo automático
- **Falta DEBUG_MODE**: No está habilitado para troubleshooting
- **DEFAULT_BACKUP_LOCATION mal configurado**: Usa "/tmp/backups" en lugar de FILESYSTEM
- **Compresión subóptima**: Usa GZ en lugar de ZSTD recomendado
- **Falta DEFAULT_CLEANUP_TIME**: Usa variables individuales DB01_CLEANUP_TIME en días en lugar de minutos globales
- **Falta DEFAULT_CREATE_LATEST_SYMLINK**: No está configurado para crear enlaces simbólicos

#### Variables Específicas por Job Incorrectas
- **DB_NAME incorrectos**: Usa nombres de bases de datos que no existen (provincia-dev, provincia-qa, etc.)
- **Falta SPLIT_DB=TRUE**: No está configurado para separar bases de datos
- **DUMP_TARGET inconsistente**: DB03 no tiene DUMP_TARGET configurado
- **Falta DEFAULT_FILESYSTEM_PATH**: No usa la estructura recomendada

### 2. Problemas de Rutas y Almacenamiento

#### Configuración de Rutas Inconsistente
- **DEFAULT_BACKUP_LOCATION**: Configurado como "/tmp/backups" (string) en lugar de FILESYSTEM
- **DUMP_TARGET**: Usa rutas individuales pero no está alineado con la estructura de carpetas requerida
- **Volúmenes**: Mezcla de ./backups:/backup y sql_backups:/tmp/backups causa confusión

#### Estructura de Carpetas
- **Carpetas individuales**: Existen pero no se usan correctamente (provincia-dev/, supervielle-dev/, etc.)
- **Archivos en raíz**: Los backups se generan en la raíz en lugar de carpetas específicas
- **Permisos**: Archivos con permisos 10000:10000 causan problemas de acceso

### 3. Problemas de Conectividad y Nombres de BD

#### Nombres de Bases de Datos Incorrectos
- **DB01_NAME: provincia-dev** → Debería ser ALL o nombres reales de BD
- **DB02_NAME: provincia-qa** → Debería ser ALL o nombres reales de BD
- **DB03_NAME: ApiBantotalDb** → Correcto, pero debería usar ALL + SPLIT_DB
- **DB04_NAME: supervielle-qa** → Debería ser ALL o nombres reales de BD
- **DB05_NAME: patagonia-dev** → Debería ser ALL o nombres reales de BD
- **DB06_NAME: patagonia-qa** → Debería ser ALL o nombres reales de BD

#### Verificación de Conectividad
- **Falta DEFAULT_SKIP_AVAILABILITY_CHECK=FALSE**: No verifica conectividad antes de backup

### 4. Problemas de Compresión y Performance

#### Configuración de Compresión Subóptima
- **DEFAULT_COMPRESSION: GZ** → Debería ser ZSTD para mejor performance
- **DEFAULT_COMPRESSION_LEVEL: 6** → Debería ser 3 para balance óptimo
- **DEFAULT_ENABLE_PARALLEL_COMPRESSION: FALSE** → Debería ser TRUE
- **Falta DEFAULT_PARALLEL_COMPRESSION_THREADS**: No configurado

### 5. Problemas de Retención y Limpieza

#### Configuración de Retención Incorrecta
- **Usa días individuales**: DB01_CLEANUP_TIME: 7 (días)
- **Debería usar minutos globales**: DEFAULT_CLEANUP_TIME: 21600 (15 días en minutos)
- **Falta DEFAULT_ARCHIVE_TIME**: No configurado para archivado

### 6. Problemas de Monitoreo y Logging

#### Logging y Debugging
- **Falta DEBUG_MODE=TRUE**: Necesario para troubleshooting
- **Logging Loki**: Configurado pero sin labels apropiados
- **Falta DEFAULT_LOG_LEVEL**: No configurado

### 7. Evidencia de Fallos en Logs

#### Errores Observados en Logs
```
md5sum: mssql_patagonia-dev_sql22-patagonia-dev_20251227-185357.bak.gz: No such file or directory
stat: cannot statx '/tmp/05_dbbackup.t5uG4i/mssql_patagonia-dev_sql22-patagonia-dev_20251227-185357.bak.gz': No such file or directory
chmod: cannot access '/tmp/05_dbbackup.t5uG4i/mssql_patagonia-dev_sql22-patagonia-dev_20251227-185357.bak.gz': No such file or directory
[ERROR] ** [05-sql22-patagonia-dev__patagonia-dev] Moving of backup 'mssql_patagonia-dev_sql22-patagonia-dev_20251227-185357.bak.gz' reported errors
[ERROR] ** [05-sql22-patagonia-dev__patagonia-dev] Skipping Cleaning up old backups because there were errors in backing up
```

#### Archivos Generados
- **Solo archivos .md5**: Existen archivos .md5 pero no los archivos .bak.gz correspondientes
- **Archivos de 0 bytes**: Los archivos .md5 tienen tamaño 0, indicando fallo en generación
- **Enlaces simbólicos**: Existen pero apuntan a archivos que no existen

## Configuración Corregida Requerida

### Variables DEFAULT_* Globales Necesarias
```yaml
MODE: AUTO
DEBUG_MODE: TRUE
DEFAULT_BACKUP_LOCATION: FILESYSTEM
DEFAULT_FILESYSTEM_PATH: /backup
DEFAULT_COMPRESSION: ZSTD
DEFAULT_COMPRESSION_LEVEL: 3
DEFAULT_ENABLE_PARALLEL_COMPRESSION: TRUE
DEFAULT_PARALLEL_COMPRESSION_THREADS: auto
DEFAULT_CLEANUP_TIME: 21600  # 15 días en minutos
DEFAULT_CREATE_LATEST_SYMLINK: TRUE
DEFAULT_CHECKSUM: MD5
DEFAULT_SKIP_AVAILABILITY_CHECK: FALSE
```

### Variables por Job Corregidas
```yaml
DB01_TYPE: mssql
DB01_HOST: sql22-provincia-dev
DB01_NAME: ALL
DB01_USER: sa
DB01_PASS: ${SA_PASSWORD}
DB01_PORT: 1433
DB01_SPLIT_DB: TRUE
DB01_FILESYSTEM_PATH: /backup/provincia-dev
```

### Estructura de Volúmenes Simplificada
```yaml
volumes:
  - ./backups:/backup
  - ./scripts/pre:/assets/scripts/pre
  - ./scripts/post:/assets/scripts/post
```

## Impacto de los Problemas

1. **Backups no se generan**: Los archivos .bak.gz no se crean correctamente
2. **Fallos en movimiento**: Los archivos no se mueven a las ubicaciones finales
3. **Checksums vacíos**: Los archivos .md5 están vacíos por fallos en generación
4. **Limpieza no funciona**: No se ejecuta limpieza por errores en backup
5. **Estructura desorganizada**: Archivos mezclados en lugar de carpetas individuales
6. **Performance subóptima**: Compresión GZ en lugar de ZSTD más eficiente

## Próximos Pasos

1. Corregir variables de entorno según mejores prácticas de tiredofit/db-backup
2. Implementar estructura de carpetas individuales por instancia
3. Configurar compresión ZSTD con paralelización
4. Implementar retención de 15 días con limpieza automática
5. Agregar hooks de pre/post backup para logging
6. Configurar monitoreo y alertas apropiadas