# SQL Servers - Docker Compose

## Instancias Configuradas

| Cliente | Ambiente | Puerto | Container Name |
|---------|----------|--------|----------------|
| Provincia | DEV | 14331 | sql22-provincia-dev |
| Provincia | QA | 14332 | sql22-provincia-qa |
| Supervielle | DEV | 14333 | sql22-supervielle-dev |
| Supervielle | QA | 14334 | sql22-supervielle-qa |
| Patagonia | DEV | 14335 | sql22-patagonia-dev |
| Patagonia | QA | 14336 | sql22-patagonia-qa |

## Credenciales

- **Usuario SA:** `sa` / `Surecomp202!`
- **Usuario SGM:** `sgmmaster` / `sgm1562$admin`

## Comandos Rápidos

```bash
# Dar permisos de ejecución
chmod +x scripts/*.sh

# Configurar sistema (una vez)
./scripts/setup-ubuntu.sh

# Iniciar todas las instancias
./scripts/manage-instances.sh start

# Verificar estado
./scripts/manage-instances.sh health

# Monitor web
./scripts/manage-instances.sh monitor
