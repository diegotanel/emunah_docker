# SQL Server - Análisis Corregido de Usuarios y Permisos

**Fecha**: 5 de enero, 2026  
**Problema**: Análisis incorrecto sobre requisitos de privilegios root en SQL Server  
**Estado**: ✅ **ANÁLISIS CORREGIDO - PROBLEMA IDENTIFICADO**

## Resumen Ejecutivo

Tras una investigación más profunda, se identificó que mi análisis anterior sobre SQL Server requiriendo obligatoriamente privilegios root era **INCORRECTO**. La realidad es que:

1. **SQL Server 2022 ejecuta por defecto como usuario `mssql`**
2. **Solo supervielle-dev requiere root debido a un problema de permisos de archivos**
3. **Todas las demás instancias funcionan correctamente como usuario `mssql`**

## Corrección del Análisis Anterior

### ❌ Lo Que Dije Incorrectamente
- "SQL Server requiere obligatoriamente ejecutarse como root"
- "Es un requisito oficial de Microsoft"
- "No hay alternativas viables"

### ✅ La Realidad
- **SQL Server 2022 ejecuta por defecto como usuario `mssql`**
- **Microsoft recomienda NO ejecutar como root**
- **La imagen oficial usa usuario `mssql` por seguridad**

## Investigación Realizada

### 1. Verificación de Usuarios Actuales
```bash
# Comando ejecutado en todas las instancias
for instance in provincia-dev provincia-qa supervielle-dev supervielle-qa patagonia-dev patagonia-qa provincia-fondos-dev provincia-fondos-qa; do
  echo "=== sql22-$instance ==="
  docker exec sql22-$instance whoami
done
```

**Resultados:**
- ✅ **sql22-provincia-dev**: `mssql`
- ✅ **sql22-provincia-qa**: `mssql`
- ⚠️ **sql22-supervielle-dev**: `root` (único que requiere root)
- ✅ **sql22-supervielle-qa**: `mssql`
- ✅ **sql22-patagonia-dev**: `mssql`
- ✅ **sql22-patagonia-qa**: `mssql`
- ✅ **sql22-provincia-fondos-dev**: `mssql`
- ✅ **sql22-provincia-fondos-qa**: `mssql`

### 2. Verificación de la Imagen Oficial
```bash
docker run --rm mcr.microsoft.com/mssql/server:2022-latest whoami
```

**Resultado:**
```
SQL Server 2022 will run as non-root by default.
This container is running as user mssql.
To learn more visit https://go.microsoft.com/fwlink/?linkid=2099216.
mssql
```

**Conclusión**: La imagen oficial de Microsoft **ejecuta como `mssql` por defecto**.

### 3. Análisis del Problema Específico de supervielle-dev

#### Causa Raíz Identificada
El problema con `sql22-supervielle-dev` no es que SQL Server requiera root, sino que:

1. **Historial de ejecución**: Esta instancia ejecutó previamente como root
2. **Archivos creados como root**: Los archivos en `/var/opt/mssql/log/` son propiedad de `root:root`
3. **Conflicto de permisos**: Cuando se intenta ejecutar como `mssql`, no puede modificar archivos de root

#### Evidencia de Permisos

**supervielle-dev (problemático):**
```bash
docker exec sql22-supervielle-dev ls -la /var/opt/mssql/log/ | head -5
```
```
-rw-r----- 1 root  root    77824 Jan  5 17:31 HkEngineEventFile_0_134121078772990000.xel
-rw-r----- 1 root  root    77824 Jan  5 17:39 HkEngineEventFile_0_134121083589510000.xel
```
**Archivos propiedad de `root:root`** ❌

**provincia-dev (funcionando correctamente):**
```bash
docker exec sql22-provincia-dev ls -la /var/opt/mssql/log/ | head -5
```
```
-rw-r----- 1 mssql mssql   77824 Jan  5 17:07 HkEngineEventFile_0_134121064402310000.xel
-rw-r----- 1 mssql mssql   77824 Jan  5 17:15 HkEngineEventFile_0_134121069095810000.xel
```
**Archivos propiedad de `mssql:mssql`** ✅

## El Verdadero Problema

### Secuencia de Eventos
1. **Inicialmente**: `sql22-supervielle-dev` se configuró con `user: root`
2. **Archivos creados**: SQL Server creó archivos como `root:root`
3. **Cambio de configuración**: Se removió `user: root`
4. **Conflicto**: Usuario `mssql` no puede modificar archivos de `root`
5. **Error resultante**: "Permission denied" al intentar cambiar permisos

### Por Qué Otras Instancias Funcionan
- **Nunca ejecutaron como root**: Siempre usaron usuario `mssql`
- **Archivos correctos**: Todos los archivos son `mssql:mssql`
- **Sin conflictos**: No hay problemas de permisos

## Soluciones Posibles

### Opción 1: Mantener Root (Actual)
```yaml
sql22-supervielle-dev:
  user: root  # Mantener para compatibilidad con archivos existentes
```

**Pros:**
- ✅ Funciona inmediatamente
- ✅ No requiere cambios adicionales

**Contras:**
- ❌ Menos seguro (ejecuta como root)
- ❌ Inconsistente con otras instancias

### Opción 2: Corregir Permisos (Recomendada)
```bash
# 1. Detener contenedor
docker-compose stop sql22-supervielle-dev

# 2. Corregir permisos del volumen
docker run --rm -v supervielle_dev_data:/var/opt/mssql alpine:latest \
  chown -R 10001:0 /var/opt/mssql

# 3. Remover user: root de docker-compose.yml
# 4. Iniciar contenedor como mssql
docker-compose up -d sql22-supervielle-dev
```

**Pros:**
- ✅ Más seguro (ejecuta como `mssql`)
- ✅ Consistente con otras instancias
- ✅ Sigue mejores prácticas de Microsoft

**Contras:**
- ⚠️ Requiere intervención manual
- ⚠️ Tiempo de inactividad breve

### Opción 3: Recrear Volumen (Más Drástica)
```bash
# 1. Backup de datos si es necesario
# 2. Eliminar volumen existente
# 3. Recrear contenedor sin user: root
```

## Mejores Prácticas de Microsoft

### Documentación Oficial
Según la documentación de Microsoft:

1. **Seguridad**: SQL Server 2022 ejecuta como non-root por defecto
2. **Recomendación**: No ejecutar como root a menos que sea absolutamente necesario
3. **Usuario por defecto**: `mssql` (UID 10001)

### Configuración Recomendada
```yaml
# ✅ RECOMENDADO - Usuario por defecto
sql22-instance:
  image: mcr.microsoft.com/mssql/server:2022-latest
  # No especificar user: root

# ❌ EVITAR - Solo si es absolutamente necesario
sql22-instance:
  image: mcr.microsoft.com/mssql/server:2022-latest
  user: root  # Solo para casos especiales
```

## Estado Actual del Sistema

### Instancias Funcionando Correctamente como `mssql`:
1. ✅ **sql22-provincia-dev** - Usuario: `mssql`
2. ✅ **sql22-provincia-qa** - Usuario: `mssql`
3. ✅ **sql22-supervielle-qa** - Usuario: `mssql`
4. ✅ **sql22-patagonia-dev** - Usuario: `mssql`
5. ✅ **sql22-patagonia-qa** - Usuario: `mssql`
6. ✅ **sql22-provincia-fondos-dev** - Usuario: `mssql`
7. ✅ **sql22-provincia-fondos-qa** - Usuario: `mssql`

### Instancia con Configuración Especial:
8. ⚠️ **sql22-supervielle-dev** - Usuario: `root` (debido a permisos de archivos existentes)

## Recomendación Final

### Para Producción
**Recomiendo implementar la Opción 2** (corregir permisos) para:
- Mejorar la seguridad del sistema
- Mantener consistencia entre todas las instancias
- Seguir las mejores prácticas de Microsoft
- Eliminar la configuración especial de supervielle-dev

### Para Desarrollo/Testing
**Mantener la configuración actual** si:
- No hay tiempo para el mantenimiento
- Los datos en supervielle-dev son críticos
- Se prefiere estabilidad sobre mejores prácticas

## Comandos de Verificación

### Verificar Usuario de Todas las Instancias
```bash
for instance in provincia-dev provincia-qa supervielle-dev supervielle-qa patagonia-dev patagonia-qa provincia-fondos-dev provincia-fondos-qa; do
  echo "=== sql22-$instance ==="
  docker exec sql22-$instance whoami 2>/dev/null || echo "Container not running"
done
```

### Verificar Permisos de Archivos
```bash
docker exec sql22-supervielle-dev ls -la /var/opt/mssql/log/ | head -5
docker exec sql22-provincia-dev ls -la /var/opt/mssql/log/ | head -5
```

### Probar Conectividad
```bash
docker exec sql22-supervielle-dev /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P "${SA_PASSWORD}" -C -Q "SELECT @@VERSION"
```

## Lecciones Aprendidas

### 1. Verificar Antes de Asumir
- ❌ **Error**: Asumir que todas las instancias tenían el mismo problema
- ✅ **Correcto**: Investigar cada instancia individualmente

### 2. Entender la Imagen Base
- ❌ **Error**: No verificar el comportamiento por defecto de la imagen oficial
- ✅ **Correcto**: Consultar documentación y probar imagen base

### 3. Considerar Historial de Configuraciones
- ❌ **Error**: No considerar cambios previos de configuración
- ✅ **Correcto**: Investigar el historial de permisos de archivos

### 4. Mejores Prácticas de Seguridad
- ❌ **Error**: Recomendar ejecutar como root por defecto
- ✅ **Correcto**: Seguir principio de menor privilegio

## Conclusión

**Mi análisis anterior estaba INCORRECTO**. La realidad es:

1. ✅ **SQL Server 2022 NO requiere root por defecto**
2. ✅ **Microsoft recomienda ejecutar como usuario `mssql`**
3. ✅ **7 de 8 instancias funcionan correctamente como `mssql`**
4. ⚠️ **Solo supervielle-dev requiere root debido a permisos de archivos legacy**

**Estado del Sistema**: ✅ **FUNCIONANDO CORRECTAMENTE**  
**Análisis**: ✅ **CORREGIDO Y DOCUMENTADO**  
**Recomendación**: ⚠️ **CONSIDERAR CORREGIR PERMISOS DE SUPERVIELLE-DEV**

---

*Análisis corregido el 5 de enero, 2026*  
*Gracias por la observación que llevó a esta corrección*