<#
  panel-auto.ps1
  Tablero de auto para encender/apagar MySQL y Apache de XAMPP sin abrir su panel:
  un tacometro y una llave de contacto por servicio (OFF -> START para prender, de vuelta a OFF para apagar).
  Los sonidos los pone motor-mysql.ps1 (el panel lanza los vigilantes si no estan corriendo).

  Uso:
    doble clic en abrir-panel.vbs     # abre el tablero sin consola
    .\panel-auto.ps1 -Autoprueba      # revisa la logica de estados
#>
param(
    [string]$Xampp = 'C:\xampp',
    [switch]$Autoprueba
)

$ErrorActionPreference = 'Stop'

# ---------------------------------------------------------------------------
# Estados: apagado -> arrancando -> encendido -> apagando -> apagado  (o fallo)
# $listo es un scriptblock porque revisar MySQL es lento: solo se evalua si hace falta.
# ---------------------------------------------------------------------------
function Get-SiguienteEstado([string]$estado, [bool]$vivo, [scriptblock]$listo, [double]$seg) {
    switch ($estado) {
        'arrancando' { if (-not $vivo) { 'fallo' } elseif (& $listo) { 'encendido' } elseif ($seg -gt 60) { 'fallo' } else { 'arrancando' } }
        'apagando'   { if ($vivo) { 'apagando' } else { 'apagado' } }
        'encendido'  { if ($vivo) { 'encendido' } else { 'apagado' } }
        'fallo'      { if ($vivo -and (& $listo)) { 'encendido' } else { 'fallo' } }
        default      { if (-not $vivo) { 'apagado' } elseif (& $listo) { 'encendido' } else { 'arrancando' } }  # apagado: lo prendieron desde fuera
    }
}

if ($Autoprueba) {
    $si = { $true }; $no = { $false }
    @(
        @('arrancando', $false, $no, 1,  'fallo'),
        @('arrancando', $true,  $si, 1,  'encendido'),
        @('arrancando', $true,  $no, 1,  'arrancando'),
        @('arrancando', $true,  $no, 61, 'fallo'),
        @('apagando',   $true,  $no, 1,  'apagando'),
        @('apagando',   $false, $no, 1,  'apagado'),
        @('encendido',  $false, $no, 1,  'apagado'),
        @('apagado',    $true,  $no, 0,  'arrancando'),
        @('apagado',    $true,  $si, 0,  'encendido'),
        @('fallo',      $true,  $no, 0,  'fallo'),
        @('fallo',      $true,  $si, 0,  'encendido'),
        @('fallo',      $false, $no, 0,  'fallo')
    ) | ForEach-Object {
        $r = Get-SiguienteEstado $_[0] $_[1] $_[2] $_[3]
        if ($r -ne $_[4]) { throw "($($_[0]), vivo=$($_[1]), $($_[3])s) dio '$r', se esperaba '$($_[4])'" }
    }
    Write-Host 'Autoprueba OK'
    return
}

# ---------------------------------------------------------------------------
# Deteccion de MySQL (igual que en motor-mysql.ps1)
# ---------------------------------------------------------------------------
$Puerto = 3306
$ini = Join-Path $Xampp 'mysql\bin\my.ini'
if (Test-Path $ini) {
    $m = Select-String -Path $ini -Pattern '^\s*port\s*=\s*(\d+)' | Select-Object -First 1
    if ($m) { $Puerto = [int]$m.Matches[0].Groups[1].Value }
}

# MySQL abre el puerto antes de terminar de iniciar: solo cuenta si manda su saludo.
function Test-MySqlListo {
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
        return ($buf[4] -eq 10 -or $buf[4] -eq 255)
    }
    catch { return $false }
    finally { $c.Dispose() }
}

# ---------------------------------------------------------------------------
# Servicios
# ---------------------------------------------------------------------------
$servicios = @(
    @{
        Nombre = 'MySQL'; Proceso = 'mysqld'; Id = 'Mysql'
        Listo  = { Test-MySqlListo }
        Prender = { Start-Process "$Xampp\mysql\bin\mysqld.exe" "--defaults-file=`"$Xampp\mysql\bin\my.ini`" --standalone" -WorkingDirectory $Xampp -WindowStyle Hidden }
        # Apagado limpio; si root tiene contrasena falla y a los 8 s se fuerza (como hace XAMPP).
        Parar  = { Start-Process "$Xampp\mysql\bin\mysqladmin.exe" '-u root shutdown' -WorkingDirectory $Xampp -WindowStyle Hidden }
    },
    @{
        Nombre = 'Apache'; Proceso = 'httpd'; Id = 'Apache'
        # listo si httpd tiene un puerto abierto (si IIS ocupa el 80, Apache se cierra -> fallo)
        Listo  = { $ids = (Get-Process -Name httpd -ErrorAction SilentlyContinue).Id; [bool]($ids -and (Get-NetTCPConnection -State Listen -OwningProcess $ids -ErrorAction SilentlyContinue)) }
        Prender = { Start-Process "$Xampp\apache\bin\httpd.exe" -WorkingDirectory $Xampp -WindowStyle Hidden }
        Parar  = { Stop-Process -Name httpd -Force -ErrorAction SilentlyContinue }
    }
)
foreach ($s in $servicios) { $s.Estado = 'inicio'; $s.Reloj = [Diagnostics.Stopwatch]::StartNew(); $s.Error = $null }

# Sonidos: cada vigilante tiene mutex, asi que si ya corren no se duplican.
$vbs = Join-Path $PSScriptRoot 'iniciar-oculto.vbs'
if (Test-Path $vbs) { Start-Process wscript.exe "`"$vbs`"" }

# ---------------------------------------------------------------------------
# Ventana
# ---------------------------------------------------------------------------
Add-Type -AssemblyName PresentationFramework

# Una columna por servicio: tacometro, testigos, pantallita y llave de contacto.
$columna = @'
<StackPanel Grid.Column="@I@" Margin="14,0">
  <Canvas x:Name="Tacometro@ID@" Width="200" Height="200" HorizontalAlignment="Center">
    <Ellipse Width="200" Height="200" Stroke="#9aa0a8" StrokeThickness="5">
      <Ellipse.Fill>
        <RadialGradientBrush><GradientStop Color="#252a30" Offset="0"/><GradientStop Color="#0a0b0d" Offset="1"/></RadialGradientBrush>
      </Ellipse.Fill>
    </Ellipse>
    <TextBlock Text="x1000 r/min" Canvas.Top="122" Width="200" TextAlignment="Center" Foreground="#7d838c" FontSize="10"/>
    <TextBlock Text="@NOMBRE@" Canvas.Top="150" Width="200" TextAlignment="Center" Foreground="#d8dce2" FontWeight="Bold" FontSize="15"/>
  </Canvas>
  <StackPanel Orientation="Horizontal" HorizontalAlignment="Center" Margin="0,12,0,0">
    <Border x:Name="Check@ID@" Style="{StaticResource Testigo}"><TextBlock Text="CHECK ENGINE"/></Border>
    <Border x:Name="Marcha@ID@" Style="{StaticResource Testigo}"><TextBlock Text="EN MARCHA"/></Border>
  </StackPanel>
  <Border Background="#0b1910" BorderBrush="#26352b" BorderThickness="2" CornerRadius="5" Margin="16,10,16,0" Padding="6,5" Width="210">
    <TextBlock x:Name="Lcd@ID@" FontFamily="Consolas" FontSize="16" Foreground="#4dff88" TextAlignment="Center" TextWrapping="Wrap"/>
  </Border>
  <Button x:Name="Contacto@ID@" Tag="@I@" Style="{StaticResource Contacto}" Margin="0,8,0,0"
          AutomationProperties.Name="Llave de @NOMBRE@: girar para encender o apagar" ToolTip="Gira la llave">
    <Canvas Width="170" Height="150">
      <TextBlock Text="OFF"   Canvas.Left="6"   Canvas.Top="43" Width="40" TextAlignment="Center" Foreground="#9aa0a8" FontSize="11" FontWeight="Bold"/>
      <TextBlock Text="ACC"   Canvas.Left="42"  Canvas.Top="11" Width="40" TextAlignment="Center" Foreground="#9aa0a8" FontSize="11" FontWeight="Bold"/>
      <TextBlock Text="ON"    Canvas.Left="88"  Canvas.Top="11" Width="40" TextAlignment="Center" Foreground="#9aa0a8" FontSize="11" FontWeight="Bold"/>
      <TextBlock Text="START" Canvas.Left="124" Canvas.Top="43" Width="40" TextAlignment="Center" Foreground="#ff6b4a" FontSize="11" FontWeight="Bold"/>
      <Ellipse Canvas.Left="30" Canvas.Top="30" Width="110" Height="110" Stroke="#2a2d33" StrokeThickness="2">
        <Ellipse.Fill>
          <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
            <GradientStop Color="#e9edf1" Offset="0"/><GradientStop Color="#7d848d" Offset="0.5"/><GradientStop Color="#c9ced4" Offset="1"/>
          </LinearGradientBrush>
        </Ellipse.Fill>
      </Ellipse>
      <Ellipse Canvas.Left="44" Canvas.Top="44" Width="82" Height="82" Fill="#16181b" Stroke="#000000" StrokeThickness="1"/>
      <Canvas x:Name="Llave@ID@" Width="170" Height="150">
        <Canvas.RenderTransform><RotateTransform Angle="-60" CenterX="85" CenterY="85"/></Canvas.RenderTransform>
        <Rectangle Canvas.Left="72" Canvas.Top="38" Width="26" Height="94" RadiusX="10" RadiusY="10" Stroke="#4a4f57" StrokeThickness="1.5">
          <Rectangle.Fill>
            <LinearGradientBrush StartPoint="0,0" EndPoint="1,0">
              <GradientStop Color="#8c939c" Offset="0"/><GradientStop Color="#f2f4f6" Offset="0.45"/><GradientStop Color="#757c85" Offset="1"/>
            </LinearGradientBrush>
          </Rectangle.Fill>
        </Rectangle>
        <Ellipse Canvas.Left="80" Canvas.Top="46" Width="10" Height="10" Fill="#14161a"/>
        <Rectangle Canvas.Left="83" Canvas.Top="70" Width="4" Height="52" RadiusX="2" RadiusY="2" Fill="#5b6169"/>
      </Canvas>
    </Canvas>
  </Button>
</StackPanel>
'@

$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="XAMPP Motors" SizeToContent="WidthAndHeight" ResizeMode="CanMinimize"
        WindowStartupLocation="CenterScreen" Background="#050506" FontFamily="Segoe UI">
  <Window.Resources>
    <Style x:Key="Testigo" TargetType="Border">
      <Setter Property="CornerRadius" Value="4"/>
      <Setter Property="Padding" Value="8,3"/>
      <Setter Property="Margin" Value="4,0"/>
      <Setter Property="Background" Value="#1d1f23"/>
      <Setter Property="TextElement.FontSize" Value="11"/>
      <Setter Property="TextElement.FontWeight" Value="Bold"/>
      <Setter Property="TextElement.Foreground" Value="#44484e"/>
    </Style>
    <Style x:Key="Contacto" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="HorizontalAlignment" Value="Center"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Foco" Background="Transparent" BorderBrush="Transparent" BorderThickness="2" CornerRadius="14">
              <ContentPresenter/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsKeyboardFocused" Value="True">
                <Setter TargetName="Foco" Property="BorderBrush" Value="#ffb020"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>
  <Border Margin="14" Padding="18,14,18,10" CornerRadius="36" BorderBrush="#3b4047" BorderThickness="3">
    <Border.Background>
      <LinearGradientBrush StartPoint="0,0" EndPoint="0,1">
        <GradientStop Color="#1e2126" Offset="0"/><GradientStop Color="#0b0c0e" Offset="1"/>
      </LinearGradientBrush>
    </Border.Background>
    <StackPanel>
      <TextBlock Text="X A M P P   M O T O R S" FontSize="20" FontWeight="Black" Foreground="#d8dce2" HorizontalAlignment="Center"/>
      <TextBlock Text="MySQL V8 turbo  /  Apache 2.4 diesel" FontSize="11" Foreground="#7d838c" HorizontalAlignment="Center" Margin="0,0,0,12"/>
      <Grid>
        <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition/></Grid.ColumnDefinitions>
        @COLUMNAS@
      </Grid>
    </StackPanel>
  </Border>
</Window>
'@

$columnas = for ($i = 0; $i -lt $servicios.Count; $i++) {
    $columna.Replace('@I@', [string]$i).Replace('@ID@', $servicios[$i].Id).Replace('@NOMBRE@', $servicios[$i].Nombre)
}
$ventana = [Windows.Markup.XamlReader]::Parse($xaml.Replace('@COLUMNAS@', ($columnas -join "`n")))

$conv = New-Object Windows.Media.BrushConverter
$inv  = [Globalization.CultureInfo]::InvariantCulture
$rnd  = New-Object Random
$parpadeo = $false

function New-Brocha([string]$hex) { $conv.ConvertFromString($hex) }

function New-Brillo([string]$hex, [int]$radio) {
    $e = New-Object Windows.Media.Effects.DropShadowEffect
    $e.Color = [Windows.Media.ColorConverter]::ConvertFromString($hex); $e.ShadowDepth = 0; $e.BlurRadius = $radio
    $e
}

# Tacometro de 0 a 8 (x1000 rpm) en 270 grados; 0 apunta abajo a la izquierda.
function Get-Angulo([double]$rpm) { -135 + $rpm * 33.75 }

function Get-Punto([double]$rpm, [double]$radio) {
    $a = (Get-Angulo $rpm) * [math]::PI / 180
    New-Object Windows.Point (100 + $radio * [math]::Sin($a)), (100 - $radio * [math]::Cos($a))
}

# Dibuja marcas, numeros, zona roja y aguja; devuelve el giro de la aguja.
function Add-Tacometro($canvas) {
    $p1 = Get-Punto 6 84; $p2 = Get-Punto 8 84
    $roja = New-Object Windows.Shapes.Path
    $roja.Data = [Windows.Media.Geometry]::Parse([string]::Format($inv, 'M {0},{1} A 84,84 0 0 1 {2},{3}', $p1.X, $p1.Y, $p2.X, $p2.Y))
    $roja.Stroke = New-Brocha '#b8322a'; $roja.StrokeThickness = 9
    [void]$canvas.Children.Add($roja)

    for ($v = 0; $v -le 8; $v += 0.5) {
        $mayor = $v % 1 -eq 0
        $a = Get-Punto $v 90; $b = Get-Punto $v $(if ($mayor) { 74 } else { 81 })
        $l = New-Object Windows.Shapes.Line
        $l.X1 = $a.X; $l.Y1 = $a.Y; $l.X2 = $b.X; $l.Y2 = $b.Y
        $l.StrokeThickness = if ($mayor) { 3 } else { 1.5 }
        $l.Stroke = New-Brocha $(if ($v -ge 6) { '#ff5a4a' } else { '#d8dce2' })
        [void]$canvas.Children.Add($l)
        if ($mayor) {
            $n = Get-Punto $v 61
            $t = New-Object Windows.Controls.TextBlock
            $t.Text = [string]$v; $t.Width = 24; $t.TextAlignment = 'Center'; $t.FontSize = 15
            $t.FontWeight = [Windows.FontWeights]::Bold
            $t.Foreground = New-Brocha $(if ($v -ge 6) { '#ff5a4a' } else { '#e8eaed' })
            [Windows.Controls.Canvas]::SetLeft($t, $n.X - 12); [Windows.Controls.Canvas]::SetTop($t, $n.Y - 11)
            [void]$canvas.Children.Add($t)
        }
    }

    $aguja = New-Object Windows.Shapes.Path
    $aguja.Data = [Windows.Media.Geometry]::Parse('M 97,108 L 100,20 L 103,108 Z')
    $aguja.Fill = New-Brocha '#ff5a2e'
    $aguja.Effect = New-Brillo '#ff5a2e' 10
    $giro = New-Object Windows.Media.RotateTransform -ArgumentList (Get-Angulo 0), 100, 100
    $aguja.RenderTransform = $giro
    [void]$canvas.Children.Add($aguja)

    $eje = New-Object Windows.Shapes.Ellipse
    $eje.Width = 22; $eje.Height = 22; $eje.Fill = New-Brocha '#2b2f35'; $eje.Stroke = New-Brocha '#9aa0a8'; $eje.StrokeThickness = 2
    [Windows.Controls.Canvas]::SetLeft($eje, 89); [Windows.Controls.Canvas]::SetTop($eje, 89)
    [void]$canvas.Children.Add($eje)
    $giro
}

function Start-Giro($giro, [double]$angulo, [int]$ms) {
    $an = New-Object Windows.Media.Animation.DoubleAnimation -ArgumentList $angulo, (New-Object Windows.Duration ([TimeSpan]::FromMilliseconds($ms)))
    $an.EasingFunction = New-Object Windows.Media.Animation.QuadraticEase
    $giro.BeginAnimation([Windows.Media.RotateTransform]::AngleProperty, $an)
}

# Al prender: la aguja acelera y baja al ralenti.
function Start-Brum($giro) {
    $k = New-Object Windows.Media.Animation.DoubleAnimationUsingKeyFrames
    foreach ($p in @(@(3.8, 350), @(2.4, 650), @(0.85, 1200))) {
        $kf = New-Object Windows.Media.Animation.EasingDoubleKeyFrame -ArgumentList (Get-Angulo $p[0]), ([Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::FromMilliseconds($p[1])))
        $kf.EasingFunction = New-Object Windows.Media.Animation.QuadraticEase
        [void]$k.KeyFrames.Add($kf)
    }
    $giro.BeginAnimation([Windows.Media.RotateTransform]::AngleProperty, $k)
}

function Set-Testigo($testigo, [bool]$prendido, [string]$hex) {
    if ($prendido) {
        $testigo.Background = New-Brocha $hex
        [Windows.Documents.TextElement]::SetForeground($testigo, (New-Brocha '#101010'))
        $testigo.Effect = New-Brillo $hex 16
    }
    else {
        $testigo.Background = New-Brocha '#1d1f23'
        [Windows.Documents.TextElement]::SetForeground($testigo, (New-Brocha '#44484e'))
        $testigo.Effect = $null
    }
}

# OFF -60, ACC -20, ON 20, START 60: mientras arranca la llave se queda en START.
$posLlave = @{ apagado = -60; fallo = -60; apagando = -60; arrancando = 60; encendido = 20 }

function Set-Tablero($s) {
    $u = $s.Ui; $est = $s.Estado; $ahora = [DateTime]::Now

    if ($u.Llave -ne $posLlave[$est]) {
        $u.Llave = $posLlave[$est]
        Start-Giro $u.GiroLlave $u.Llave $(if ($est -eq 'encendido') { 150 } else { 300 })
    }

    if ($est -ne $u.Previo) {
        if ($est -eq 'encendido' -and $u.Previo -eq 'arrancando') { Start-Brum $u.Aguja; $u.Brum = $ahora.AddMilliseconds(1300) }
        $u.Previo = $est; $u.Rpm = $null
    }
    $brum = $ahora -lt $u.Brum
    if (-not $brum) {
        $rpm = switch ($est) { 'arrancando' { 1 + $rnd.NextDouble() * 1.4 } 'encendido' { 0.8 + $rnd.NextDouble() * 0.12 } default { 0 } }
        if ($rpm -ne $u.Rpm) { $u.Rpm = $rpm; Start-Giro $u.Aguja (Get-Angulo $rpm) $(if ($rpm -eq 0) { 900 } else { 220 }) }
    }

    # como en un auto: el CHECK prende mientras arranca y se queda en rojo si falla
    Set-Testigo $u.Check ($est -eq 'fallo' -or ($est -eq 'arrancando' -and $script:parpadeo)) $(if ($est -eq 'fallo') { '#ff3b30' } else { '#ffb020' })
    Set-Testigo $u.Marcha ($est -eq 'encendido') '#2ecc71'

    $u.Lcd.Text = if ($brum) { 'BRUMMM!' } else {
        switch ($est) {
            'apagado'    { 'APAGADO' }
            'arrancando' { if ($script:parpadeo) { 'rrr-rrr-rrr' } else { 'rrr-rrr...' } }
            'encendido'  { 'EN MARCHA' }
            'apagando'   { 'APAGANDO...' }
            'fallo'      { if ($s.Error) { "SE AHOGO`n$($s.Error)" } else { 'SE AHOGO :(' } }
        }
    }
    $u.Lcd.Foreground = New-Brocha $(if ($est -eq 'fallo') { '#ff5a4a' } else { '#4dff88' })
}

function Update-Servicios {
    $script:parpadeo = -not $script:parpadeo
    foreach ($s in $servicios) {
        $vivo = [bool](Get-Process -Name $s.Proceso -ErrorAction SilentlyContinue)
        $nuevo = Get-SiguienteEstado $s.Estado $vivo $s.Listo $s.Reloj.Elapsed.TotalSeconds
        if ($nuevo -ne $s.Estado) { $s.Estado = $nuevo; $s.Reloj.Restart(); if ($nuevo -ne 'fallo') { $s.Error = $null } }
        if ($s.Estado -eq 'apagando' -and $s.Reloj.Elapsed.TotalSeconds -gt 8) {
            Stop-Process -Name $s.Proceso -Force -ErrorAction SilentlyContinue
        }
        Set-Tablero $s
    }
}

foreach ($s in $servicios) {
    $s.Ui = @{
        Aguja     = Add-Tacometro $ventana.FindName("Tacometro$($s.Id)")
        GiroLlave = $ventana.FindName("Llave$($s.Id)").RenderTransform
        Check     = $ventana.FindName("Check$($s.Id)")
        Marcha    = $ventana.FindName("Marcha$($s.Id)")
        Lcd       = $ventana.FindName("Lcd$($s.Id)")
        Llave = -60; Previo = 'inicio'; Rpm = 0; Brum = [DateTime]::MinValue
    }
    $ventana.FindName("Contacto$($s.Id)").add_Click({
        param($boton)
        $s = $servicios[[int]$boton.Tag]
        try {
            if ($s.Estado -in 'encendido', 'arrancando') { & $s.Parar; $s.Estado = 'apagando' }
            elseif ($s.Estado -ne 'apagando') { $s.Error = $null; & $s.Prender; $s.Estado = 'arrancando' }
        }
        catch { $s.Estado = 'fallo'; $s.Error = $_.Exception.Message }
        $s.Reloj.Restart()
        Set-Tablero $s
    })
}

$timer = New-Object Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(250)   # mismo ritmo que el vigilante
$timer.add_Tick({ Update-Servicios })
$ventana.add_ContentRendered({ Update-Servicios; $timer.Start() })
$ventana.add_Closed({ $timer.Stop() })   # cerrar el tablero no apaga los servicios

[void]$ventana.ShowDialog()
