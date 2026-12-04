USE OpinionesClientesDW;
GO

-- El comentario completo queda en la OLTP. Los hechos anteriores conservan su valor.
IF EXISTS (
    SELECT 1 FROM sys.columns
    WHERE object_id = OBJECT_ID(N'dbo.HechoOpiniones')
      AND name = N'Comentario' AND is_nullable = 0
)
    ALTER TABLE dbo.HechoOpiniones ALTER COLUMN Comentario NVARCHAR(MAX) NULL;
GO

IF NOT EXISTS (
    SELECT 1 FROM OpinionesClientesDB.sys.indexes
    WHERE object_id = OBJECT_ID(N'OpinionesClientesDB.dbo.Opiniones', N'U')
      AND name = N'IX_Opiniones_CargaHecho'
)
    CREATE INDEX IX_Opiniones_CargaHecho
        ON OpinionesClientesDB.dbo.Opiniones (IdOpinion)
        INCLUDE (IdProducto, IdCliente, IdFuente, Fecha, IdClasificacion,
                 IdRegistroOrigen, PuntajeSatisfaccion);
GO

IF TYPE_ID(N'dbo.OpinionParaHecho') IS NULL
    EXEC(N'CREATE TYPE dbo.OpinionParaHecho AS TABLE
    (
        IdOpinionOLTP BIGINT PRIMARY KEY,
        ProductoKey INT NOT NULL,
        ClienteKey INT NULL,
        FuenteKey INT NOT NULL,
        FechaKey INT NOT NULL,
        ClasificacionKey TINYINT NOT NULL,
        IdRegistroOrigen NVARCHAR(100) NOT NULL,
        FechaOpinion DATETIME2(0) NOT NULL,
        PuntajeSatisfaccion TINYINT NULL
    );');
GO

CREATE OR ALTER VIEW dbo.vw_OpinionesParaHechos
AS
    WITH Mapeadas AS (
        SELECT o.IdOpinion AS IdOpinionOLTP, p.ProductoKey, c.ClienteKey, f.FuenteKey,
               d.FechaKey, co.ClasificacionKey, o.IdRegistroOrigen COLLATE DATABASE_DEFAULT AS IdRegistroOrigen,
               o.Fecha AS FechaOpinion, o.PuntajeSatisfaccion,
               CASE WHEN p.ProductoKey IS NULL OR f.FuenteKey IS NULL OR d.FechaKey IS NULL
                         OR co.ClasificacionKey IS NULL
                         OR (o.IdCliente IS NOT NULL AND c.ClienteKey IS NULL)
                    THEN 1 ELSE 0 END AS SinDimensiones
        FROM OpinionesClientesDB.dbo.Opiniones AS o
        LEFT JOIN dbo.DimProducto AS p ON p.IdProductoOLTP = o.IdProducto
        LEFT JOIN dbo.DimCliente AS c ON c.IdClienteOLTP = o.IdCliente
        LEFT JOIN dbo.DimFuente AS f ON f.IdFuenteOLTP = o.IdFuente COLLATE DATABASE_DEFAULT
        LEFT JOIN dbo.DimFecha AS d ON d.Fecha = CONVERT(DATE, o.Fecha)
        LEFT JOIN OpinionesClientesDB.dbo.Clasificaciones AS cl
            ON cl.IdClasificacion = o.IdClasificacion
        LEFT JOIN dbo.DimClasificacion AS co ON co.Nombre =
            CASE WHEN o.IdClasificacion IS NULL THEN N'Pendiente'
                 ELSE cl.Nombre COLLATE DATABASE_DEFAULT END
    )
    SELECT s.*,
           CASE WHEN s.SinDimensiones = 0 AND (h.IdOpinionOLTP IS NULL OR EXISTS (
               SELECT s.ProductoKey, s.ClienteKey, s.FuenteKey, s.FechaKey, s.ClasificacionKey,
                      s.IdRegistroOrigen COLLATE Latin1_General_100_BIN2, s.FechaOpinion, s.PuntajeSatisfaccion
               EXCEPT
               SELECT h.ProductoKey, h.ClienteKey, h.FuenteKey, h.FechaKey, h.ClasificacionKey,
                      h.IdRegistroOrigen COLLATE Latin1_General_100_BIN2, h.FechaOpinion, h.PuntajeSatisfaccion
           )) THEN 1 ELSE 0 END AS RequiereCarga
    FROM Mapeadas AS s
    LEFT JOIN dbo.HechoOpiniones AS h ON h.IdOpinionOLTP = s.IdOpinionOLTP;
GO

CREATE OR ALTER PROCEDURE dbo.usp_LeerOpinionesParaHechos
    @DespuesDe BIGINT,
    @TamanoLote INT
AS
BEGIN
    SET NOCOUNT ON;

    SELECT TOP (@TamanoLote)
           IdOpinionOLTP, ProductoKey, ClienteKey, FuenteKey, FechaKey, ClasificacionKey,
           IdRegistroOrigen, FechaOpinion, PuntajeSatisfaccion
    FROM dbo.vw_OpinionesParaHechos
    WHERE RequiereCarga = 1 AND (@DespuesDe IS NULL OR IdOpinionOLTP > @DespuesDe)
    ORDER BY IdOpinionOLTP
    OPTION (RECOMPILE);
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_CargarHechoOpiniones
    @Lote dbo.OpinionParaHecho READONLY
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF ISNULL(APPLOCK_MODE(N'public', N'OpinionesClientesDW.CargaDimensiones', N'Transaction'), N'NoLock') <> N'Exclusive'
        THROW 51004, N'La carga de hechos requiere la transacción y el bloqueo de la aplicación.', 1;

    UPDATE h
    SET ProductoKey = s.ProductoKey,
        ClienteKey = s.ClienteKey,
        FuenteKey = s.FuenteKey,
        FechaKey = s.FechaKey,
        ClasificacionKey = s.ClasificacionKey,
        IdRegistroOrigen = s.IdRegistroOrigen,
        FechaOpinion = s.FechaOpinion,
        PuntajeSatisfaccion = s.PuntajeSatisfaccion
    FROM dbo.HechoOpiniones AS h
    JOIN @Lote AS s ON s.IdOpinionOLTP = h.IdOpinionOLTP
    WHERE EXISTS (
        SELECT s.ProductoKey, s.ClienteKey, s.FuenteKey, s.FechaKey, s.ClasificacionKey,
               s.IdRegistroOrigen COLLATE Latin1_General_100_BIN2, s.FechaOpinion, s.PuntajeSatisfaccion
        EXCEPT
        SELECT h.ProductoKey, h.ClienteKey, h.FuenteKey, h.FechaKey, h.ClasificacionKey,
               h.IdRegistroOrigen COLLATE Latin1_General_100_BIN2, h.FechaOpinion, h.PuntajeSatisfaccion
    );
    DECLARE @Actualizadas BIGINT = ROWCOUNT_BIG();

    INSERT dbo.HechoOpiniones (
        IdOpinionOLTP, ProductoKey, ClienteKey, FuenteKey, FechaKey, ClasificacionKey,
        IdRegistroOrigen, FechaOpinion, PuntajeSatisfaccion
    )
    SELECT s.IdOpinionOLTP, s.ProductoKey, s.ClienteKey, s.FuenteKey, s.FechaKey, s.ClasificacionKey,
           s.IdRegistroOrigen, s.FechaOpinion, s.PuntajeSatisfaccion
    FROM @Lote AS s
    WHERE NOT EXISTS (
        SELECT 1 FROM dbo.HechoOpiniones AS h WHERE h.IdOpinionOLTP = s.IdOpinionOLTP
    );
    DECLARE @Insertadas BIGINT = ROWCOUNT_BIG();

    SELECT @Insertadas AS Insertadas, @Actualizadas AS Actualizadas;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_ResumenHechoOpiniones
AS
BEGIN
    SET NOCOUNT ON;

    SELECT COUNT_BIG(*) AS OpinionesValidasOrigen,
           COUNT_BIG(CASE WHEN SinDimensiones = 1 THEN 1 END) AS SinDimensiones,
           COUNT_BIG(CASE WHEN RequiereCarga = 1 THEN 1 END) AS PendientesDeCarga,
           (SELECT COUNT_BIG(*) FROM dbo.HechoOpiniones) AS TotalDW
    FROM dbo.vw_OpinionesParaHechos;
END;
GO
