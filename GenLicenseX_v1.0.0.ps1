#requires -Version 5.1
<#
    GenLicenseX v1.0.0 - License Manager
    Autor: GeniousMods / GnDev

    Objetivo:
    - Consultar estado de licencia de Windows
    - Instalar una clave de producto valida
    - Reintentar activacion mediante mecanismos oficiales de Windows
    - Configurar/limpiar KMS de una organizacion
    - Diagnosticar servicios y configuracion de licenciamiento
    - Exportar un reporte sin exponer la clave completa

    Esta herramienta NO implementa HWID bypass, Ohook, TSforge ni servidores KMS publicos.

    v1.0.0: Diseno limpio - boton principal azul solido + icono de llave, sin glow
#>

param(
    [switch]$SnapshotOnly,
    [string]$SnapshotOutputPath
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

try {
    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;

public static class GNDpiNative {
    [DllImport("user32.dll")] private static extern bool SetProcessDPIAware();
    [DllImport("shcore.dll")] private static extern int SetProcessDpiAwareness(int value);

    public static void Enable() {
        try {
            SetProcessDpiAwareness(1);
            return;
        } catch {
        }
        try {
            SetProcessDPIAware();
        } catch {
        }
    }
}
"@
    [GNDpiNative]::Enable()
} catch {}

# WinForms funciona de forma mas fiable en un hilo STA. Si se abre desde
# PowerShell 7/MTA, relanzamos en Windows PowerShell 5.1 automaticamente.
if ([System.Threading.Thread]::CurrentThread.ApartmentState -ne [System.Threading.ApartmentState]::STA -and $PSCommandPath) {
    $winPS = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    if (Test-Path $winPS) {
        Start-Process -FilePath $winPS -ArgumentList @('-NoProfile','-STA','-File',('"{0}"' -f $PSCommandPath))
        exit 0
    }
}

[System.Windows.Forms.Application]::EnableVisualStyles()
[System.Windows.Forms.Application]::SetCompatibleTextRenderingDefault($false)

# Si ocurre un error no controlado, evita que la herramienta se cierre sin explicar por que.
trap {
    $msg = $_.Exception.Message
    $detail = $_ | Out-String
    if ($SnapshotOnly) {
        try { [Console]::Error.WriteLine($detail) } catch {}
        exit 1
    }
    try {
        $logDir = Join-Path $env:LOCALAPPDATA 'GenLicenseX'
        if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
        $logFile = Join-Path $logDir 'startup-error.log'
        ("[{0}] {1}`r`n{2}`r`n" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $msg, $detail) | Add-Content -Path $logFile -Encoding UTF8
    } catch {}
    try {
        [System.Windows.Forms.MessageBox]::Show(
            "GenLicenseX encontro un error inesperado y no continuara.`r`n`r`n$msg`r`n`r`nSe intento guardar un registro en:`r`n$env:LOCALAPPDATA\GenLicenseX\startup-error.log",
            'GenLicenseX - Error de inicio',
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Error
        ) | Out-Null
    } catch {
        Write-Host "GenLicenseX - Error: $msg" -ForegroundColor Red
    }
    exit 1
}

# -----------------------------
# Configuracion / Branding
# -----------------------------
$script:AppName    = 'GenLicenseX'
$script:AppVersion = '1.0.0'
$script:Author     = 'GeniousMods | GnDev'
$script:YouTube    = 'https://www.youtube.com/@GeniousMods'
$script:GitHub     = 'https://github.com/GensOsOfc'
$script:Slmgr      = Join-Path $env:SystemRoot 'System32\slmgr.vbs'
$script:LastResult = $null
$script:CurrentTheme = 'Dark'  # Dark, Light, Blue, Green

$C = @{
    # Paleta v1.0.0 Precision UI - basada en el mockup aprobado.
    # Negro/azul muy oscuro, tarjetas discretas y un unico azul de identidad.
    Bg         = [System.Drawing.Color]::FromArgb(13, 16, 22)      # #0D1016
    Sidebar    = [System.Drawing.Color]::FromArgb(17, 21, 29)      # #11151D
    Header     = [System.Drawing.Color]::FromArgb(12, 15, 21)      # #0C0F15
    Panel      = [System.Drawing.Color]::FromArgb(20, 25, 33)      # superficie elevada
    Panel2     = [System.Drawing.Color]::FromArgb(17, 22, 30)      # superficie secundaria
    Panel3     = [System.Drawing.Color]::FromArgb(28, 36, 48)      # hover Fluent discreto
    Border     = [System.Drawing.Color]::FromArgb(43, 52, 65)      # borde suave

    Text       = [System.Drawing.Color]::FromArgb(240, 243, 248)
    Muted      = [System.Drawing.Color]::FromArgb(184, 193, 205)
    Muted2     = [System.Drawing.Color]::FromArgb(145, 157, 173)

    # Azul tomado del boton de referencia "New entry" y ajustado a la UI.
    Accent     = [System.Drawing.Color]::FromArgb(0, 120, 212)     # azul Fluent / Windows
    Accent2    = [System.Drawing.Color]::FromArgb(17, 130, 230)    # hover
    AccentDown = [System.Drawing.Color]::FromArgb(0, 90, 158)      # pressed
    AccentSoft = [System.Drawing.Color]::FromArgb(26, 41, 64)      # nav activo

    Success    = [System.Drawing.Color]::FromArgb(70, 211, 122)
    Warning    = [System.Drawing.Color]::FromArgb(245, 178, 56)
    Danger     = [System.Drawing.Color]::FromArgb(232, 75, 75)
    Blue       = [System.Drawing.Color]::FromArgb(35, 142, 255)
}

# Temas alternativos
$script:Themes = @{
    'Dark' = $C
    'Light' = @{
        Bg         = [System.Drawing.Color]::FromArgb(245, 245, 245)
        Sidebar    = [System.Drawing.Color]::FromArgb(240, 240, 240)
        Header     = [System.Drawing.Color]::FromArgb(250, 250, 250)
        Panel      = [System.Drawing.Color]::FromArgb(255, 255, 255)
        Panel2     = [System.Drawing.Color]::FromArgb(248, 248, 248)
        Panel3     = [System.Drawing.Color]::FromArgb(240, 240, 240)
        Border     = [System.Drawing.Color]::FromArgb(220, 220, 220)
        Text       = [System.Drawing.Color]::FromArgb(30, 30, 30)
        Muted      = [System.Drawing.Color]::FromArgb(120, 120, 120)
        Muted2     = [System.Drawing.Color]::FromArgb(150, 150, 150)
        Accent     = [System.Drawing.Color]::FromArgb(0, 120, 215)
        Accent2    = [System.Drawing.Color]::FromArgb(0, 140, 240)
        AccentDown = [System.Drawing.Color]::FromArgb(0, 100, 200)
        AccentSoft = [System.Drawing.Color]::FromArgb(230, 240, 250)
        Success    = [System.Drawing.Color]::FromArgb(40, 167, 69)
        Warning    = [System.Drawing.Color]::FromArgb(255, 193, 7)
        Danger     = [System.Drawing.Color]::FromArgb(220, 53, 69)
        Blue       = [System.Drawing.Color]::FromArgb(0, 120, 215)
    }
    'Green' = @{
        Bg         = [System.Drawing.Color]::FromArgb(11, 22, 16)
        Sidebar    = [System.Drawing.Color]::FromArgb(15, 28, 20)
        Header     = [System.Drawing.Color]::FromArgb(10, 20, 15)
        Panel      = [System.Drawing.Color]::FromArgb(16, 30, 22)
        Panel2     = [System.Drawing.Color]::FromArgb(14, 26, 20)
        Panel3     = [System.Drawing.Color]::FromArgb(22, 38, 28)
        Border     = [System.Drawing.Color]::FromArgb(35, 55, 45)
        Text       = [System.Drawing.Color]::FromArgb(240, 243, 248)
        Muted      = [System.Drawing.Color]::FromArgb(166, 176, 189)
        Muted2     = [System.Drawing.Color]::FromArgb(128, 139, 154)
        Accent     = [System.Drawing.Color]::FromArgb(46, 204, 113)
        Accent2    = [System.Drawing.Color]::FromArgb(52, 230, 128)
        AccentDown = [System.Drawing.Color]::FromArgb(40, 180, 100)
        AccentSoft = [System.Drawing.Color]::FromArgb(25, 50, 35)
        Success    = [System.Drawing.Color]::FromArgb(46, 204, 113)
        Warning    = [System.Drawing.Color]::FromArgb(245, 178, 56)
        Danger     = [System.Drawing.Color]::FromArgb(232, 75, 75)
        Blue       = [System.Drawing.Color]::FromArgb(52, 230, 128)
    }
}

# Logo autocontenido. Se usa una version optimizada del arte "exact" para que
# el script no dependa de PNG, SVG ni ICO externos al ejecutarse.
$script:EmbeddedLogoBase64 = @'
/9j/4AAQSkZJRgABAQEAYABgAAD/2wBDAAICAgICAQICAgIDAgIDAwYEAwMDAwcFBQQGCAcJCAgHCAgJCg0LCQoMCggICw8LDA0ODg8OCQsQERAOEQ0ODg7/
2wBDAQIDAwMDAwcEBAcOCQgJDg4ODg4ODg4ODg4ODg4ODg4ODg4ODg4ODg4ODg4ODg4ODg4ODg4ODg4ODg4ODg4ODg7/wAARCAEAAQADASIAAhEBAxEB/8QA
HwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkK
FhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXG
x8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAEC
AxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOE
hYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwD8De1L3pO1
LXsHKLRSUdqBBS0naloAO1HaikoAKWk7UtABRRSUALRRRQAUUYp22gBtFO203FABR3oooAKKKKBhRRRQIKKKSgYvaim06gQUUlLQAUUUUANpe1HaigYdqKO1
HegBaSlptAh1FFFABRQKdto3AbTttP21J5daqDZHMkQbacF4q0sPtmplh5+7W8aLZm6iRR8s56VJ5fFbFrpt1eX8drZ20t5dP92G3iMjt9FUEmvW9L/Z++Lm
qWC3EPgq6tYXXchv54rVmH+7I4b9K9TD5bisU7UacpPyTf5Hl4rM8Fg0niKsYJ/zSS/No8L8s/5FIY6901b9n34u6PaPcXHgi8uIUXc7WEkV1tHqVidm/SvJ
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
'@

function New-EmbeddedLogoImage {
    $bytes=[Convert]::FromBase64String($script:EmbeddedLogoBase64)
    $stream=New-Object System.IO.MemoryStream(,$bytes)
    $source=$null
    try {
        $source=[System.Drawing.Image]::FromStream($stream)
        return New-Object System.Drawing.Bitmap($source)
    }
    finally {
        if($source){$source.Dispose()}
        $stream.Dispose()
    }
}

# Función para cambiar tema
function Set-AppTheme([string]$ThemeName) {
    if ($script:Themes.ContainsKey($ThemeName)) {
        $script:CurrentTheme = $ThemeName
        $newTheme = $script:Themes[$ThemeName]
        foreach ($key in $newTheme.Keys) {
            $C[$key] = $newTheme[$key]
        }
    }
}

# -----------------------------
# Helpers de sistema
# -----------------------------
function Test-IsAdmin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($id)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Restart-AsAdmin {
    if (Test-IsAdmin) { return $true }

    if (-not $PSCommandPath) {
        [System.Windows.Forms.MessageBox]::Show(
            'No se pudo determinar la ruta del script para elevar permisos.',
            $script:AppName,
            'OK',
            'Error'
        ) | Out-Null
        return $false
    }

    try {
        Start-Process powershell.exe -Verb RunAs -ArgumentList @(
            '-NoProfile',
            '-File', ('"{0}"' -f $PSCommandPath)
        )
        return $true
    }
    catch {
        [System.Windows.Forms.MessageBox]::Show(
            'La operacion requiere permisos de administrador.',
            $script:AppName,
            'OK',
            'Warning'
        ) | Out-Null
        return $false
    }
}

function Get-RegistryValueSafe {
    param([string]$Path, [string]$Name)
    try { return (Get-ItemProperty -Path $Path -Name $Name -ErrorAction Stop).$Name }
    catch { return $null }
}

function Get-OSInfo {
    $path = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $productName = Get-RegistryValueSafe $path 'ProductName'
    $editionId = Get-RegistryValueSafe $path 'EditionID'
    $displayVersion = Get-RegistryValueSafe $path 'DisplayVersion'
    $build = Get-RegistryValueSafe $path 'CurrentBuildNumber'
    $ubr = Get-RegistryValueSafe $path 'UBR'
    $installType = Get-RegistryValueSafe $path 'InstallationType'

    if (-not $productName) { $productName = (Get-CimInstance Win32_OperatingSystem).Caption }
    if (-not $editionId) { $editionId = 'Desconocida' }
    if (-not $displayVersion) { $displayVersion = 'N/D' }
    if (-not $build) { $build = [Environment]::OSVersion.Version.Build }

    $fullBuild = if ($null -ne $ubr) { "$build.$ubr" } else { [string]$build }
    $isServer = ($installType -match 'Server') -or ($productName -match 'Server')
    $architecture = if ([Environment]::Is64BitOperatingSystem) { 'x64' } else { 'x86' }

    [pscustomobject]@{
        ProductName      = $productName
        EditionID        = $editionId
        DisplayVersion   = $displayVersion
        Build            = $fullBuild
        InstallationType = $installType
        Architecture     = $architecture
        IsServer         = $isServer
    }
}

function Get-LicenseProduct {
    try {
        $windowsAppId = '55c92734-d682-4d71-983e-d6ec3f16059f'
        # Filtrar en el proveedor CIM evita enumerar centenares de productos
        # para descartarlos despues en PowerShell.
        $cimFilter = "ApplicationID='$windowsAppId' AND PartialProductKey IS NOT NULL"
        $items = Get-CimInstance -ClassName SoftwareLicensingProduct -Filter $cimFilter -ErrorAction Stop |
            Where-Object {
                $_.Name -like 'Windows*' -and
                $_.PartialProductKey
            }

        $licensed = $items | Where-Object LicenseStatus -eq 1 | Select-Object -First 1
        if ($licensed) { return $licensed }
        return ($items | Select-Object -First 1)
    }
    catch {
        return $null
    }
}

function Convert-LicenseStatus {
    param([int]$Status)
    switch ($Status) {
        0 { 'Sin licencia' }
        1 { 'Activado' }
        2 { 'Periodo de gracia OOB' }
        3 { 'Periodo de gracia OOT' }
        4 { 'Gracia no genuina' }
        5 { 'Notificacion' }
        6 { 'Gracia extendida' }
        default { 'Desconocido' }
    }
}

function Get-LicenseChannel {
    param($Product)
    if (-not $Product) { return 'N/D' }
    $desc = [string]$Product.Description
    if ($desc -match 'VOLUME_KMSCLIENT') { return 'Volume: KMS Client' }
    if ($desc -match 'VOLUME_MAK')       { return 'Volume: MAK' }
    if ($desc -match 'OEM_DM')           { return 'OEM: DM' }
    if ($desc -match 'OEM')              { return 'OEM' }
    if ($desc -match 'RETAIL')           { return 'Retail' }
    return ($desc -replace '^.*?,\s*', '' -replace '\s*channel.*$', '').Trim()
}

function Get-ActivationDurationText {
    param($Product, [string]$Channel)

    if (-not $Product) { return 'No disponible' }
    if ([int]$Product.LicenseStatus -ne 1) { return 'No activada' }

    $remainingMinutes = $null
    if ($Product.PSObject.Properties['GracePeriodRemaining'] -and $null -ne $Product.GracePeriodRemaining) {
        $remainingMinutes = [int64]$Product.GracePeriodRemaining
    }

    if ($Channel -match 'KMS') {
        if ($null -ne $remainingMinutes -and $remainingMinutes -gt 0) {
            $remainingDays = [Math]::Max(1, [int][Math]::Ceiling($remainingMinutes / 1440.0))
            return "Vigente · KMS ($remainingDays días)"
        }
        return 'Vigente · renovable por KMS'
    }

    if ($null -ne $remainingMinutes) {
        if ($remainingMinutes -eq 0) { return 'Permanente' }
        if ($remainingMinutes -gt 0) {
            $remainingDays = [Math]::Max(1, [int][Math]::Ceiling($remainingMinutes / 1440.0))
            return "Vigente · $remainingDays días"
        }
    }

    return 'Activada'
}

function Get-KmsConfiguration {
    $name = $null
    $port = $null
    try {
        $svc = Get-CimInstance SoftwareLicensingService -ErrorAction Stop
        if ($svc.KeyManagementServiceMachine) { $name = [string]$svc.KeyManagementServiceMachine }
        if ($svc.KeyManagementServicePort)    { $port = [int]$svc.KeyManagementServicePort }
    } catch {}

    if (-not $name) {
        $spp = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SoftwareProtectionPlatform'
        $name = Get-RegistryValueSafe $spp 'KeyManagementServiceName'
        $regPort = Get-RegistryValueSafe $spp 'KeyManagementServicePort'
        if ($regPort) { $port = [int]$regPort }
    }

    [pscustomobject]@{
        Host = if ($name) { $name } else { $null }
        Port = if ($port) { $port } else { 1688 }
    }
}

function Invoke-Slmgr {
    param(
        [Parameter(Mandatory)][string[]]$Arguments,
        [switch]$RequireAdmin
    )

    if ($RequireAdmin -and -not (Test-IsAdmin)) {
        throw 'Esta operacion requiere permisos de administrador.'
    }

    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = "$env:SystemRoot\System32\cscript.exe"
    $psi.Arguments = ('//Nologo "{0}" {1}' -f $script:Slmgr, (($Arguments | ForEach-Object {
        if ($_ -match '\s') { '"' + ($_ -replace '"','\"') + '"' } else { $_ }
    }) -join ' '))
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true

    $p = New-Object Diagnostics.Process
    $p.StartInfo = $psi
    [void]$p.Start()
    $stdout = $p.StandardOutput.ReadToEnd()
    $stderr = $p.StandardError.ReadToEnd()
    $p.WaitForExit()

    [pscustomobject]@{
        ExitCode = $p.ExitCode
        Output   = (($stdout + [Environment]::NewLine + $stderr).Trim())
    }
}

function Get-ServiceState {
    param([string]$Name)
    try {
        $s = Get-Service -Name $Name -ErrorAction Stop
        return [pscustomobject]@{ Exists=$true; Status=[string]$s.Status; StartType=[string]$s.StartType }
    } catch {
        return [pscustomobject]@{ Exists=$false; Status='No encontrado'; StartType='N/D' }
    }
}

function Test-InternetBasic {
    try {
        return [bool](Test-NetConnection -ComputerName 'www.microsoft.com' -Port 443 -InformationLevel Quiet -WarningAction SilentlyContinue)
    } catch { return $false }
}

function Get-ActivationSnapshot {
    $os = Get-OSInfo
    $product = Get-LicenseProduct
    $kms = Get-KmsConfiguration
    $services = [ordered]@{}
    foreach ($name in @('sppsvc','LicenseManager','ClipSVC')) {
        $services[$name] = Get-ServiceState $name
    }

    $statusCode = if ($product) { [int]$product.LicenseStatus } else { -1 }
    $channel = Get-LicenseChannel $product

    [pscustomobject]@{
        Time        = Get-Date
        OS          = $os
        Product     = $product
        StatusCode  = $statusCode
        Status      = if ($product) { Convert-LicenseStatus $statusCode } else { 'No se pudo consultar' }
        Channel     = $channel
        Activation  = Get-ActivationDurationText $product $channel
        PartialKey  = if ($product -and $product.PartialProductKey) { [string]$product.PartialProductKey } else { 'N/D' }
        ProductId   = Get-RegistryValueSafe 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' 'ProductId'
        Kms         = $kms
        Services    = $services
        Internet    = Test-InternetBasic
        IsAdmin     = Test-IsAdmin
    }
}

# Modo interno utilizado por la UI para consultar en un proceso separado.
# No modifica el sistema; solo serializa el mismo snapshot de lectura.
if ($SnapshotOnly) {
    if ([string]::IsNullOrWhiteSpace($SnapshotOutputPath)) {
        throw 'SnapshotOutputPath es obligatorio en modo SnapshotOnly.'
    }
    Get-ActivationSnapshot | Export-Clixml -LiteralPath $SnapshotOutputPath -Depth 5 -Force
    exit 0
}

function Get-CommonErrorHint {
    param([string]$Text)

    $map = [ordered]@{
        '0xC004F074' = 'Windows esta configurado como cliente KMS, pero no pudo contactar el servidor KMS. Revisa DNS, red, VPN corporativa y puerto 1688.'
        '0xC004F050' = 'La clave de producto no es valida para esta edicion de Windows o el formato no corresponde.'
        '0xC004C003' = 'El servidor de activacion rechazo la clave. Puede estar bloqueada, no corresponder a esta edicion o no ser valida.'
        '0x803F7001' = 'Windows no encontro una licencia digital o clave valida asociada a este equipo.'
        '0xC004F213' = 'Windows no encontro una clave de producto instalada para esta edicion.'
        '0xC004F038' = 'El cliente KMS no cumple el umbral requerido por el host KMS de la organizacion.'
        '0xC004F06C' = 'La hora del sistema puede estar desincronizada respecto al host KMS.'
    }

    foreach ($code in $map.Keys) {
        if ($Text -match [regex]::Escape($code)) {
            return "$code`r`n`r`n$($map[$code])"
        }
    }
    return $null
}

function Test-ProductKeyFormat {
    param([string]$Key)
    return ($Key.Trim().ToUpperInvariant() -match '^[A-Z0-9]{5}(-[A-Z0-9]{5}){4}$')
}

function Test-KmsHostFormat {
    param([string]$Value)
    if ([string]::IsNullOrWhiteSpace($Value)) { return $false }
    return ($Value.Trim() -match '^[A-Za-z0-9][A-Za-z0-9\.\-]{0,252}(?::([1-9][0-9]{0,4}))?$')
}


function Get-DetectedWindowsVersion {
    try {
        $v = (Get-CimInstance Win32_OperatingSystem -ErrorAction Stop).Version
        return [version]$v
    }
    catch {
        return [Environment]::OSVersion.Version
    }
}

function New-IntegratedKeyEntry {
    param(
        [string]$Family,
        [string]$EditionID,
        [string]$Key,
        [string]$Name,
        [string]$Type = 'GVLK / KMS Client'
    )
    [pscustomobject]@{
        Family    = $Family
        EditionID = $EditionID
        Key       = $Key
        Name      = $Name
        Type      = $Type
    }
}

function Get-IntegratedKeyCatalog {
    # Catalogo migrado desde GenLicenseX_Tool.cmd.
    # Las claves Home/Core son claves genericas de instalacion, no GVLK KMS.
    @(
        # Windows 10 / 11
        New-IntegratedKeyEntry 'Client10' 'Core' 'TX9XD-98N7V-6WMQ6-BX7FG-H8Q99' 'Home / Core' 'Clave generica de instalacion'
        New-IntegratedKeyEntry 'Client10' 'CoreN' '3KHY7-WNT83-DGQKR-F7HPR-844BM' 'Home / Core N' 'Clave generica de instalacion'
        New-IntegratedKeyEntry 'Client10' 'CoreSingleLanguage' '7HNRX-D7KGG-3K4RQ-4WPJ4-YTDFH' 'Home Single Language' 'Clave generica de instalacion'
        New-IntegratedKeyEntry 'Client10' 'CoreCountrySpecific' 'PVMJN-6DFY6-9CCP6-7BKTT-D3WVR' 'Home Country Specific' 'Clave generica de instalacion'
        New-IntegratedKeyEntry 'Client10' 'Professional' 'W269N-WFGWX-YVC9B-4J6C9-T83GX' 'Pro'
        New-IntegratedKeyEntry 'Client10' 'ProfessionalN' 'MH37W-N47XK-V7XM9-C7227-GCQG9' 'Pro N'
        New-IntegratedKeyEntry 'Client10' 'ProfessionalWorkstation' 'NRG8B-VKK3Q-CXVCJ-9G2XF-6Q84J' 'Pro for Workstations'
        New-IntegratedKeyEntry 'Client10' 'ProfessionalWorkstationN' '9FNHH-K3HBT-3W4TD-6383H-6XYWF' 'Pro for Workstations N'
        New-IntegratedKeyEntry 'Client10' 'ProfessionalEducation' '6TP4R-GNPTD-KYYHQ-7B7DP-J447Y' 'Pro Education'
        New-IntegratedKeyEntry 'Client10' 'ProfessionalEducationN' 'YVWGF-BXNMC-HTQYQ-CPQ99-66QFC' 'Pro Education N'
        New-IntegratedKeyEntry 'Client10' 'Education' 'NW6C2-QMPVW-D7KKK-3GKT6-VCFB2' 'Education'
        New-IntegratedKeyEntry 'Client10' 'EducationN' '2WH4N-8QGBV-H22JP-CT43Q-MDWWJ' 'Education N'
        New-IntegratedKeyEntry 'Client10' 'Enterprise' 'NPPR9-FWDCX-D2C8J-H872K-2YT43' 'Enterprise'
        New-IntegratedKeyEntry 'Client10' 'EnterpriseN' 'DPH2V-TTNVB-4X9Q3-TJR4H-KHJW4' 'Enterprise N'
        New-IntegratedKeyEntry 'Client10' 'EnterpriseG' 'YYVX9-NTFWV-6MDM3-9PT4T-4M68B' 'Enterprise G'
        New-IntegratedKeyEntry 'Client10' 'EnterpriseGN' '44RPN-FTY23-9VTTB-MP9BX-T84FV' 'Enterprise G N'
        New-IntegratedKeyEntry 'Client10' 'EnterpriseS' 'M7XTQ-FN8P6-TTKYV-9D4CC-J462D' 'Enterprise LTSC'
        New-IntegratedKeyEntry 'Client10' 'EnterpriseSN' '92NFX-8DJQP-P6BBQ-THF9C-7CG2H' 'Enterprise N LTSC'
        New-IntegratedKeyEntry 'Client10' 'IoTEnterpriseS' 'KBN8V-HFGQ4-MGXVD-347P6-PDQGT' 'IoT Enterprise LTSC'
        New-IntegratedKeyEntry 'Client10' 'EnterpriseLTSB' 'DCPHK-NFMTC-H88MJ-PFHPY-QJ4BJ' 'Enterprise LTSB 2016'
        New-IntegratedKeyEntry 'Client10' 'EnterpriseNLTSB' 'QFFDN-GRT3P-VKWWX-X7T3R-8B639' 'Enterprise N LTSB 2016'

        # Windows 8.1
        New-IntegratedKeyEntry 'Client6.3' 'Professional' 'GCRJD-8NW9H-F2CDX-CCM8D-9D6T9' 'Windows 8.1 Pro'
        New-IntegratedKeyEntry 'Client6.3' 'ProfessionalN' 'HMCNV-VVBFX-7HMBH-CTY9B-B4FXY' 'Windows 8.1 Pro N'
        New-IntegratedKeyEntry 'Client6.3' 'Enterprise' 'MHF9N-XY6XB-WVXMC-BTDCT-MKKG7' 'Windows 8.1 Enterprise'
        New-IntegratedKeyEntry 'Client6.3' 'EnterpriseN' 'TT4HM-HN7YT-62K67-RGRQJ-JFFXW' 'Windows 8.1 Enterprise N'

        # Windows 8
        New-IntegratedKeyEntry 'Client6.2' 'Professional' 'NG4HW-VH26C-733KW-K6F98-J8CK4' 'Windows 8 Pro'
        New-IntegratedKeyEntry 'Client6.2' 'ProfessionalN' 'XCVCF-2NXM9-723PB-MHCB7-2RYQQ' 'Windows 8 Pro N'
        New-IntegratedKeyEntry 'Client6.2' 'Enterprise' '32JNW-9KQ84-P47T8-D8GGY-CWCK7' 'Windows 8 Enterprise'
        New-IntegratedKeyEntry 'Client6.2' 'EnterpriseN' 'JMNMF-RHW7P-DMY6X-RF3DR-X2BQT' 'Windows 8 Enterprise N'

        # Windows 7
        New-IntegratedKeyEntry 'Client6.1' 'Professional' 'FJ82H-XT6CR-J8D7P-XQJJ2-GPDD4' 'Windows 7 Professional'
        New-IntegratedKeyEntry 'Client6.1' 'ProfessionalN' 'MRPKT-YTG23-K7D7T-X2JMM-QY7MG' 'Windows 7 Professional N'
        New-IntegratedKeyEntry 'Client6.1' 'Enterprise' '33PXH-7Y6KF-2VJC9-XBBR8-HVTHH' 'Windows 7 Enterprise'
        New-IntegratedKeyEntry 'Client6.1' 'EnterpriseN' 'YDRBP-3D83W-TY26F-D46B2-XCKRJ' 'Windows 7 Enterprise N'

        # Windows Vista
        New-IntegratedKeyEntry 'Client6.0' 'Business' 'YFKBB-PQJJV-G996G-VWGXY-2V3X8' 'Windows Vista Business'
        New-IntegratedKeyEntry 'Client6.0' 'BusinessN' 'HMBQG-8H2RH-C77VX-27R82-VMQBT' 'Windows Vista Business N'
        New-IntegratedKeyEntry 'Client6.0' 'Enterprise' 'VKK3X-68KWM-X2YGT-QR4M6-4BWMV' 'Windows Vista Enterprise'
        New-IntegratedKeyEntry 'Client6.0' 'EnterpriseN' 'VTC42-BM838-43QHV-84HX6-XJXKV' 'Windows Vista Enterprise N'

        # Windows Server SAC
        New-IntegratedKeyEntry 'ServerSAC' 'ServerStandardACor' 'N2KJX-J94YW-TQVFB-DG9YT-724CC' 'Windows Server Standard (SAC)'
        New-IntegratedKeyEntry 'ServerSAC' 'ServerDatacenterACor' '6NMRW-2C8FM-D24W7-TQWMY-CWH2D' 'Windows Server Datacenter (SAC)'

        # Windows Server 2025
        New-IntegratedKeyEntry 'Server2025' 'ServerStandard' 'TVRH6-WHNXV-R9WG3-9XRFY-MY832' 'Windows Server 2025 Standard'
        New-IntegratedKeyEntry 'Server2025' 'ServerDatacenter' 'D764K-2NDRG-47T6Q-P8T8W-YP6DF' 'Windows Server 2025 Datacenter'
        New-IntegratedKeyEntry 'Server2025Azure' '*' 'XGN3F-F394H-FD2MY-PP6FD-8MCRC' 'Windows Server 2025 Datacenter: Azure Edition'

        # Windows Server 2022
        New-IntegratedKeyEntry 'Server2022' 'ServerStandard' 'VDYBN-27WPP-V4HQT-9VMD4-VMK7H' 'Windows Server 2022 Standard'
        New-IntegratedKeyEntry 'Server2022' 'ServerDatacenter' 'WX4NM-KYWYW-QJJR4-XV3QB-6VM33' 'Windows Server 2022 Datacenter'
        New-IntegratedKeyEntry 'Server2022Azure' '*' 'NTBV8-9K7Q8-V27C6-M2BTV-KHMXV' 'Windows Server 2022 Datacenter: Azure Edition'

        # Windows Server 2019
        New-IntegratedKeyEntry 'Server2019' 'ServerStandard' 'N69G4-B89J2-4G8F4-WWYCC-J464C' 'Windows Server 2019 Standard'
        New-IntegratedKeyEntry 'Server2019' 'ServerDatacenter' 'WMDGN-G9PQG-XVVXX-R3X43-63DFG' 'Windows Server 2019 Datacenter'
        New-IntegratedKeyEntry 'Server2019' 'ServerSolution' 'WVDHN-86M7X-466P6-VHXV7-YY726' 'Windows Server 2019 Essentials'

        # Windows Server 2016
        New-IntegratedKeyEntry 'Server2016' 'ServerStandard' 'WC2BQ-8NRM3-FDDYY-2BFGV-KHKQY' 'Windows Server 2016 Standard'
        New-IntegratedKeyEntry 'Server2016' 'ServerDatacenter' 'CB7KF-BWN84-R7R2Y-793K2-8XDDG' 'Windows Server 2016 Datacenter'
        New-IntegratedKeyEntry 'Server2016' 'ServerSolution' 'JCKRF-N37P4-C2D82-9YXRT-4M63B' 'Windows Server 2016 Essentials'

        # Windows Server 2012 R2
        New-IntegratedKeyEntry 'Server6.3' 'ServerStandard' 'D2N9P-3P6X9-2R39C-7RTCD-MDVJX' 'Windows Server 2012 R2 Standard'
        New-IntegratedKeyEntry 'Server6.3' 'ServerDatacenter' 'W3GGN-FT8W3-Y4M27-J84CP-Q3VJ9' 'Windows Server 2012 R2 Datacenter'
        New-IntegratedKeyEntry 'Server6.3' 'ServerSolution' 'KNC87-3J2TX-XB4WP-VCPJV-M4FWM' 'Windows Server 2012 R2 Essentials'

        # Windows Server 2012
        New-IntegratedKeyEntry 'Server6.2' 'ServerStandard' 'XC9B7-NBPP2-83J2H-RHMBY-92BT4' 'Windows Server 2012 Standard'
        New-IntegratedKeyEntry 'Server6.2' 'ServerDatacenter' '48HP8-DN98B-MYWDG-T2DCC-8W83P' 'Windows Server 2012 Datacenter'
        New-IntegratedKeyEntry 'Server6.2' 'ServerSolution' 'HTDQM-NBMMG-KGYDT-2DTKT-J2MPV' 'Windows Server 2012 Essentials'

        # Windows Server 2008 R2
        New-IntegratedKeyEntry 'Server6.1' 'ServerWeb' '6TPJF-RBVHG-WBW2R-86QPH-6RTM4' 'Windows Server 2008 R2 Web'
        New-IntegratedKeyEntry 'Server6.1' 'ServerHPC' 'TT8MH-CG224-D3D7Q-498W2-9QCTX' 'Windows Server 2008 R2 HPC'
        New-IntegratedKeyEntry 'Server6.1' 'ServerStandard' 'YC6KT-GKW9T-YTKYR-T4X34-R7VHC' 'Windows Server 2008 R2 Standard'
        New-IntegratedKeyEntry 'Server6.1' 'ServerEnterprise' '489J6-VHDMP-X63PK-3K798-CPX3Y' 'Windows Server 2008 R2 Enterprise'
        New-IntegratedKeyEntry 'Server6.1' 'ServerDatacenter' '74YFP-3QFB3-KQT8W-PMXWJ-7M648' 'Windows Server 2008 R2 Datacenter'

        # Windows Server 2008
        New-IntegratedKeyEntry 'Server6.0' 'ServerWeb' 'WYR28-R7TFJ-3X2YQ-YCY4H-M249D' 'Windows Web Server 2008'
        New-IntegratedKeyEntry 'Server6.0' 'ServerStandard' 'TM24T-X9RMF-VWXK6-X8JC9-BFGM2' 'Windows Server 2008 Standard'
        New-IntegratedKeyEntry 'Server6.0' 'ServerStandardCore' 'W7VD6-7JFBR-RX26B-YKQ3Y-6FFFJ' 'Windows Server 2008 Standard sin Hyper-V'
        New-IntegratedKeyEntry 'Server6.0' 'ServerEnterprise' 'YQGMW-MPWTJ-34KDK-48M3W-X4Q6V' 'Windows Server 2008 Enterprise'
        New-IntegratedKeyEntry 'Server6.0' 'ServerEnterpriseCore' '39BXF-X8Q23-P2WWT-38T2F-G3FPG' 'Windows Server 2008 Enterprise sin Hyper-V'
        New-IntegratedKeyEntry 'Server6.0' 'ServerDatacenter' '7M67G-PC374-GR742-YH8V4-TCBY3' 'Windows Server 2008 Datacenter'
    )
}


function Get-SetupKeyCatalog {
    <#
        Claves genericas de instalacion para Windows 10/11.
        Estas claves NO activan Windows y NO convierten el equipo en cliente KMS.
        El catalogo GVLK historico del CMD se conserva por separado en
        Get-IntegratedKeyCatalog, pero no se usa en el boton "Clave generica".
    #>
    @(
        New-IntegratedKeyEntry 'Setup10' 'Core'                    'YTMG3-N6DKC-DKB77-7M9GH-8HVX7' 'Home'                   'Clave generica de instalacion'
        New-IntegratedKeyEntry 'Setup10' 'CoreN'                   '4CPRK-NM3K3-X6XXQ-RXX86-WXCHW' 'Home N'                 'Clave generica de instalacion'
        New-IntegratedKeyEntry 'Setup10' 'CoreSingleLanguage'      '7HNRX-D7KGG-3K4RQ-4WPJ4-YTDFH' 'Home Single Language'   'Clave generica de instalacion'
        New-IntegratedKeyEntry 'Setup10' 'CoreCountrySpecific'     'PVMJN-6DFY6-9CCP6-7BKTT-D3WVR' 'Home Country Specific'  'Clave generica de instalacion'
        New-IntegratedKeyEntry 'Setup10' 'Professional'            'VK7JG-NPHTM-C97JM-9MPGT-3V66T' 'Pro'                    'Clave generica de instalacion'
        New-IntegratedKeyEntry 'Setup10' 'ProfessionalN'           '2B87N-8KFHP-DKV6R-Y2C8J-PKCKT' 'Pro N'                  'Clave generica de instalacion'
        New-IntegratedKeyEntry 'Setup10' 'ProfessionalWorkstation' 'DXG7C-N36C4-C4HTG-X4T3X-2YV77' 'Pro for Workstations'   'Clave generica de instalacion'
        New-IntegratedKeyEntry 'Setup10' 'ProfessionalWorkstationN' 'WYPNQ-8C467-V2W6J-TX4WX-WT2RQ' 'Pro N for Workstations' 'Clave generica de instalacion'
        New-IntegratedKeyEntry 'Setup10' 'ProfessionalEducation'   '8PTT6-RNW4C-6V7J2-C2D3X-MHBPB' 'Pro Education'          'Clave generica de instalacion'
        New-IntegratedKeyEntry 'Setup10' 'ProfessionalEducationN'  'GJTYN-HDMQY-FRR76-HVGC7-QPF8P' 'Pro Education N'        'Clave generica de instalacion'
        New-IntegratedKeyEntry 'Setup10' 'Education'               'YNMGQ-8RYV3-4PGQ3-C8XTP-7CFBY' 'Education'              'Clave generica de instalacion'
        New-IntegratedKeyEntry 'Setup10' 'EducationN'              '84NGF-MHBT6-FXBX8-QWJK7-DRR8H' 'Education N'            'Clave generica de instalacion'
        New-IntegratedKeyEntry 'Setup10' 'Enterprise'              'XGVPP-NMH47-7TTHJ-W3FW7-8HV2C' 'Enterprise'             'Clave generica de instalacion'
        New-IntegratedKeyEntry 'Setup10' 'EnterpriseN'             'WGGHN-J84D6-QYCPR-T7PJ7-X766F' 'Enterprise N'           'Clave generica de instalacion'
        New-IntegratedKeyEntry 'Setup10' 'EnterpriseS'             'NK96Y-D9CD8-W44CQ-R8YTK-DYJWX' 'Enterprise LTSC/LTSB'   'Clave generica de instalacion'
    )
}

function Get-SetupProductKey {
    param($OS)
    if (-not $OS) { $OS = Get-OSInfo }
    if ($OS.IsServer) { return $null }

    $version = Get-DetectedWindowsVersion
    if ($version.Major -lt 10) { return $null }

    $edition = [string]$OS.EditionID
    return @(Get-SetupKeyCatalog) | Where-Object { $_.EditionID -eq $edition } | Select-Object -First 1
}

function Repair-PaintDesktopVersion {
    $path = 'HKCU:\Control Panel\Desktop'
    try {
        if (-not (Test-Path $path)) { New-Item -Path $path -Force | Out-Null }
        $currentValue = $null
        $currentKind = $null
        try {
            $key = Get-Item -Path $path -ErrorAction Stop
            $currentValue = $key.GetValue('PaintDesktopVersion', $null)
            if ($null -ne $currentValue) { $currentKind = $key.GetValueKind('PaintDesktopVersion') }
        } catch {}

        if ($currentKind -eq [Microsoft.Win32.RegistryValueKind]::DWord -and [int]$currentValue -eq 0) {
            return '[OK] PaintDesktopVersion ya estaba correcto (DWORD = 0).'
        }

        New-ItemProperty -Path $path -Name 'PaintDesktopVersion' -PropertyType DWord -Value 0 -Force | Out-Null
        return '[OK] PaintDesktopVersion restaurado como DWORD = 0.'
    }
    catch {
        return "[!] PaintDesktopVersion: $($_.Exception.Message)"
    }
}

function Clear-KmsResidualConfiguration {
    $messages = New-Object System.Collections.Generic.List[string]
    if (-not (Test-IsAdmin)) {
        $messages.Add('[!] La limpieza KMS requiere permisos de administrador.')
        return $messages
    }

    try {
        $kms = Get-KmsConfiguration
        if ($kms.Host) {
            $r = Invoke-Slmgr -Arguments @('/ckms') -RequireAdmin
            if ($r.ExitCode -eq 0) {
                $messages.Add("[OK] Servidor KMS manual eliminado: $($kms.Host):$($kms.Port)")
            } else {
                $messages.Add("[!] /ckms: $($r.Output)")
            }
        } else {
            $messages.Add('[OK] No habia un servidor KMS manual configurado.')
        }
    }
    catch {
        $messages.Add("[!] /ckms: $($_.Exception.Message)")
    }

    # Fallback: limpia solo los dos valores que almacenan un host KMS manual.
    # No toca licencias, tokens ni claves de producto.
    $regPath = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SoftwareProtectionPlatform'
    foreach ($name in @('KeyManagementServiceName','KeyManagementServicePort')) {
        try {
            if ($null -ne (Get-RegistryValueSafe $regPath $name)) {
                Remove-ItemProperty -Path $regPath -Name $name -Force -ErrorAction Stop
                $messages.Add("[OK] Residuo de registro eliminado: $name")
            }
        }
        catch {
            $messages.Add("[!] Registro ${name}: $($_.Exception.Message)")
        }
    }
    return $messages
}

function Repair-LicensingServices {
    $messages = New-Object System.Collections.Generic.List[string]
    foreach($name in @('sppsvc','LicenseManager')) {
        try {
            $svc = Get-Service -Name $name -ErrorAction Stop
            if ($svc.Status -ne 'Running') {
                Start-Service -Name $name -ErrorAction Stop
                $messages.Add("[OK] $name iniciado.")
            } else {
                $messages.Add("[OK] $name ya estaba activo.")
            }
        }
        catch {
            $messages.Add("[!] ${name}: $($_.Exception.Message)")
        }
    }

    try {
        $clip = Get-Service -Name 'ClipSVC' -ErrorAction Stop
        if ($clip.StartType -eq 'Disabled') {
            $messages.Add('[!] ClipSVC esta deshabilitado; revisa la configuracion del servicio.')
        } else {
            $messages.Add('[OK] ClipSVC disponible (inicio bajo demanda permitido).')
        }
    }
    catch {
        $messages.Add("[!] ClipSVC: $($_.Exception.Message)")
    }
    return $messages
}

function Invoke-ApplyGenericAndRepair {
    param([switch]$RepairOnly)

    if (-not (Test-IsAdmin)) {
        Show-Warn 'Esta operacion requiere ejecutar GenLicenseX como administrador.'
        return $false
    }

    $os = Get-OSInfo
    $keyInfo = Get-SetupProductKey $os
    $product = Get-LicenseProduct
    $installedLast5 = if ($product -and $product.PartialProductKey) { [string]$product.PartialProductKey } else { '' }
    $targetLast5 = if ($keyInfo) { ($keyInfo.Key -replace '-','').Substring(20,5) } else { '' }
    $keyAlreadyInstalled = ($keyInfo -and $installedLast5 -eq $targetLast5)

    $actionText = if ($RepairOnly) {
        'Se revisara y reparara la configuracion de licencia sin intentar activar Windows.'
    } elseif ($keyInfo -and $keyAlreadyInstalled) {
        "La clave generica de $($keyInfo.Name) ya esta instalada. Se repararan residuos KMS y configuracion del escritorio."
    } elseif ($keyInfo) {
        "Se instalara la clave generica de instalacion para $($keyInfo.Name), se limpiaran residuos KMS y se restaurara la configuracion del escritorio."
    } else {
        "No hay una clave generica de instalacion segura en el catalogo para $($os.ProductName) / $($os.EditionID). Se repararan los demas componentes sin cambiar la clave."
    }

    if (-not (Confirm-Action "$actionText`r`n`r`nNo se ejecutara /ato y no se configurara ningun servidor KMS.`r`n`r`n¿Continuar?" 'Reparacion de licencia')) {
        return $false
    }

    $messages = New-Object System.Collections.Generic.List[string]
    $messages.Add("Sistema: $($os.ProductName) ($($os.Architecture))")
    $messages.Add("EditionID: $($os.EditionID)")
    $messages.Add('')

    if (-not $RepairOnly -and $keyInfo) {
        if ($keyAlreadyInstalled) {
            $messages.Add("[OK] Clave generica ya instalada: *****-$targetLast5")
        } else {
            try {
                $r = Invoke-Slmgr -Arguments @('/ipk',$keyInfo.Key) -RequireAdmin
                if ($r.ExitCode -eq 0) {
                    $messages.Add("[OK] Clave generica instalada para $($keyInfo.Name): *****-$targetLast5")
                } else {
                    $messages.Add("[!] No se pudo instalar la clave generica: $($r.Output)")
                }
            }
            catch {
                $messages.Add("[!] Clave generica: $($_.Exception.Message)")
            }
        }
    } elseif (-not $keyInfo) {
        $messages.Add('[INFO] No se cambio la clave: no hay clave generica de instalacion segura para esta edicion en el catalogo moderno.')
    } else {
        $messages.Add('[INFO] Modo reparar: se conserva la clave instalada.')
    }

    $messages.Add('')
    foreach($m in @(Clear-KmsResidualConfiguration)) { $messages.Add([string]$m) }
    $messages.Add((Repair-PaintDesktopVersion))
    foreach($m in @(Repair-LicensingServices)) { $messages.Add([string]$m) }
    $messages.Add('')
    $messages.Add('[INFO] GenLicenseX no intento activar Windows. Si existe una licencia digital valida, usa el Solucionador de problemas o la activacion oficial de Windows.')

    Show-Info ($messages -join "`r`n") 'Reparacion finalizada'
    Set-StatusMessage 'Reparacion de licencia completada.' $C.Success
    Refresh-Dashboard
    return $true
}

function Get-IntegratedProductKey {
    param($OS)
    if (-not $OS) { $OS = Get-OSInfo }

    $version = Get-DetectedWindowsVersion
    $family = $null
    $edition = [string]$OS.EditionID
    $productName = [string]$OS.ProductName

    if ($OS.IsServer) {
        if ($edition -in @('ServerStandardACor','ServerDatacenterACor')) {
            $family = 'ServerSAC'
        }
        elseif ($version.Major -eq 10) {
            if ($productName -match '2025') {
                if ($productName -match 'Azure') { $family = 'Server2025Azure' } else { $family = 'Server2025' }
            }
            elseif ($productName -match '2022') {
                if ($productName -match 'Azure') { $family = 'Server2022Azure' } else { $family = 'Server2022' }
            }
            elseif ($productName -match '2019') { $family = 'Server2019' }
            elseif ($productName -match '2016') { $family = 'Server2016' }
        }
        elseif ($version.Major -eq 6 -and $version.Minor -eq 3) { $family = 'Server6.3' }
        elseif ($version.Major -eq 6 -and $version.Minor -eq 2) { $family = 'Server6.2' }
        elseif ($version.Major -eq 6 -and $version.Minor -eq 1) { $family = 'Server6.1' }
        elseif ($version.Major -eq 6 -and $version.Minor -eq 0) { $family = 'Server6.0' }
    }
    else {
        if ($version.Major -ge 10) { $family = 'Client10' }
        elseif ($version.Major -eq 6 -and $version.Minor -eq 3) { $family = 'Client6.3' }
        elseif ($version.Major -eq 6 -and $version.Minor -eq 2) { $family = 'Client6.2' }
        elseif ($version.Major -eq 6 -and $version.Minor -eq 1) { $family = 'Client6.1' }
        elseif ($version.Major -eq 6 -and $version.Minor -eq 0) { $family = 'Client6.0' }
    }

    if (-not $family) { return $null }

    $catalog = @(Get-IntegratedKeyCatalog)
    $match = $catalog | Where-Object {
        $_.Family -eq $family -and ($_.EditionID -eq $edition -or $_.EditionID -eq '*')
    } | Select-Object -First 1

    return $match
}

function Invoke-InstallProductKey {
    param(
        [Parameter(Mandatory=$true)][string]$Key,
        [string]$Description = 'clave indicada'
    )

    if (-not (Test-ProductKeyFormat $Key)) {
        Show-Warn 'Formato invalido. Usa XXXXX-XXXXX-XXXXX-XXXXX-XXXXX.'
        return $false
    }
    if (-not (Test-IsAdmin)) {
        Show-Warn 'Reabre GenLicenseX como administrador para instalar una clave.'
        return $false
    }
    if (-not (Confirm-Action "Se instalara $Description en Windows.`r`n`r`n¿Continuar?" 'Instalar clave')) {
        return $false
    }

    try {
        $r = Invoke-Slmgr -Arguments @('/ipk',$Key) -RequireAdmin
        if ($r.ExitCode -eq 0) {
            Show-Info "Windows proceso la solicitud.`r`n`r`n$($r.Output)" 'Clave instalada'
            return $true
        }
        $hint = Get-CommonErrorHint $r.Output
        $message = $r.Output
        if ($hint) { $message += "`r`n`r`n$hint" }
        Show-ErrorBox $message 'No se pudo instalar la clave'
        return $false
    }
    catch {
        Show-ErrorBox $_.Exception.Message
        return $false
    }
}

function Get-ReportText {
    param($Snapshot)
    if (-not $Snapshot) { $Snapshot = Get-ActivationSnapshot }

    $kmsText = if ($Snapshot.Kms.Host) { "$($Snapshot.Kms.Host):$($Snapshot.Kms.Port)" } else { 'No configurado' }
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add("GenLicenseX v$($script:AppVersion) - Reporte")
    $lines.Add(('=' * 58))
    $lines.Add("Fecha:              $($Snapshot.Time)")
    $lines.Add("Administrador:      $($Snapshot.IsAdmin)")
    $lines.Add('')
    $lines.Add('[Windows]')
    $lines.Add("Producto:           $($Snapshot.OS.ProductName)")
    $lines.Add("EditionID:          $($Snapshot.OS.EditionID)")
    $lines.Add("Version:            $($Snapshot.OS.DisplayVersion)")
    $lines.Add("Build:              $($Snapshot.OS.Build)")
    $lines.Add("Arquitectura:       $($Snapshot.OS.Architecture)")
    $lines.Add("Tipo instalacion:   $($Snapshot.OS.InstallationType)")
    $lines.Add('')
    $lines.Add('[Licencia]')
    $lines.Add("Estado:             $($Snapshot.Status)")
    $lines.Add("Tipo activacion:    $($Snapshot.Activation)")
    $lines.Add("Canal:              $($Snapshot.Channel)")
    $lines.Add("Clave parcial:      *****-$($Snapshot.PartialKey)")
    $lines.Add("ID del producto:    $($Snapshot.ProductId)")
    $lines.Add("KMS configurado:    $kmsText")
    $lines.Add("Internet Microsoft: $($Snapshot.Internet)")
    $lines.Add('')
    $lines.Add('[Servicios]')
    foreach ($name in $Snapshot.Services.Keys) {
        $s = $Snapshot.Services[$name]
        $lines.Add(("{0,-18} {1,-12} Inicio: {2}" -f $name, $s.Status, $s.StartType))
    }
    $lines.Add('')
    $lines.Add('El reporte no contiene la clave de producto completa.')
    return ($lines -join [Environment]::NewLine)
}

# -----------------------------
# UI Helpers
# -----------------------------
function New-Label {
    param([string]$Text, [int]$X, [int]$Y, [int]$W, [int]$H=24, [float]$Size=9.5, [System.Drawing.Color]$Color=$C.Text, [switch]$Bold)
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $Text; $l.Location = New-Object System.Drawing.Point($X,$Y); $l.Size = New-Object System.Drawing.Size($W,$H)
    $style = if ($Bold) { [System.Drawing.FontStyle]::Bold } else { [System.Drawing.FontStyle]::Regular }
    $l.Font = New-Object System.Drawing.Font('Segoe UI',$Size,$style)
    $l.UseCompatibleTextRendering = $false
    $l.ForeColor = $Color; $l.BackColor = [System.Drawing.Color]::Transparent
    return $l
}

function New-Button {
    param([string]$Text, [int]$X, [int]$Y, [int]$W=180, [int]$H=38, [switch]$Primary, [switch]$Danger)
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $Text; $b.Location = New-Object System.Drawing.Point($X,$Y); $b.Size = New-Object System.Drawing.Size($W,$H)
    $b.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat; $b.FlatAppearance.BorderSize = 1
    $b.Font = New-Object System.Drawing.Font('Segoe UI Semibold',9,[System.Drawing.FontStyle]::Regular)
    $b.Cursor = [System.Windows.Forms.Cursors]::Hand
    $b.UseCompatibleTextRendering = $false
    if ($Primary) {
        $b.BackColor = $C.Accent; $b.ForeColor = [System.Drawing.Color]::White; $b.FlatAppearance.BorderColor = $C.Accent
        $b.FlatAppearance.MouseOverBackColor = $C.Accent2; $b.FlatAppearance.MouseDownBackColor = $C.Accent2
    } elseif ($Danger) {
        $b.BackColor = $C.Panel2; $b.ForeColor = $C.Danger; $b.FlatAppearance.BorderColor = $C.Danger
        $b.FlatAppearance.MouseOverBackColor = $C.Panel3; $b.FlatAppearance.MouseDownBackColor = $C.Panel3
    } else {
        $b.BackColor = $C.Panel2; $b.ForeColor = $C.Text; $b.FlatAppearance.BorderColor = $C.Border
        $b.FlatAppearance.MouseOverBackColor = $C.Panel3; $b.FlatAppearance.MouseDownBackColor = $C.Panel3
    }
    return $b
}

function New-Card {
    param([int]$X, [int]$Y, [int]$W, [int]$H)
    $p = New-Object System.Windows.Forms.Panel
    $p.Location = New-Object System.Drawing.Point($X,$Y); $p.Size = New-Object System.Drawing.Size($W,$H)
    $p.BackColor = $C.Panel
    return $p
}

function New-ModernDialogShell {
    param(
        [string]$Title,
        [int]$Width = 520,
        [int]$Height = 280,
        [int]$MinWidth = 420,
        [int]$MinHeight = 220
    )

    $form = New-Object System.Windows.Forms.Form
    $form.Text = $Title
    $form.Size = New-Object System.Drawing.Size($Width,$Height)
    $form.MinimumSize = New-Object System.Drawing.Size($MinWidth,$MinHeight)
    $form.StartPosition = 'CenterParent'
    $form.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::None
    $form.BackColor = $C.Border
    $form.ForeColor = $C.Text
    $form.Padding = New-Object System.Windows.Forms.Padding(1)
    $form.Font = New-Object System.Drawing.Font('Segoe UI',9)
    $form.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::Dpi
    $form.AutoScaleDimensions = New-Object System.Drawing.SizeF(96,96)
    $form.KeyPreview = $true

    $shell = New-Object System.Windows.Forms.TableLayoutPanel
    $shell.Dock = 'Fill'
    $shell.Margin = New-Object System.Windows.Forms.Padding(0)
    $shell.Padding = New-Object System.Windows.Forms.Padding(0)
    $shell.BackColor = $C.Bg
    $shell.ColumnCount = 1
    $shell.RowCount = 2
    [void]$shell.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
    [void]$shell.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,44)))
    [void]$shell.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
    $form.Controls.Add($shell)

    $header = New-Object System.Windows.Forms.TableLayoutPanel
    $header.Dock = 'Fill'
    $header.Margin = New-Object System.Windows.Forms.Padding(0)
    $header.Padding = New-Object System.Windows.Forms.Padding(16,0,0,0)
    $header.BackColor = $C.Header
    $header.ColumnCount = 3
    $header.RowCount = 1
    [void]$header.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,24)))
    [void]$header.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
    [void]$header.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,46)))
    [void]$header.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
    $shell.Controls.Add($header,0,0)

    $icon = New-Label ([string][char]0xE9D9) 0 0 24 44 10 $C.Blue
    $icon.Font = New-Object System.Drawing.Font('Segoe MDL2 Assets',10,[System.Drawing.FontStyle]::Regular)
    $icon.Dock = 'Fill'
    $icon.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter

    $titleLabel = New-Label $Title 0 0 300 44 9.5 $C.Text
    $titleLabel.Dock = 'Fill'

    $closeButton = New-Object System.Windows.Forms.Button
    $closeButton.Text = '×'
    $closeButton.Dock = 'Fill'
    $closeButton.Margin = New-Object System.Windows.Forms.Padding(0)
    $closeButton.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $closeButton.FlatAppearance.BorderSize = 0
    $closeButton.FlatAppearance.MouseOverBackColor = $C.Danger
    $closeButton.FlatAppearance.MouseDownBackColor = $C.Danger
    $closeButton.BackColor = $C.Header
    $closeButton.ForeColor = $C.Text
    $closeButton.Font = New-Object System.Drawing.Font('Segoe UI',15,[System.Drawing.FontStyle]::Regular)
    $closeButton.UseCompatibleTextRendering = $false
    $closeButton.TabStop = $false
    $closeButton.Add_Click({
        $owner = $this.FindForm()
        if ($owner) { $owner.Close() }
    })

    $header.Controls.Add($icon,0,0)
    $header.Controls.Add($titleLabel,1,0)
    $header.Controls.Add($closeButton,2,0)

    $dragHandler = {
        param($sender,$e)
        if($e.Button -eq [System.Windows.Forms.MouseButtons]::Left){
            $owner = $sender.FindForm()
            if ($owner) {
                [GNWindowNative]::ReleaseCapture() | Out-Null
                [GNWindowNative]::SendMessage($owner.Handle,0xA1,0x2,0) | Out-Null
            }
        }
    }
    $header.Add_MouseDown($dragHandler)
    $titleLabel.Add_MouseDown($dragHandler)
    $icon.Add_MouseDown($dragHandler)

    $body = New-Object System.Windows.Forms.Panel
    $body.Dock = 'Fill'
    $body.Margin = New-Object System.Windows.Forms.Padding(0)
    $body.BackColor = $C.Bg
    $shell.Controls.Add($body,0,1)

    [pscustomobject]@{
        Form = $form
        Body = $body
        Header = $header
        CloseButton = $closeButton
    }
}

function Show-ModernMessageDialog {
    param(
        [string]$Message,
        [string]$Title = 'GenLicenseX',
        [ValidateSet('Info','Warning','Error','Question')]
        [string]$Kind = 'Info',
        [switch]$YesNo
    )

    $height = if ($Message.Length -gt 420 -or $Message -match "`r|`n") { 360 } else { 245 }
    $dialog = New-ModernDialogShell $Title 540 $height 460 220
    $form = $dialog.Form
    $body = $dialog.Body

    $layout = New-Object System.Windows.Forms.TableLayoutPanel
    $layout.Dock = 'Fill'
    $layout.Margin = New-Object System.Windows.Forms.Padding(0)
    $layout.Padding = New-Object System.Windows.Forms.Padding(22,18,22,16)
    $layout.BackColor = $C.Bg
    $layout.ColumnCount = 2
    $layout.RowCount = 2
    [void]$layout.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,42)))
    [void]$layout.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
    [void]$layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
    [void]$layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,44)))
    $body.Controls.Add($layout)

    $glyph = switch($Kind){
        'Warning' { [string][char]0xE7BA }
        'Error' { [string][char]0xEA39 }
        'Question' { [string][char]0xE9CE }
        default { [string][char]0xE946 }
    }
    $glyphColor = switch($Kind){
        'Warning' { $C.Warning }
        'Error' { $C.Danger }
        default { $C.Blue }
    }

    $icon = New-Label $glyph 0 0 32 32 15 $glyphColor
    $icon.Font = New-Object System.Drawing.Font('Segoe MDL2 Assets',15,[System.Drawing.FontStyle]::Regular)
    $icon.Dock = 'Top'
    $icon.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $layout.Controls.Add($icon,0,0)

    $text = New-Object System.Windows.Forms.RichTextBox
    $text.Dock = 'Fill'
    $text.Margin = New-Object System.Windows.Forms.Padding(10,0,0,0)
    $text.BackColor = $C.Bg
    $text.ForeColor = $C.Text
    $text.BorderStyle = 'None'
    $text.ReadOnly = $true
    $text.DetectUrls = $false
    $text.ScrollBars = 'Vertical'
    $text.Font = New-Object System.Drawing.Font('Segoe UI',9.2,[System.Drawing.FontStyle]::Regular)
    $text.Text = $Message
    $text.TabStop = $false
    $layout.Controls.Add($text,1,0)

    $buttons = New-Object System.Windows.Forms.FlowLayoutPanel
    $buttons.Dock = 'Fill'
    $buttons.FlowDirection = [System.Windows.Forms.FlowDirection]::RightToLeft
    $buttons.WrapContents = $false
    $buttons.Margin = New-Object System.Windows.Forms.Padding(0)
    $buttons.Padding = New-Object System.Windows.Forms.Padding(0,8,0,0)
    $buttons.BackColor = $C.Bg
    $layout.Controls.Add($buttons,1,1)

    if ($YesNo) {
        $yes = New-Button 'Sí' 0 0 92 34 -Primary
        $no = New-Button 'No' 0 0 92 34
        $yes.Margin = New-Object System.Windows.Forms.Padding(8,0,0,0)
        $no.Margin = New-Object System.Windows.Forms.Padding(8,0,0,0)
        $yes.Add_Click({ $form.Tag='Yes'; $form.Close() })
        $no.Add_Click({ $form.Tag='No'; $form.Close() })
        $buttons.Controls.AddRange(@($yes,$no))
        $form.AcceptButton = $yes
        $form.CancelButton = $no
    } else {
        $ok = New-Button 'Aceptar' 0 0 110 34 -Primary
        $ok.Margin = New-Object System.Windows.Forms.Padding(8,0,0,0)
        $ok.Add_Click({ $form.Tag='OK'; $form.Close() })
        $buttons.Controls.Add($ok)
        $form.AcceptButton = $ok
        $form.CancelButton = $ok
    }

    $form.Add_KeyDown({
        param($sender,$e)
        if($e.KeyCode -eq [System.Windows.Forms.Keys]::Escape){$form.Close()}
    })

    $ownerVar = Get-Variable -Scope Script -Name MainForm -ErrorAction SilentlyContinue
    if ($ownerVar -and $ownerVar.Value -and -not $ownerVar.Value.IsDisposed) {
        [void]$form.ShowDialog($ownerVar.Value)
    } else {
        [void]$form.ShowDialog()
    }
    return $form.Tag
}

function Show-Info([string]$Message, [string]$Title='GenLicenseX') {
    [void](Show-ModernMessageDialog -Message $Message -Title $Title -Kind Info)
}
function Show-Warn([string]$Message, [string]$Title='GenLicenseX') {
    [void](Show-ModernMessageDialog -Message $Message -Title $Title -Kind Warning)
}
function Show-ErrorBox([string]$Message, [string]$Title='GenLicenseX') {
    [void](Show-ModernMessageDialog -Message $Message -Title $Title -Kind Error)
}
function Confirm-Action([string]$Message, [string]$Title='Confirmar') {
    return ((Show-ModernMessageDialog -Message $Message -Title $Title -Kind Question -YesNo) -eq 'Yes')
}

# -----------------------------
# Dialogos de acciones
# -----------------------------
function Show-InstallKeyDialog {
    $dialog = New-ModernDialogShell 'Instalar clave de producto' 650 500 620 455
    $f = $dialog.Form
    $dialogBody = $dialog.Body

    $dialogBody.Controls.Add((New-Label 'Instalar clave de producto' 24 18 500 30 15 $C.Text -Bold))
    $dialogBody.Controls.Add((New-Label 'Elige una clave manual o instala la clave generica correspondiente a esta edicion.' 24 51 575 24 9.5 $C.Muted))

    $btnManualMode = New-Button 'Clave manual' 24 86 286 38 -Primary
    $btnIntegratedMode = New-Button 'Clave generica' 320 86 286 38
    $dialogBody.Controls.AddRange(@($btnManualMode,$btnIntegratedMode))

    $panelManual = New-Card 24 138 582 232
    $panelIntegrated = New-Card 24 138 582 232
    $panelIntegrated.Visible = $false
    $dialogBody.Controls.AddRange(@($panelManual,$panelIntegrated))

    # ---- Clave manual ----
    $panelManual.Controls.Add((New-Label 'Clave manual' 18 14 250 26 12 $C.Text -Bold))
    $panelManual.Controls.Add((New-Label 'Escribe una clave valida para la edicion instalada.' 18 43 520 22 9 $C.Muted))

    $tb = New-Object System.Windows.Forms.TextBox
    $tb.Location=New-Object System.Drawing.Point(18,82)
    $tb.Size=New-Object System.Drawing.Size(546,30)
    $tb.Font=New-Object System.Drawing.Font('Consolas',12)
    $tb.BackColor=$C.Panel2
    $tb.ForeColor=$C.Text
    $tb.BorderStyle='FixedSingle'
    $tb.CharacterCasing='Upper'
    $tb.MaxLength=29
    $panelManual.Controls.Add($tb)

    $panelManual.Controls.Add((New-Label 'La clave completa no se guarda ni aparece en los reportes.' 18 122 535 22 8.5 $C.Muted))
    $btnManualInstall = New-Button 'Instalar clave manual' 344 168 220 38 -Primary
    $panelManual.Controls.Add($btnManualInstall)

    # ---- Clave integrada ----
    $os = Get-OSInfo
    $keyInfo = Get-SetupProductKey $os
    $panelIntegrated.Controls.Add((New-Label 'Clave generica para este Windows' 18 14 350 26 12 $C.Text -Bold))

    if ($keyInfo) {
        $panelIntegrated.Controls.Add((New-Label "Edicion: $($keyInfo.Name)" 18 48 535 22 9.5 $C.Text -Bold))
        $displayKeyType = 'Clave generica de instalacion (sin KMS)'
        $panelIntegrated.Controls.Add((New-Label "Tipo: $displayKeyType" 18 75 535 22 9 $C.Muted))

        $keyBox = New-Object System.Windows.Forms.TextBox
        $keyBox.Location=New-Object System.Drawing.Point(18,106)
        $keyBox.Size=New-Object System.Drawing.Size(546,30)
        $keyBox.Font=New-Object System.Drawing.Font('Consolas',12)
        $keyBox.BackColor=$C.Panel2
        $keyBox.ForeColor=$C.Text
        $keyBox.BorderStyle='FixedSingle'
        $keyBox.ReadOnly=$true
        $keyBox.Text=$keyInfo.Key
        $panelIntegrated.Controls.Add($keyBox)

        $noteText = 'Instala la clave generica de instalacion, limpia residuos KMS y restaura PaintDesktopVersion como DWORD = 0. No intenta activar Windows.'
        $panelIntegrated.Controls.Add((New-Label $noteText 18 143 535 42 8.5 $C.Muted))
        $btnIntegratedInstall = New-Button 'Instalar clave generica' 344 184 220 36 -Primary
        $panelIntegrated.Controls.Add($btnIntegratedInstall)
        $btnIntegratedInstall.Add_Click({
            $f.Hide()
            if (Invoke-ApplyGenericAndRepair) {
                $f.Tag='refresh'
                $f.Close()
            } else {
                $f.Show()
            }
        })
    }
    else {
        $panelIntegrated.Controls.Add((New-Label "Edicion detectada: $($os.EditionID)" 18 52 535 24 9.5 $C.Text -Bold))
        $panelIntegrated.Controls.Add((New-Label 'No encontre una clave generica de instalacion compatible para esta edicion. El catalogo GVLK historico se conserva, pero no se aplica automaticamente.' 18 88 535 48 9 $C.Warning))
        $panelIntegrated.Controls.Add((New-Label 'Puedes volver a Clave manual e instalar una clave valida para esta edicion.' 18 142 535 42 8.5 $C.Muted))
    }

    $cancel = New-Button 'Cerrar' 510 382 96 34
    $dialogBody.Controls.Add($cancel)

    $btnManualMode.Add_Click({
        $panelManual.Visible=$true
        $panelIntegrated.Visible=$false
        $btnManualMode.BackColor=$C.Accent
        $btnManualMode.ForeColor=[System.Drawing.Color]::White
        $btnManualMode.FlatAppearance.BorderColor=$C.Accent
        $btnIntegratedMode.BackColor=$C.Panel2
        $btnIntegratedMode.ForeColor=$C.Text
        $btnIntegratedMode.FlatAppearance.BorderColor=$C.Border
    })

    $btnIntegratedMode.Add_Click({
        $panelManual.Visible=$false
        $panelIntegrated.Visible=$true
        $btnIntegratedMode.BackColor=$C.Accent
        $btnIntegratedMode.ForeColor=[System.Drawing.Color]::White
        $btnIntegratedMode.FlatAppearance.BorderColor=$C.Accent
        $btnManualMode.BackColor=$C.Panel2
        $btnManualMode.ForeColor=$C.Text
        $btnManualMode.FlatAppearance.BorderColor=$C.Border
    })

    $btnManualInstall.Add_Click({
        $key = $tb.Text.Trim().ToUpperInvariant()
        if (Invoke-InstallProductKey -Key $key -Description 'la clave indicada') {
            $f.Tag='refresh'
            $f.Close()
        }
    })

    $cancel.Add_Click({ $f.Close() })
    $f.CancelButton=$cancel
    [void]$f.ShowDialog($script:MainForm)
    return $f.Tag
}

function Show-KmsDialog {
    $dialog = New-ModernDialogShell 'KMS de organizacion' 570 404 520 340
    $f = $dialog.Form
    $dialogBody = $dialog.Body

    $dialogBody.Controls.Add((New-Label 'KMS de organizacion' 24 20 500 30 15 $C.Text -Bold))
    $dialogBody.Controls.Add((New-Label 'Configura solo el servidor KMS autorizado por tu empresa o institucion.' 24 56 510 40 9.5 $C.Muted))

    $dialogBody.Controls.Add((New-Label 'Servidor' 24 108 100 22 9 $C.Muted -Bold))
    $tb = New-Object System.Windows.Forms.TextBox
    $tb.Location=New-Object System.Drawing.Point(24,134); $tb.Size=New-Object System.Drawing.Size(510,28)
    $tb.Font=New-Object System.Drawing.Font('Segoe UI',10); $tb.BackColor=$C.Panel2; $tb.ForeColor=$C.Text; $tb.BorderStyle='FixedSingle'
    $tb.Text='kms.empresa.local:1688'
    $dialogBody.Controls.Add($tb)

    $current = Get-KmsConfiguration
    $currentText = if($current.Host){"Actual: $($current.Host):$($current.Port)"}else{'Actual: no configurado'}
    $dialogBody.Controls.Add((New-Label $currentText 24 172 510 24 9 $C.Muted))

    $clear = New-Button 'Limpiar KMS' 24 238 130 38 -Danger
    $cancel = New-Button 'Cancelar' 322 238 100 38
    $save = New-Button 'Guardar' 434 238 100 38 -Primary

    $save.Add_Click({
        if (-not (Test-IsAdmin)) { Show-Warn 'Reabre GenLicenseX como administrador.'; return }
        $value=$tb.Text.Trim()
        if (-not (Test-KmsHostFormat $value)) { Show-Warn 'Servidor invalido. Ejemplo: kms.empresa.local:1688'; return }
        if (-not (Confirm-Action "Se configurara '$value' como KMS de la organizacion.`r`n`r`n¿Continuar?")) { return }
        try {
            $r=Invoke-Slmgr -Arguments @('/skms',$value) -RequireAdmin
            if($r.ExitCode -eq 0){ Show-Info $r.Output; $f.Tag='refresh'; $f.Close() } else { Show-ErrorBox $r.Output }
        }catch{Show-ErrorBox $_.Exception.Message}
    })
    $clear.Add_Click({
        if (-not (Test-IsAdmin)) { Show-Warn 'Reabre GenLicenseX como administrador.'; return }
        if (-not (Confirm-Action 'Esto eliminara el servidor KMS configurado manualmente. ¿Continuar?')) { return }
        try {
            $r=Invoke-Slmgr -Arguments @('/ckms') -RequireAdmin
            if($r.ExitCode -eq 0){ Show-Info $r.Output; $f.Tag='refresh'; $f.Close() } else { Show-ErrorBox $r.Output }
        }catch{Show-ErrorBox $_.Exception.Message}
    })
    $cancel.Add_Click({$f.Close()})
    $dialogBody.Controls.AddRange(@($clear,$cancel,$save))
    [void]$f.ShowDialog($script:MainForm)
    return $f.Tag
}

function Show-Diagnostics {
    param($Snapshot)

    # Diagnostico forma parte de la navegacion principal. Nunca abre un modal:
    # actualiza la pagina interna y reutiliza la verificacion en segundo plano.
    if ($Snapshot) {
        Update-DiagnosticsPage $Snapshot
    } elseif ($script:LastResult) {
        Update-DiagnosticsPage $script:LastResult
    }
    Show-Page $pageDiagnostics
    if (-not $Snapshot -and -not $script:LastResult) { Refresh-Dashboard }
}

function Show-LegacyDiagnosticsDialog {
    param($Snapshot)
    if (-not $Snapshot) { $Snapshot=Get-ActivationSnapshot }

    $f=New-Object System.Windows.Forms.Form
    $f.Text='Diagnostico de licenciamiento'
    $f.Size=New-Object System.Drawing.Size(760,560)
    $f.MinimumSize=New-Object System.Drawing.Size(700,500)
    $f.StartPosition='CenterParent'
    $f.FormBorderStyle=[System.Windows.Forms.FormBorderStyle]::None
    $f.BackColor=$C.Border
    $f.ForeColor=$C.Text
    $f.Padding=New-Object System.Windows.Forms.Padding(1)
    $f.Font=New-Object System.Drawing.Font('Segoe UI',9)
    $f.AutoScaleMode=[System.Windows.Forms.AutoScaleMode]::Dpi
    $f.AutoScaleDimensions=New-Object System.Drawing.SizeF(96,96)
    $f.KeyPreview=$true

    $shell=New-Object System.Windows.Forms.TableLayoutPanel
    $shell.Dock='Fill'
    $shell.Margin=New-Object System.Windows.Forms.Padding(0)
    $shell.Padding=New-Object System.Windows.Forms.Padding(0)
    $shell.BackColor=$C.Bg
    $shell.ColumnCount=1
    $shell.RowCount=3
    [void]$shell.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
    [void]$shell.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,44)))
    [void]$shell.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
    [void]$shell.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,56)))
    $f.Controls.Add($shell)

    $top=New-Object System.Windows.Forms.TableLayoutPanel
    $top.Dock='Fill'
    $top.Margin=New-Object System.Windows.Forms.Padding(0)
    $top.Padding=New-Object System.Windows.Forms.Padding(18,0,0,0)
    $top.BackColor=$C.Header
    $top.ColumnCount=3
    $top.RowCount=1
    [void]$top.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,24)))
    [void]$top.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
    [void]$top.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,46)))
    [void]$top.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
    $shell.Controls.Add($top,0,0)

    $topIcon=New-ModernLabel ([string][char]0xE9D9) 10 $C.Blue
    $topIcon.Font=New-Object System.Drawing.Font('Segoe MDL2 Assets',10,[System.Drawing.FontStyle]::Regular)
    $topIcon.Dock='Fill'
    $topIcon.TextAlign=[System.Drawing.ContentAlignment]::MiddleCenter
    $topTitle=New-ModernLabel 'Diagnóstico de licenciamiento' 9.5 $C.Text
    $topTitle.Dock='Fill'
    $btnDialogClose=New-Object System.Windows.Forms.Button
    $btnDialogClose.Text='×'
    $btnDialogClose.Dock='Fill'
    $btnDialogClose.Margin=New-Object System.Windows.Forms.Padding(0)
    $btnDialogClose.FlatStyle=[System.Windows.Forms.FlatStyle]::Flat
    $btnDialogClose.FlatAppearance.BorderSize=0
    $btnDialogClose.FlatAppearance.MouseOverBackColor=$C.Danger
    $btnDialogClose.FlatAppearance.MouseDownBackColor=$C.Danger
    $btnDialogClose.BackColor=$C.Header
    $btnDialogClose.ForeColor=$C.Text
    $btnDialogClose.Font=New-Object System.Drawing.Font('Segoe UI',15,[System.Drawing.FontStyle]::Regular)
    $btnDialogClose.UseCompatibleTextRendering=$false
    $btnDialogClose.TabStop=$false
    $top.Controls.Add($topIcon,0,0)
    $top.Controls.Add($topTitle,1,0)
    $top.Controls.Add($btnDialogClose,2,0)

    $body=New-Object System.Windows.Forms.TableLayoutPanel
    $body.Dock='Fill'
    $body.Margin=New-Object System.Windows.Forms.Padding(0)
    $body.Padding=New-Object System.Windows.Forms.Padding(22,18,22,0)
    $body.BackColor=$C.Bg
    $body.ColumnCount=1
    $body.RowCount=3
    [void]$body.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
    [void]$body.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,34)))
    [void]$body.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,26)))
    [void]$body.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
    $shell.Controls.Add($body,0,1)

    $heading=New-SectionHeader 'Diagnóstico de licenciamiento'
    $heading.Dock='Fill'
    $sub=New-ModernLabel 'GenLicenseX revisa el estado sin modificar tu licencia.' 9 $C.Muted
    $sub.Dock='Fill'
    $body.Controls.Add($heading,0,0)
    $body.Controls.Add($sub,0,1)

    $box=New-Object System.Windows.Forms.RichTextBox
    $box.Dock='Fill'
    $box.Margin=New-Object System.Windows.Forms.Padding(0,8,0,0)
    $box.Padding=New-Object System.Windows.Forms.Padding(12)
    $box.BackColor=$C.Panel
    $box.ForeColor=$C.Text
    $box.BorderStyle='FixedSingle'
    $box.ReadOnly=$true
    $box.Font=New-Object System.Drawing.Font('Consolas',10,[System.Drawing.FontStyle]::Regular)
    $box.DetectUrls=$false
    $box.TabStop=$false

    $kms = if($Snapshot.Kms.Host){"$($Snapshot.Kms.Host):$($Snapshot.Kms.Port)"}else{'No configurado'}
    $lines=@()
    $lines += "[Windows]"
    $lines += "  Producto .......... $($Snapshot.OS.ProductName)"
    $lines += "  EditionID ......... $($Snapshot.OS.EditionID)"
    $lines += "  Build ............. $($Snapshot.OS.Build)"
    $lines += "  Arquitectura ...... $($Snapshot.OS.Architecture)"
    $lines += ''
    $lines += '[Licencia]'
    $lines += "  Estado ............ $($Snapshot.Status)"
    $lines += "  Canal ............. $($Snapshot.Channel)"
    $lines += "  Clave parcial ..... *****-$($Snapshot.PartialKey)"
    $lines += "  KMS ............... $kms"
    $lines += ''
    $lines += '[Servicios]'
    foreach($name in $Snapshot.Services.Keys){
        $s=$Snapshot.Services[$name]
        $mark=if($s.Status -eq 'Running'){'OK'}elseif(-not $s.Exists){'N/A'}else{'REVISAR'}
        $lines += ("  {0,-16} {1,-10} [{2}]" -f $name,$s.Status,$mark)
    }
    $lines += ''
    $lines += '[Conectividad]'
    $lines += "  Microsoft HTTPS ... $(if($Snapshot.Internet){'OK'}else{'Sin respuesta'})"
    $lines += ''
    $lines += '[Resultado]'
    if($Snapshot.StatusCode -eq 1){
        $lines += '  Windows está activado.'
    } elseif($Snapshot.Channel -match 'KMS' -and -not $Snapshot.Kms.Host){
        $lines += '  Windows usa canal KMS, pero no hay un host KMS configurado manualmente.'
        $lines += '  Si pertenece a una organizacion, comprueba red/VPN/DNS corporativo.'
    } else {
        $lines += '  Windows no está activado. Comprueba la clave de esta edición.'
    }
    $box.Text=$lines -join "`r`n"
    $body.Controls.Add($box,0,2)

    $footer=New-Object System.Windows.Forms.TableLayoutPanel
    $footer.Dock='Fill'
    $footer.Margin=New-Object System.Windows.Forms.Padding(0)
    $footer.Padding=New-Object System.Windows.Forms.Padding(22,9,22,14)
    $footer.BackColor=$C.Bg
    $footer.ColumnCount=2
    $footer.RowCount=1
    [void]$footer.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
    [void]$footer.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,116)))
    [void]$footer.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
    $shell.Controls.Add($footer,0,2)

    $hint=New-ModernLabel 'Solo lectura. No se modifica la licencia ni la configuración.' 8.5 $C.Muted
    $hint.Dock='Fill'
    $close=New-ModernActionButton 'Cerrar' $null -Primary -NoChevron
    $close.Dock='Fill'
    $close.Margin=New-Object System.Windows.Forms.Padding(0)
    $close.Height=36
    $footer.Controls.Add($hint,0,0)
    $footer.Controls.Add($close,1,0)

    $close.Add_Click({$f.Close()})
    $btnDialogClose.Add_Click({$f.Close()})
    $f.Add_KeyDown({
        param($sender,$e)
        if($e.KeyCode -eq [System.Windows.Forms.Keys]::Escape){$f.Close()}
    })
    $dialogDragHandler={
        param($sender,$e)
        if($e.Button -eq [System.Windows.Forms.MouseButtons]::Left){
            [GNWindowNative]::ReleaseCapture() | Out-Null
            [GNWindowNative]::SendMessage($f.Handle,0xA1,0x2,0) | Out-Null
        }
    }
    $top.Add_MouseDown($dialogDragHandler)
    $topTitle.Add_MouseDown($dialogDragHandler)
    $topIcon.Add_MouseDown($dialogDragHandler)
    $f.CancelButton=$close
    [void]$f.ShowDialog($script:MainForm)
}

function Invoke-BasicRepair {
    return (Invoke-ApplyGenericAndRepair -RepairOnly)
}


# -----------------------------
# UI moderna v2.2
# -----------------------------
try {
    Add-Type -TypeDefinition @"
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Text;
using System.Runtime.InteropServices;
using System.Windows.Forms;

public class GNRoundedPanel : Panel {
    public int CornerRadius { get; set; }
    public Color BorderColor { get; set; }
    public int BorderSize { get; set; }

    public GNRoundedPanel() {
        CornerRadius = 14;
        BorderColor = Color.FromArgb(45, 52, 68);
        BorderSize = 1;
        DoubleBuffered = true;
        ResizeRedraw = true;
    }

    private GraphicsPath BuildPath(Rectangle rect, int radius) {
        int d = Math.Max(2, radius * 2);
        GraphicsPath path = new GraphicsPath();
        path.AddArc(rect.X, rect.Y, d, d, 180, 90);
        path.AddArc(rect.Right - d, rect.Y, d, d, 270, 90);
        path.AddArc(rect.Right - d, rect.Bottom - d, d, d, 0, 90);
        path.AddArc(rect.X, rect.Bottom - d, d, d, 90, 90);
        path.CloseFigure();
        return path;
    }

    protected override void OnResize(EventArgs e) {
        base.OnResize(e);
        if (Width > 2 && Height > 2) {
            using (GraphicsPath path = BuildPath(new Rectangle(0, 0, Width, Height), CornerRadius)) {
                Region = new Region(path);
            }
        }
        Invalidate();
    }

    protected override void OnPaint(PaintEventArgs e) {
        base.OnPaint(e);
        e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
        e.Graphics.PixelOffsetMode = PixelOffsetMode.HighQuality;
        e.Graphics.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;
        e.Graphics.InterpolationMode = InterpolationMode.HighQualityBicubic;
        Rectangle rect = new Rectangle(0, 0, Width - 1, Height - 1);
        using (GraphicsPath path = BuildPath(rect, CornerRadius))
        using (Pen pen = new Pen(BorderColor, BorderSize)) {
            e.Graphics.DrawPath(pen, path);
        }
    }
}

public class GNRoundedButton : Button {
    public int CornerRadius { get; set; }
    public Color BorderColor { get; set; }
    public int BorderSize { get; set; }
    public bool ShowChevron { get; set; }
    public Color ChevronColor { get; set; }

    public GNRoundedButton() {
        CornerRadius = 10;
        BorderColor = Color.FromArgb(37, 46, 58);
        BorderSize = 1;
        ShowChevron = false;
        ChevronColor = Color.FromArgb(166,176,189);
        DoubleBuffered = true;
        ResizeRedraw = true;
    }

    private GraphicsPath BuildPath(Rectangle rect, int radius) {
        int d = Math.Max(2, radius * 2);
        GraphicsPath path = new GraphicsPath();
        path.AddArc(rect.X, rect.Y, d, d, 180, 90);
        path.AddArc(rect.Right - d, rect.Y, d, d, 270, 90);
        path.AddArc(rect.Right - d, rect.Bottom - d, d, d, 0, 90);
        path.AddArc(rect.X, rect.Bottom - d, d, d, 90, 90);
        path.CloseFigure();
        return path;
    }

    protected override void OnResize(EventArgs e) {
        base.OnResize(e);
        if (Width > 2 && Height > 2) {
            using (GraphicsPath path = BuildPath(new Rectangle(0, 0, Width, Height), CornerRadius)) {
                Region = new Region(path);
            }
        }
        Invalidate();
    }

    protected override void OnPaint(PaintEventArgs pevent) {
        base.OnPaint(pevent);
        pevent.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
        pevent.Graphics.PixelOffsetMode = PixelOffsetMode.HighQuality;
        pevent.Graphics.TextRenderingHint = TextRenderingHint.ClearTypeGridFit;
        pevent.Graphics.InterpolationMode = InterpolationMode.HighQualityBicubic;
        Rectangle rect = new Rectangle(0, 0, Width - 1, Height - 1);
        using (GraphicsPath path = BuildPath(rect, CornerRadius))
        using (Pen pen = new Pen(BorderColor, BorderSize)) {
            pevent.Graphics.DrawPath(pen, path);
        }

        if (ShowChevron && Width > 38) {
            int cx = Width - 22;
            int cy = Height / 2;
            using (Pen p = new Pen(ChevronColor, 1.7f)) {
                p.StartCap = LineCap.Round;
                p.EndCap = LineCap.Round;
                pevent.Graphics.DrawLine(p, cx - 3, cy - 5, cx + 2, cy);
                pevent.Graphics.DrawLine(p, cx + 2, cy, cx - 3, cy + 5);
            }
        }
    }
}

public static class GNWindowNative {
    [DllImport("user32.dll")] public static extern bool ReleaseCapture();
    [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr hWnd, int Msg, int wParam, int lParam);
    [DllImport("user32.dll")] public static extern bool DestroyIcon(IntPtr hIcon);
}
"@ -ReferencedAssemblies 'System.Windows.Forms','System.Drawing'
} catch {
    if (-not ('GNRoundedPanel' -as [type])) { throw }
}

function New-ModernLabel {
    param(
        [string]$Text,
        [float]$Size = 10,
        [System.Drawing.Color]$Color = $C.Text,
        [switch]$Bold,
        [System.Drawing.ContentAlignment]$Align = [System.Drawing.ContentAlignment]::MiddleLeft
    )
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $Text
    $l.AutoSize = $false
    $l.AutoEllipsis = $true
    $l.ForeColor = $Color
    $l.BackColor = [System.Drawing.Color]::Transparent
    $l.TextAlign = $Align
    $l.UseCompatibleTextRendering = $false
    $style = if ($Bold) { [System.Drawing.FontStyle]::Bold } else { [System.Drawing.FontStyle]::Regular }
    $l.Font = New-Object System.Drawing.Font('Segoe UI', $Size, $style)
    return $l
}

function New-GlyphBitmap {
    param(
        [string]$Glyph,
        [System.Drawing.Color]$Color,
        [int]$Size = 16,
        [int]$YOffset = 0
    )
    $bitmap = New-Object System.Drawing.Bitmap($Size,$Size)
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    # El lienzo y la fuente crecen juntos: evita ampliar un bitmap pequeño y
    # conserva bordes nítidos en escalado DPI.
    # El glifo se dibuja directamente al tamaño final del lienzo. Segoe MDL2
    # incluye margen interno propio, por lo que reducir la fuente hacía que los
    # símbolos se percibieran bastante más pequeños que el bitmap solicitado.
    $glyphFontSize = [Math]::Max(14,$Size)
    $font = New-Object System.Drawing.Font('Segoe MDL2 Assets',$glyphFontSize,[System.Drawing.FontStyle]::Regular,[System.Drawing.GraphicsUnit]::Pixel)
    $brush = New-Object System.Drawing.SolidBrush($Color)
    $format = New-Object System.Drawing.StringFormat
    try {
        $graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $graphics.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAliasGridFit
        $format.Alignment = [System.Drawing.StringAlignment]::Center
        $format.LineAlignment = [System.Drawing.StringAlignment]::Center
        $graphics.DrawString($Glyph,$font,$brush,(New-Object System.Drawing.RectangleF(0,$YOffset,$Size,$Size)),$format)
    }
    finally {
        $format.Dispose()
        $brush.Dispose()
        $font.Dispose()
        $graphics.Dispose()
    }
    return $bitmap
}

function New-KeyIconBitmap {
    param(
        [System.Drawing.Color]$Color,
        [int]$Size = 24
    )
    $bitmap = New-Object System.Drawing.Bitmap($Size,$Size)
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    try {
        $graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $thickness = [Math]::Max(1.8,$Size/10.5)
        $pen = New-Object System.Drawing.Pen($Color, $thickness)
        $pen.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
        $pen.EndCap = [System.Drawing.Drawing2D.LineCap]::Round
        $s = $Size / 24.0

        # Llave horizontal clasica: aro a la izquierda, vastago recto a la
        # derecha y dientes perpendiculares en la punta (evita que se
        # confunda con el icono de un control deslizante/slider).
        $ringD = 9 * $s
        $ringX = 1.5 * $s
        $ringY = (12 * $s) - ($ringD/2)
        $graphics.DrawEllipse($pen, $ringX, $ringY, $ringD, $ringD)

        $shaftY = 12 * $s
        $shaftStartX = $ringX + $ringD
        $shaftEndX = 21.5 * $s
        $graphics.DrawLine($pen, $shaftStartX, $shaftY, $shaftEndX, $shaftY)

        # Dientes: dos trazos verticales que bajan desde el vastago
        $tooth1X = 16 * $s
        $tooth2X = $shaftEndX
        $graphics.DrawLine($pen, $tooth1X, $shaftY, $tooth1X, ($shaftY + 4.5*$s))
        $graphics.DrawLine($pen, $tooth2X, $shaftY, $tooth2X, ($shaftY + 3.2*$s))

        $pen.Dispose()
    }
    finally {
        $graphics.Dispose()
    }
    return $bitmap
}

function New-AppIconBitmap {
    <#
        Iconos del sidebar dibujados a mano con GDI+ en una rejilla de 24x24.
        Evita depender de que un code point concreto de Segoe MDL2 Assets
        exista/coincida con lo esperado: eso ya fallo varias veces (llave,
        Reportes) y termino mostrando glifos genericos o irreconocibles.
    #>
    param(
        [Parameter(Mandatory)][ValidateSet(
            'Home','More','About','Diagnostics','Tools','Reports',
            'Key','ManualKey','Refresh','Copy','Repair','ClearKms','Export','Settings',
            'Shield','License','Computer','Network','GitHub','YouTube'
        )]
        [string]$Name,
        [System.Drawing.Color]$Color,
        [int]$Size = 24
    )
    $bitmap = New-Object System.Drawing.Bitmap($Size,$Size)
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    try {
        $graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $s = $Size / 24.0
        $thickness = [Math]::Max(1.7,$Size/11.0)
        $pen = New-Object System.Drawing.Pen($Color, $thickness)
        $pen.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
        $pen.EndCap = [System.Drawing.Drawing2D.LineCap]::Round
        $pen.LineJoin = [System.Drawing.Drawing2D.LineJoin]::Round
        $brush = New-Object System.Drawing.SolidBrush($Color)

        function P([double]$x,[double]$y) { New-Object System.Drawing.PointF(($x*$s),($y*$s)) }

        switch ($Name) {
            'Home' {
                # Techo a dos aguas + base rectangular
                $roof = @( (P 3 12), (P 12 4), (P 21 12) )
                $graphics.DrawLines($pen, $roof)
                $graphics.DrawLine($pen, (P 6 11), (P 6 20))
                $graphics.DrawLine($pen, (P 18 11), (P 18 20))
                $graphics.DrawLine($pen, (P 6 20), (P 18 20))
                $graphics.DrawLine($pen, (P 10 20), (P 10 15))
                $graphics.DrawLine($pen, (P 14 15), (P 14 20))
                $graphics.DrawLine($pen, (P 10 15), (P 14 15))
            }
            'More' {
                # Tres puntos horizontales
                foreach ($cx in @(5,12,19)) {
                    $r = 2.1*$s
                    $graphics.FillEllipse($brush, ($cx*$s-$r), (12*$s-$r), $r*2, $r*2)
                }
            }
            'About' {
                # Circulo con "i"
                $graphics.DrawEllipse($pen, (2.2*$s), (2.2*$s), (19.6*$s), (19.6*$s))
                $dotR = 1.4*$s
                $graphics.FillEllipse($brush, (12*$s-$dotR), (6.8*$s-$dotR), $dotR*2, $dotR*2)
                $graphics.DrawLine($pen, (P 12 10.5), (P 12 17))
            }
            'Diagnostics' {
                # Linea de pulso (ECG)
                $pulse = @( (P 2.5 14), (P 7.5 14), (P 10 6.5), (P 13.5 19.5), (P 16.5 9.5), (P 21.5 9.5) )
                $graphics.DrawLines($pen, $pulse)
            }
            'Tools' {
                # Maletín de herramientas inspirado en el SVG de referencia.
                $graphics.DrawRectangle($pen,(8*$s),(3*$s),(8*$s),(4*$s))
                $graphics.DrawRectangle($pen,(2.5*$s),(7*$s),(19*$s),(14*$s))
                $graphics.DrawLine($pen,(P 2.5 13),(P 21.5 13))
                $graphics.DrawRectangle($pen,(6*$s),(11.8*$s),(3.5*$s),(3.5*$s))
                $graphics.DrawRectangle($pen,(14.5*$s),(11.8*$s),(3.5*$s),(3.5*$s))
            }
            'Reports' {
                # Documento con esquina doblada y grafico lineal.
                $document = @( (P 5 2.5), (P 15 2.5), (P 20 7.5), (P 20 21.5), (P 5 21.5), (P 5 2.5) )
                $graphics.DrawLines($pen,$document)
                $graphics.DrawLine($pen,(P 15 2.5),(P 15 7.5))
                $graphics.DrawLine($pen,(P 15 7.5),(P 20 7.5))
                $chart = @( (P 8 17), (P 11 13.5), (P 14 15), (P 17 10.5) )
                $graphics.DrawLines($pen,$chart)
            }
            'Key' {
                $graphics.DrawEllipse($pen,(2*$s),(7*$s),(8*$s),(8*$s))
                $graphics.DrawLine($pen,(P 10 11),(P 21 11))
                $graphics.DrawLine($pen,(P 17 11),(P 17 15))
                $graphics.DrawLine($pen,(P 21 11),(P 21 14))
            }
            'ManualKey' {
                # Documento de licencia con llave superpuesta. Conserva la
                # idea de la referencia 3D, simplificada para 22-24 px.
                $document=@((P 5 2.5),(P 15 2.5),(P 20 7.5),(P 20 16.5),(P 5 16.5),(P 5 2.5))
                $graphics.DrawLines($pen,$document)
                $graphics.DrawLine($pen,(P 15 2.5),(P 15 7.5))
                $graphics.DrawLine($pen,(P 15 7.5),(P 20 7.5))
                $graphics.DrawLine($pen,(P 8 8.5),(P 13 8.5))
                $graphics.DrawLine($pen,(P 8 12),(P 16 12))
                $graphics.FillEllipse($brush,(3*$s),(15*$s),(7*$s),(7*$s))
                $innerBrush=New-Object System.Drawing.SolidBrush($C.Panel2)
                try{$graphics.FillEllipse($innerBrush,(5.1*$s),(17.1*$s),(2.8*$s),(2.8*$s))}finally{$innerBrush.Dispose()}
                $graphics.DrawLine($pen,(P 9 18.5),(P 21 18.5))
                $graphics.DrawLine($pen,(P 17 18.5),(P 17 22))
                $graphics.DrawLine($pen,(P 20 18.5),(P 20 20.8))
            }
            'Refresh' {
                # Dos flechas de sincronización: reproduce la lectura visual
                # del icono de referencia sin depender de un SVG externo.
                $pen.Width=[Math]::Max(2.0,($Size/10.0))
                $graphics.DrawArc($pen,(4.5*$s),(4.5*$s),(15*$s),(15*$s),270,120)
                $graphics.DrawArc($pen,(4.5*$s),(4.5*$s),(15*$s),(15*$s),210,-120)
                $topArrow=@((P 7.0 4.5),(P 11.8 1.1),(P 11.8 7.9))
                $bottomArrow=@((P 17.0 19.5),(P 12.2 16.1),(P 12.2 22.9))
                $graphics.FillPolygon($brush,$topArrow)
                $graphics.FillPolygon($brush,$bottomArrow)
            }
            'Copy' {
                $graphics.DrawRectangle($pen,(7*$s),(3*$s),(13*$s),(15*$s))
                $graphics.DrawRectangle($pen,(4*$s),(7*$s),(13*$s),(14*$s))
            }
            'Repair' {
                $graphics.DrawLine($pen,(P 5 19),(P 18.5 5.5))
                $graphics.DrawEllipse($pen,(2.5*$s),(16.5*$s),(5*$s),(5*$s))
                $graphics.DrawLine($pen,(P 14.5 4.5),(P 19.5 9.5))
                $graphics.DrawLine($pen,(P 16.5 2.5),(P 21.5 7.5))
                $graphics.DrawLine($pen,(P 14.5 4.5),(P 16.5 2.5))
                $graphics.DrawLine($pen,(P 19.5 9.5),(P 21.5 7.5))
            }
            'ClearKms' {
                $graphics.DrawLine($pen,(P 4 4),(P 14 14))
                $broom = @((P 12 12),(P 20.5 17.5),(P 16.5 21.5),(P 9 14.5),(P 12 12))
                $graphics.DrawLines($pen,$broom)
                $graphics.DrawLine($pen,(P 12.5 17.5),(P 18 17.5))
            }
            'Export' {
                $graphics.DrawRectangle($pen,(4*$s),(2.5*$s),(13*$s),(19*$s))
                $graphics.DrawLine($pen,(P 8 7),(P 14 7))
                $graphics.DrawLine($pen,(P 8 11),(P 12 11))
                $graphics.DrawLine($pen,(P 19 10),(P 19 19))
                $graphics.DrawLines($pen,@((P 15.5 15.5),(P 19 19),(P 22.5 15.5)))
            }
            'Settings' {
                $cx = 12*$s; $cy = 12*$s; $ringR = 5.2*$s
                for ($angle = 0; $angle -lt 360; $angle += 45) {
                    $a1=[Math]::PI*$angle/180; $a2=[Math]::PI*($angle+0.1)/180
                    $graphics.DrawLine($pen,($cx+[Math]::Cos($a1)*$ringR),($cy+[Math]::Sin($a1)*$ringR),($cx+[Math]::Cos($a2)*($ringR+2.8*$s)),($cy+[Math]::Sin($a2)*($ringR+2.8*$s)))
                }
                $graphics.DrawEllipse($pen,($cx-$ringR),($cy-$ringR),($ringR*2),($ringR*2))
                $graphics.DrawEllipse($pen,(10*$s),(10*$s),(4*$s),(4*$s))
            }
            'Shield' {
                $shield=@((P 12 2.5),(P 20 5.5),(P 19 14.5),(P 16 19),(P 12 22),(P 8 19),(P 5 14.5),(P 4 5.5),(P 12 2.5))
                $graphics.DrawLines($pen,$shield)
                $graphics.DrawLines($pen,@((P 8 12),(P 11 15),(P 16.5 9)))
            }
            'License' {
                $graphics.DrawRectangle($pen,(3*$s),(5*$s),(18*$s),(14*$s))
                $graphics.DrawEllipse($pen,(6*$s),(9*$s),(4*$s),(4*$s))
                $graphics.DrawLine($pen,(P 13 9),(P 18 9))
                $graphics.DrawLine($pen,(P 13 13),(P 18 13))
            }
            'Computer' {
                $graphics.DrawRectangle($pen,(3*$s),(4*$s),(18*$s),(13*$s))
                $graphics.DrawLine($pen,(P 12 17),(P 12 21))
                $graphics.DrawLine($pen,(P 8 21),(P 16 21))
            }
            'Network' {
                $graphics.DrawEllipse($pen,(2.5*$s),(2.5*$s),(19*$s),(19*$s))
                $graphics.DrawEllipse($pen,(7.5*$s),(2.5*$s),(9*$s),(19*$s))
                $graphics.DrawLine($pen,(P 3 12),(P 21 12))
            }
        'GitHub' {
            $cat = New-Object System.Drawing.Drawing2D.GraphicsPath
            $cat.StartFigure()
            $cat.AddLines([System.Drawing.PointF[]]@(
                (P 4.2 9.2),
                (P 5.2 4.2),
                (P 9 6.0),
                (P 12 5.4),
                (P 15 6.0),
                (P 18.8 4.2),
                (P 19.8 9.2)
            ))
            $cat.AddBezier((P 19.8 9.2),(P 20.2 14.7),(P 17.2 18.2),(P 13.8 18.7))
            $cat.AddLine((P 13.8 18.7),(P 13.8 22))
            $cat.AddLine((P 10.2 22),(P 10.2 18.7))
            $cat.AddBezier((P 10.2 18.7),(P 6.8 18.2),(P 3.8 14.7),(P 4.2 9.2))
            $cat.CloseFigure()
            $graphics.FillPath($brush,$cat)
            $cat.Dispose()

            $oldWidth = $pen.Width
            $pen.Width = [Math]::Max(2.1,($Size / 8.5))
            $graphics.DrawBezier($pen,(P 10.4 18.5),(P 7.5 20),(P 6.0 17),(P 3.2 17))
            $pen.Width = $oldWidth
        }
            'YouTube' {
                $video=New-Object System.Drawing.Drawing2D.GraphicsPath
                $video.AddArc((2.5*$s),(6*$s),(4*$s),(4*$s),180,90)
                $video.AddArc((17.5*$s),(6*$s),(4*$s),(4*$s),270,90)
                $video.AddArc((17.5*$s),(14*$s),(4*$s),(4*$s),0,90)
                $video.AddArc((2.5*$s),(14*$s),(4*$s),(4*$s),90,90)
                $video.CloseFigure(); $graphics.DrawPath($pen,$video); $video.Dispose()
                $play=@((P 10 9),(P 10 17),(P 16 13),(P 10 9))
                $graphics.DrawLines($pen,$play)
            }
        }

        $pen.Dispose()
        $brush.Dispose()
    }
    finally {
        $graphics.Dispose()
    }
    return $bitmap
}

function New-NavIconBitmap {
    param([string]$Name,[System.Drawing.Color]$Color,[int]$Size=24)
    return New-AppIconBitmap $Name $Color $Size
}

function New-NavigationGlyphBitmap {
    param(
        [string]$Glyph,
        [System.Drawing.Color]$Color,
        [int]$Size,
        [int]$YOffset = 0
    )
    # El glifo MDL2 de "Más" tiene demasiado espacio vacío. Conservamos los
    # tres puntos, pero los dibujamos directamente para que sean legibles.
    if($Glyph -eq [string][char]0xE712){
        $bitmap=New-Object System.Drawing.Bitmap($Size,$Size)
        $graphics=[System.Drawing.Graphics]::FromImage($bitmap)
        $brush=New-Object System.Drawing.SolidBrush($Color)
        try{
            $graphics.SmoothingMode=[System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
            $diameter=[single][Math]::Max(4,[Math]::Round($Size*0.18))
            $gap=[single][Math]::Round($Size*0.14)
            $total=[single](($diameter*3)+($gap*2))
            $left=[single](($Size-$total)/2.0)
            $top=[single]((($Size-$diameter)/2.0)+$YOffset)
            for($index=0;$index -lt 3;$index++){
                $graphics.FillEllipse($brush,($left+($index*($diameter+$gap))),$top,$diameter,$diameter)
            }
        }
        finally{$brush.Dispose();$graphics.Dispose()}
        return $bitmap
    }
    return New-GlyphBitmap $Glyph $Color $Size $YOffset
}

function New-SectionHeader {
    param([string]$Text)
    $panel = New-Object System.Windows.Forms.Panel
    $panel.BackColor = [System.Drawing.Color]::Transparent

    $bar = New-Object System.Windows.Forms.Panel
    $bar.Location = New-Object System.Drawing.Point(0,7)
    $bar.Size = New-Object System.Drawing.Size(4,20)
    $bar.BackColor = $C.Accent

    $label = New-ModernLabel $Text 11.8 $C.Text -Bold
    $label.Dock = 'Fill'
    $label.Padding = New-Object System.Windows.Forms.Padding(14,0,0,0)

    $panel.Controls.AddRange(@($label,$bar))
    $bar.BringToFront()
    return $panel
}

function New-RoundedCard {
    param([System.Drawing.Color]$BackColor = $C.Panel, [int]$Radius = 10)
    $p = New-Object GNRoundedPanel
    $p.BackColor = $BackColor
    $p.BorderColor = $C.Border
    $p.BorderSize = 1
    $p.CornerRadius = $Radius
    return $p
}

function Enable-SoftButtonHover {
    param(
        [System.Windows.Forms.ButtonBase]$Button,
        [System.Drawing.Color]$NormalColor,
        [System.Drawing.Color]$HoverColor
    )

    $state=[pscustomobject]@{
        Timer=(New-Object System.Windows.Forms.Timer)
        Start=$NormalColor
        Target=$NormalColor
        Step=0
        Normal=$NormalColor
        Hover=$HoverColor
        Owner=$Button
    }
    $state.Timer.Interval=16
    $Button | Add-Member -NotePropertyName SoftHoverState -NotePropertyValue $state -Force
    $Button.FlatAppearance.MouseOverBackColor=$NormalColor
    $state.Timer.Add_Tick({
        $s=$Button.SoftHoverState
        $s.Step++
        $progress=[Math]::Min(1.0,$s.Step/6.0)
        $eased=1-[Math]::Pow((1-$progress),2)
        $blend={param($from,$to) [int][Math]::Round($from+(($to-$from)*$eased))}
        $s.Owner.BackColor=[System.Drawing.Color]::FromArgb(
            (&$blend $s.Start.R $s.Target.R),
            (&$blend $s.Start.G $s.Target.G),
            (&$blend $s.Start.B $s.Target.B)
        )
        if($progress -ge 1){$s.Timer.Stop()}
    }.GetNewClosure())
    $Button.Add_MouseEnter({
        $s=$Button.SoftHoverState
        if(-not $s.Owner.Enabled){return}
        $s.Start=$s.Owner.BackColor; $s.Target=$s.Hover; $s.Step=0; $s.Timer.Start()
    }.GetNewClosure())
    $Button.Add_MouseLeave({
        $s=$Button.SoftHoverState
        if(-not $s.Owner.Enabled){return}
        $s.Start=$s.Owner.BackColor; $s.Target=$s.Normal; $s.Step=0; $s.Timer.Start()
    }.GetNewClosure())
    $Button.Add_Disposed({try{$Button.SoftHoverState.Timer.Dispose()}catch{}}.GetNewClosure())
}

function New-ModernActionButton {
    param(
        [string]$Text,
        [string]$Icon,
        [switch]$Primary,
        [switch]$Secondary,
        [switch]$Ghost,
        [switch]$Danger,
        [switch]$NoChevron,
        [System.Drawing.Bitmap]$IconBitmap
    )
    $b = New-Object GNRoundedButton
    $b.Text = $Text
    $b.Height = 46
    $b.Dock = 'Top'
    $b.Margin = New-Object System.Windows.Forms.Padding(0)
    $b.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $b.FlatAppearance.BorderSize = 0
    $b.Font = New-Object System.Drawing.Font('Segoe UI',10,[System.Drawing.FontStyle]::Regular)
    $b.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    $b.Padding = New-Object System.Windows.Forms.Padding(18,0,18,0)
    $b.Cursor = [System.Windows.Forms.Cursors]::Hand
    $b.CornerRadius = 10
    $b.UseCompatibleTextRendering = $false
    $b.AutoEllipsis = $true
    $b.TabStop = $false
    $b.ShowChevron = $false

    if ($Primary) {
        $b.BackColor = $C.Accent
        $b.ForeColor = [System.Drawing.Color]::White
        $b.BorderColor = $C.Accent
        $b.BorderSize = 1
        $b.ChevronColor = [System.Drawing.Color]::White
        $b.Font = New-Object System.Drawing.Font('Segoe UI Semibold',10.2,[System.Drawing.FontStyle]::Regular)
        $b.FlatAppearance.MouseOverBackColor = $C.Accent2
        $b.FlatAppearance.MouseDownBackColor = $C.AccentDown
    } elseif ($Ghost) {
        $b.BackColor = $C.Panel
        $b.ForeColor = [System.Drawing.Color]::FromArgb(198,211,228)
        $b.BorderColor = [System.Drawing.Color]::FromArgb(38,57,80)
        $b.BorderSize = 1
        $b.ChevronColor = $C.Blue
        $b.FlatAppearance.MouseOverBackColor = [System.Drawing.Color]::FromArgb(24,36,52)
        $b.FlatAppearance.MouseDownBackColor = $C.AccentSoft
    } elseif ($Danger) {
        $b.BackColor = $C.Panel2
        $b.ForeColor = $C.Danger
        $b.BorderColor = $C.Border
        $b.BorderSize = 1
        $b.ChevronColor = $C.Muted
        $b.FlatAppearance.MouseOverBackColor = $C.Panel3
        $b.FlatAppearance.MouseDownBackColor = $C.Panel3
    } else {
        # Secondary: superficie de la card con contorno visible.
        $b.BackColor = $C.Panel
        $b.ForeColor = $C.Text
        $b.BorderColor = [System.Drawing.Color]::FromArgb(63,91,124)
        $b.BorderSize = 1
        $b.ChevronColor = $C.Muted
        $b.FlatAppearance.MouseOverBackColor = $C.Panel3
        $b.FlatAppearance.MouseDownBackColor = $C.AccentSoft
    }

    if ($IconBitmap) {
        $b.Text = $Text
        $b.Image = $IconBitmap
        $b.ImageAlign = [System.Drawing.ContentAlignment]::MiddleLeft
        $b.TextImageRelation = [System.Windows.Forms.TextImageRelation]::ImageBeforeText
    }
    elseif ($Icon) {
        # Espacio óptico entre el bitmap y el texto; el padding exterior del
        # botón se mantiene intacto.
        $b.Text = $Text
        $iconColor = if ($Primary) { [System.Drawing.Color]::White } else { $C.Blue }
        $iconSize = if ($Primary) { 30 } else { 24 }
        $iconYOffset = if ($Primary) { 3 } else { 0 }
        $b.Image = New-GlyphBitmap $Icon $iconColor $iconSize $iconYOffset
        $b.ImageAlign = [System.Drawing.ContentAlignment]::MiddleLeft
        $b.TextImageRelation = [System.Windows.Forms.TextImageRelation]::ImageBeforeText
    }

    $normalColor=$b.BackColor
    $hoverColor=$b.FlatAppearance.MouseOverBackColor
    Enable-SoftButtonHover $b $normalColor $hoverColor

    $busyBack=if($Primary){$C.AccentDown}else{$C.Panel3}
    $busyFore=if($Primary){[System.Drawing.Color]::White}else{$C.Muted}
    $busyBorder=if($Primary){$C.AccentDown}elseif($Ghost){$C.Panel3}else{$b.BorderColor}
    $busyIcon=if($Primary){[System.Drawing.Color]::White}else{$C.Blue}
    $b | Add-Member -NotePropertyName ModernStyleState -NotePropertyValue ([pscustomobject]@{
        NormalBack=$normalColor
        NormalFore=$b.ForeColor
        NormalBorder=$b.BorderColor
        NormalBorderSize=$b.BorderSize
        HoverBack=$hoverColor
        DownBack=$b.FlatAppearance.MouseDownBackColor
        BusyBack=$busyBack
        BusyFore=$busyFore
        BusyBorder=$busyBorder
        BusyIcon=$busyIcon
    }) -Force
    $buttonRef=$b
    $b.Add_EnabledChanged({
        $style=$buttonRef.ModernStyleState
        if($buttonRef.Enabled){
            $buttonRef.BackColor=$style.NormalBack
            $buttonRef.ForeColor=$style.NormalFore
            $buttonRef.BorderColor=$style.NormalBorder
            $buttonRef.BorderSize=$style.NormalBorderSize
            $buttonRef.Cursor=[System.Windows.Forms.Cursors]::Hand
        }else{
            if($buttonRef.PSObject.Properties['SoftHoverState']){$buttonRef.SoftHoverState.Timer.Stop()}
            $buttonRef.BackColor=[System.Drawing.Color]::FromArgb(20,25,33)
            $buttonRef.ForeColor=$C.Muted2
            $buttonRef.BorderColor=[System.Drawing.Color]::FromArgb(38,46,58)
            $buttonRef.Cursor=[System.Windows.Forms.Cursors]::Default
        }
        $buttonRef.Invalidate()
    }.GetNewClosure())

    return $b
}

function New-NavButton {
    param([string]$Text, [string]$Icon, [switch]$Active, [int]$IconSize = 26, [int]$IconYOffset = 0, [string]$IconName)
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $Text
    $b.Height = 58
    $b.Dock = 'Top'
    $b.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $b.FlatAppearance.BorderSize = 0
    $b.Font = New-Object System.Drawing.Font('Segoe UI',10,[System.Drawing.FontStyle]::Regular)
    $b.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    $b.Padding = New-Object System.Windows.Forms.Padding(18,0,0,0)
    $b.Cursor = [System.Windows.Forms.Cursors]::Hand
    $b.UseCompatibleTextRendering = $false
    $b.AutoEllipsis = $true
    $b.TabStop = $false
    $b.Tag = [pscustomobject]@{
        Kind = if($IconName){'Named'}elseif($Icon){'Glyph'}else{'None'}
        Value = if($IconName){$IconName}else{$Icon}
        Size = $IconSize
        YOffset = $IconYOffset
    }
    if ($Active) {
        $b.BackColor = $C.AccentSoft
        $b.ForeColor = $C.Text
        $b.FlatAppearance.MouseOverBackColor = [System.Drawing.Color]::FromArgb(33,50,76)
        $b.FlatAppearance.MouseDownBackColor = $C.AccentSoft
    } else {
        $b.BackColor = $C.Sidebar
        $b.ForeColor = $C.Muted
        $b.FlatAppearance.MouseOverBackColor = [System.Drawing.Color]::FromArgb(23,29,39)
        $b.FlatAppearance.MouseDownBackColor = $C.Panel2
    }
    $iconColor = if ($Active) { $C.Blue } else { $C.Muted }
    if ($IconName) {
        $b.Text = "  $Text"
        $b.Image = New-NavIconBitmap $IconName $iconColor $IconSize
        $b.ImageAlign = [System.Drawing.ContentAlignment]::MiddleLeft
        $b.TextImageRelation = [System.Windows.Forms.TextImageRelation]::ImageBeforeText
    }
    elseif ($Icon) {
        $b.Text = "  $Text"
        $b.Image = New-NavigationGlyphBitmap $Icon $iconColor $IconSize $IconYOffset
        $b.ImageAlign = [System.Drawing.ContentAlignment]::MiddleLeft
        $b.TextImageRelation = [System.Windows.Forms.TextImageRelation]::ImageBeforeText
    }
    return $b
}

function New-DiagnosticRow {
    param([string]$Name, [string]$IconName)
    $row = New-Object System.Windows.Forms.Panel
    $row.Height = 46
    $row.Margin = New-Object System.Windows.Forms.Padding(0)
    $row.BackColor = $C.Panel

    $inner = New-Object System.Windows.Forms.TableLayoutPanel
    $inner.Dock = 'Fill'
    $inner.Margin = New-Object System.Windows.Forms.Padding(0)
    $inner.Padding = New-Object System.Windows.Forms.Padding(2,0,2,0)
    $inner.BackColor = [System.Drawing.Color]::Transparent
    $inner.ColumnCount = 3
    $inner.RowCount = 1
    [void]$inner.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,40)))
    [void]$inner.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
    [void]$inner.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,190)))
    [void]$inner.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))

    $iconBox = New-Object System.Windows.Forms.PictureBox
    $iconBox.Dock = 'Fill'
    $iconBox.Margin = New-Object System.Windows.Forms.Padding(5,0,5,0)
    $iconBox.SizeMode = [System.Windows.Forms.PictureBoxSizeMode]::CenterImage
    $iconBox.BackColor = [System.Drawing.Color]::Transparent
    if ($IconName) { $iconBox.Image = New-AppIconBitmap $IconName $C.Muted 20 }

    $nameLabel = New-ModernLabel $Name 9.5 $C.Text
    $nameLabel.Dock = 'Fill'
    $nameLabel.Padding = New-Object System.Windows.Forms.Padding(0)
    $stateGroup=New-Object System.Windows.Forms.FlowLayoutPanel
    $stateGroup.Dock='None'
    $stateGroup.Anchor=[System.Windows.Forms.AnchorStyles]::Right
    $stateGroup.AutoSize=$true
    $stateGroup.AutoSizeMode=[System.Windows.Forms.AutoSizeMode]::GrowAndShrink
    $stateGroup.Margin=New-Object System.Windows.Forms.Padding(0,0,2,0)
    $stateGroup.Padding=New-Object System.Windows.Forms.Padding(0)
    $stateGroup.BackColor=[System.Drawing.Color]::Transparent
    $stateGroup.FlowDirection=[System.Windows.Forms.FlowDirection]::RightToLeft
    $stateGroup.WrapContents=$false

    $stateIndicator=New-Object System.Windows.Forms.PictureBox
    $stateIndicator.Size=New-Object System.Drawing.Size(22,22)
    $stateIndicator.Margin=New-Object System.Windows.Forms.Padding(2,0,0,0)
    $stateIndicator.SizeMode=[System.Windows.Forms.PictureBoxSizeMode]::CenterImage
    $stateIndicator.BackColor=[System.Drawing.Color]::Transparent
    $stateIndicator.Image=New-DiagnosticIndicatorBitmap 'Neutral' 17

    $stateLabel = New-ModernLabel 'Consultando' 9.2 $C.Muted -Bold -Align ([System.Drawing.ContentAlignment]::MiddleLeft)
    $stateLabel.AutoSize = $true
    $stateLabel.Height = 22
    $stateLabel.Margin = New-Object System.Windows.Forms.Padding(5,0,2,0)
    $stateLabel.Padding = New-Object System.Windows.Forms.Padding(0)

    $separator = New-Object System.Windows.Forms.Panel
    $separator.Dock = 'Bottom'
    $separator.Height = 1
    $separator.BackColor = [System.Drawing.Color]::FromArgb(31,39,50)

    $inner.Controls.Add($iconBox,0,0)
    $inner.Controls.Add($nameLabel,1,0)
    $stateGroup.Controls.Add($stateLabel)
    $stateGroup.Controls.Add($stateIndicator)
    $inner.Controls.Add($stateGroup,2,0)
    $row.Controls.Add($inner)
    $row.Controls.Add($separator)
    $separator.BringToFront()

    return [pscustomobject]@{ Panel=$row; State=$stateLabel; Indicator=$stateIndicator }
}

function Set-StatusMessage {
    param([string]$Text, [System.Drawing.Color]$Color = $C.Muted)
    if ($script:lblBottomStatus) {
        $script:lblBottomStatus.Text = $Text
        $script:lblBottomStatus.ForeColor = $Color
    }
}

function Set-ActionFeedback {
    param(
        [string]$Text,
        [System.Drawing.Color]$Color = $C.Muted
    )
    if($script:lblActionFeedback){
        $script:lblActionFeedback.Text=$Text
        $script:lblActionFeedback.ForeColor=$Color
    }
    Set-StatusMessage $Text $Color
}

function New-LoadingSpinnerBitmap {
    param(
        [System.Drawing.Color]$Color,
        [int]$Size = 20,
        [int]$Angle = 0
    )
    $bitmap=New-Object System.Drawing.Bitmap($Size,$Size)
    $graphics=[System.Drawing.Graphics]::FromImage($bitmap)
    try{
        $graphics.SmoothingMode=[System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $graphics.PixelOffsetMode=[System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
        $pen=New-Object System.Drawing.Pen($Color,[Math]::Max(1.8,($Size/8.5)))
        $pen.StartCap=[System.Drawing.Drawing2D.LineCap]::Round
        $pen.EndCap=[System.Drawing.Drawing2D.LineCap]::Round
        $inset=[single]($pen.Width+1)
        $rect=New-Object System.Drawing.RectangleF($inset,$inset,($Size-(2*$inset)),($Size-(2*$inset)))
        $graphics.DrawArc($pen,$rect,$Angle,268)
        $pen.Dispose()
    }finally{$graphics.Dispose()}
    return $bitmap
}

function New-DiagnosticIndicatorBitmap {
    param(
        [ValidateSet('Success','Warning','Error','Neutral')][string]$State,
        [int]$Size = 17
    )
    $bitmap=New-Object System.Drawing.Bitmap($Size,$Size)
    $graphics=[System.Drawing.Graphics]::FromImage($bitmap)
    try{
        $graphics.SmoothingMode=[System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $graphics.PixelOffsetMode=[System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
        $color=switch($State){'Success'{$C.Success}'Warning'{$C.Warning}'Error'{$C.Danger}default{$C.Muted2}}
        $pen=New-Object System.Drawing.Pen($color,[Math]::Max(1.5,($Size/9.0)))
        $pen.StartCap=[System.Drawing.Drawing2D.LineCap]::Round
        $pen.EndCap=[System.Drawing.Drawing2D.LineCap]::Round
        $s=$Size/17.0
        switch($State){
            'Success'{
                $graphics.DrawLine($pen,(3*$s),(9*$s),(7*$s),(13*$s))
                $graphics.DrawLine($pen,(7*$s),(13*$s),(14*$s),(4*$s))
            }
            'Warning'{
                $points=[System.Drawing.PointF[]]@(
                    ([System.Drawing.PointF]::new([single](8.5*$s),[single](2*$s))),
                    ([System.Drawing.PointF]::new([single](15*$s),[single](14.5*$s))),
                    ([System.Drawing.PointF]::new([single](2*$s),[single](14.5*$s)))
                )
                $graphics.DrawPolygon($pen,$points)
                $graphics.DrawLine($pen,(8.5*$s),(6*$s),(8.5*$s),(10*$s))
                $brush=New-Object System.Drawing.SolidBrush($color)
                $graphics.FillEllipse($brush,(7.6*$s),(12*$s),(1.8*$s),(1.8*$s))
                $brush.Dispose()
            }
            'Error'{
                $graphics.DrawEllipse($pen,(2*$s),(2*$s),(13*$s),(13*$s))
                $graphics.DrawLine($pen,(5.5*$s),(5.5*$s),(11.5*$s),(11.5*$s))
                $graphics.DrawLine($pen,(11.5*$s),(5.5*$s),(5.5*$s),(11.5*$s))
            }
            default{$graphics.DrawLine($pen,(5*$s),(8.5*$s),(12*$s),(8.5*$s))}
        }
        $pen.Dispose()
    }finally{$graphics.Dispose()}
    return $bitmap
}

function Set-OperationButtonBusy {
    param(
        [System.Windows.Forms.ButtonBase]$Button,
        [bool]$Busy,
        [string]$BusyText='Procesando…',
        [switch]$KeepEnabled
    )
    if(-not $Button){return}
    if($Busy){
        if($Button.PSObject.Properties['OperationState']){return}
        $style=if($Button.PSObject.Properties['ModernStyleState']){$Button.ModernStyleState}else{$null}
        if(-not $Button.PSObject.Properties['OperationState']){
            $Button | Add-Member -NotePropertyName OperationState -NotePropertyValue ([pscustomobject]@{
                Text=$Button.Text
                Image=$Button.Image
                Enabled=$Button.Enabled
                Timer=$null
                Angle=210
                BusyImage=$null
                BusyColor=if($style){$style.BusyIcon}else{$Button.ForeColor}
                ImageAlign=$Button.ImageAlign
                TextAlign=$Button.TextAlign
                TextImageRelation=$Button.TextImageRelation
                Padding=$Button.Padding
                Cursor=$Button.Cursor
            }) -Force
        }
        if($KeepEnabled){$Button.Cursor=[System.Windows.Forms.Cursors]::WaitCursor}else{$Button.Enabled=$false}
        if($style){
            $Button.BackColor=$style.BusyBack
            $Button.ForeColor=$style.BusyFore
            $Button.BorderColor=$style.BusyBorder
        }
        $Button.Text="  $BusyText"
        if($style){
            $Button.ImageAlign=[System.Drawing.ContentAlignment]::MiddleLeft
            $Button.TextAlign=[System.Drawing.ContentAlignment]::MiddleCenter
            $Button.TextImageRelation=[System.Windows.Forms.TextImageRelation]::ImageBeforeText
            $Button.Padding=New-Object System.Windows.Forms.Padding(14,0,8,0)
        }else{
            $Button.ImageAlign=[System.Drawing.ContentAlignment]::MiddleLeft
            $Button.TextAlign=[System.Drawing.ContentAlignment]::MiddleRight
            $Button.TextImageRelation=[System.Windows.Forms.TextImageRelation]::Overlay
            $Button.Padding=New-Object System.Windows.Forms.Padding(8,0,8,0)
        }
        $Button.OperationState.BusyImage=New-LoadingSpinnerBitmap $Button.OperationState.BusyColor 20 $Button.OperationState.Angle
        $Button.Image=$Button.OperationState.BusyImage
        $loadingTimer=New-Object System.Windows.Forms.Timer
        $loadingTimer.Interval=70
        $Button.OperationState.Timer=$loadingTimer
        $buttonRef=$Button
        $loadingTimer.Add_Tick({
            if(-not $buttonRef.PSObject.Properties['OperationState']){return}
            $state=$buttonRef.OperationState
            $state.Angle=($state.Angle+24)%360
            $nextImage=New-LoadingSpinnerBitmap $state.BusyColor 20 $state.Angle
            $previousImage=$state.BusyImage
            $state.BusyImage=$nextImage
            $buttonRef.Image=$nextImage
            if($previousImage){try{$previousImage.Dispose()}catch{}}
            $buttonRef.Invalidate()
        }.GetNewClosure())
        $loadingTimer.Start()
        $Button.Refresh()
        [System.Windows.Forms.Application]::DoEvents()
    }elseif($Button.PSObject.Properties['OperationState']){
        $state=$Button.OperationState
        if($state.Timer){try{$state.Timer.Stop();$state.Timer.Dispose()}catch{}}
        $busyImage=$state.BusyImage
        $Button.Text=$state.Text
        $Button.Image=$state.Image
        $Button.ImageAlign=$state.ImageAlign
        $Button.TextAlign=$state.TextAlign
        $Button.TextImageRelation=$state.TextImageRelation
        $Button.Padding=$state.Padding
        $Button.Cursor=$state.Cursor
        $Button.Enabled=$state.Enabled
        if($busyImage -and $busyImage -ne $state.Image){try{$busyImage.Dispose()}catch{}}
        $Button.PSObject.Properties.Remove('OperationState')
        $Button.Refresh()
    }
}

function Set-RefreshButtonsBusy {
    param([bool]$Busy)
    foreach($button in @($btnRefresh,$btnDiagnosticsRefresh)){
        if($button){Set-OperationButtonBusy $button $Busy 'Verificando'}
    }
}

function Copy-DiagnosticInformation {
    if(-not $script:LastResult){
        Set-ActionFeedback 'No hay información para copiar.' $C.Warning
        return
    }
    try{
        [System.Windows.Forms.Clipboard]::SetText((Get-ReportText $script:LastResult))
        Set-ActionFeedback 'Información de Windows copiada al portapapeles.' $C.Success
    }catch{
        Set-ActionFeedback 'No se pudo copiar la información.' $C.Danger
    }
}

function Export-GenLicenseReport {
    try {
        $save = New-Object System.Windows.Forms.SaveFileDialog
        $save.Title = 'Exportar reporte de GenLicenseX'
        $save.Filter = 'Archivo de texto (*.txt)|*.txt'
        $save.FileName = "GenLicenseX_Report_$(Get-Date -Format 'yyyyMMdd_HHmmss').txt"
        if ($save.ShowDialog($script:MainForm) -eq 'OK') {
            Get-ReportText $script:LastResult | Set-Content -Path $save.FileName -Encoding UTF8
            Set-StatusMessage 'Reporte exportado correctamente.' $C.Success
            Show-Info "Reporte guardado en:`r`n$($save.FileName)"
        }
    } catch {
        Show-ErrorBox $_.Exception.Message
    }
}

function Invoke-DetectedGenericKey {
    return (Invoke-ApplyGenericAndRepair)
}

function Invoke-ClearKmsConfiguration {
    if (-not (Test-IsAdmin)) {
        Show-Warn 'Reabre GenLicenseX como administrador para limpiar la configuracion KMS.'
        return $false
    }
    if (-not (Confirm-Action 'Se eliminara cualquier servidor KMS configurado manualmente y sus valores residuales de registro. No se instalara ni activara ninguna licencia. ¿Continuar?' 'Limpiar KMS')) { return $false }

    $messages = @(Clear-KmsResidualConfiguration)
    Show-Info ($messages -join "`r`n") 'Limpieza KMS finalizada'
    Set-StatusMessage 'Configuracion KMS revisada y limpiada.' $C.Success
    Refresh-Dashboard
    return $true
}

# -----------------------------
# Ventana principal - v1.0.0 Precision UI
# Objetivo visual: reproducir el mockup aprobado con proporciones humanas,
# densidad de utilidad de escritorio y sin apariencia de dashboard generico.
# -----------------------------
$script:MainForm = New-Object System.Windows.Forms.Form
$script:MainForm.Text = "$($script:AppName) v$($script:AppVersion)"
$mainWorkingArea = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
# Responsivo: Ajusta al tamaño de la pantalla
$mainInitialWidth = [Math]::Min(1600,[Math]::Max(900,$mainWorkingArea.Width - 56))
$mainInitialHeight = [Math]::Min(1000,[Math]::Max(600,$mainWorkingArea.Height - 42))
$mainMinimumWidth = 1050
$mainMinimumHeight = 700
$script:MainForm.Size = New-Object System.Drawing.Size($mainInitialWidth,$mainInitialHeight)
$script:MainForm.MinimumSize = New-Object System.Drawing.Size($mainMinimumWidth,$mainMinimumHeight)
$script:MainForm.StartPosition = 'CenterScreen'
$script:MainForm.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::None
$script:MainForm.BackColor = $C.Border
$script:MainForm.ForeColor = $C.Text
$script:MainForm.Font = New-Object System.Drawing.Font('Segoe UI',9)
$script:MainForm.Padding = New-Object System.Windows.Forms.Padding(1)
$script:MainForm.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::Dpi
$script:MainForm.AutoScaleDimensions = New-Object System.Drawing.SizeF(96,96)
$script:MainForm.KeyPreview = $true

$windowIconBitmap=New-EmbeddedLogoImage
try {
    $windowIconHandle=$windowIconBitmap.GetHicon()
    try { $script:MainForm.Icon=[System.Drawing.Icon]::FromHandle($windowIconHandle).Clone() }
    finally { [GNWindowNative]::DestroyIcon($windowIconHandle) | Out-Null }
}
finally { $windowIconBitmap.Dispose() }

$root = New-Object System.Windows.Forms.TableLayoutPanel
$root.Dock = 'Fill'
$root.BackColor = $C.Bg
$root.Margin = New-Object System.Windows.Forms.Padding(0)
$root.Padding = New-Object System.Windows.Forms.Padding(0)
$root.ColumnCount = 1
$root.RowCount = 2
[void]$root.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
[void]$root.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,96)))
[void]$root.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
$script:MainForm.Controls.Add($root)

# ----------------------------- HEADER -----------------------------
$headerHost = New-Object System.Windows.Forms.Panel
$headerHost.Dock = 'Fill'
$headerHost.Margin = New-Object System.Windows.Forms.Padding(0)
$headerHost.BackColor = $C.Header
$root.Controls.Add($headerHost,0,0)

$header = New-Object System.Windows.Forms.TableLayoutPanel
$header.Dock = 'Fill'
$header.Margin = New-Object System.Windows.Forms.Padding(0)
$header.Padding = New-Object System.Windows.Forms.Padding(24,14,0,12)
$header.BackColor = $C.Header
$header.ColumnCount = 3
$header.RowCount = 1
[void]$header.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,70)))
[void]$header.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
[void]$header.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,156)))
[void]$header.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
$headerHost.Controls.Add($header)

$logoBox = New-Object System.Windows.Forms.PictureBox
$logoBox.Dock = 'Fill'
$logoBox.Margin = New-Object System.Windows.Forms.Padding(0,0,14,0)
$logoBox.SizeMode = [System.Windows.Forms.PictureBoxSizeMode]::Zoom
$logoBox.BackColor = [System.Drawing.Color]::Transparent
$logoBox.Image = New-EmbeddedLogoImage
$header.Controls.Add($logoBox,0,0)

$identity = New-Object System.Windows.Forms.TableLayoutPanel
$identity.Dock = 'Fill'
$identity.Margin = New-Object System.Windows.Forms.Padding(0)
$identity.Padding = New-Object System.Windows.Forms.Padding(0)
$identity.BackColor = [System.Drawing.Color]::Transparent
$identity.ColumnCount = 1
$identity.RowCount = 2
[void]$identity.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
[void]$identity.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,58)))
[void]$identity.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,42)))

$titleLine = New-Object System.Windows.Forms.Panel
$titleLine.Dock='Fill'; $titleLine.Margin=New-Object System.Windows.Forms.Padding(0); $titleLine.Padding=New-Object System.Windows.Forms.Padding(0)
$titleLine.BackColor=[System.Drawing.Color]::Transparent
$titleLine.Tag=[pscustomobject]@{
    BaseText='GenLicense'
    AccentText='X'
    VersionText="v$($script:AppVersion)"
    BrandFont=(New-Object System.Drawing.Font('Segoe UI',16,[System.Drawing.FontStyle]::Bold))
    VersionFont=(New-Object System.Drawing.Font('Segoe UI Semibold',8.5,[System.Drawing.FontStyle]::Regular))
    BaseColor=$C.Text
    AccentColor=$C.Accent
    VersionColor=$C.Muted2
}
$titleLine.Add_Paint({
    param($sender,$e)
    $brand=$sender.Tag
    $flags=[System.Windows.Forms.TextFormatFlags]::NoPadding -bor [System.Windows.Forms.TextFormatFlags]::NoPrefix -bor [System.Windows.Forms.TextFormatFlags]::VerticalCenter -bor [System.Windows.Forms.TextFormatFlags]::Left
    $proposal=New-Object System.Drawing.Size([int]::MaxValue,$sender.Height)
    $baseSize=[System.Windows.Forms.TextRenderer]::MeasureText($e.Graphics,$brand.BaseText,$brand.BrandFont,$proposal,$flags)
    $accentSize=[System.Windows.Forms.TextRenderer]::MeasureText($e.Graphics,$brand.AccentText,$brand.BrandFont,$proposal,$flags)
    $baseRect=New-Object System.Drawing.Rectangle(0,0,$baseSize.Width,$sender.Height)
    $accentRect=New-Object System.Drawing.Rectangle(($baseSize.Width-1),0,32,$sender.Height)
    $versionX=$baseSize.Width+$accentSize.Width+8
    $versionRect=New-Object System.Drawing.Rectangle($versionX,1,76,$sender.Height)
    [System.Windows.Forms.TextRenderer]::DrawText($e.Graphics,$brand.BaseText,$brand.BrandFont,$baseRect,$brand.BaseColor,$flags)
    [System.Windows.Forms.TextRenderer]::DrawText($e.Graphics,$brand.AccentText,$brand.BrandFont,$accentRect,$brand.AccentColor,$flags)
    [System.Windows.Forms.TextRenderer]::DrawText($e.Graphics,$brand.VersionText,$brand.VersionFont,$versionRect,$brand.VersionColor,$flags)
})
$titleLine.Add_Disposed({
    param($sender,$e)
    if($sender.Tag -and $sender.Tag.BrandFont){$sender.Tag.BrandFont.Dispose()}
    if($sender.Tag -and $sender.Tag.VersionFont){$sender.Tag.VersionFont.Dispose()}
})

$subtitle = New-ModernLabel 'Administrador de licencias de Windows' 9.7 $C.Muted
$subtitle.Dock = 'Fill'; $subtitle.Margin=New-Object System.Windows.Forms.Padding(0); $subtitle.TextAlign=[System.Drawing.ContentAlignment]::TopLeft
$identity.Controls.Add($titleLine,0,0)
$identity.Controls.Add($subtitle,0,1)
$header.Controls.Add($identity,1,0)

$headerRight = New-Object System.Windows.Forms.TableLayoutPanel
$headerRight.Dock='Top'; $headerRight.Height=40; $headerRight.Margin=New-Object System.Windows.Forms.Padding(0); $headerRight.Padding=New-Object System.Windows.Forms.Padding(0)
$headerRight.BackColor=$C.Header; $headerRight.ColumnCount=3; $headerRight.RowCount=1
for($i=0;$i -lt 3;$i++){[void]$headerRight.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,52)))}
[void]$headerRight.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
$header.Controls.Add($headerRight,2,0)

function New-WindowGlyphBitmap {
    <#
        Iconos de minimizar/maximizar/restaurar/cerrar dibujados a mano en
        una rejilla de 10x10, mismo grosor de trazo para los tres. Un
        caracter de texto ("-", "x") pesa distinto segun la fuente y termina
        viendose descuadrado frente a los demas.
    #>
    param(
        [Parameter(Mandatory)][ValidateSet('Minimize','Maximize','Restore','Close')]
        [string]$Name,
        [System.Drawing.Color]$Color,
        [int]$Size = 10
    )
    $bitmap = New-Object System.Drawing.Bitmap($Size,$Size)
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    try {
        $graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $s = $Size / 10.0
        $pen = New-Object System.Drawing.Pen($Color, [Math]::Max(1.2,$Size/9.0))
        $pen.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
        $pen.EndCap = [System.Drawing.Drawing2D.LineCap]::Round

        switch ($Name) {
            'Minimize' {
                $y = 7.2*$s
                $graphics.DrawLine($pen, (1*$s), $y, (9*$s), $y)
            }
            'Maximize' {
                $graphics.DrawRectangle($pen, (1.3*$s), (1.3*$s), (7.4*$s), (7.4*$s))
            }
            'Restore' {
                $graphics.DrawRectangle($pen, (0.8*$s), (2.6*$s), (6.6*$s), (6.6*$s))
                $graphics.DrawLine($pen, (2.6*$s), (2.6*$s), (2.6*$s), (0.8*$s))
                $graphics.DrawLine($pen, (2.6*$s), (0.8*$s), (9.2*$s), (0.8*$s))
                $graphics.DrawLine($pen, (9.2*$s), (0.8*$s), (9.2*$s), (7.4*$s))
                $graphics.DrawLine($pen, (9.2*$s), (7.4*$s), (7.4*$s), (7.4*$s))
            }
            'Close' {
                $graphics.DrawLine($pen, (1*$s), (1*$s), (9*$s), (9*$s))
                $graphics.DrawLine($pen, (9*$s), (1*$s), (1*$s), (9*$s))
            }
        }
        $pen.Dispose()
    }
    finally {
        $graphics.Dispose()
    }
    return $bitmap
}

function New-WindowButton([string]$IconName,[System.Drawing.Color]$Color){
    $b=New-Object System.Windows.Forms.Button
    $b.Dock='Fill'; $b.Margin=New-Object System.Windows.Forms.Padding(0); $b.FlatStyle=[System.Windows.Forms.FlatStyle]::Flat
    $b.FlatAppearance.BorderSize=0; $b.BackColor=$C.Header; $b.ForeColor=$Color
    $b.UseCompatibleTextRendering=$false; $b.TabStop=$false
    $b.Image=New-WindowGlyphBitmap $IconName $Color 12
    $b.ImageAlign=[System.Drawing.ContentAlignment]::MiddleCenter
    $b.Tag=$IconName
    return $b
}
$btnMin=New-WindowButton 'Minimize' $C.Muted
$btnMax=New-WindowButton 'Maximize' $C.Text
$btnClose=New-WindowButton 'Close' $C.Text
$headerRight.Controls.Add($btnMin,0,0); $headerRight.Controls.Add($btnMax,1,0); $headerRight.Controls.Add($btnClose,2,0)

$headerBorder=New-Object System.Windows.Forms.Panel
$headerBorder.Dock='Bottom'; $headerBorder.Height=1; $headerBorder.BackColor=$C.Border
$headerHost.Controls.Add($headerBorder); $headerBorder.BringToFront()

$btnClose.Add_MouseEnter({$this.BackColor=$C.Danger}); $btnClose.Add_MouseLeave({$this.BackColor=$C.Header})
$btnMin.Add_MouseEnter({$this.BackColor=$C.Panel2}); $btnMin.Add_MouseLeave({$this.BackColor=$C.Header})
$btnMax.Add_MouseEnter({$this.BackColor=$C.Panel2}); $btnMax.Add_MouseLeave({$this.BackColor=$C.Header})
$script:MainWindowIsMaximized=$false
$script:MainWindowRestoreBounds=$null

function Set-MainWindowMaximizedState {
    param([bool]$Maximized)
    if ($Maximized) {
        if (-not $script:MainWindowIsMaximized) { $script:MainWindowRestoreBounds=$script:MainForm.Bounds }
        $workingArea=[System.Windows.Forms.Screen]::FromControl($script:MainForm).WorkingArea
        $script:MainWindowIsMaximized=$true
        $script:MainForm.SuspendLayout(); try{$script:MainForm.Bounds=$workingArea}finally{$script:MainForm.ResumeLayout($true)}
        $btnMax.Image=New-WindowGlyphBitmap 'Restore' $C.Text 12
    } else {
        if($script:MainWindowRestoreBounds){$restoreArea=$script:MainWindowRestoreBounds; $script:MainForm.SuspendLayout(); try{$script:MainForm.Bounds=$restoreArea}finally{$script:MainForm.ResumeLayout($true)}}
        $script:MainWindowIsMaximized=$false; $btnMax.Image=New-WindowGlyphBitmap 'Maximize' $C.Text 12
    }
}
function Restore-MainWindowForDrag {
    $cursorPoint=[System.Windows.Forms.Cursor]::Position; $currentBounds=$script:MainForm.Bounds; $restoreArea=$script:MainWindowRestoreBounds
    if(-not $restoreArea){return}
    $screenArea=[System.Windows.Forms.Screen]::FromPoint($cursorPoint).WorkingArea
    $ratio=if($currentBounds.Width -gt 0){[Math]::Max(0.15,[Math]::Min(0.85,($cursorPoint.X-$currentBounds.Left)/$currentBounds.Width))}else{0.5}
    $newWidth=[Math]::Min($restoreArea.Width,$screenArea.Width); $newHeight=[Math]::Min($restoreArea.Height,$screenArea.Height)
    $newX=[int]($cursorPoint.X-($newWidth*$ratio)); $newY=[int]($cursorPoint.Y-28)
    $newX=[Math]::Max($screenArea.Left,[Math]::Min($newX,$screenArea.Right-$newWidth)); $newY=[Math]::Max($screenArea.Top,[Math]::Min($newY,$screenArea.Bottom-$newHeight))
    $script:MainWindowIsMaximized=$false; $btnMax.Image=New-WindowGlyphBitmap 'Maximize' $C.Text 12; $script:MainForm.Bounds=New-Object System.Drawing.Rectangle($newX,$newY,$newWidth,$newHeight)
}
$btnMin.Add_Click({$script:MainForm.WindowState='Minimized'})
$btnMax.Add_Click({Set-MainWindowMaximizedState (-not $script:MainWindowIsMaximized)})
$btnClose.Add_Click({$script:MainForm.Close()})
$dragHandler={param($sender,$e); if($e.Button -eq [System.Windows.Forms.MouseButtons]::Left){if($script:MainWindowIsMaximized){Restore-MainWindowForDrag}; [GNWindowNative]::ReleaseCapture()|Out-Null; [GNWindowNative]::SendMessage($script:MainForm.Handle,0xA1,0x2,0)|Out-Null}}
$header.Add_MouseDown($dragHandler); $titleLine.Add_MouseDown($dragHandler); $subtitle.Add_MouseDown($dragHandler); $logoBox.Add_MouseDown($dragHandler)
$header.Add_DoubleClick({Set-MainWindowMaximizedState (-not $script:MainWindowIsMaximized)})

# ----------------------------- BODY -----------------------------
$bodyLayout=New-Object System.Windows.Forms.TableLayoutPanel
$bodyLayout.Dock='Fill'; $bodyLayout.Margin=New-Object System.Windows.Forms.Padding(0); $bodyLayout.Padding=New-Object System.Windows.Forms.Padding(0); $bodyLayout.BackColor=$C.Bg
$bodyLayout.ColumnCount=2; $bodyLayout.RowCount=1
# Sidebar responsivo: se reduce en pantallas pequeñas
$sidebarWidth = if ($mainInitialWidth -lt 1200) { 196 } else { 232 }
[void]$bodyLayout.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,$sidebarWidth)))
[void]$bodyLayout.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
[void]$bodyLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
$root.Controls.Add($bodyLayout,0,1)

# Sidebar: navegacion con aire, seleccion oscura y linea azul fina.
$sidebar=New-Object System.Windows.Forms.Panel
$sidebar.Dock='Fill'; $sidebar.Margin=New-Object System.Windows.Forms.Padding(0); $sidebar.BackColor=$C.Sidebar
$bodyLayout.Controls.Add($sidebar,0,0)
$sidebarRightBorder=New-Object System.Windows.Forms.Panel
$sidebarRightBorder.Dock='Right'; $sidebarRightBorder.Width=1; $sidebarRightBorder.BackColor=$C.Border; $sidebar.Controls.Add($sidebarRightBorder)

$sidebarLayout=New-Object System.Windows.Forms.TableLayoutPanel
$sidebarLayout.Dock='Fill'; $sidebarLayout.Margin=New-Object System.Windows.Forms.Padding(0); $sidebarLayout.Padding=New-Object System.Windows.Forms.Padding(0,8,0,6)
$sidebarLayout.BackColor=$C.Sidebar; $sidebarLayout.ColumnCount=1; $sidebarLayout.RowCount=3
[void]$sidebarLayout.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
[void]$sidebarLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
[void]$sidebarLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,0)))
[void]$sidebarLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,44)))
$sidebar.Controls.Add($sidebarLayout)

$navPanel=New-Object System.Windows.Forms.Panel
$navPanel.Dock='Fill'; $navPanel.Margin=New-Object System.Windows.Forms.Padding(0); $navPanel.BackColor=$C.Sidebar
$sidebarLayout.Controls.Add($navPanel,0,0)
$navTable=New-Object System.Windows.Forms.TableLayoutPanel
$navTable.Dock='Top'; $navTable.AutoSize=$true; $navTable.AutoSizeMode=[System.Windows.Forms.AutoSizeMode]::GrowAndShrink
$navTable.Margin=New-Object System.Windows.Forms.Padding(0); $navTable.Padding=New-Object System.Windows.Forms.Padding(0)
$navTable.ColumnCount=1; $navTable.RowCount=4; $navTable.BackColor=$C.Sidebar
[void]$navTable.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
[void]$navTable.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,54)))
[void]$navTable.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,54)))
$moreNavigationRow=New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,0)
[void]$navTable.RowStyles.Add($moreNavigationRow)
[void]$navTable.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,54)))
$navPanel.Controls.Add($navTable)

$navDashboard=New-NavButton 'Inicio' '' -Active -IconName 'Home'
$navMore=New-NavButton 'Más' '' -IconName 'More'
$navAbout=New-NavButton 'Acerca de' '' -IconName 'About'
$navButtons=@($navDashboard,$navMore,$navAbout)
$navDashboard.Dock='Fill'; $navDashboard.Height=54; $navDashboard.Margin=New-Object System.Windows.Forms.Padding(0); $navTable.Controls.Add($navDashboard,0,0)
$navMore.Dock='Fill'; $navMore.Height=54; $navMore.Margin=New-Object System.Windows.Forms.Padding(0); $navTable.Controls.Add($navMore,0,1)
$navAbout.Dock='Fill'; $navAbout.Height=54; $navAbout.Margin=New-Object System.Windows.Forms.Padding(0); $navTable.Controls.Add($navAbout,0,3)

# Panel secundario compacto para las opciones menos frecuentes.
$moreNavigationPanel=New-Object System.Windows.Forms.TableLayoutPanel
$moreNavigationPanel.Dock='Fill'; $moreNavigationPanel.Margin=New-Object System.Windows.Forms.Padding(0); $moreNavigationPanel.Padding=New-Object System.Windows.Forms.Padding(0)
$moreNavigationPanel.BackColor=$C.Sidebar; $moreNavigationPanel.ColumnCount=1; $moreNavigationPanel.RowCount=3; $moreNavigationPanel.Visible=$false
[void]$moreNavigationPanel.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
for($i=0;$i -lt 3;$i++){[void]$moreNavigationPanel.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,44)))}
$navDiag=New-NavButton 'Diagnóstico' '' -IconName 'Diagnostics'
$navTools=New-NavButton 'Herramientas' '' -IconName 'Tools'
$navReports=New-NavButton 'Reportes' '' -IconName 'Reports'
$secondaryNavButtons=@($navDiag,$navTools,$navReports)
for($i=0;$i -lt $secondaryNavButtons.Count;$i++){
    $secondaryNavButtons[$i].Dock='Fill'; $secondaryNavButtons[$i].Height=44; $secondaryNavButtons[$i].Margin=New-Object System.Windows.Forms.Padding(0)
    $secondaryNavButtons[$i].Padding=New-Object System.Windows.Forms.Padding(24,0,0,0)
    $secondaryNavButtons[$i].Font=New-Object System.Drawing.Font('Segoe UI',9.2,[System.Drawing.FontStyle]::Regular)
    $moreNavigationPanel.Controls.Add($secondaryNavButtons[$i],0,$i)
}
$navTable.Controls.Add($moreNavigationPanel,0,2)
$script:MoreNavigationExpanded=$false

$activeBar=New-Object System.Windows.Forms.Panel
$activeBar.Width=4; $activeBar.Height=60; $activeBar.BackColor=$C.Accent; $activeBar.Location=New-Object System.Drawing.Point(0,0); $activeBar.Anchor='Top,Left'
$navPanel.Controls.Add($activeBar); $activeBar.BringToFront()

$configWrap=New-Object System.Windows.Forms.Panel
$configWrap.Dock='Fill'; $configWrap.Margin=New-Object System.Windows.Forms.Padding(28,0,28,0); $configWrap.BackColor=$C.Sidebar
$configTop=New-Object System.Windows.Forms.Panel
$configTop.Dock='Top'; $configTop.Height=1; $configTop.BackColor=$C.Border; $configWrap.Controls.Add($configTop)
$navConfig=New-NavButton 'Configuración' ([char]0xE713)
$navConfig.Dock='Bottom'; $navConfig.Height=58; $navConfig.BackColor=$C.Sidebar
$navConfig.Padding=New-Object System.Windows.Forms.Padding(0)
$configWrap.Controls.Add($navConfig)
$configWrap.Visible=$false
$sidebarLayout.Controls.Add($configWrap,0,1)

$versionPanel=New-Object System.Windows.Forms.TableLayoutPanel
$versionPanel.Dock='Fill'; $versionPanel.Margin=New-Object System.Windows.Forms.Padding(0); $versionPanel.Padding=New-Object System.Windows.Forms.Padding(20,2,12,2)
$versionPanel.BackColor=$C.Sidebar; $versionPanel.ColumnCount=1; $versionPanel.RowCount=1
[void]$versionPanel.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
[void]$versionPanel.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
$versionLbl=New-ModernLabel "v$($script:AppVersion)" 8.8 $C.Muted2
$versionLbl.Dock='Fill'
$versionPanel.Controls.Add($versionLbl,0,0)
$sidebarLayout.Controls.Add($versionPanel,0,2)
function Show-ThemeSelector {
    $dialog=New-ModernDialogShell 'Seleccionar Tema' 420 280 380 250
    $f=$dialog.Form; $body=$dialog.Body
    $layout=New-Object System.Windows.Forms.TableLayoutPanel
    $layout.Dock='Fill'; $layout.Margin=New-Object System.Windows.Forms.Padding(0); $layout.Padding=New-Object System.Windows.Forms.Padding(22,18,22,16)
    $layout.BackColor=$C.Bg; $layout.ColumnCount=1; $layout.RowCount=6
    [void]$layout.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
    [void]$layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,32)))
    for($i=0;$i -lt 4;$i++){[void]$layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,48)))}
    [void]$layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,44)))
    $body.Controls.Add($layout)

    $title=New-ModernLabel 'Temas disponibles' 11 $C.Text -Bold; $title.Dock='Fill'; $layout.Controls.Add($title,0,0)

    $themes=@('Dark','Light','Green')
    for($i=0;$i -lt $themes.Count;$i++){
        $btn=New-Object System.Windows.Forms.Button
        $btn.Text="  $($themes[$i])"; $btn.Dock='Fill'; $btn.FlatStyle=[System.Windows.Forms.FlatStyle]::Flat
        $btn.FlatAppearance.BorderSize=1; $btn.Font=New-Object System.Drawing.Font('Segoe UI',10)
        $btn.Cursor=[System.Windows.Forms.Cursors]::Hand; $btn.UseCompatibleTextRendering=$false
        if($script:CurrentTheme -eq $themes[$i]){
            $btn.BackColor=$C.Accent; $btn.ForeColor=[System.Drawing.Color]::White; $btn.FlatAppearance.BorderColor=$C.Accent
        }else{
            $btn.BackColor=$C.Panel2; $btn.ForeColor=$C.Text; $btn.FlatAppearance.BorderColor=$C.Border
        }
        $btn.Margin=New-Object System.Windows.Forms.Padding(0,0,0,6)
        $themeName=$themes[$i]
        $btn.Add_Click({Set-AppTheme $themeName; $f.Tag=$themeName; $f.Close()})
        $layout.Controls.Add($btn,0,($i+1))
    }

    $btnClose=New-Button 'Cerrar' 0 0 92 34; $btnClose.Margin=New-Object System.Windows.Forms.Padding(8,0,0,0)
    $btnClose.Add_Click({$f.Close()}); $layout.Controls.Add($btnClose,0,5)

    if($ownerVar.Value){[void]$f.ShowDialog($ownerVar.Value)}else{[void]$f.ShowDialog()}
}

$navConfig.Add_Click({Show-ThemeSelector})

# ----------------------------- CONTENT -----------------------------
$content=New-Object System.Windows.Forms.TableLayoutPanel
$content.Dock='Fill'; $content.Margin=New-Object System.Windows.Forms.Padding(0); $content.Padding=New-Object System.Windows.Forms.Padding(24,18,24,0)
$content.BackColor=$C.Bg; $content.ColumnCount=1; $content.RowCount=2
[void]$content.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
[void]$content.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
[void]$content.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,36)))
$bodyLayout.Controls.Add($content,1,0)

$pageHost=New-Object System.Windows.Forms.Panel
$pageHost.Dock='Fill'; $pageHost.Margin=New-Object System.Windows.Forms.Padding(0); $pageHost.BackColor=$C.Bg
$content.Controls.Add($pageHost,0,0)

$pageHome=New-Object System.Windows.Forms.Panel
$pageHome.Name='pageHome'; $pageHome.Dock='Fill'; $pageHome.Margin=New-Object System.Windows.Forms.Padding(0); $pageHome.BackColor=$C.Bg
$pageHost.Controls.Add($pageHome)

$grid=New-Object System.Windows.Forms.TableLayoutPanel
$grid.Dock='Fill'; $grid.Margin=New-Object System.Windows.Forms.Padding(0); $grid.Padding=New-Object System.Windows.Forms.Padding(0); $grid.BackColor=$C.Bg
$grid.ColumnCount=2; $grid.RowCount=2
[void]$grid.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,58)))
[void]$grid.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,42)))
[void]$grid.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,56)))
[void]$grid.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,44)))
$pageHome.Controls.Add($grid)

# ----- Estado de Windows -----
$cardStatus=New-RoundedCard $C.Panel 10
$cardStatus.Dock='Fill'; $cardStatus.Margin=New-Object System.Windows.Forms.Padding(0,0,5,3); $cardStatus.Padding=New-Object System.Windows.Forms.Padding(20,12,20,10)
$grid.Controls.Add($cardStatus,0,0)
$statusLayout=New-Object System.Windows.Forms.TableLayoutPanel
$statusLayout.Dock='Fill'; $statusLayout.Margin=New-Object System.Windows.Forms.Padding(0); $statusLayout.Padding=New-Object System.Windows.Forms.Padding(0); $statusLayout.BackColor=[System.Drawing.Color]::Transparent
$statusLayout.ColumnCount=1; $statusLayout.RowCount=8
[void]$statusLayout.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
[void]$statusLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,32)))
[void]$statusLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,76)))
[void]$statusLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,1)))
for($i=0;$i -lt 5;$i++){[void]$statusLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,20)))}
$cardStatus.Controls.Add($statusLayout)

$statusHeaderLayout=New-Object System.Windows.Forms.TableLayoutPanel
$statusHeaderLayout.Dock='Fill'; $statusHeaderLayout.Margin=New-Object System.Windows.Forms.Padding(0); $statusHeaderLayout.Padding=New-Object System.Windows.Forms.Padding(0); $statusHeaderLayout.BackColor=[System.Drawing.Color]::Transparent
$statusHeaderLayout.ColumnCount=2; $statusHeaderLayout.RowCount=1
[void]$statusHeaderLayout.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
[void]$statusHeaderLayout.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,144)))
$statusLayout.Controls.Add($statusHeaderLayout,0,0)
$statusHeader=New-ModernLabel 'Estado de Windows' 12 $C.Muted -Bold
$statusHeader.Dock='Fill'; $statusHeaderLayout.Controls.Add($statusHeader,0,0)
$btnCopyInfo=New-Object System.Windows.Forms.Button
$btnCopyInfo.Text='Copiar info'; $btnCopyInfo.AccessibleName='Copiar información'; $btnCopyInfo.Dock='Fill'; $btnCopyInfo.Margin=New-Object System.Windows.Forms.Padding(0); $btnCopyInfo.Padding=New-Object System.Windows.Forms.Padding(8,0,0,0)
$btnCopyInfo.FlatStyle=[System.Windows.Forms.FlatStyle]::Flat; $btnCopyInfo.FlatAppearance.BorderSize=0
$btnCopyInfo.ForeColor=$C.Blue; $btnCopyInfo.BackColor=$C.Panel; $btnCopyInfo.Font=New-Object System.Drawing.Font('Segoe UI',8.8,[System.Drawing.FontStyle]::Regular)
$btnCopyInfo.Image=New-AppIconBitmap 'Copy' $C.Blue 18; $btnCopyInfo.ImageAlign=[System.Drawing.ContentAlignment]::MiddleLeft
$btnCopyInfo.TextImageRelation=[System.Windows.Forms.TextImageRelation]::ImageBeforeText; $btnCopyInfo.TextAlign=[System.Drawing.ContentAlignment]::MiddleCenter
$btnCopyInfo.Cursor=[System.Windows.Forms.Cursors]::Hand; $btnCopyInfo.TabStop=$false; $btnCopyInfo.UseCompatibleTextRendering=$false
$btnCopyInfo.FlatAppearance.MouseDownBackColor=$C.Panel3
Enable-SoftButtonHover $btnCopyInfo $C.Panel $C.Panel2
$statusHeaderLayout.Controls.Add($btnCopyInfo,1,0)
$hero=New-Object System.Windows.Forms.TableLayoutPanel
$hero.Dock='Fill'; $hero.Margin=New-Object System.Windows.Forms.Padding(0); $hero.Padding=New-Object System.Windows.Forms.Padding(0,0,0,4); $hero.BackColor=[System.Drawing.Color]::Transparent
$hero.ColumnCount=2; $hero.RowCount=1
[void]$hero.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,94)))
[void]$hero.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
[void]$hero.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
$statusLayout.Controls.Add($hero,0,1)

$winIcon=New-Object System.Windows.Forms.Panel
$winIcon.Dock='Fill'; $winIcon.Margin=New-Object System.Windows.Forms.Padding(0); $winIcon.BackColor=[System.Drawing.Color]::Transparent
$winIcon.Add_Paint({
    param($sender,$e)
    $graphics=$e.Graphics
    $graphics.SmoothingMode=[System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $graphics.PixelOffsetMode=[System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    # 42 px lógicos; se regenera al tamaño físico correspondiente al DPI.
    $iconScale=1.0
    if($sender.PSObject.Properties['DeviceDpi']){$iconScale=[Math]::Max(1.0,([single]$sender.DeviceDpi/96.0))}
    $targetIconSize=[single](42*$iconScale)
    $available=[Math]::Max(32,[Math]::Min($targetIconSize,[Math]::Min($sender.ClientSize.Width,$sender.ClientSize.Height)))
    $side=[single]$available
    $scale=[single]($side/64.0)
    $offsetX=[single](($sender.ClientSize.Width-$side)/2.0)
    $offsetY=[single](($sender.ClientSize.Height-$side)/2.0)
    $point={param([single]$x,[single]$y) [System.Drawing.PointF]::new(($offsetX+($x*$scale)),($offsetY+($y*$scale)))}
    $polygons=@(
        [System.Drawing.PointF[]]@((&$point 7 10),(&$point 29 7),(&$point 29 30),(&$point 7 30)),
        [System.Drawing.PointF[]]@((&$point 34 6),(&$point 57 3),(&$point 57 30),(&$point 34 30)),
        [System.Drawing.PointF[]]@((&$point 7 34),(&$point 29 34),(&$point 29 57),(&$point 7 54)),
        [System.Drawing.PointF[]]@((&$point 34 34),(&$point 57 34),(&$point 57 61),(&$point 34 58))
    )
    $brush=New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(59,130,246))
    try { foreach($polygon in $polygons){$graphics.FillPolygon($brush,$polygon)} }
    finally { $brush.Dispose() }
})
$hero.Controls.Add($winIcon,0,0)

$heroText=New-Object System.Windows.Forms.TableLayoutPanel
$heroText.Dock='Fill'; $heroText.Margin=New-Object System.Windows.Forms.Padding(0); $heroText.Padding=New-Object System.Windows.Forms.Padding(8,1,0,0); $heroText.BackColor=[System.Drawing.Color]::Transparent
$heroText.ColumnCount=1; $heroText.RowCount=3
[void]$heroText.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
[void]$heroText.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,42)))
[void]$heroText.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
[void]$heroText.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,0)))
$hero.Controls.Add($heroText,1,0)

$titleStatusRow=New-Object System.Windows.Forms.TableLayoutPanel
$titleStatusRow.Dock='Fill'; $titleStatusRow.Margin=New-Object System.Windows.Forms.Padding(0); $titleStatusRow.Padding=New-Object System.Windows.Forms.Padding(0); $titleStatusRow.BackColor=[System.Drawing.Color]::Transparent
$titleStatusRow.ColumnCount=2; $titleStatusRow.RowCount=1
[void]$titleStatusRow.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
[void]$titleStatusRow.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,182)))
[void]$titleStatusRow.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
$heroText.Controls.Add($titleStatusRow,0,0)

$lblOs=New-ModernLabel 'Consultando...' 13.6 $C.Text -Bold; $lblOs.Dock='Fill'
$lblBuild=New-ModernLabel '' 8.7 $C.Muted; $lblBuild.Dock='Fill'
$statusBadge=New-RoundedCard ([System.Drawing.Color]::FromArgb(42,36,24)) 11
$statusBadge.Dock='Fill'; $statusBadge.Margin=New-Object System.Windows.Forms.Padding(10,7,6,7); $statusBadge.Padding=New-Object System.Windows.Forms.Padding(8,0,8,0)
$statusBadge.BorderColor=[System.Drawing.Color]::FromArgb(108,84,38)
$lblStatus=New-ModernLabel '—  Consultando' 9.4 $C.Warning -Bold -Align ([System.Drawing.ContentAlignment]::MiddleCenter); $lblStatus.Dock='Fill'
$statusBadge.Controls.Add($lblStatus)
$titleStatusRow.Controls.Add($lblOs,0,0); $titleStatusRow.Controls.Add($statusBadge,1,0)
$heroText.Controls.Add($lblBuild,0,1)
$script:HeroCompactLayout=$false

$divider=New-Object System.Windows.Forms.Panel
$divider.Dock='Fill'; $divider.Margin=New-Object System.Windows.Forms.Padding(0); $divider.BackColor=$C.Border
$statusLayout.Controls.Add($divider,0,2)

function New-StatusDetailRow([string]$Name,[int]$Row){
    $t=New-Object System.Windows.Forms.TableLayoutPanel
    $t.Dock='Fill'; $t.Margin=New-Object System.Windows.Forms.Padding(0); $t.Padding=New-Object System.Windows.Forms.Padding(0); $t.BackColor=[System.Drawing.Color]::Transparent
    $t.ColumnCount=2; $t.RowCount=1
    [void]$t.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,38)))
    [void]$t.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,62)))
    $n=New-ModernLabel $Name 8.9 $C.Muted; $n.Dock='Fill'
    $v=New-ModernLabel 'N/D' 9.2 $C.Text; $v.Dock='Fill'; $v.AutoEllipsis=$true
    $t.Controls.Add($n,0,0); $t.Controls.Add($v,1,0); $statusLayout.Controls.Add($t,0,$Row)
    return $v
}
$lblEdition=New-StatusDetailRow 'Edición' 3
$lblChannel=New-StatusDetailRow 'Canal' 4
$lblActivation=New-StatusDetailRow 'Activación' 5
$lblKey=New-StatusDetailRow 'Clave parcial' 6
$lblKms=New-StatusDetailRow 'KMS Host' 7

# ----- Acciones -----
$cardActions=New-RoundedCard $C.Panel 10
$cardActions.Dock='Fill'; $cardActions.Margin=New-Object System.Windows.Forms.Padding(5,0,0,3); $cardActions.Padding=New-Object System.Windows.Forms.Padding(20,12,20,10)
$grid.Controls.Add($cardActions,1,0)
$actionsLayout=New-Object System.Windows.Forms.TableLayoutPanel
$actionsLayout.Dock='Fill'; $actionsLayout.Margin=New-Object System.Windows.Forms.Padding(0); $actionsLayout.Padding=New-Object System.Windows.Forms.Padding(0); $actionsLayout.BackColor=[System.Drawing.Color]::Transparent
$actionsLayout.ColumnCount=1; $actionsLayout.RowCount=7
[void]$actionsLayout.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
foreach($h in @(32,46,8,46,8,46)){[void]$actionsLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,$h)))}
[void]$actionsLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
$cardActions.Controls.Add($actionsLayout)

$actionHeader=New-ModernLabel 'Acciones' 13 $C.Muted -Bold
$actionHeader.Dock='Fill'; $actionsLayout.Controls.Add($actionHeader,0,0)
$btnGeneric=New-ModernActionButton 'Instalar clave genérica' '' -Primary -NoChevron -IconBitmap (New-AppIconBitmap 'Key' ([System.Drawing.Color]::White) 24)
$btnManual=New-ModernActionButton 'Instalar clave manual' '' -Secondary -NoChevron -IconBitmap (New-AppIconBitmap 'ManualKey' $C.Blue 22)
$btnActivate=New-ModernActionButton 'Reintentar activación' '' -Ghost -NoChevron -IconBitmap (New-AppIconBitmap 'Refresh' $C.Blue 22)
$btnGeneric.Dock='Fill'; $btnGeneric.Margin=New-Object System.Windows.Forms.Padding(0); $actionsLayout.Controls.Add($btnGeneric,0,1)
$btnManual.Dock='Fill'; $btnManual.Margin=New-Object System.Windows.Forms.Padding(0); $actionsLayout.Controls.Add($btnManual,0,3)
$btnActivate.Dock='Fill'; $btnActivate.Margin=New-Object System.Windows.Forms.Padding(0); $actionsLayout.Controls.Add($btnActivate,0,5)
$script:lblActionFeedback=New-ModernLabel '' 8.7 $C.Muted
$script:lblActionFeedback.Dock='Fill'; $script:lblActionFeedback.Padding=New-Object System.Windows.Forms.Padding(2,8,2,0); $script:lblActionFeedback.TextAlign=[System.Drawing.ContentAlignment]::TopLeft; $script:lblActionFeedback.AutoEllipsis=$true
$actionsLayout.Controls.Add($script:lblActionFeedback,0,6)

# ----- Comprobaciones -----
$cardDiag=New-RoundedCard $C.Panel 10
$cardDiag.Dock='Fill'; $cardDiag.Margin=New-Object System.Windows.Forms.Padding(0,3,0,0); $cardDiag.Padding=New-Object System.Windows.Forms.Padding(20,10,20,8)
$grid.Controls.Add($cardDiag,0,1); $grid.SetColumnSpan($cardDiag,2)
$diagLayout=New-Object System.Windows.Forms.TableLayoutPanel
$diagLayout.Dock='Fill'; $diagLayout.Margin=New-Object System.Windows.Forms.Padding(0); $diagLayout.Padding=New-Object System.Windows.Forms.Padding(0); $diagLayout.BackColor=[System.Drawing.Color]::Transparent
$diagLayout.ColumnCount=1; $diagLayout.RowCount=6
[void]$diagLayout.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
[void]$diagLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,32)))
for($i=0;$i -lt 3;$i++){[void]$diagLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,48)))}
[void]$diagLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
[void]$diagLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,40)))
$cardDiag.Controls.Add($diagLayout)
$diagHeader=New-ModernLabel 'Comprobaciones del sistema' 12.6 $C.Muted -Bold
$diagHeader.Dock='Fill'; $diagLayout.Controls.Add($diagHeader,0,0)
$diagLabels=@{}
$diagIndicators=@{}
$diagItems=@(
    [pscustomobject]@{Key='Software Protection';Label='Software Protection';Icon='Shield'},
    [pscustomobject]@{Key='License Manager';Label='License Manager';Icon='License'},
    [pscustomobject]@{Key='Conectividad de activacion';Label='Conectividad de activación';Icon='Network'}
)
for($i=0;$i -lt $diagItems.Count;$i++){
    $r=New-DiagnosticRow $diagItems[$i].Label $diagItems[$i].Icon
    $r.Panel.Dock='Fill'
    $diagLayout.Controls.Add($r.Panel,0,$i+1)
    $diagLabels[$diagItems[$i].Key]=$r.State
    $diagIndicators[$diagItems[$i].Key]=$r.Indicator
}
$script:DiagnosticToolTip=New-Object System.Windows.Forms.ToolTip
$script:DiagnosticToolTip.AutoPopDelay=7000; $script:DiagnosticToolTip.InitialDelay=300; $script:DiagnosticToolTip.ReshowDelay=100
$diagFooter=New-Object System.Windows.Forms.TableLayoutPanel
$diagFooter.Dock='Fill'; $diagFooter.Margin=New-Object System.Windows.Forms.Padding(0); $diagFooter.Padding=New-Object System.Windows.Forms.Padding(0); $diagFooter.BackColor=[System.Drawing.Color]::Transparent
$diagFooter.ColumnCount=2; $diagFooter.RowCount=1
[void]$diagFooter.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
[void]$diagFooter.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,155)))
$diagLayout.Controls.Add($diagFooter,0,5)
$lblLastCheck=New-ModernLabel 'Última verificación: --' 8.2 $C.Muted; $lblLastCheck.Dock='Fill'
$btnRefresh=New-ModernActionButton 'Verificar' '' -Ghost -NoChevron -IconBitmap (New-AppIconBitmap 'Refresh' $C.Blue 20)
$btnRefresh.Dock='Fill'; $btnRefresh.Margin=New-Object System.Windows.Forms.Padding(4,2,0,2); $btnRefresh.Padding=New-Object System.Windows.Forms.Padding(12,0,10,0)
$btnRefresh.Font=New-Object System.Drawing.Font('Segoe UI Semibold',9.2,[System.Drawing.FontStyle]::Regular)
$diagFooter.Controls.Add($lblLastCheck,0,0); $diagFooter.Controls.Add($btnRefresh,1,0)

$script:DiagnosticRevealTimer=$null
$script:DiagnosticLoadingTimer=$null

function Set-DiagnosticIndicator {
    param([string]$Key,[ValidateSet('Success','Warning','Error','Neutral')][string]$State)
    $indicator=$diagIndicators[$Key]
    if(-not $indicator){return}
    $previous=$indicator.Image
    $indicator.Image=New-DiagnosticIndicatorBitmap $State 17
    if($previous){try{$previous.Dispose()}catch{}}
}

function Stop-DiagnosticLoadingAnimation {
    if($script:DiagnosticLoadingTimer){
        try{$script:DiagnosticLoadingTimer.Stop();$script:DiagnosticLoadingTimer.Dispose()}catch{}
        $script:DiagnosticLoadingTimer=$null
    }
}
function Stop-DiagnosticStatusReveal {
    if($script:DiagnosticRevealTimer){
        try{$script:DiagnosticRevealTimer.Stop();$script:DiagnosticRevealTimer.Dispose()}catch{}
        $script:DiagnosticRevealTimer=$null
    }
}

function Set-DashboardChecksLoading {
    Stop-DiagnosticStatusReveal
    Stop-DiagnosticLoadingAnimation
    foreach($definition in $diagItems){
        $label=$diagLabels[$definition.Key]
        $label.Text='Comprobando'
        $label.ForeColor=$C.Blue
        $indicator=$diagIndicators[$definition.Key]
        $previous=$indicator.Image
        $indicator.Image=New-LoadingSpinnerBitmap $C.Blue 17 210
        if($previous){try{$previous.Dispose()}catch{}}
        if($script:DiagnosticToolTip){$script:DiagnosticToolTip.SetToolTip($label,'Comprobación en curso.')}
    }
    $loadingTimer=New-Object System.Windows.Forms.Timer
    $loadingTimer.Interval=70
    $loadingTimer.Tag=210
    $script:DiagnosticLoadingTimer=$loadingTimer
    $loadingTimer.Add_Tick({
        $angle=([int]$loadingTimer.Tag+24)%360
        $loadingTimer.Tag=$angle
        foreach($definition in $diagItems){
            $indicator=$diagIndicators[$definition.Key]
            $previous=$indicator.Image
            $indicator.Image=New-LoadingSpinnerBitmap $C.Blue 17 $angle
            if($previous){try{$previous.Dispose()}catch{}}
        }
    }.GetNewClosure())
    $loadingTimer.Start()
    $lblLastCheck.Text='Comprobando el sistema…'
}

function Start-DiagnosticStatusReveal {
    Stop-DiagnosticStatusReveal
    $steps=New-Object System.Collections.ArrayList
    foreach($definition in $diagItems){
        $label=$diagLabels[$definition.Key]
        [void]$steps.Add([pscustomobject]@{Label=$label;Color=$label.ForeColor})
        $label.ForeColor=$C.Muted2
    }
    $timer=New-Object System.Windows.Forms.Timer
    $timer.Interval=65
    $timer.Tag=[pscustomobject]@{Index=0;Steps=$steps}
    $script:DiagnosticRevealTimer=$timer
    $timer.Add_Tick({
        $state=$timer.Tag
        if($state.Index -ge $state.Steps.Count){Stop-DiagnosticStatusReveal;return}
        $step=$state.Steps[$state.Index]
        $step.Label.ForeColor=$step.Color
        $step.Label.Invalidate()
        $state.Index++
    }.GetNewClosure())
    $timer.Start()
}

# ----------------------------- PAGINA HERRAMIENTAS -----------------------------
$pageTools=New-Object System.Windows.Forms.Panel
$pageTools.Name='pageTools'; $pageTools.Dock='Fill'; $pageTools.Margin=New-Object System.Windows.Forms.Padding(0); $pageTools.BackColor=$C.Bg; $pageTools.Visible=$false
$pageHost.Controls.Add($pageTools)

$toolsPageLayout=New-Object System.Windows.Forms.TableLayoutPanel
$toolsPageLayout.Dock='Fill'; $toolsPageLayout.Margin=New-Object System.Windows.Forms.Padding(0); $toolsPageLayout.Padding=New-Object System.Windows.Forms.Padding(0)
$toolsPageLayout.BackColor=$C.Bg; $toolsPageLayout.ColumnCount=2; $toolsPageLayout.RowCount=2
[void]$toolsPageLayout.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,72)))
[void]$toolsPageLayout.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,28)))
[void]$toolsPageLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,72)))
[void]$toolsPageLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
$pageTools.Controls.Add($toolsPageLayout)

$toolsHeader=New-Object System.Windows.Forms.TableLayoutPanel
$toolsHeader.Dock='Fill'; $toolsHeader.Margin=New-Object System.Windows.Forms.Padding(0); $toolsHeader.BackColor=$C.Bg; $toolsHeader.ColumnCount=1; $toolsHeader.RowCount=2
[void]$toolsHeader.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
[void]$toolsHeader.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,40)))
[void]$toolsHeader.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,32)))
$toolsTitle=New-ModernLabel 'Herramientas' 16 $C.Text -Bold; $toolsTitle.Dock='Fill'
$toolsSubtitle=New-ModernLabel 'Mantenimiento de licencias de Windows.' 9.4 $C.Muted; $toolsSubtitle.Dock='Fill'
$toolsHeader.Controls.Add($toolsTitle,0,0); $toolsHeader.Controls.Add($toolsSubtitle,0,1)
$toolsPageLayout.Controls.Add($toolsHeader,0,0); $toolsPageLayout.SetColumnSpan($toolsHeader,2)

$toolsBody=New-Object System.Windows.Forms.Panel
$toolsBody.Dock='Fill'; $toolsBody.Margin=New-Object System.Windows.Forms.Padding(0,0,18,0); $toolsBody.BackColor=$C.Bg
$toolsPageLayout.Controls.Add($toolsBody,0,1)
$toolsCard=New-RoundedCard $C.Panel 10
$toolsCard.Dock='Top'; $toolsCard.Height=280; $toolsCard.Padding=New-Object System.Windows.Forms.Padding(28,20,28,20)
$toolsBody.Controls.Add($toolsCard)
$toolsActionsLayout=New-Object System.Windows.Forms.TableLayoutPanel
$toolsActionsLayout.Dock='Top'; $toolsActionsLayout.AutoSize=$true; $toolsActionsLayout.AutoSizeMode=[System.Windows.Forms.AutoSizeMode]::GrowAndShrink
$toolsActionsLayout.Margin=New-Object System.Windows.Forms.Padding(0); $toolsActionsLayout.BackColor=[System.Drawing.Color]::Transparent
$toolsActionsLayout.ColumnCount=1; $toolsActionsLayout.RowCount=4
[void]$toolsActionsLayout.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
for($i=0;$i -lt 4;$i++){[void]$toolsActionsLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,54)))}
$toolsCard.Controls.Add($toolsActionsLayout)

$btnRepair=New-ModernActionButton 'Reparación automática' '' -NoChevron -IconBitmap (New-AppIconBitmap 'Repair' $C.Blue 22)
$btnClearKms=New-ModernActionButton 'Limpiar configuración KMS' '' -NoChevron -IconBitmap (New-AppIconBitmap 'ClearKms' $C.Blue 22)
$btnExport=New-ModernActionButton 'Exportar reporte' '' -NoChevron -IconBitmap (New-AppIconBitmap 'Export' $C.Blue 22)
$btnSettings=New-ModernActionButton 'Abrir configuración de activación' '' -NoChevron -IconBitmap (New-AppIconBitmap 'Settings' $C.Blue 22)
$toolActionButtons=@($btnRepair,$btnClearKms,$btnExport,$btnSettings)
for($i=0;$i -lt $toolActionButtons.Count;$i++){
    $toolActionButtons[$i].Dock='Fill'
    $toolActionButtons[$i].Margin=if($i -eq ($toolActionButtons.Count-1)){New-Object System.Windows.Forms.Padding(0)}else{New-Object System.Windows.Forms.Padding(0,0,0,8)}
    $toolsActionsLayout.Controls.Add($toolActionButtons[$i],0,$i)
}

# ----------------------------- PAGINA DIAGNOSTICO -----------------------------
$pageDiagnostics=New-Object System.Windows.Forms.Panel
$pageDiagnostics.Name='pageDiagnostics'; $pageDiagnostics.Dock='Fill'; $pageDiagnostics.Margin=New-Object System.Windows.Forms.Padding(0); $pageDiagnostics.BackColor=$C.Bg; $pageDiagnostics.Visible=$false
$pageHost.Controls.Add($pageDiagnostics)

$diagnosticsPageLayout=New-Object System.Windows.Forms.TableLayoutPanel
$diagnosticsPageLayout.Dock='Fill'; $diagnosticsPageLayout.Margin=New-Object System.Windows.Forms.Padding(0); $diagnosticsPageLayout.Padding=New-Object System.Windows.Forms.Padding(0)
$diagnosticsPageLayout.BackColor=$C.Bg; $diagnosticsPageLayout.ColumnCount=1; $diagnosticsPageLayout.RowCount=2
[void]$diagnosticsPageLayout.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
[void]$diagnosticsPageLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,72)))
[void]$diagnosticsPageLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
$pageDiagnostics.Controls.Add($diagnosticsPageLayout)

$diagnosticsHeader=New-Object System.Windows.Forms.TableLayoutPanel
$diagnosticsHeader.Dock='Fill'; $diagnosticsHeader.Margin=New-Object System.Windows.Forms.Padding(0); $diagnosticsHeader.BackColor=$C.Bg; $diagnosticsHeader.ColumnCount=1; $diagnosticsHeader.RowCount=2
[void]$diagnosticsHeader.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
[void]$diagnosticsHeader.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,40)))
[void]$diagnosticsHeader.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,32)))
$diagnosticsTitle=New-ModernLabel 'Diagnóstico de licenciamiento' 16 $C.Text -Bold; $diagnosticsTitle.Dock='Fill'
$diagnosticsSubtitle=New-ModernLabel 'Estado actual de la licencia de Windows.' 9.4 $C.Muted; $diagnosticsSubtitle.Dock='Fill'
$diagnosticsHeader.Controls.Add($diagnosticsTitle,0,0); $diagnosticsHeader.Controls.Add($diagnosticsSubtitle,0,1)
$diagnosticsPageLayout.Controls.Add($diagnosticsHeader,0,0)

$diagnosticsBody=New-Object System.Windows.Forms.TableLayoutPanel
$diagnosticsBody.Dock='Fill'; $diagnosticsBody.Margin=New-Object System.Windows.Forms.Padding(0); $diagnosticsBody.Padding=New-Object System.Windows.Forms.Padding(0)
$diagnosticsBody.BackColor=$C.Bg; $diagnosticsBody.ColumnCount=2; $diagnosticsBody.RowCount=1
[void]$diagnosticsBody.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,62)))
[void]$diagnosticsBody.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,38)))
[void]$diagnosticsBody.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
$diagnosticsPageLayout.Controls.Add($diagnosticsBody,0,1)

$diagnosticsOverviewCard=New-RoundedCard $C.Panel 10
$diagnosticsOverviewCard.Dock='Fill'; $diagnosticsOverviewCard.Margin=New-Object System.Windows.Forms.Padding(0,0,8,0); $diagnosticsOverviewCard.Padding=New-Object System.Windows.Forms.Padding(28,20,28,18)
$diagnosticsBody.Controls.Add($diagnosticsOverviewCard,0,0)
$diagnosticsOverviewLayout=New-Object System.Windows.Forms.TableLayoutPanel
$diagnosticsOverviewLayout.Dock='Fill'; $diagnosticsOverviewLayout.Margin=New-Object System.Windows.Forms.Padding(0); $diagnosticsOverviewLayout.BackColor=[System.Drawing.Color]::Transparent
$diagnosticsOverviewLayout.ColumnCount=1; $diagnosticsOverviewLayout.RowCount=9
[void]$diagnosticsOverviewLayout.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
foreach($height in @(42,86,1,52,52,52,52,52)){[void]$diagnosticsOverviewLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,$height)))}
[void]$diagnosticsOverviewLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
$diagnosticsOverviewCard.Controls.Add($diagnosticsOverviewLayout)
$diagnosticsOverviewHeader=New-ModernLabel 'Resumen del sistema' 12.8 $C.Muted -Bold; $diagnosticsOverviewHeader.Dock='Fill'
$diagnosticsOverviewLayout.Controls.Add($diagnosticsOverviewHeader,0,0)

$diagnosticsSummary=New-Object System.Windows.Forms.TableLayoutPanel
$diagnosticsSummary.Dock='Fill'; $diagnosticsSummary.Margin=New-Object System.Windows.Forms.Padding(0); $diagnosticsSummary.Padding=New-Object System.Windows.Forms.Padding(0,4,0,8); $diagnosticsSummary.BackColor=[System.Drawing.Color]::Transparent
$diagnosticsSummary.ColumnCount=2; $diagnosticsSummary.RowCount=1
[void]$diagnosticsSummary.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,66)))
[void]$diagnosticsSummary.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
$diagnosticsSummaryIcon=New-Object System.Windows.Forms.PictureBox
$diagnosticsSummaryIcon.Dock='Fill'; $diagnosticsSummaryIcon.Margin=New-Object System.Windows.Forms.Padding(0); $diagnosticsSummaryIcon.SizeMode=[System.Windows.Forms.PictureBoxSizeMode]::CenterImage; $diagnosticsSummaryIcon.BackColor=[System.Drawing.Color]::Transparent
$diagnosticsSummaryIcon.Image=New-AppIconBitmap 'Diagnostics' $C.Blue 36
$diagnosticsSummaryText=New-Object System.Windows.Forms.TableLayoutPanel
$diagnosticsSummaryText.Dock='Fill'; $diagnosticsSummaryText.Margin=New-Object System.Windows.Forms.Padding(0); $diagnosticsSummaryText.BackColor=[System.Drawing.Color]::Transparent; $diagnosticsSummaryText.ColumnCount=1; $diagnosticsSummaryText.RowCount=2
[void]$diagnosticsSummaryText.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
[void]$diagnosticsSummaryText.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,34)))
[void]$diagnosticsSummaryText.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
$script:lblDiagnosticsSummary=New-ModernLabel 'Estado sin verificar' 13.2 $C.Text -Bold; $script:lblDiagnosticsSummary.Dock='Fill'
$script:lblDiagnosticsSummaryDetail=New-ModernLabel 'Sin datos disponibles.' 9.2 $C.Muted; $script:lblDiagnosticsSummaryDetail.Dock='Fill'
$diagnosticsSummaryText.Controls.Add($script:lblDiagnosticsSummary,0,0); $diagnosticsSummaryText.Controls.Add($script:lblDiagnosticsSummaryDetail,0,1)
$diagnosticsSummary.Controls.Add($diagnosticsSummaryIcon,0,0); $diagnosticsSummary.Controls.Add($diagnosticsSummaryText,1,0)
$diagnosticsOverviewLayout.Controls.Add($diagnosticsSummary,0,1)
$diagnosticsDivider=New-Object System.Windows.Forms.Panel; $diagnosticsDivider.Dock='Fill'; $diagnosticsDivider.Margin=New-Object System.Windows.Forms.Padding(0); $diagnosticsDivider.BackColor=$C.Border
$diagnosticsOverviewLayout.Controls.Add($diagnosticsDivider,0,2)

function New-DiagnosticsDetailRow {
    param([string]$Name)
    $row=New-Object System.Windows.Forms.TableLayoutPanel
    $row.Dock='Fill'; $row.Margin=New-Object System.Windows.Forms.Padding(0); $row.Padding=New-Object System.Windows.Forms.Padding(0); $row.BackColor=[System.Drawing.Color]::Transparent
    $row.ColumnCount=2; $row.RowCount=1
    [void]$row.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,34)))
    [void]$row.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,66)))
    $nameLabel=New-ModernLabel $Name 9.5 $C.Muted; $nameLabel.Dock='Fill'
    $valueLabel=New-ModernLabel 'N/D' 9.7 $C.Text; $valueLabel.Dock='Fill'; $valueLabel.TextAlign=[System.Drawing.ContentAlignment]::MiddleRight
    $row.Controls.Add($nameLabel,0,0); $row.Controls.Add($valueLabel,1,0)
    return [pscustomobject]@{Panel=$row;Value=$valueLabel}
}
$diagnosticsDetailRows=@(
    [pscustomobject]@{Key='System';Name='Sistema'},
    [pscustomobject]@{Key='License';Name='Licencia'},
    [pscustomobject]@{Key='Key';Name='Clave parcial'},
    [pscustomobject]@{Key='Kms';Name='KMS'},
    [pscustomobject]@{Key='Network';Name='Conectividad'}
)
$script:diagnosticsDetailLabels=@{}
for($i=0;$i -lt $diagnosticsDetailRows.Count;$i++){
    $detailRow=New-DiagnosticsDetailRow $diagnosticsDetailRows[$i].Name
    $diagnosticsOverviewLayout.Controls.Add($detailRow.Panel,0,($i+3))
    $script:diagnosticsDetailLabels[$diagnosticsDetailRows[$i].Key]=$detailRow.Value
}

$diagnosticsAnalysisCard=New-RoundedCard $C.Panel 10
$diagnosticsAnalysisCard.Dock='Fill'; $diagnosticsAnalysisCard.Margin=New-Object System.Windows.Forms.Padding(8,0,0,0); $diagnosticsAnalysisCard.Padding=New-Object System.Windows.Forms.Padding(24,20,24,18)
$diagnosticsBody.Controls.Add($diagnosticsAnalysisCard,1,0)
$diagnosticsAnalysisLayout=New-Object System.Windows.Forms.TableLayoutPanel
$diagnosticsAnalysisLayout.Dock='Fill'; $diagnosticsAnalysisLayout.Margin=New-Object System.Windows.Forms.Padding(0); $diagnosticsAnalysisLayout.BackColor=[System.Drawing.Color]::Transparent
$diagnosticsAnalysisLayout.ColumnCount=1; $diagnosticsAnalysisLayout.RowCount=9
[void]$diagnosticsAnalysisLayout.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
foreach($height in @(42,150,38,46,46,46)){[void]$diagnosticsAnalysisLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,$height)))}
[void]$diagnosticsAnalysisLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
[void]$diagnosticsAnalysisLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,30)))
[void]$diagnosticsAnalysisLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,48)))
$diagnosticsAnalysisCard.Controls.Add($diagnosticsAnalysisLayout)
$diagnosticsAnalysisHeader=New-ModernLabel 'Estado de la licencia' 12.8 $C.Muted -Bold; $diagnosticsAnalysisHeader.Dock='Fill'
$script:lblDiagnosticsAnalysis=New-ModernLabel 'Sin datos disponibles.' 9.7 $C.Text
$script:lblDiagnosticsAnalysis.Dock='Fill'; $script:lblDiagnosticsAnalysis.AutoEllipsis=$false; $script:lblDiagnosticsAnalysis.Padding=New-Object System.Windows.Forms.Padding(0,4,0,12)
$diagnosticsServicesHeader=New-ModernLabel 'Servicios de licencia' 10.2 $C.Muted -Bold; $diagnosticsServicesHeader.Dock='Fill'
$diagnosticsAnalysisLayout.Controls.Add($diagnosticsAnalysisHeader,0,0); $diagnosticsAnalysisLayout.Controls.Add($script:lblDiagnosticsAnalysis,0,1); $diagnosticsAnalysisLayout.Controls.Add($diagnosticsServicesHeader,0,2)

function New-DiagnosticsServiceRow {
    param([string]$Name,[string]$IconName)
    $row=New-Object System.Windows.Forms.TableLayoutPanel
    $row.Dock='Fill'; $row.Margin=New-Object System.Windows.Forms.Padding(0); $row.Padding=New-Object System.Windows.Forms.Padding(0); $row.BackColor=[System.Drawing.Color]::Transparent
    $row.ColumnCount=3; $row.RowCount=1
    [void]$row.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,32)))
    [void]$row.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
    [void]$row.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,118)))
    $iconBox=New-Object System.Windows.Forms.PictureBox; $iconBox.Dock='Fill'; $iconBox.Margin=New-Object System.Windows.Forms.Padding(0); $iconBox.SizeMode=[System.Windows.Forms.PictureBoxSizeMode]::CenterImage; $iconBox.BackColor=[System.Drawing.Color]::Transparent
    $iconBox.Image=New-AppIconBitmap $IconName $C.Muted 18
    $nameLabel=New-ModernLabel $Name 9.1 $C.Text; $nameLabel.Dock='Fill'
    $stateLabel=New-ModernLabel '…' 9.1 $C.Muted -Bold -Align ([System.Drawing.ContentAlignment]::MiddleRight); $stateLabel.Dock='Fill'
    $row.Controls.Add($iconBox,0,0); $row.Controls.Add($nameLabel,1,0); $row.Controls.Add($stateLabel,2,0)
    return [pscustomobject]@{Panel=$row;State=$stateLabel}
}
$diagnosticsServiceDefinitions=@(
    [pscustomobject]@{Key='sppsvc';Name='Protección';Icon='Shield'},
    [pscustomobject]@{Key='LicenseManager';Name='Administrador';Icon='License'},
    [pscustomobject]@{Key='ClipSVC';Name='Cliente';Icon='Computer'}
)
$script:diagnosticsServiceLabels=@{}
for($i=0;$i -lt $diagnosticsServiceDefinitions.Count;$i++){
    $serviceRow=New-DiagnosticsServiceRow $diagnosticsServiceDefinitions[$i].Name $diagnosticsServiceDefinitions[$i].Icon
    $diagnosticsAnalysisLayout.Controls.Add($serviceRow.Panel,0,($i+3))
    $script:diagnosticsServiceLabels[$diagnosticsServiceDefinitions[$i].Key]=$serviceRow.State
}
$diagnosticsReadOnlyHint=New-ModernLabel 'Solo lectura' 8.2 $C.Muted; $diagnosticsReadOnlyHint.Dock='Fill'
$btnDiagnosticsRefresh=New-ModernActionButton 'Verificar de nuevo' '' -NoChevron -IconBitmap (New-AppIconBitmap 'Refresh' $C.Blue 24)
$btnDiagnosticsRefresh.Dock='Fill'; $btnDiagnosticsRefresh.Margin=New-Object System.Windows.Forms.Padding(0)
$diagnosticsAnalysisLayout.Controls.Add($diagnosticsReadOnlyHint,0,7); $diagnosticsAnalysisLayout.Controls.Add($btnDiagnosticsRefresh,0,8)
$btnDiagnosticsRefresh.Add_Click({Refresh-Dashboard})

function Update-DiagnosticsPage {
    param($Snapshot)
    if(-not $Snapshot){return}

    $kmsText=if($Snapshot.Kms.Host){"$($Snapshot.Kms.Host):$($Snapshot.Kms.Port)"}else{'No configurado'}
    $script:diagnosticsDetailLabels['System'].Text="$($Snapshot.OS.ProductName) · Build $($Snapshot.OS.Build)"
    $script:diagnosticsDetailLabels['License'].Text="$($Snapshot.Status) · $($Snapshot.Channel)"
    $script:diagnosticsDetailLabels['Key'].Text=if($Snapshot.PartialKey -and $Snapshot.PartialKey -ne 'N/D'){"*****-$($Snapshot.PartialKey)"}else{'N/D'}
    $script:diagnosticsDetailLabels['Kms'].Text=$kmsText
    $script:diagnosticsDetailLabels['Network'].Text=if($Snapshot.Internet){'Conexión disponible'}else{'Sin conexión con Microsoft'}

    $analysis=@()
    if($Snapshot.StatusCode -eq 1){
        $script:lblDiagnosticsSummary.Text='Sin problemas detectados'
        $script:lblDiagnosticsSummary.ForeColor=$C.Success
        $script:lblDiagnosticsSummaryDetail.Text='Windows está activado correctamente.'
        $analysis+='Windows está activado.'
    }elseif($Snapshot.Channel -match 'KMS' -and -not $Snapshot.Kms.Host){
        $script:lblDiagnosticsSummary.Text='Comprobar conexión KMS'
        $script:lblDiagnosticsSummary.ForeColor=$C.Warning
        $script:lblDiagnosticsSummaryDetail.Text='Canal KMS sin servidor configurado.'
        $analysis+='Windows usa un canal KMS y no hay un servidor configurado.'
        $analysis+='Comprueba la red, VPN o DNS de la organización.'
    }else{
        $script:lblDiagnosticsSummary.Text='Windows no está activado'
        $script:lblDiagnosticsSummary.ForeColor=$C.Warning
        $script:lblDiagnosticsSummaryDetail.Text='La licencia actual no está activa.'
        $analysis+='Comprueba que la clave corresponda a esta edición de Windows.'
    }
    if(-not $Snapshot.Internet){$analysis+='Sin respuesta de Microsoft. Comprueba la conexión de red.'}

    $servicesOk=$true
    foreach($definition in $diagnosticsServiceDefinitions){
        $state=$Snapshot.Services[$definition.Key]
        $label=$script:diagnosticsServiceLabels[$definition.Key]
        if(-not $state.Exists){
            $label.Text='N/D'; $label.ForeColor=$C.Muted
        }elseif($state.Status -eq 'Running' -or ($definition.Key -eq 'ClipSVC' -and $state.StartType -ne 'Disabled')){
            $label.Text='●  Correcto'; $label.ForeColor=$C.Success
        }else{
            $servicesOk=$false; $label.Text='●  Revisar'; $label.ForeColor=$C.Warning
        }
    }
    if(-not $servicesOk){$analysis+='Uno o más servicios de licencia requieren revisión.'}
    if($analysis.Count -eq 1 -and $Snapshot.StatusCode -eq 1 -and $Snapshot.Internet){$analysis+='Los servicios de licencia funcionan correctamente.'}
    $script:lblDiagnosticsAnalysis.Text=$analysis -join "`r`n`r`n"
}

# ----------------------------- PAGINA ACERCA DE -----------------------------
$pageAbout=New-Object System.Windows.Forms.Panel
$pageAbout.Name='pageAbout'; $pageAbout.Dock='Fill'; $pageAbout.Margin=New-Object System.Windows.Forms.Padding(0); $pageAbout.BackColor=$C.Bg; $pageAbout.Visible=$false
$pageHost.Controls.Add($pageAbout)

$aboutPageLayout=New-Object System.Windows.Forms.TableLayoutPanel
$aboutPageLayout.Dock='Fill'; $aboutPageLayout.Margin=New-Object System.Windows.Forms.Padding(0); $aboutPageLayout.Padding=New-Object System.Windows.Forms.Padding(0)
$aboutPageLayout.BackColor=$C.Bg; $aboutPageLayout.ColumnCount=2; $aboutPageLayout.RowCount=2
[void]$aboutPageLayout.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,72)))
[void]$aboutPageLayout.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,28)))
[void]$aboutPageLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,72)))
[void]$aboutPageLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
$pageAbout.Controls.Add($aboutPageLayout)

$aboutHeader=New-Object System.Windows.Forms.TableLayoutPanel
$aboutHeader.Dock='Fill'; $aboutHeader.Margin=New-Object System.Windows.Forms.Padding(0); $aboutHeader.BackColor=$C.Bg; $aboutHeader.ColumnCount=1; $aboutHeader.RowCount=2
[void]$aboutHeader.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
[void]$aboutHeader.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,40)))
[void]$aboutHeader.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,32)))
$aboutTitle=New-ModernLabel 'Acerca de GenLicenseX' 16 $C.Text -Bold; $aboutTitle.Dock='Fill'
$aboutSubtitle=New-ModernLabel '' 9.4 $C.Muted; $aboutSubtitle.Dock='Fill'
$aboutHeader.Controls.Add($aboutTitle,0,0); $aboutHeader.Controls.Add($aboutSubtitle,0,1)
$aboutPageLayout.Controls.Add($aboutHeader,0,0); $aboutPageLayout.SetColumnSpan($aboutHeader,2)

$aboutBody=New-Object System.Windows.Forms.Panel
$aboutBody.Dock='Fill'; $aboutBody.Margin=New-Object System.Windows.Forms.Padding(0,0,18,0); $aboutBody.BackColor=$C.Bg
$aboutPageLayout.Controls.Add($aboutBody,0,1)
$aboutCard=New-RoundedCard $C.Panel 10
$aboutCard.Dock='Top'; $aboutCard.Height=396; $aboutCard.Padding=New-Object System.Windows.Forms.Padding(28,24,28,24)
$aboutBody.Controls.Add($aboutCard)
$aboutCardLayout=New-Object System.Windows.Forms.TableLayoutPanel
$aboutCardLayout.Dock='Fill'; $aboutCardLayout.Margin=New-Object System.Windows.Forms.Padding(0); $aboutCardLayout.BackColor=[System.Drawing.Color]::Transparent
$aboutCardLayout.ColumnCount=2; $aboutCardLayout.RowCount=7
[void]$aboutCardLayout.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,116)))
[void]$aboutCardLayout.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
foreach($height in @(44,30,64,38,52,52)){[void]$aboutCardLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Absolute,$height)))}
[void]$aboutCardLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
$aboutCard.Controls.Add($aboutCardLayout)

$aboutLogo=New-Object System.Windows.Forms.PictureBox
$aboutLogo.Dock='Top'; $aboutLogo.Height=100; $aboutLogo.Margin=New-Object System.Windows.Forms.Padding(0,0,24,0); $aboutLogo.SizeMode=[System.Windows.Forms.PictureBoxSizeMode]::Zoom
$aboutLogo.BackColor=[System.Drawing.Color]::Transparent
if($logoBox.Image){$aboutLogo.Image=$logoBox.Image.Clone()}
$aboutCardLayout.Controls.Add($aboutLogo,0,0); $aboutCardLayout.SetRowSpan($aboutLogo,3)
$aboutName=New-ModernLabel 'GenLicenseX' 17 $C.Text -Bold; $aboutName.Dock='Fill'
$aboutVersion=New-ModernLabel "Versión $($script:AppVersion)" 9.5 $C.Blue; $aboutVersion.Dock='Fill'
$aboutDescription=New-ModernLabel 'Herramienta de administración y diagnóstico de licencias de Windows.' 10 $C.Muted; $aboutDescription.Dock='Fill'
$aboutAuthor=New-ModernLabel "Desarrollador  ·  $($script:Author)" 9.5 $C.Text -Bold; $aboutAuthor.Dock='Fill'
$aboutCardLayout.Controls.Add($aboutName,1,0)
$aboutCardLayout.Controls.Add($aboutVersion,1,1)
$aboutCardLayout.Controls.Add($aboutDescription,1,2)
$aboutCardLayout.Controls.Add($aboutAuthor,1,3)

$aboutYouTube=New-ModernActionButton 'YouTube  ·  @GeniousMods' '' -NoChevron -IconBitmap (New-AppIconBitmap 'YouTube' $C.Blue 22)
$aboutGitHub=New-ModernActionButton 'GitHub  ·  GensOsOfc' '' -NoChevron -IconBitmap (New-AppIconBitmap 'GitHub' $C.Blue 22)
$aboutYouTube.Dock='Fill'; $aboutYouTube.Margin=New-Object System.Windows.Forms.Padding(0,4,0,4)
$aboutGitHub.Dock='Fill'; $aboutGitHub.Margin=New-Object System.Windows.Forms.Padding(0,4,0,4)
$aboutYouTube.Add_Click({try{Start-Process $script:YouTube}catch{Show-ErrorBox $_.Exception.Message}})
$aboutGitHub.Add_Click({try{Start-Process $script:GitHub}catch{Show-ErrorBox $_.Exception.Message}})
$aboutCardLayout.Controls.Add($aboutYouTube,1,4)
$aboutCardLayout.Controls.Add($aboutGitHub,1,5)
$aboutMadeBy=New-ModernLabel 'Hecho por GnDev ♥' 8.7 $C.Muted2 -Align ([System.Drawing.ContentAlignment]::BottomRight)
$aboutMadeBy.Dock='Fill'; $aboutMadeBy.Padding=New-Object System.Windows.Forms.Padding(0,8,2,0)
$aboutCardLayout.Controls.Add($aboutMadeBy,1,6)

function Show-Page {
    param([System.Windows.Forms.Control]$Page)
    $pageHost.SuspendLayout()
    try{
        foreach($candidate in @($pageHome,$pageDiagnostics,$pageTools,$pageAbout)){$candidate.Visible=($candidate -eq $Page)}
        $Page.BringToFront()
    }
    finally{$pageHost.ResumeLayout($true)}
}
Show-Page $pageHome

# ----------------------------- FOOTER -----------------------------
$footer=New-Object System.Windows.Forms.Panel
$footer.Dock='Fill'; $footer.Margin=New-Object System.Windows.Forms.Padding(0); $footer.BackColor=$C.Header
$content.Controls.Add($footer,0,1)
$footerBorder=New-Object System.Windows.Forms.Panel
$footerBorder.Dock='Top'; $footerBorder.Height=1; $footerBorder.BackColor=$C.Border; $footer.Controls.Add($footerBorder)
$footerLayout=New-Object System.Windows.Forms.TableLayoutPanel
$footerLayout.Dock='Fill'; $footerLayout.Margin=New-Object System.Windows.Forms.Padding(0); $footerLayout.Padding=New-Object System.Windows.Forms.Padding(24,0,20,0); $footerLayout.BackColor=[System.Drawing.Color]::Transparent
$footerLayout.ColumnCount=1; $footerLayout.RowCount=1
[void]$footerLayout.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
[void]$footerLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle -ArgumentList ([System.Windows.Forms.SizeType]::Percent,100)))
$footer.Controls.Add($footerLayout)
$script:lblBottomStatus=New-ModernLabel '' 8.5 $C.Muted; $script:lblBottomStatus.Dock='Fill'
$footerBrand=New-ModernLabel "v$($script:AppVersion)" 8.1 $C.Muted2 -Align ([System.Drawing.ContentAlignment]::MiddleRight); $footerBrand.Dock='Fill'
$footerLayout.Controls.Add($footerBrand,0,0)

$script:DashboardRefreshProcess = $null
$script:DashboardRefreshTimer = $null
$script:DashboardSnapshotPath = $null
$script:DashboardErrorPath = $null

function Update-DashboardFromSnapshot {
    param($Snapshot)
    Stop-DiagnosticLoadingAnimation
    $script:LastResult=$Snapshot
    $lblOs.Text="$($Snapshot.OS.ProductName)"
    $lblBuild.Text="$($Snapshot.OS.DisplayVersion)   •   Build $($Snapshot.OS.Build)   •   $($Snapshot.OS.Architecture)"
    if($Snapshot.StatusCode -eq 1){
        $lblStatus.Text="✓  $($Snapshot.Status)"; $lblStatus.ForeColor=$C.Success
        $statusBadge.BackColor=[System.Drawing.Color]::FromArgb(18,50,34)
        $statusBadge.BorderColor=[System.Drawing.Color]::FromArgb(45,116,73)
    }elseif($Snapshot.StatusCode -in @(2,3,4,5,6)){
        $lblStatus.Text="!  $($Snapshot.Status)"; $lblStatus.ForeColor=$C.Warning
        $statusBadge.BackColor=[System.Drawing.Color]::FromArgb(50,39,19)
        $statusBadge.BorderColor=[System.Drawing.Color]::FromArgb(116,88,38)
    }else{
        $lblStatus.Text="×  $($Snapshot.Status)"; $lblStatus.ForeColor=$C.Danger
        $statusBadge.BackColor=[System.Drawing.Color]::FromArgb(51,25,28)
        $statusBadge.BorderColor=[System.Drawing.Color]::FromArgb(119,48,55)
    }
    $statusBadge.Invalidate()
    $lblEdition.Text=if($Snapshot.OS.EditionID){[string]$Snapshot.OS.EditionID}else{'N/D'}
    $lblChannel.Text=$Snapshot.Channel
    $lblActivation.Text=if($Snapshot.PSObject.Properties['Activation'] -and $Snapshot.Activation){[string]$Snapshot.Activation}else{[string]$Snapshot.Status}
    $keyType=switch -Regex ([string]$Snapshot.Channel){
        'OEM' {'OEM';break}
        'Retail' {'Retail';break}
        'GVLK|Volume|KMS|Generic' {'Generic';break}
        default {if($Snapshot.Channel -and $Snapshot.Channel -ne 'N/D'){[string]$Snapshot.Channel}else{'N/D'}}
    }
    $lblKey.Text=if($Snapshot.PartialKey -and $Snapshot.PartialKey -ne 'N/D'){"*****-$($Snapshot.PartialKey)  ·  $keyType"}else{'N/D'}
    $lblKms.Text=if($Snapshot.Kms.Host){"$($Snapshot.Kms.Host):$($Snapshot.Kms.Port)"}else{'No configurado'}

    $map=@{
        'Software Protection'=$Snapshot.Services['sppsvc']
        'License Manager'=$Snapshot.Services['LicenseManager']
    }
    foreach($k in $map.Keys){
        $state=$map[$k]; $lbl=$diagLabels[$k]
        if(-not $state.Exists){
            $lbl.Text='No disponible'; $lbl.ForeColor=$C.Muted
            Set-DiagnosticIndicator $k 'Neutral'
            $script:DiagnosticToolTip.SetToolTip($lbl,'Este servicio no está disponible en esta edición de Windows.')
        }elseif($state.Status -eq 'Running'){
            $lbl.Text='Correcto'; $lbl.ForeColor=$C.Success
            Set-DiagnosticIndicator $k 'Success'
            $script:DiagnosticToolTip.SetToolTip($lbl,"Servicio en ejecución · inicio $($state.StartType).")
        }else{
            $lbl.Text=[string]$state.Status; $lbl.ForeColor=$C.Warning
            Set-DiagnosticIndicator $k 'Warning'
            $script:DiagnosticToolTip.SetToolTip($lbl,"El servicio no está activo · inicio $($state.StartType).")
        }
    }
    $combinedKey='Conectividad de activacion'
    $combined=$diagLabels[$combinedKey]
    $clientService=$Snapshot.Services['ClipSVC']
    if(-not $clientService.Exists){
        $combined.Text='No disponible'; $combined.ForeColor=$C.Muted
        Set-DiagnosticIndicator $combinedKey 'Neutral'
        $script:DiagnosticToolTip.SetToolTip($combined,'Client License Service no está disponible en esta edición de Windows.')
    }elseif($clientService.StartType -eq 'Disabled'){
        $combined.Text='Deshabilitado'; $combined.ForeColor=$C.Warning
        Set-DiagnosticIndicator $combinedKey 'Warning'
        $script:DiagnosticToolTip.SetToolTip($combined,'Client License Service está deshabilitado.')
    }elseif(-not $Snapshot.Internet){
        $combined.Text='Sin conexión'; $combined.ForeColor=$C.Warning
        Set-DiagnosticIndicator $combinedKey 'Warning'
        $script:DiagnosticToolTip.SetToolTip($combined,'El servicio está disponible, pero Microsoft no respondió. Revisa la conexión, proxy o firewall.')
    }else{
        $combined.Text='En linea'; $combined.ForeColor=$C.Success
        Set-DiagnosticIndicator $combinedKey 'Success'
        $script:DiagnosticToolTip.SetToolTip($combined,'El servicio de licencia está disponible y hay conectividad para la activación en línea.')
    }
    $checkedAt=try{[datetime]$Snapshot.Time}catch{Get-Date}
    $lblLastCheck.Text="Última verificación: $($checkedAt.ToString('dd/MM/yyyy HH:mm:ss'))"
    Start-DiagnosticStatusReveal
    Update-DiagnosticsPage $Snapshot
    Set-ActionFeedback 'Verificación completada.' $C.Success
}

function Set-DashboardCheckError {
    param([string]$Detail)
    Stop-DiagnosticLoadingAnimation
    foreach($definition in $diagItems){
        $label=$diagLabels[$definition.Key]
        $label.Text='No comprobado'; $label.ForeColor=$C.Danger
        Set-DiagnosticIndicator $definition.Key 'Error'
        if($script:DiagnosticToolTip){$script:DiagnosticToolTip.SetToolTip($label,$Detail)}
    }
    $lblLastCheck.Text="Última verificación: error · $(Get-Date -Format 'HH:mm:ss')"
    Start-DiagnosticStatusReveal
}

function Clear-DashboardRefreshWorker {
    param([switch]$Terminate)
    if($script:DashboardRefreshTimer){
        try{$script:DashboardRefreshTimer.Stop()}catch{}
        try{$script:DashboardRefreshTimer.Dispose()}catch{}
    }
    if($script:DashboardRefreshProcess){
        if($Terminate -and -not $script:DashboardRefreshProcess.HasExited){
            try{$script:DashboardRefreshProcess.Kill()}catch{}
        }
        try{$script:DashboardRefreshProcess.Dispose()}catch{}
    }
    foreach($temporaryPath in @($script:DashboardSnapshotPath,$script:DashboardErrorPath)){
        if($temporaryPath -and (Test-Path -LiteralPath $temporaryPath)){
            try{Remove-Item -LiteralPath $temporaryPath -Force}catch{}
        }
    }
    $script:DashboardRefreshTimer=$null
    $script:DashboardRefreshProcess=$null
    $script:DashboardSnapshotPath=$null
    $script:DashboardErrorPath=$null
}

function Refresh-Dashboard {
    if($script:DashboardRefreshProcess){
        Set-StatusMessage 'Verificación en curso.' $C.Accent
        return
    }

    Set-ActionFeedback 'Comprobando el estado del sistema…' $C.Blue
    Set-DashboardChecksLoading
    Set-RefreshButtonsBusy $true
    $uniqueId=[Guid]::NewGuid().ToString('N')
    $script:DashboardSnapshotPath=Join-Path ([IO.Path]::GetTempPath()) "GenLicenseX_$($PID)_$uniqueId.clixml"
    $script:DashboardErrorPath="$($script:DashboardSnapshotPath).err"
    $enginePath=if([Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess){
        # Sysnative permite que una UI x86 consulte el proveedor de licencias
        # de 64 bits y obtenga el mismo resultado que la ejecucion normal.
        Join-Path $env:SystemRoot 'Sysnative\WindowsPowerShell\v1.0\powershell.exe'
    }else{
        Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    }
    $arguments=@(
        '-NoProfile','-STA','-ExecutionPolicy','Bypass','-File',('"{0}"' -f $PSCommandPath),
        '-SnapshotOnly','-SnapshotOutputPath',('"{0}"' -f $script:DashboardSnapshotPath)
    )

    try{
        $script:DashboardRefreshProcess=Start-Process -FilePath $enginePath -ArgumentList $arguments -WindowStyle Hidden -RedirectStandardError $script:DashboardErrorPath -PassThru
        $script:DashboardRefreshTimer=New-Object System.Windows.Forms.Timer
        $script:DashboardRefreshTimer.Interval=125
        $script:DashboardRefreshTimer.Add_Tick({
            if(-not $script:DashboardRefreshProcess -or -not $script:DashboardRefreshProcess.HasExited){return}
            $script:DashboardRefreshTimer.Stop()
            try{
                [void]$script:DashboardRefreshProcess.WaitForExit()
                $script:DashboardRefreshProcess.Refresh()
                $exitCode=$script:DashboardRefreshProcess.ExitCode
                if($null -ne $exitCode -and [int]$exitCode -ne 0){
                    $details=if(Test-Path -LiteralPath $script:DashboardErrorPath){Get-Content -LiteralPath $script:DashboardErrorPath -Raw}else{'Sin detalle adicional.'}
                    throw "La consulta terminó con código $exitCode. $details"
                }
                if(-not (Test-Path -LiteralPath $script:DashboardSnapshotPath)){
                    throw 'La consulta no generó un resultado.'
                }
                $snapshot=Import-Clixml -LiteralPath $script:DashboardSnapshotPath
                Update-DashboardFromSnapshot $snapshot
            }
            catch{
                Set-DashboardCheckError $_.Exception.Message
                Set-ActionFeedback 'Error de verificación. Consulta los indicadores.' $C.Danger
            }
            finally{
                Set-RefreshButtonsBusy $false
                Clear-DashboardRefreshWorker
            }
        })
        $script:DashboardRefreshTimer.Start()
    }
    catch{
        Set-RefreshButtonsBusy $false
        Clear-DashboardRefreshWorker -Terminate
        Set-DashboardCheckError $_.Exception.Message
        Set-ActionFeedback 'No se pudo iniciar la verificación.' $C.Danger
    }
}

# Eventos de acciones
$btnRefresh.Add_Click({Refresh-Dashboard})
$btnCopyInfo.Add_Click({Copy-DiagnosticInformation})
$btnGeneric.Add_Click({
    Set-OperationButtonBusy $btnGeneric $true 'Procesando…'
    try{
        if(Invoke-DetectedGenericKey){Set-ActionFeedback 'Clave y configuración revisadas correctamente.' $C.Success}
    }catch{
        Set-ActionFeedback 'No se pudo completar la operación.' $C.Danger
        Show-ErrorBox $_.Exception.Message
    }finally{Set-OperationButtonBusy $btnGeneric $false}
})
$btnManual.Add_Click({
    Set-OperationButtonBusy $btnManual $true 'Abriendo…'
    try{
        if((Show-InstallKeyDialog)-eq'refresh'){
            Set-ActionFeedback 'Clave instalada; actualizando el estado…' $C.Success
            Refresh-Dashboard
        }
    }finally{Set-OperationButtonBusy $btnManual $false}
})
$btnClearKms.Add_Click({
    Set-OperationButtonBusy $btnClearKms $true 'Limpiando…'
    try{if(Invoke-ClearKmsConfiguration){Set-ActionFeedback 'Configuración KMS limpiada.' $C.Success}}
    catch{Set-ActionFeedback 'No se pudo limpiar la configuración KMS.' $C.Danger; Show-ErrorBox $_.Exception.Message}
    finally{Set-OperationButtonBusy $btnClearKms $false}
})
$btnRepair.Add_Click({
    Set-OperationButtonBusy $btnRepair $true 'Reparando…'
    try{if(Invoke-BasicRepair){Set-ActionFeedback 'Reparación completada.' $C.Success}}
    catch{Set-ActionFeedback 'No se pudo completar la reparación.' $C.Danger; Show-ErrorBox $_.Exception.Message}
    finally{Set-OperationButtonBusy $btnRepair $false}
})
$btnSettings.Add_Click({try{Start-Process 'ms-settings:activation'; Set-ActionFeedback 'Configuración de activación abierta.' $C.Success}catch{Set-ActionFeedback 'No se pudo abrir Configuración.' $C.Danger; Show-ErrorBox $_.Exception.Message}})
$btnExport.Add_Click({
    Set-OperationButtonBusy $btnExport $true 'Exportando…'
    try{Export-GenLicenseReport}finally{Set-OperationButtonBusy $btnExport $false}
})

$btnActivate.Add_Click({
    if(-not(Test-IsAdmin)){Show-Warn 'Reabre GenLicenseX como administrador para activar Windows.';return}
    if(-not(Confirm-Action 'Windows intentara activarse usando la licencia y configuracion actuales. ¿Continuar?')){return}
    Set-OperationButtonBusy $btnActivate $true 'Activando…'
    try{
        Set-ActionFeedback 'Intentando activar Windows…' $C.Blue
        $r=Invoke-Slmgr -Arguments @('/ato') -RequireAdmin
        $msg=$r.Output; $hint=Get-CommonErrorHint $msg
        if($hint){$msg+="`r`n`r`n$hint"}
        if($r.ExitCode -eq 0){Set-ActionFeedback 'Activación completada.' $C.Success; Show-Info $msg 'Resultado de activacion'}else{Set-ActionFeedback 'Windows no pudo activarse.' $C.Danger; Show-ErrorBox $msg 'Resultado de activacion'}
        Refresh-Dashboard
    }catch{Set-ActionFeedback 'Windows no pudo activarse.' $C.Danger; Show-ErrorBox $_.Exception.Message}
    finally{Set-OperationButtonBusy $btnActivate $false}
})

# Navegacion lateral
function Set-NavigationButtonIcon {
    param([System.Windows.Forms.Button]$Button,[System.Drawing.Color]$Color)
    $metadata=$Button.Tag
    if(-not $metadata -or -not $metadata.PSObject.Properties['Kind'] -or $metadata.Kind -eq 'None'){return}
    $newImage=if($metadata.Kind -eq 'Named'){
        New-AppIconBitmap ([string]$metadata.Value) $Color ([int]$metadata.Size)
    }else{
        New-NavigationGlyphBitmap ([string]$metadata.Value) $Color ([int]$metadata.Size) ([int]$metadata.YOffset)
    }
    $previousImage=$Button.Image
    $Button.Image=$newImage
    if($previousImage){$previousImage.Dispose()}
}

function Set-PrimaryNavigationSelection {
    param([System.Windows.Forms.Button]$SelectedButton)
    foreach($button in $navButtons){
        $isSelected=($button -eq $SelectedButton)
        $button.BackColor=if($isSelected){$C.AccentSoft}else{$C.Sidebar}
        $button.ForeColor=if($isSelected){$C.Text}else{$C.Muted}
        $button.FlatAppearance.MouseOverBackColor=if($isSelected){[System.Drawing.Color]::FromArgb(33,50,76)}else{[System.Drawing.Color]::FromArgb(23,29,39)}
        Set-NavigationButtonIcon $button $(if($isSelected){$C.Blue}else{$C.Muted})
    }
    $activeBar.Top=$SelectedButton.Top
    $activeBar.Height=$SelectedButton.Height
    $activeBar.Visible=$true
    $activeBar.BringToFront()
}

function Set-SecondaryNavigationSelection {
    param([System.Windows.Forms.Button]$SelectedButton)
    foreach($button in $secondaryNavButtons){
        $isSelected=($button -eq $SelectedButton)
        $button.BackColor=if($isSelected){$C.AccentSoft}else{$C.Sidebar}
        $button.ForeColor=if($isSelected){$C.Text}else{$C.Muted}
        $button.FlatAppearance.MouseOverBackColor=if($isSelected){[System.Drawing.Color]::FromArgb(33,50,76)}else{[System.Drawing.Color]::FromArgb(23,29,39)}
        Set-NavigationButtonIcon $button $(if($isSelected){$C.Blue}else{$C.Muted})
    }
}

function Set-MoreNavigationExpanded {
    param([bool]$Expanded)
    $script:MoreNavigationExpanded=$Expanded
    $navTable.SuspendLayout()
    try{
        $moreNavigationPanel.Visible=$Expanded
        $moreNavigationRow.Height=if($Expanded){132}else{0}
    }
    finally{$navTable.ResumeLayout($true)}
}

$navDashboard.Add_Click({Set-MoreNavigationExpanded $false; Set-SecondaryNavigationSelection $null; Set-PrimaryNavigationSelection $navDashboard; Show-Page $pageHome; Set-StatusMessage '' $C.Muted})
$navMore.Add_Click({
    Set-PrimaryNavigationSelection $navMore
    Set-MoreNavigationExpanded (-not $script:MoreNavigationExpanded)
})
$navDiag.Add_Click({Set-PrimaryNavigationSelection $navMore; Set-SecondaryNavigationSelection $navDiag; Show-Diagnostics $script:LastResult})
$navTools.Add_Click({Set-PrimaryNavigationSelection $navMore; Set-SecondaryNavigationSelection $navTools; Show-Page $pageTools})
$navReports.Add_Click({Set-PrimaryNavigationSelection $navMore; Set-SecondaryNavigationSelection $navReports; Export-GenLicenseReport})
$navAbout.Add_Click({Set-MoreNavigationExpanded $false; Set-SecondaryNavigationSelection $null; Set-PrimaryNavigationSelection $navAbout; Show-Page $pageAbout})

function Set-HeroResponsiveLayout {
    param([bool]$Compact)
    if($script:HeroCompactLayout -eq $Compact){return}
    $heroText.SuspendLayout(); $titleStatusRow.SuspendLayout()
    try{
        if($Compact){
            $titleStatusRow.Controls.Remove($statusBadge)
            $heroText.Controls.Remove($lblBuild)
            $titleStatusRow.ColumnStyles[1].Width=0
            $heroText.RowStyles[0].SizeType=[System.Windows.Forms.SizeType]::Absolute; $heroText.RowStyles[0].Height=28
            $heroText.RowStyles[1].SizeType=[System.Windows.Forms.SizeType]::Absolute; $heroText.RowStyles[1].Height=24
            $heroText.RowStyles[2].SizeType=[System.Windows.Forms.SizeType]::Percent; $heroText.RowStyles[2].Height=100
            $statusBadge.Dock='Left'; $statusBadge.Width=174; $statusBadge.Margin=New-Object System.Windows.Forms.Padding(0,1,6,1)
            $heroText.Controls.Add($statusBadge,0,1)
            $heroText.Controls.Add($lblBuild,0,2)
        }else{
            $heroText.Controls.Remove($statusBadge)
            $heroText.Controls.Remove($lblBuild)
            $titleStatusRow.ColumnStyles[1].Width=182
            $heroText.RowStyles[0].SizeType=[System.Windows.Forms.SizeType]::Absolute; $heroText.RowStyles[0].Height=42
            $heroText.RowStyles[1].SizeType=[System.Windows.Forms.SizeType]::Percent; $heroText.RowStyles[1].Height=100
            $heroText.RowStyles[2].SizeType=[System.Windows.Forms.SizeType]::Absolute; $heroText.RowStyles[2].Height=0
            $statusBadge.Dock='Fill'; $statusBadge.Margin=New-Object System.Windows.Forms.Padding(10,7,6,7)
            $titleStatusRow.Controls.Add($statusBadge,1,0)
            $heroText.Controls.Add($lblBuild,0,1)
        }
        $script:HeroCompactLayout=$Compact
    }
    finally{$titleStatusRow.ResumeLayout($true);$heroText.ResumeLayout($true)}
}

# Mantiene la composición utilizable al restaurar o reducir la ventana y escala
# las medidas de manera proporcional en 100 %, 125 % y 150 % de DPI.
function Update-ResponsiveLayout {
    $dpi=96
    if($script:MainForm.PSObject.Properties['DeviceDpi']){$dpi=[Math]::Max(96,[int]$script:MainForm.DeviceDpi)}
    $scale=$dpi/96.0
    $compact=($script:MainForm.ClientSize.Width -lt [int](1200*$scale))
    $short=($script:MainForm.ClientSize.Height -lt [int](800*$scale))
    $scaled={param([int]$value) [int][Math]::Round($value*$scale)}

    Set-HeroResponsiveLayout $compact
    $bodyLayout.ColumnStyles[0].Width=&$scaled $(if($compact){196}else{232})
    if($compact){
        $content.Padding=New-Object System.Windows.Forms.Padding((&$scaled 14),(&$scaled 12),(&$scaled 14),0)
        $configWrap.Margin=New-Object System.Windows.Forms.Padding((&$scaled 16),0,(&$scaled 16),0)
        $grid.ColumnStyles[0].Width=58; $grid.ColumnStyles[1].Width=42
        $cardStatus.Margin=New-Object System.Windows.Forms.Padding(0,0,(&$scaled 4),(&$scaled 3))
        $cardStatus.Padding=New-Object System.Windows.Forms.Padding((&$scaled 15),(&$scaled 10),(&$scaled 15),(&$scaled 8))
        $cardDiag.Margin=New-Object System.Windows.Forms.Padding(0,(&$scaled 3),0,0)
        $cardDiag.Padding=New-Object System.Windows.Forms.Padding((&$scaled 15),(&$scaled 9),(&$scaled 15),(&$scaled 7))
        $cardActions.Margin=New-Object System.Windows.Forms.Padding((&$scaled 4),0,0,(&$scaled 3))
        $cardActions.Padding=New-Object System.Windows.Forms.Padding((&$scaled 15),(&$scaled 10),(&$scaled 15),(&$scaled 8))
    }else{
        $content.Padding=New-Object System.Windows.Forms.Padding((&$scaled 18),(&$scaled 14),(&$scaled 18),0)
        $configWrap.Margin=New-Object System.Windows.Forms.Padding((&$scaled 28),0,(&$scaled 28),0)
        $grid.ColumnStyles[0].Width=58; $grid.ColumnStyles[1].Width=42
        $cardStatus.Margin=New-Object System.Windows.Forms.Padding(0,0,(&$scaled 5),(&$scaled 3))
        $cardStatus.Padding=New-Object System.Windows.Forms.Padding((&$scaled 20),(&$scaled 12),(&$scaled 20),(&$scaled 10))
        $cardDiag.Margin=New-Object System.Windows.Forms.Padding(0,(&$scaled 3),0,0)
        $cardDiag.Padding=New-Object System.Windows.Forms.Padding((&$scaled 20),(&$scaled 10),(&$scaled 20),(&$scaled 8))
        $cardActions.Margin=New-Object System.Windows.Forms.Padding((&$scaled 5),0,0,(&$scaled 3))
        $cardActions.Padding=New-Object System.Windows.Forms.Padding((&$scaled 20),(&$scaled 12),(&$scaled 20),(&$scaled 10))
    }

    $grid.RowStyles[0].Height=if($short){48}else{42}
    $grid.RowStyles[1].Height=if($short){52}else{58}
    $content.RowStyles[1].Height=&$scaled 28
    $diagLayout.RowStyles[0].Height=&$scaled 32
    for($rowIndex=1;$rowIndex -le 3;$rowIndex++){
        $diagLayout.RowStyles[$rowIndex].Height=&$scaled $(if($short){42}else{48})
    }
    $diagLayout.RowStyles[5].Height=&$scaled 38
}

$script:MainForm.Add_KeyDown({
    param($sender,$e)
    if($e.KeyCode -eq [System.Windows.Forms.Keys]::F5){Refresh-Dashboard}
    elseif($e.KeyCode -eq [System.Windows.Forms.Keys]::Escape -and $script:MainWindowIsMaximized){Set-MainWindowMaximizedState $false}
})
$script:MainForm.Add_Resize({Update-ResponsiveLayout})
$script:MainForm.Add_Shown({Refresh-Dashboard})
$script:MainForm.Add_FormClosed({
    Clear-DashboardRefreshWorker -Terminate
    Stop-DiagnosticStatusReveal
    Stop-DiagnosticLoadingAnimation
    foreach($indicator in $diagIndicators.Values){try{if($indicator.Image){$indicator.Image.Dispose()}}catch{}}
    try{if($aboutLogo.Image){$aboutLogo.Image.Dispose()}}catch{}
    try{if($logoBox.Image){$logoBox.Image.Dispose()}}catch{}
    try{if($script:MainForm.Icon){$script:MainForm.Icon.Dispose()}}catch{}
})

Update-ResponsiveLayout
[void][System.Windows.Forms.Application]::Run($script:MainForm)
