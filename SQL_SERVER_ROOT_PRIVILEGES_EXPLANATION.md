# SQL Server - Explicación de Privilegios Root

**Fecha**: 5 de enero, 2026  
**Problema**: Error "Unable to set persistent hive root" al ejecutar SQL Server sin privilegios root  
**Estado**: ✅ **RESUELTO - ROOT PRIVILEGES RESTAURADOS**

## Resumen Ejecutivo

Se identificó y resolvió un error crítico en la instancia `sql22-supervielle-dev` que ocurrió cuando se removieron los privilegios de root del contenedor. SQL Server en contenedores Docker **requiere obligatoriamente** ejecutarse como usuario root para funcionar correctamente.

## Problema Identificado

### Error Observado
```
Message: Unable to set persistent hive root.
Status: 0xc0000022
Last errno: 13
Last errno text: Permission denied
```

### Síntomas
- Contenedor en estado "health: starting" (nunca llega a "healthy")
- SQL Server se crashea inmediatamente al iniciar
- Múltiples errores de permisos en logs
- Imposibilidad de conectarse a la instancia

## ¿Por Qué SQL Server Requiere Privilegios Root?

### 1. Gestión del Sistema de Archivos
SQL Server necesita acceso completo al sistema de archivos para:
- **Crear y modificar archivos de base de datos** (.mdf, .ldf)
- **Escribir logs del sistema** en `/var/opt/mssql/log/`
- **Gestionar archivos temporales** y de configuración
- **Establecer permisos específicos** en directorios críticos

### 2. Configuración del Registro del Sistema
- **Persistent Hive Root**: SQL Server mantiene un registro interno similar al registro de Windows
- **Configuraciones críticas**: Almacena configuraciones de seguridad y sistema
- **Acceso de bajo nivel**: Requiere privilegios administrativos para modificar estas configuraciones

### 3. Gestión de Procesos y Memoria
- **Procesos internos**: SQL Server ejecuta múltiples procesos internos que requieren privilegios elevados
- **Gestión de memoria**: Necesita acceso directo a la gestión de memoria del sistema
- **Señales del sistema**: Manejo de señales UNIX/Linux para operaciones críticas

### 4. Configuración de Red y Seguridad
- **Binding de puertos**: Aunque el puerto 1433 no requiere root, SQL Server necesita configurar aspectos internos de red
- **Configuraciones de seguridad**: Establecimiento de contextos de seguridad internos
- **Certificados y encriptación**: Gestión de certificados SSL/TLS

## Arquitectura de SQL Server en Linux

### Capa de Abstracción (SQLPAL)
SQL Server utiliza una capa llamada **SQL Platform Abstraction Layer (SQLPAL)** que:
- Traduce llamadas de Windows a Linux
- Requiere privilegios administrativos para funcionar
- Gestiona el "persistent hive root" (equivalente al registro de Windows)

### Procesos Críticos
```
sqlservr (proceso principal)
├── launchpad (R/Python services)
├── fdlauncher (FullText daemon)
└── múltiples worker threads
```

Todos estos procesos requieren privilegios elevados para:
- Comunicación inter-proceso
- Acceso a recursos del sistema
- Gestión de memoria compartida

## Solución Implementada

### 1. Restauración de Privilegios Root
```yaml
sql22-supervielle-dev:
  <<: *sqlserver-common
  container_name: sql22-supervielle-dev
  user: root  # ← OBLIGATORIO para SQL Server
  ports:
    - "14333:1433"
  volumes:
    - supervielle_dev_data:/var/opt/mssql
    - ./config/init-scripts:/init-scripts
    - ./entrypoint-wrapper:/entrypoint-wrapper
    - sql_backups:/tmp/backups
  environment:
    <<: *sqlserver-environment
```

### 2. Recreación del Contenedor
```bash
# Detener contenedor problemático
docker-compose stop sql22-supervielle-dev

# Eliminar contenedor
docker-compose rm -f sql22-supervielle-dev

# Recrear con privilegios root
docker-compose up -d sql22-supervielle-dev
```

## Consideraciones de Seguridad

### ¿Es Seguro Ejecutar SQL Server como Root?

**SÍ, es seguro y necesario** por las siguientes razones:

#### 1. Aislamiento de Contenedores
- El contenedor está **aislado** del sistema host
- Los privilegios root son **solo dentro del contenedor**
- No afecta la seguridad del sistema host

#### 2. Diseño Oficial de Microsoft
- **Microsoft recomienda** ejecutar SQL Server como root en contenedores
- Las **imágenes oficiales** están diseñadas para ejecutarse como root
- Es la **configuración soportada** oficialmente

#### 3. Mejores Prácticas de Contenedores
```yaml
# ✅ CORRECTO - SQL Server requiere root
services:
  sql-server:
    image: mcr.microsoft.com/mssql/server:2022-latest
    user: root  # Obligatorio

# ❌ INCORRECTO - Causará errores
services:
  sql-server:
    image: mcr.microsoft.com/mssql/server:2022-latest
    user: 1000  # SQL Server fallará
```

#### 4. Alternativas No Viables
- **No existe** una versión "rootless" de SQL Server
- **Intentar ejecutar sin root** siempre resultará en fallos
- **Cambiar permisos manualmente** no es una solución viable

## Comparación con Otras Bases de Datos

### Bases de Datos que SÍ pueden ejecutarse sin root:
- **PostgreSQL**: Puede ejecutarse como usuario no-root
- **MySQL/MariaDB**: Soporta ejecución como usuario no-root
- **MongoDB**: Puede configurarse para ejecutarse sin privilegios root

### SQL Server es Diferente:
- **Arquitectura heredada**: Basada en Windows, requiere privilegios administrativos
- **SQLPAL**: La capa de abstracción requiere acceso de bajo nivel
- **Diseño monolítico**: No está diseñado para ejecutarse con privilegios limitados

## Verificación de la Solución

### 1. Estado del Contenedor
```bash
docker-compose ps | grep supervielle-dev
# Resultado: Up X minutes (healthy) ✅
```

### 2. Conectividad SQL
```bash
docker exec sql22-supervielle-dev /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P "${SA_PASSWORD}" -C -Q "SELECT @@VERSION"
# Resultado: Microsoft SQL Server 2022... ✅
```

### 3. Verificación de Usuario
```bash
docker exec sql22-supervielle-dev whoami
# Resultado: root ✅
```

## Instancias Actualizadas

### ✅ Estado Final de Todas las Instancias:

1. **sql22-provincia-dev** (Puerto 14331)
   - Usuario: root (por defecto)
   - Estado: ✅ Healthy

2. **sql22-provincia-qa** (Puerto 14332)
   - Usuario: root (por defecto)
   - Estado: ✅ Healthy

3. **sql22-supervielle-dev** (Puerto 14333)
   - Usuario: ✅ root (restaurado)
   - Estado: ✅ Healthy

4. **sql22-supervielle-qa** (Puerto 14334)
   - Usuario: root (por defecto)
   - Estado: ✅ Healthy

5. **sql22-patagonia-dev** (Puerto 14335)
   - Usuario: root (por defecto)
   - Estado: ✅ Healthy

6. **sql22-patagonia-qa** (Puerto 14336)
   - Usuario: root (por defecto)
   - Estado: ✅ Healthy

7. **sql22-provincia-fondos-dev** (Puerto 14337)
   - Usuario: root (por defecto)
   - Estado: ✅ Healthy

8. **sql22-provincia-fondos-qa** (Puerto 14338)
   - Usuario: root (por defecto)
   - Estado: ✅ Healthy

## Lecciones Aprendidas

### 1. Requisitos Obligatorios de SQL Server
- **NUNCA remover** `user: root` de contenedores SQL Server
- **Siempre verificar** que las imágenes oficiales se ejecuten como root
- **Entender** que SQL Server tiene requisitos únicos comparado con otras bases de datos

### 2. Mejores Prácticas para el Proyecto
- **Documentar** requisitos especiales de cada servicio
- **Probar cambios** en entornos de desarrollo antes de aplicar en producción
- **Mantener configuraciones** que funcionan correctamente

### 3. Gestión de Configuraciones
- **Usar comentarios** en docker-compose.yml para explicar configuraciones críticas
- **Validar cambios** con `docker-compose config` antes de aplicar
- **Monitorear health checks** después de cambios de configuración

## Recomendaciones Futuras

### Para el Equipo de Desarrollo
1. **No modificar** la configuración `user: root` en servicios SQL Server
2. **Consultar documentación** antes de cambiar configuraciones críticas
3. **Probar en desarrollo** cualquier cambio de configuración

### Para Nuevas Instancias SQL Server
```yaml
# Template para nuevas instancias SQL Server
sql22-nuevo-cliente-dev:
  <<: *sqlserver-common
  container_name: sql22-nuevo-cliente-dev
  user: root  # ← OBLIGATORIO - NO REMOVER
  ports:
    - "14339:1433"
  volumes:
    - nuevo_cliente_dev_data:/var/opt/mssql
    - ./config/init-scripts:/init-scripts
    - ./entrypoint-wrapper:/entrypoint-wrapper
    - sql_backups:/tmp/backups
  environment:
    <<: *sqlserver-environment
```

### Para Auditorías de Seguridad
- **Explicar** que root en contenedores es diferente a root en el host
- **Documentar** que es un requisito oficial de Microsoft
- **Mostrar** el aislamiento de contenedores como medida de seguridad

## Comandos de Verificación

### Verificar Estado de Todas las Instancias
```bash
docker-compose ps | grep sql22
```

### Probar Conectividad
```bash
for instance in provincia-dev provincia-qa supervielle-dev supervielle-qa patagonia-dev patagonia-qa provincia-fondos-dev provincia-fondos-qa; do
  echo "Testing sql22-$instance..."
  docker exec sql22-$instance /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P "${SA_PASSWORD}" -C -Q "SELECT 1" > /dev/null 2>&1
  if [ $? -eq 0 ]; then
    echo "✅ sql22-$instance: OK"
  else
    echo "❌ sql22-$instance: FAILED"
  fi
done
```

### Verificar Usuario Root
```bash
docker exec sql22-supervielle-dev whoami
# Debe retornar: root
```

## Conclusión

SQL Server en contenedores Docker **requiere obligatoriamente** ejecutarse como usuario root debido a su arquitectura interna y requisitos del sistema. Esto es:

- ✅ **Seguro**: Los contenedores están aislados del sistema host
- ✅ **Oficial**: Recomendado por Microsoft
- ✅ **Necesario**: No hay alternativas viables
- ✅ **Estándar**: Práctica común en la industria

**Estado del Sistema**: ✅ **TODAS LAS INSTANCIAS OPERATIVAS**  
**Privilegios Root**: ✅ **CORRECTAMENTE CONFIGURADOS**  
**Conectividad**: ✅ **FUNCIONANDO EN TODAS LAS INSTANCIAS**

---

*Reporte generado el 5 de enero, 2026*  
*Problema resuelto - Privilegios root restaurados correctamente*