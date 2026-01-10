# Guía de Usuario - Dashboard de Monitoreo de Backups

## Acceso al Dashboard

### Requisitos Previos
- El stack de monitoreo debe estar ejecutándose (Grafana, Loki, Promtail)
- Acceso de red al servidor donde está desplegado el sistema

### Acceso a Grafana
1. **URL de Acceso**: `http://localhost:3000` (o la IP del servidor)
2. **Credenciales por Defecto**:
   - Usuario: `admin`
   - Contraseña: `admin` (cambiar en primer acceso)

### Navegación Inicial
1. Después del login, verá el dashboard principal de Grafana
2. En el menú lateral izquierdo, seleccione **"Dashboards"**
3. Busque y seleccione **"SQL Server Backup Monitoring"**

## Estructura del Dashboard

### Panel Principal: Estado Actual de Backups
**Ubicación**: Parte superior izquierda
**Tipo**: Stat Panel
**Propósito**: Muestra el estado de la última ejecución de backup por instancia

**Interpretación de Colores**:
- 🟢 **Verde**: Backup exitoso reciente (últimas 24 horas)
- 🔴 **Rojo**: Backup fallido o sin backup en 24+ horas
- 🟡 **Amarillo**: Backup en progreso o estado incierto

**Información Mostrada**:
- Nombre de la instancia SQL
- Timestamp del último backup
- Estado (Success/Failed/Missing)

### Panel de Logs Recientes
**Ubicación**: Parte superior derecha
**Tipo**: Logs Panel
**Propósito**: Muestra los logs más recientes del sistema de backup

**Filtros Disponibles**:
- **Nivel de Log**: INFO, NOTICE, ERROR, WARN
- **Instancia**: Filtrar por instancia SQL específica
- **Rango de Tiempo**: Últimas 1h, 6h, 24h, 7d

### Panel de Tendencias de Duración
**Ubicación**: Fila central
**Tipo**: Time Series
**Propósito**: Muestra la evolución del tiempo de backup por instancia

**Métricas Visualizadas**:
- Tiempo de ejecución en minutos
- Líneas separadas por instancia SQL
- Tendencias a lo largo del tiempo

**Interpretación**:
- **Líneas ascendentes**: Incremento en tiempo de backup (posible degradación)
- **Líneas estables**: Rendimiento consistente
- **Picos aislados**: Problemas puntuales

### Panel de Métricas por Instancia
**Ubicación**: Parte inferior
**Tipo**: Table
**Propósito**: Comparación detallada entre instancias

**Columnas Disponibles**:
- **Instancia**: Nombre de la instancia SQL
- **Último Backup**: Timestamp del último backup exitoso
- **Duración**: Tiempo promedio de backup
- **Tamaño**: Tamaño promedio de archivos de backup
- **Ratio Compresión**: Eficiencia de compresión ZSTD
- **Estado**: Estado actual (Success/Failed/Warning)

## Navegación y Controles

### Selector de Tiempo
**Ubicación**: Esquina superior derecha
**Opciones Comunes**:
- **Last 1 hour**: Para monitoreo en tiempo real
- **Last 24 hours**: Para revisión diaria
- **Last 7 days**: Para análisis de tendencias
- **Last 30 days**: Para análisis histórico

### Refresh Automático
**Ubicación**: Junto al selector de tiempo
**Opciones**:
- **5s**: Para monitoreo activo durante backups
- **30s**: Para supervisión general
- **5m**: Para revisión periódica
- **Off**: Sin refresh automático

### Filtros Globales
**Ubicación**: Parte superior del dashboard
**Filtros Disponibles**:
- **Instance**: Seleccionar instancia(s) específica(s)
- **Environment**: dev, qa, prod
- **Client**: supervielle, provincia, patagonia

## Interpretación de Métricas

### Métricas de Tiempo
- **Duración Normal**: 1-5 minutos para bases de datos pequeñas
- **Duración Elevada**: >10 minutos (investigar causas)
- **Duración Crítica**: >30 minutos (posible problema)

### Métricas de Tamaño
- **Tamaño Típico**: Varía según el contenido de la base de datos
- **Cambios Significativos**: >50% de variación (investigar)
- **Crecimiento Sostenido**: Tendencia ascendente normal

### Ratios de Compresión
- **Ratio Bueno**: 60-80% de compresión
- **Ratio Excelente**: >80% de compresión
- **Ratio Bajo**: <50% (revisar configuración)

## Acciones Comunes

### Investigar un Backup Fallido
1. Identificar la instancia con estado rojo en el panel principal
2. Hacer clic en el panel de logs recientes
3. Filtrar por la instancia específica
4. Cambiar el filtro de nivel a "ERROR" y "WARN"
5. Revisar los mensajes de error detallados

### Analizar Tendencias de Rendimiento
1. Observar el panel de tendencias de duración
2. Identificar instancias con tendencias ascendentes
3. Usar el selector de tiempo para ver períodos más largos
4. Correlacionar con el panel de métricas por instancia

### Comparar Rendimiento Entre Instancias
1. Revisar la tabla de métricas por instancia
2. Ordenar por columna de duración o tamaño
3. Identificar instancias con rendimiento atípico
4. Usar filtros para comparar instancias similares

## Personalización del Dashboard

### Modificar Rangos de Tiempo
1. Hacer clic en el título de cualquier panel
2. Seleccionar "Edit"
3. En la pestaña "Query", ajustar el rango de tiempo
4. Guardar los cambios

### Agregar Filtros Adicionales
1. Hacer clic en el ícono de configuración del dashboard
2. Seleccionar "Variables"
3. Agregar nueva variable con query LogQL
4. Aplicar la variable a los paneles deseados

### Configurar Alertas Visuales
1. Editar el panel deseado
2. Ir a la pestaña "Alert"
3. Configurar condiciones de alerta
4. Definir umbrales y acciones

## Resolución de Problemas Comunes

### Dashboard No Muestra Datos
**Posibles Causas**:
- Loki no está recibiendo logs
- Promtail no está funcionando
- Queries incorrectas

**Solución**:
1. Verificar estado de servicios: `docker-compose ps`
2. Revisar logs de Promtail: `docker-compose logs promtail`
3. Probar conectividad a Loki: `curl http://localhost:3100/ready`

### Métricas Inconsistentes
**Posibles Causas**:
- Parsing de logs incorrecto
- Cambios en formato de logs
- Problemas de timezone

**Solución**:
1. Revisar configuración de Promtail
2. Verificar formato de logs en contenedor de backup
3. Ajustar regex patterns si es necesario

### Performance Lenta del Dashboard
**Posibles Causas**:
- Queries muy amplias en tiempo
- Demasiados datos en Loki
- Recursos insuficientes

**Solución**:
1. Reducir rango de tiempo por defecto
2. Implementar agregaciones en queries
3. Configurar retención de datos en Loki

## Mejores Prácticas

### Monitoreo Diario
- Revisar el dashboard cada mañana
- Verificar que todos los backups nocturnos fueron exitosos
- Investigar inmediatamente cualquier fallo

### Análisis Semanal
- Revisar tendencias de rendimiento
- Identificar patrones de crecimiento
- Planificar optimizaciones si es necesario

### Mantenimiento Mensual
- Limpiar logs antiguos
- Revisar configuración de alertas
- Actualizar documentación si hay cambios

Esta guía proporciona una base sólida para el uso efectivo del dashboard de monitoreo de backups. Para consultas específicas o problemas no cubiertos, consulte la documentación de troubleshooting.