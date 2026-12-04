USE OpinionesClientesDW;
GO

-- A. Comparación antes y después de ejecutar el programa de carga.
EXEC dbo.usp_ResumenHechoOpiniones;
GO

-- B. Muestra de los hechos y sus dimensiones.
SELECT TOP (10) h.OpinionKey, h.IdOpinionOLTP, p.Nombre AS Producto,
       f.TipoFuente, d.Fecha, cl.Nombre AS Clasificacion, h.PuntajeSatisfaccion
FROM dbo.HechoOpiniones AS h
JOIN dbo.DimProducto AS p ON p.ProductoKey = h.ProductoKey
JOIN dbo.DimFuente AS f ON f.FuenteKey = h.FuenteKey
JOIN dbo.DimFecha AS d ON d.FechaKey = h.FechaKey
JOIN dbo.DimClasificacion AS cl ON cl.ClasificacionKey = h.ClasificacionKey
ORDER BY h.IdOpinionOLTP;

SELECT f.TipoFuente, cl.Nombre AS Clasificacion, COUNT_BIG(*) AS TotalOpiniones,
       CAST(AVG(CONVERT(DECIMAL(10, 2), h.PuntajeSatisfaccion)) AS DECIMAL(10, 2)) AS PuntajePromedio
FROM dbo.HechoOpiniones AS h
JOIN dbo.DimFuente AS f ON f.FuenteKey = h.FuenteKey
JOIN dbo.DimClasificacion AS cl ON cl.ClasificacionKey = h.ClasificacionKey
GROUP BY f.TipoFuente, cl.Nombre
ORDER BY f.TipoFuente, cl.Nombre;
GO

-- C. Duplicados, comentarios copiados y eventos asociados.
SELECT
    (SELECT COUNT_BIG(*) FROM (
        SELECT IdOpinionOLTP FROM dbo.HechoOpiniones GROUP BY IdOpinionOLTP HAVING COUNT_BIG(*) > 1
    ) AS x) AS IdsDuplicados,
    (SELECT COUNT_BIG(*) FROM (
        SELECT FuenteKey, IdRegistroOrigen FROM dbo.HechoOpiniones
        GROUP BY FuenteKey, IdRegistroOrigen HAVING COUNT_BIG(*) > 1
    ) AS x) AS RegistrosDuplicadosPorFuente,
    COUNT_BIG(CASE WHEN Comentario IS NOT NULL THEN 1 END) AS HechosConTexto,
    COUNT_BIG(EventoKey) AS HechosConEvento
FROM dbo.HechoOpiniones;
GO

-- D. Índices que respaldan la lectura y la búsqueda por identificador.
SELECT N'OpinionesClientesDB' AS BaseDatos, name AS Indice
FROM OpinionesClientesDB.sys.indexes
WHERE object_id = OBJECT_ID(N'OpinionesClientesDB.dbo.Opiniones', N'U')
  AND name = N'IX_Opiniones_CargaHecho'
UNION ALL
SELECT N'OpinionesClientesDW', name
FROM sys.indexes
WHERE object_id = OBJECT_ID(N'dbo.HechoOpiniones', N'U')
  AND name IN (N'UQ_HechoOpiniones_Origen', N'UQ_HechoOpiniones_Fuente_Registro',
               N'IX_HechoOpiniones_Fecha_Producto')
ORDER BY BaseDatos, Indice;
GO

-- E. Ejecuta solo este bloque con Include Actual Execution Plan activado.
EXEC dbo.usp_LeerOpinionesParaHechos @DespuesDe = NULL, @TamanoLote = 500;
GO
