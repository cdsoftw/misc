#Requires -Version 7.0
<#
.SYNOPSIS
    Idempotent Wi-Fi provisioning script for a 1st-gen Chromecast (2013) via its local setup API.
.DESCRIPTION
    Connects to the Chromecast's local /setup/eureka_info endpoint, checks if it is already
    connected to the target SSID, fetches its PKCS#1 RSA public key dynamically, encrypts
    the Wi-Fi password, posts to /setup/connect_wifi, and only calls /setup/save_wifi on HTTP 200.
.EXAMPLE
    .\Connect-ChromecastGen1.ps1 -Ssid "MyWiFi"
.EXAMPLE
    .\Connect-ChromecastGen1.ps1 -Ssid "MyWiFi" -KeepHotspotUntilConnected -WpaAuth 7 -WpaCipher 4
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$Ssid,

    [SecureString]$Password,

    [string]$TargetIp = "192.168.255.249",

    [ValidateSet(8008, 8443)]
    [int]$Port = 8443,

    [int]$WpaAuth = 7,

    [int]$WpaCipher = 4,

    [switch]$KeepHotspotUntilConnected,

    [switch]$Force
)

$ErrorActionPreference = "Stop"

$scheme  = if ($Port -eq 8443) { "https" } else { "http" }
$baseUrl = "${scheme}://${TargetIp}:${Port}"

$curlBaseArgs = @("-sS", "-H", "User-Agent:")
if ($scheme -eq "https") {
    $curlBaseArgs += @("-k", "--tlsv1.2", "--tls-max", "1.2")
}

# 1. Pre-flight check: fetch eureka_info
Write-Host "1. Querying $baseUrl/setup/eureka_info..." -ForegroundColor Cyan
$eurekaArgs = $curlBaseArgs + @("$baseUrl/setup/eureka_info")
$eurekaRaw  = & curl.exe @eurekaArgs
if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($eurekaRaw)) {
    throw "Failed to reach $baseUrl/setup/eureka_info (curl exit code: $LASTEXITCODE)."
}

$eureka = $eurekaRaw | ConvertFrom-Json

# Idempotency check
if (-not $Force -and $eureka.wifi.connected -eq $true -and $eureka.wifi.ssid -eq $Ssid) {
    Write-Host "Already connected to '$Ssid'. Nothing to do (use -Force to re-apply)." -ForegroundColor Green
    exit 0
}

$pubKeyB64 = $eureka.public_key
if ([string]::IsNullOrWhiteSpace($pubKeyB64)) {
    throw "Device response did not include a public_key field."
}

# 2. Read and encrypt password
if (-not $Password) {
    $Password = Read-Host -Prompt "Enter Wi-Fi password for '$Ssid'" -AsSecureString
}

$bstr = [IntPtr]::Zero
$plainPassword = $null
$rsa = [System.Security.Cryptography.RSA]::Create()
try {
    $bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($Password)
    $plainPassword = [System.Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)

    $der = [Convert]::FromBase64String($pubKeyB64)
    $bytesRead = 0
    $rsa.ImportRSAPublicKey($der, [ref]$bytesRead)

    $encPasswd = [Convert]::ToBase64String(
        $rsa.Encrypt(
            [System.Text.Encoding]::UTF8.GetBytes($plainPassword),
            [System.Security.Cryptography.RSAEncryptionPadding]::Pkcs1
        )
    )
}
finally {
    if ($bstr -ne [IntPtr]::Zero) {
        [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
    }
    $plainPassword = $null
    $rsa.Dispose()
}

# 3. POST /setup/connect_wifi
$connectPayload = @{
    ssid       = $Ssid
    wpa_auth   = $WpaAuth
    wpa_cipher = $WpaCipher
    enc_passwd = $encPasswd
} | ConvertTo-Json -Compress

$connectArgs = $curlBaseArgs + @(
    "-i",
    "-H", "Content-Type: application/json",
    "-X", "POST",
    "--data-binary", "@-",
    "-w", "`nHTTP:%{http_code}",
    "$baseUrl/setup/connect_wifi"
)

Write-Host "2. Sending POST /setup/connect_wifi..." -ForegroundColor Cyan
$connectResponse = $connectPayload | & curl.exe @connectArgs
$connectResponse | Out-Host

if ($connectResponse -notmatch "HTTP:200") {
    Write-Error "connect_wifi did not return HTTP 200. Stopping before save_wifi."
    exit 1
}

# 4. POST /setup/save_wifi (gated on HTTP 200)
$savePayload = @{
    keep_hotspot_until_connected = [bool]$KeepHotspotUntilConnected
} | ConvertTo-Json -Compress

$saveArgs = $curlBaseArgs + @(
    "-i",
    "-H", "Content-Type: application/json",
    "-X", "POST",
    "--data-binary", "@-",
    "-w", "`nHTTP:%{http_code}",
    "$baseUrl/setup/save_wifi"
)

Write-Host "3. connect_wifi returned HTTP 200. Sending POST /setup/save_wifi..." -ForegroundColor Green
$saveResponse = $savePayload | & curl.exe @saveArgs
$saveResponse | Out-Host

if ($saveResponse -notmatch "HTTP:200") {
    Write-Error "save_wifi did not return HTTP 200."
    exit 1
}

Write-Host "Done. Check the TV and reconnect your PC to '$Ssid'." -ForegroundColor Green
