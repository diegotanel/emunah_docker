# Documentación del Sistema de Monitoreo de Backups

## Introducción

Esta documentación cubre el sistema completo de monitoreo de backups para SQL Server, incluyendo configuración, uso, troubleshooting y mantenimiento.

## Estructura de la Documentación

### 📊 [Guía de Usuario del Dashboard](backup-monitoring-user-guide.md)
**Propósito**: Guía completa para acceder y navegar el dashboard de Grafana
**Audiencia**: Administradores de base de datos, operadores de sistemas
**Contenido**:
- Acceso a Grafana y navegación inicial
- Explicación detallada de cada panel y métrica
- Interpretación de indicadores y colores
- Acciones comunes de monitoreo
- Personalización del dashboard

### 🔧 [Guía de Troubleshooting](backup-monitoring-troubleshooting.md)
**Propósito**: Procedimientos paso a paso para investigar y resolver problemas
**Audiencia**: Administradores de sistemas, equipo de soporte técnico
**Contenido**:
- Problemas comunes y sus soluciones
- Queries específicas para diferentes tipos de incidentes
- Scripts de diagnóstico
- Herramientas de verificación
- Procedimientos de escalación

### 🚨 [Configuración de Alertas](backup-monitoring-alerts-guide.md)
**Propósito**: Guía completa para crear, modificar y gestionar alertas
**Audiencia**: Administradores de monitoreo, equipo de operaciones
**Contenido**:
- Configuración de reglas de alerta
- Canales de notificación (Email, Slack, Webhook)
- Testing y validación de alertas
- Gestión de silenciamientos
- Mejores prácticas

### 🛠️ [Procedimientos de Mantenimiento](backup-monitoring-maintenance.md)
**Propósito**: Mantenimiento rutinario y optimización del sistema
**Audiencia**: Administradores de infraestructura, equipo de mantenimiento
**Contenido**:
- Cronograma de mantenimiento (diario, semanal, mensual)
- Limpieza de datos y optimización
- Backup de configuraciones
- Procedimientos de emergencia
- Automatización con cron jobs

## Arquitectura del Sistema

```mermaid
graph TB
    A[SQL Server Instances] --> B[mssql-backup-full Container]
    B --> C[Docker Logging Driver]
    B --> D[Log Files]
    
    C --> E[Loki]
    D --> F[Promtail]
    F --> E
    
    E --> G[Grafana]
    G --> H[Dashboards]
    G --> I[Alerts]
    
    I --> J[Email Notifications]
    I --> K[Slack Notifications]
    I --> L[Webhook Notifications]
    
    subgraph "Monitoring Stack"
        E
        F
        G
    end
    
    subgraph "Visualization"
        H
        I
    end
    
    subgraph "Notifications"
        J
        K
        L
    end
```

## Componentes del Sistema

### Servicios Principales
- **Grafana** (puerto 3000): Visualización y dashboards
- **Loki** (puerto 3100): Agregación y almacenamiento de logs
- **Promtail**: Recolección de logs desde contenedores y archivos
- **mssql-backup-full**: Contenedor de backup con logging estructurado

### Fuentes de Datos
- Logs de contenedores Docker (via Loki driver)
- Archivos de log del sistema de backup
- Métricas extraídas de logs estructurados

## Acceso Rápido

### URLs de Servicios
- **Grafana**: http://localhost:3000 (admin/admin)
- **Loki API**: http://localhost:3100
- **Dashboard Principal**: http://localhost:3000/d/backup-monitoring

### Comandos Útiles
```bash
# Verificar estado de servicios
docker-compose ps

# Ver logs de backup en tiempo real
docker-compose logs -f mssql-backup-full

# Verificar conectividad del stack
curl -f http://localhost:3000/api/health  # Grafana
curl -f http://localhost:3100/ready       # Loki

# Ejecutar backup manual
docker exec mssql-backup-full backup-now
```

### Queries LogQL Comunes
```logql
# Ver todos los logs de backup
{service="mssql-backup"}

# Solo errores
{service="mssql-backup"} |= "ERROR"

# Backups exitosos recientes
{service="mssql-backup"} |= "completed successfully" [24h]

# Filtrar por instancia específica
{service="mssql-backup"} |~ "sql22-supervielle-dev"
```

## Flujo de Trabajo Típico

### Monitoreo Diario
1. **Acceder al Dashboard**: http://localhost:3000/d/backup-monitoring
2. **Verificar Estado**: Revisar panel de estado actual (verde = OK, rojo = problema)
3. **Revisar Alertas**: Verificar si hay alertas activas
4. **Investigar Problemas**: Usar logs recientes para detalles de errores

### Investigación de Problemas
1. **Identificar el Problema**: Panel de estado o alerta recibida
2. **Consultar Logs**: Usar filtros por instancia y nivel de error
3. **Aplicar Solución**: Seguir procedimientos de troubleshooting
4. **Verificar Resolución**: Confirmar que el problema se resolvió

### Mantenimiento Rutinario
1. **Verificación Semanal**: Ejecutar scripts de limpieza
2. **Revisión Mensual**: Backup de configuraciones y optimización
3. **Auditoría Trimestral**: Actualizar componentes y revisar capacidad

## Alertas Configuradas

### Alertas Críticas
- **Backup Failed**: Fallo inmediato en backup (5 min)
- **Monitoring System Failure**: Fallo del sistema de monitoreo (5 min)

### Alertas de Warning
- **Missing Backup**: Sin backup en 25+ horas
- **Backup Size Anomaly**: Cambio significativo en tamaño (>50%)

### Canales de Notificación
- **Email**: Para alertas críticas y warnings
- **Slack**: Para notificaciones de equipo (opcional)
- **Webhook**: Para integración con sistemas externos (opcional)

## Métricas Principales

### Métricas de Estado
- **Estado de Backup**: Success/Failed/Missing por instancia
- **Última Ejecución**: Timestamp del último backup exitoso
- **Tendencias**: Historial de éxitos/fallos

### Métricas de Performance
- **Duración**: Tiempo de ejecución por backup
- **Tamaño**: Tamaño de archivos de backup comprimidos
- **Compresión**: Ratio de compresión ZSTD
- **Recursos**: CPU, memoria, I/O durante backups

## Resolución de Problemas Comunes

### Dashboard Sin Datos
1. Verificar que Loki esté ejecutándose: `curl http://localhost:3100/ready`
2. Verificar que Promtail esté enviando logs
3. Revisar configuración de datasource en Grafana

### Backup Fallido
1. Revisar logs de error en el panel de logs recientes
2. Verificar conectividad con instancia SQL Server
3. Verificar espacio en disco disponible
4. Consultar guía de troubleshooting detallada

### Alertas No Funcionan
1. Verificar configuración de reglas de alerta
2. Probar canales de notificación
3. Revisar logs de Grafana para errores

## Mejores Prácticas

### Monitoreo
- Revisar el dashboard diariamente
- Configurar alertas apropiadas para su entorno
- Mantener umbrales realistas basados en datos históricos
- Documentar procedimientos específicos de su organización

### Mantenimiento
- Ejecutar limpieza de logs semanalmente
- Hacer backup de configuraciones mensualmente
- Probar procedimientos de recuperación regularmente
- Mantener documentación actualizada

### Seguridad
- Cambiar credenciales por defecto de Grafana
- Configurar acceso basado en roles
- Usar HTTPS en producción
- Auditar accesos regularmente

## Soporte y Contacto

### Documentación Técnica
- [Grafana Documentation](https://grafana.com/docs/)
- [Loki Documentation](https://grafana.com/docs/loki/)
- [Promtail Documentation](https://grafana.com/docs/loki/latest/clients/promtail/)

### Escalación
1. **Nivel 1**: Consultar esta documentación
2. **Nivel 2**: Contactar administrador de sistemas
3. **Nivel 3**: Escalar a equipo de infraestructura
4. **Nivel 4**: Contactar soporte técnico especializado

### Contribuciones
Para mejoras o correcciones a esta documentación:
1. Crear issue describiendo el problema o mejora
2. Proponer cambios específicos
3. Actualizar documentación relevante
4. Probar cambios en entorno de desarrollo

---

**Última Actualización**: $(date +%Y-%m-%d)
**Versión**: 1.0
**Mantenido por**: Equipo de Infraestructura y Base de Datos