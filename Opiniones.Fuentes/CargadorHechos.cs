using System.Data;
using Microsoft.Data.SqlClient;

namespace Opiniones.Fuentes;

public sealed record ResultadoHechos(
    long Origen, int Lotes, long Enviadas, long Insertadas, long Actualizadas,
    long SinDimensiones, long Pendientes, long Total);

public sealed class CargadorHechos(string conexion)
{
    private const int TamanoLote = 500;

    public async Task<ResultadoHechos> EjecutarAsync()
    {
        await using var cn = new SqlConnection(conexion);
        await cn.OpenAsync();
        await using var tx = (SqlTransaction)await cn.BeginTransactionAsync(IsolationLevel.Serializable);

        await using (var bloqueo = new SqlCommand("""
            DECLARE @Estado INT;
            EXEC @Estado = sys.sp_getapplock @Resource = N'OpinionesClientesDW.CargaDimensiones',
                @LockMode = 'Exclusive', @LockOwner = 'Transaction', @LockTimeout = 30000;
            IF @Estado < 0 THROW 51005, 'Otra carga mantiene el bloqueo. Repita la ejecución.', 1;
            """, cn, tx) { CommandTimeout = 45 })
        {
            await bloqueo.ExecuteNonQueryAsync();
        }

        long? despuesDe = null;
        long enviadas = 0;
        long insertadas = 0;
        long actualizadas = 0;
        var lotes = 0;
        using var lote = CrearTabla();
        while (true)
        {
            await LeerLoteAsync(cn, tx, despuesDe, lote);
            if (lote.Rows.Count == 0)
                break;

            var cambios = await CargarLoteAsync(cn, tx, lote);
            lotes++;
            enviadas += lote.Rows.Count;
            insertadas += cambios.Insertadas;
            actualizadas += cambios.Actualizadas;
            if (lote.Rows.Count < TamanoLote)
                break;

            despuesDe = (long)lote.Rows[lote.Rows.Count - 1]["IdOpinionOLTP"];
            lote.Clear();
        }

        ResultadoHechos resultado;
        await using (var resumen = Procedimiento(cn, tx, "dbo.usp_ResumenHechoOpiniones"))
        await using (var lector = await resumen.ExecuteReaderAsync())
        {
            if (!await lector.ReadAsync())
                throw new InvalidOperationException("SQL Server no devolvió el resumen de hechos.");

            resultado = new(
                lector.GetInt64(0), lotes, enviadas, insertadas, actualizadas,
                lector.GetInt64(1), lector.GetInt64(2), lector.GetInt64(3));
        }

        await tx.CommitAsync();
        return resultado;
    }

    private static DataTable CrearTabla()
    {
        var lote = new DataTable();
        lote.Columns.Add("IdOpinionOLTP", typeof(long));
        lote.Columns.Add("ProductoKey", typeof(int));
        lote.Columns.Add("ClienteKey", typeof(int));
        lote.Columns.Add("FuenteKey", typeof(int));
        lote.Columns.Add("FechaKey", typeof(int));
        lote.Columns.Add("ClasificacionKey", typeof(byte));
        lote.Columns.Add("IdRegistroOrigen", typeof(string)).MaxLength = 100;
        lote.Columns.Add("FechaOpinion", typeof(DateTime));
        lote.Columns.Add("PuntajeSatisfaccion", typeof(byte));
        return lote;
    }

    private static async Task LeerLoteAsync(SqlConnection cn, SqlTransaction tx, long? cursor, DataTable lote)
    {
        await using var cmd = Procedimiento(cn, tx, "dbo.usp_LeerOpinionesParaHechos");
        cmd.Parameters.Add("@DespuesDe", SqlDbType.BigInt).Value = (object?)cursor ?? DBNull.Value;
        cmd.Parameters.Add("@TamanoLote", SqlDbType.Int).Value = TamanoLote;
        await using var lector = await cmd.ExecuteReaderAsync();
        var valores = new object[lote.Columns.Count];
        while (await lector.ReadAsync())
        {
            lector.GetValues(valores);
            lote.Rows.Add(valores);
        }
    }

    private static async Task<(long Insertadas, long Actualizadas)> CargarLoteAsync(
        SqlConnection cn, SqlTransaction tx, DataTable lote)
    {
        await using var cmd = Procedimiento(cn, tx, "dbo.usp_CargarHechoOpiniones");
        var parametro = cmd.Parameters.Add("@Lote", SqlDbType.Structured);
        parametro.TypeName = "dbo.OpinionParaHecho";
        parametro.Value = lote;
        await using var lector = await cmd.ExecuteReaderAsync();
        if (!await lector.ReadAsync())
            throw new InvalidOperationException("SQL Server no devolvió los cambios del lote.");

        return (lector.GetInt64(0), lector.GetInt64(1));
    }

    private static SqlCommand Procedimiento(SqlConnection cn, SqlTransaction tx, string nombre) =>
        new(nombre, cn, tx) { CommandType = CommandType.StoredProcedure, CommandTimeout = 180 };
}
