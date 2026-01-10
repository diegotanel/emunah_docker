PRINT 'Creando login $(EMUNAH_USER)';
GO

-- Crear LOGIN si no existe
IF NOT EXISTS (SELECT 1 FROM sys.server_principals WHERE name = '$(EMUNAH_USER)')
BEGIN
    EXEC('CREATE LOGIN [$(EMUNAH_USER)] WITH PASSWORD = ''$(EMUNAH_PASSWORD)'', CHECK_POLICY = OFF;');
END
GO

-- Crear USER en master si no existe
USE master;
GO
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = '$(EMUNAH_USER)')
BEGIN
    EXEC('CREATE USER [$(EMUNAH_USER)] FOR LOGIN [$(EMUNAH_USER)];');
END
GO

-- Hacerlo sysadmin
ALTER SERVER ROLE sysadmin ADD MEMBER [$(EMUNAH_USER)];
GO

