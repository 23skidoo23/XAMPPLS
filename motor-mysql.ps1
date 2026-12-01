<#
  motor-mysql.ps1
  Sonido de auto para el MySQL de XAMPP:
    - Mientras MySQL esta cargando  -> intento de arranque en bucle ("rrr-rrr-rrr")
    - Cuando MySQL ya acepta conexiones -> se corta el intento (y suena arranque.wav si existe)
    - Si MySQL se cierra sin arrancar   -> suena fallo.wav (si existe)

  Uso:
    .\motor-mysql.ps1                  # vigila MySQL (Ctrl+C para salir)
    .\motor-mysql.ps1 -Proceso httpd   # vigila Apache (puerto de httpd.conf)
    .\motor-mysql.ps1 -Probar          # reproduce el intento + el final fallido (o arranque.wav si existe)
    .\motor-mysql.ps1 -Probar -ProbarFallo   # reproduce intento + fallo
    .\motor-mysql.ps1 -Generar         # crea intento-sintetico.wav
    .\motor-mysql.ps1 -InstalarInicio  # se ejecuta oculto al iniciar Windows
    .\motor-mysql.ps1 -QuitarInicio    # quita el inicio automatico
    .\motor-mysql.ps1 -SonidoIntento a.wav -SonidoArranque b.wav   # tus WAV
#>
param(
    [string]$SonidoIntento  = (Join-Path $PSScriptRoot 'intento.wav'),
    [string]$SonidoArranque = (Join-Path $PSScriptRoot 'arranque.wav'),  # opcional
    [string]$SonidoFallo    = (Join-Path $PSScriptRoot 'fallo.wav'),   # opcional
    [switch]$ProbarFallo,
    [string]$Proceso = 'mysqld',
    [int]$Puerto = 0,                 # 0 = leerlo de C:\xampp\mysql\bin\my.ini (o 3306)
    [int]$IntervaloMs = 250,
    [int]$IntentoMinimoMs = 0,        # el intento suena al menos esto, aunque MySQL cargue rapido (0 = tiempo real)
    [int]$IntentoMaximoS = 60,        # si no carga en este tiempo, se rinde
    [switch]$Probar,
    [switch]$Generar,
    [switch]$InstalarInicio,
    [switch]$QuitarInicio
)

$ErrorActionPreference = 'Stop'

# ---------------------------------------------------------------------------
# Sintetizador de los sonidos (C# para que sea rapido)
# ---------------------------------------------------------------------------
Add-Type -TypeDefinition @'
using System;
using System.IO;

public static class MotorSynth
{
    const int SR = 22050;
    const double CRANK_HZ = 5.0;

    // Motor de arranque. Devuelve la muestra para el tiempo t.
    static double Starter(double t, ref double fase, Random rnd)
    {
        // ciclo = 0 en t = 0 y en cada periodo -> el bucle empalma sin "click"
        double ciclo = 0.5 + 0.5 * Math.Sin(2 * Math.PI * CRANK_HZ * t - Math.PI / 2);
        ciclo = ciclo * ciclo;
        double fWhine = 150 + 40 * ciclo;
        fase += fWhine / SR;
        double whine = 0.35 * Math.Sin(2 * Math.PI * fase)
                     + 0.15 * Math.Sin(4 * Math.PI * fase);
        double ruido = rnd.NextDouble() * 2 - 1;
        return (whine + 0.35 * ruido) * (0.05 + 0.95 * ciclo) * 0.55;
    }

    // Intento de arranque: 6 ciclos exactos de "rrr" para reproducir en bucle.
    public static void GenerarIntento(string path)
    {
        int n = (int)Math.Round(SR * 6 / CRANK_HZ);
        double[] s = new double[n];
        Random rnd = new Random(3);
        double fase = 0, lp = 0, lp2 = 0;
        for (int i = 0; i < n; i++)
        {
            double v = Starter((double)i / SR, ref fase, rnd);
            lp += 0.22 * (v - lp);
            lp2 += 0.35 * (lp - lp2);
            s[i] = lp2;
        }
        EscribirWav(path, s, 0.75);
    }

    static void EscribirWav(string path, double[] s, double pico)
    {
        double max = 1e-9;
        foreach (double x in s) max = Math.Max(max, Math.Abs(x));
        double g = pico / max;
        using (var w = new BinaryWriter(new FileStream(path, FileMode.Create)))
        {
            int dataLen = s.Length * 2;
            w.Write(new char[] { 'R', 'I', 'F', 'F' }); w.Write(36 + dataLen);
            w.Write(new char[] { 'W', 'A', 'V', 'E' });
            w.Write(new char[] { 'f', 'm', 't', ' ' }); w.Write(16);
            w.Write((short)1); w.Write((short)1); w.Write(SR); w.Write(SR * 2);
            w.Write((short)2); w.Write((short)16);
            w.Write(new char[] { 'd', 'a', 't', 'a' }); w.Write(dataLen);
            foreach (double x in s) w.Write((short)(x * g * 32767));
        }
    }
}
'@

# ---------------------------------------------------------------------------
# Inicio automatico con Windows (acceso directo en la carpeta Inicio)
# ---------------------------------------------------------------------------
$atajo = Join-Path ([Environment]::GetFolderPath('Startup')) 'Motor MySQL XAMPP.lnk'

if ($QuitarInicio) {
    if (Test-Path $atajo) { Remove-Item $atajo; Write-Host "Inicio automatico quitado." }
    else { Write-Host "No estaba instalado." }
    return
}

if ($InstalarInicio) {
    $sh = New-Object -ComObject WScript.Shell
    $lnk = $sh.CreateShortcut($atajo)
    $lnk.TargetPath = "$env:WINDIR\System32\wscript.exe"
    $lnk.Arguments = "`"$(Join-Path $PSScriptRoot 'iniciar-oculto.vbs')`""
    $lnk.WorkingDirectory = $PSScriptRoot
    $lnk.Save()
    Write-Host "Instalado: se ejecutara oculto al iniciar sesion ($atajo)."
    return
}

# ---------------------------------------------------------------------------
# Sonidos
# ---------------------------------------------------------------------------
$defIntento = Join-Path $PSScriptRoot 'intento.wav'

# -Generar crea el intento sintetizado en intento-sintetico.wav (no pisa tu sonido).
# Si falta intento.wav, se crea el sintetizado en su lugar.
if ($Generar) {
    [MotorSynth]::GenerarIntento((Join-Path $PSScriptRoot 'intento-sintetico.wav'))
    Write-Host "Generado intento-sintetico.wav"
    return
}
if ($SonidoIntento -eq $defIntento -and -not (Test-Path $defIntento)) {
    [MotorSynth]::GenerarIntento($defIntento); Write-Host "Sonido generado: $defIntento"
}
if (-not (Test-Path $SonidoIntento)) { throw "No existe el archivo de sonido: $SonidoIntento" }

$playerIntento = New-Object System.Media.SoundPlayer $SonidoIntento
$playerIntento.Load()

# Opcionales: solo suenan si el archivo existe
function Nuevo-Player([string]$ruta) {
    if ($ruta -and (Test-Path $ruta)) { $p = New-Object System.Media.SoundPlayer $ruta; $p.Load(); return $p }
    return $null
}
$playerArranque = Nuevo-Player $SonidoArranque   # cuando MySQL ya inicio
$playerFallo    = Nuevo-Player $SonidoFallo      # cuando MySQL se cierra sin arrancar

if ($Probar) {
    $playerIntento.PlayLooping()
    Start-Sleep -Milliseconds 4000
    $playerIntento.Stop()
    # Por defecto termina con el final fallido; si hay arranque.wav y no se pidio -ProbarFallo, usa ese
    $final = if ($playerArranque -and -not $ProbarFallo) { $playerArranque } else { $playerFallo }
    if ($final) { $final.PlaySync() }
    return
}

# ---------------------------------------------------------------------------
# Deteccion de MySQL
# ---------------------------------------------------------------------------
$esMySql = $Proceso -eq 'mysqld'
$Nombre = if ($esMySql) { 'MySQL' } elseif ($Proceso -eq 'httpd') { 'Apache' } else { $Proceso }

if ($Puerto -le 0) {
    $Puerto = 3306
    $ini = 'C:\xampp\mysql\bin\my.ini'
    if (Test-Path $ini) {
        $m = Select-String -Path $ini -Pattern '^\s*port\s*=\s*(\d+)' | Select-Object -First 1
        if ($m) { $Puerto = [int]$m.Matches[0].Groups[1].Value }
    }
}

function Test-ProcesoVivo { [bool](Get-Process -Name $Proceso -ErrorAction SilentlyContinue) }

# Otros servicios (Apache): listos cuando el propio proceso tiene un puerto abierto.
# Conectarse al puerto no basta: otro programa (p.ej. IIS en el 80) puede contestar por el.
function Test-Escuchando {
    $ids = (Get-Process -Name $Proceso -ErrorAction SilentlyContinue).Id
    [bool]($ids -and (Get-NetTCPConnection -State Listen -OwningProcess $ids -ErrorAction SilentlyContinue))
}

# MySQL abre el puerto ANTES de terminar de iniciar (y puede caerse despues),
# asi que solo cuenta como listo si responde con su saludo del protocolo.
function Test-MySqlListo {
    if (-not $esMySql) { return Test-Escuchando }
    $c = New-Object System.Net.Sockets.TcpClient
    try {
        $t = $c.ConnectAsync('127.0.0.1', $Puerto)
        if (-not ($t.Wait(200) -and $c.Connected)) { return $false }
        $s = $c.GetStream(); $s.ReadTimeout = 400
        $buf = New-Object byte[] 5
        $leidos = 0
        while ($leidos -lt 5) {
            $r = $s.Read($buf, $leidos, 5 - $leidos)
            if ($r -le 0) { return $false }
            $leidos += $r
        }
        # byte 4: 10 = saludo normal, 255 = error (p.ej. host no permitido) -> el servidor esta vivo
        return ($buf[4] -eq 10 -or $buf[4] -eq 255)
    }
    catch { return $false }
    finally { $c.Dispose() }
}

function Hora { Get-Date -Format HH:mm:ss }

# ---------------------------------------------------------------------------
# Vigilante (una sola instancia)
# ---------------------------------------------------------------------------
$mutex = New-Object System.Threading.Mutex($false, "Global\MotorXampp_$Proceso")
if (-not $mutex.WaitOne(0)) { Write-Host "Ya hay otra instancia corriendo."; return }

try {
    $corriendo = Test-ProcesoVivo
    Write-Host "Vigilando '$Proceso.exe' (ahora: $(if ($corriendo) {'encendido'} else {'apagado'})). Ctrl+C para salir."

    while ($true) {
        Start-Sleep -Milliseconds $IntervaloMs
        $ahora = Test-ProcesoVivo

        if ($ahora -and -not $corriendo) {
            # --- Fase 1: intento de arranque mientras carga ---
            Write-Host "$(Hora)  $Nombre cargando...  rrr-rrr-rrr"
            $playerIntento.PlayLooping()
            $reloj = [Diagnostics.Stopwatch]::StartNew()
            $resultado = 'timeout'
            while ($reloj.Elapsed.TotalSeconds -lt $IntentoMaximoS) {
                if (-not (Test-ProcesoVivo)) { $resultado = 'fallo'; break }
                if (Test-MySqlListo) { $resultado = 'listo'; break }
                Start-Sleep -Milliseconds 150
            }
            # que el intento se alcance a escuchar aunque MySQL cargue muy rapido
            $resta = $IntentoMinimoMs - $reloj.ElapsedMilliseconds
            if ($resultado -eq 'listo' -and $resta -gt 0) { Start-Sleep -Milliseconds $resta }
            $playerIntento.Stop()

            # --- Fase 2: arranque, en cuanto MySQL esta listo ---
            # si "arranco" pero se cae enseguida, tambien es un fallo: se corta el arranque y suena el fallo
            if ($resultado -eq 'listo') {
                if ($playerArranque) { $playerArranque.Play() }
                $gracia = [Diagnostics.Stopwatch]::StartNew()
                while ($gracia.ElapsedMilliseconds -lt 3000) {
                    if (-not (Test-ProcesoVivo)) { $resultado = 'fallo'; if ($playerArranque) { $playerArranque.Stop() }; break }
                    Start-Sleep -Milliseconds 150
                }
            }
            switch ($resultado) {
                'listo'   { Write-Host "$(Hora)  $Nombre iniciado en $([int]$reloj.Elapsed.TotalSeconds)s  " }
                'fallo'   { Write-Host "$(Hora)  $Nombre se cerro mientras cargaba (no arranco)"; if ($playerFallo) { $playerFallo.PlaySync() } }
                'timeout' { Write-Host "$(Hora)  $Nombre no respondio tras $IntentoMaximoS s" }
            }
            $ahora = Test-ProcesoVivo
        }
        elseif (-not $ahora -and $corriendo) {
            Write-Host "$(Hora)  $Nombre se detuvo"
        }
        $corriendo = $ahora
    }
}
finally {
    $playerIntento.Stop()
    $playerIntento.Dispose()
    if ($playerArranque) { $playerArranque.Dispose() }
    if ($playerFallo) { $playerFallo.Dispose() }
    $mutex.ReleaseMutex(); $mutex.Dispose()
}
