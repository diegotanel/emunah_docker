PRINT 'Creando login $(APP_USER)';
GO

-- Crear LOGIN si no existe
IF NOT EXISTS (SELECT 1 FROM sys.server_principals WHERE name = '$(APP_USER)')
BEGIN
    CREATE LOGIN [$(APP_USER)] WITH PASSWORD = '$(APP_PASSWORD)', CHECK_POLICY = OFF;
END
GO

-- Crear USER en master si no existe
USE master;
GO
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = '$(APP_USER)')
BEGIN
    CREATE USER [$(APP_USER)] FOR LOGIN [$(APP_USER)];
END
GO

-- Hacerlo sysadmin
ALTER SERVER ROLE sysadmin ADD MEMBER [$(APP_USER)];
GO
