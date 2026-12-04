using System.Text;
using Microsoft.Data.SqlClient;
using Opiniones.Fuentes;

Console.OutputEncoding = Encoding.UTF8;
var cargarHechos = args.Length == 1 && args[0].Equals("hechos", StringComparison.OrdinalIgnoreCase);
if (args.Length > 0 && !cargarHechos)
{
    Console.Error.WriteLine("Uso: ejecuta sin argumentos para cargar dimensiones o usa el argumento hechos.");
    return 1;
}

var conexion = Environment.GetEnvironmentVariable("ConnectionStrings__OpinionesClientesDW");
if (string.IsNullOrWhiteSpace(conexion))
{
    Console.Error.WriteLine("Define ConnectionStrings__OpinionesClientesDW en esta terminal.");
    return 1;
}

try
{
    if (cargarHechos)
    {
        var hecho = await new CargadorHechos(conexion).EjecutarAsync();
        Console.WriteLine("OpinionesClientesDW | Carga de hechos");
        Console.WriteLine($"Opiniones válidas en el origen: {hecho.Origen}");
        Console.WriteLine($"Filas enviadas: {hecho.Enviadas} | Lotes: {hecho.Lotes}");
        Console.WriteLine($"Insertadas: {hecho.Insertadas} | Actualizadas: {hecho.Actualizadas}");
        Console.WriteLine($"Pendientes por dimensiones: {hecho.SinDimensiones}");
        Console.WriteLine($"Cambios pendientes: {hecho.Pendientes} | Total DW: {hecho.Total}");
        Console.WriteLine("Transacción confirmada.");
        if (hecho.SinDimensiones > 0)
            Console.WriteLine("Ejecuta la carga de dimensiones y vuelve a cargar hechos.");

        return hecho.SinDimensiones == 0 && hecho.Pendientes == 0 ? 0 : 2;
    }

    var resultados = await new CargadorDimensiones(conexion).EjecutarAsync();
    Console.WriteLine("OpinionesClientesDW | Carga de dimensiones");
    Console.WriteLine($"{"Dimensión",-19} {"Insertadas",10} {"Actualizadas",12} {"Total DW",9}");
    foreach (var fila in resultados)
        Console.WriteLine($"{fila.Dimension,-19} {fila.Insertadas,10} {fila.Actualizadas,12} {fila.Total,9}");

    Console.WriteLine("Transacción confirmada.");
    if (resultados.Any(f => f.Dimension == "DimEvento" && f.Total == 0))
        Console.WriteLine("DimEvento sin filas: no hay eventos en el catálogo de entrada.");
    return 0;
}
catch (Exception ex) when (ex is SqlException or InvalidOperationException or ArgumentException)
{
    Console.Error.WriteLine($"Carga sin confirmar: {ex.Message}");
    return 1;
}
