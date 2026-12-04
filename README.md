# Opiniones de clientes

Solución .NET 8 del proyecto de Electiva I. La Actividad 1 extrae encuestas desde CSV, reseñas desde SQL Server y comentarios desde la API. El proyecto `Opiniones.Carga` incorpora la carga de dimensiones de `OpinionesClientesDW` con ADO.NET y procedimientos almacenados.

## Ejecutar la carga de dimensiones

1. Usa la misma instancia de SQL Server que en las prácticas anteriores. Debe contener `OpinionesClientesDB` con sus catálogos y opiniones ya validados. El usuario necesita leer esas tablas y desplegar los objetos en el DW. La aplicación se conecta con la cuenta que tenga acceso a ambas bases.
2. En SSMS abre y ejecuta completo (F5) `SQL/01_crear_OpinionesClientesDW.sql`. Es el script del modelo estrella. Después ejecuta `SQL/02_procedimientos_dimensiones.sql` para instalar los procedimientos y el catálogo de entrada `stg.Eventos`.
3. En una terminal PowerShell, desde la carpeta de la solución, ejecuta los comandos siguientes. Ajusta el nombre del servidor al de tu instancia local.

```powershell
$env:ConnectionStrings__OpinionesClientesDW = 'Server=localhost\SQLEXPRESS;Database=OpinionesClientesDW;Integrated Security=True;Encrypt=True;TrustServerCertificate=True;'
dotnet build .\Opiniones.Actividad1.sln
dotnet run --project .\Opiniones.Carga --no-build
```

4. Consulta las seis filas del resumen. Cada una muestra las inserciones, las actualizaciones y el total de la tabla al confirmar la transacción. Repite el último comando con el origen sin cambios para verificar cero inserciones y actualizaciones.
5. Abre `SQL/03_verificar_dimensiones.sql` en SSMS. El bloque A compara los tamaños y cuenta los hechos. B y C muestran registros. D cuenta claves de origen sin correspondencia. El catálogo del DW incorpora el estado adicional `Pendiente`.

## Origen de los datos

| Dimensión | Fuente |
| --- | --- |
| DimCliente | Clientes de la base transaccional. País, grupo de edad y tipo de cliente admiten NULL. |
| DimProducto | Productos y Categorias. Se conserva el identificador del producto. |
| DimFuente | FuenteDatos. En este proyecto CSV corresponde a Encuesta, Web a ResenaWeb y Red Social a RedSocial. |
| DimFecha | Días distintos de las opiniones aceptadas en la tabla transaccional Opiniones. |
| DimClasificacion | Catálogo fijo del modelo. El origen se valida por nombre y Pendiente tiene la clave 4. |
| DimEvento | Eventos verificados registrados en OpinionesClientesDW.stg.Eventos. Los archivos de la práctica no traen un catálogo de campañas. |

Los identificadores del staging JSONL de la extracción pueden carecer de correspondencia en los catálogos. Por eso la carga usa los registros consolidados en SQL Server. Se ejecuta de forma independiente de la API y del Worker de extracción. Las modificaciones descriptivas se aplican a la fila existente (tipo 1). Una excepción durante la carga revierte la transacción completa.

## Ejecutar la carga de hechos

1. Carga primero las dimensiones. Después ejecuta completo `SQL/04_carga_hechos.sql` en SSMS, en la misma instancia. Usa una cuenta con permiso para crear el índice en la base de origen y los objetos en el DW.
2. Con la misma variable de conexión del paso de dimensiones, compila y ejecuta el modo `hechos`.

```powershell
dotnet build .\Opiniones.Actividad1.sln
dotnet run --project .\Opiniones.Carga --no-build -- hechos
```

3. Ejecuta `SQL/05_verificar_hechos.sql`. El bloque A compara el origen con el DW, B muestra los hechos y los indicadores, C comprueba duplicados y D enumera los índices. Antes de cargar, puedes ejecutar el bloque E con el plan real activado y comprobar que devuelve los registros pendientes.

Cada fila de `HechoOpiniones` representa una opinión validada de `OpinionesClientesDB.dbo.Opiniones`. SQL Server resuelve las claves del DW y compara los valores que entran en el hecho. Solo las opiniones nuevas o modificadas se envían al procedimiento por lotes de hasta 500 filas, mediante el tipo tabla `dbo.OpinionParaHecho`. Un cliente no identificado queda como NULL y una clasificación ausente se registra como Pendiente. Si falta una dimensión requerida para una opinión, la consola cuenta esa fila como pendiente.

El hecho conserva el puntaje, la fecha, las claves y los identificadores de origen. El texto completo se consulta en la OLTP por `IdOpinionOLTP`. El script permite NULL en el campo `Comentario` que ya existía. SQL Server asigna la clave y la fecha de primera carga. `EventoKey` se incorpora cuando existe una asociación verificada. El índice de origen cubre la consulta sin incluir el texto de las opiniones. El almacén usa el índice único de `IdOpinionOLTP` para localizar un hecho existente y conservar su clave al actualizarlo.
