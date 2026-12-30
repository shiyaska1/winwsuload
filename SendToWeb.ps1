param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Files)

$url       = 'https://eschoolsolutions.xyz/phpmailer/ai/uploadnew.php'
$chunkSize = 1MB
$keyFile   = Join-Path $PSScriptRoot 'key.txt'

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Net.Http
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$client = New-Object System.Net.Http.HttpClient
$client.Timeout = [TimeSpan]::FromMinutes(10)

function Send-Form($fields, [byte[]]$bytes, [int]$count) {
    $form = New-Object System.Net.Http.MultipartFormDataContent
    foreach ($k in $fields.Keys) {
        $form.Add((New-Object System.Net.Http.StringContent([string]$fields[$k])), $k)
    }
    if ($bytes) {
        $form.Add((New-Object System.Net.Http.ByteArrayContent($bytes, 0, $count)), 'file', 'piece')
    }
    try {
        $res = $client.PostAsync($url, $form).GetAwaiter().GetResult()
        $text = $res.Content.ReadAsStringAsync().GetAwaiter().GetResult()
        return @{ Code = [int]$res.StatusCode; Text = $text.Trim() }
    } finally { $form.Dispose() }
}

# One piece, tried up to 4 times. 400/403/409 are answers, not network faults.
function Send-Piece($fields, [byte[]]$bytes, [int]$count) {
    for ($try = 1; ; $try++) {
        try {
            $r = Send-Form $fields $bytes $count
            if ($r.Code -lt 500 -or $try -ge 4) { return $r }
        } catch { if ($try -ge 4) { throw } }
        Start-Sleep -Seconds (2 * $try)
    }
}

# Lowest number not used by any file on the server, keeping the original extension.
function Get-NumberName($extension) {
    $html = $client.GetStringAsync($url).GetAwaiter().GetResult()
    $used = @{}
    foreach ($m in [regex]::Matches($html, 'data-name="(\d{1,9})(\.[^"]*)?"')) { $used[[int]$m.Groups[1].Value] = $true }
    $n = 1
    while ($used.ContainsKey($n)) { $n++ }
    return "$n$extension"
}

function Send-File($path, $key) {
    $item = Get-Item -LiteralPath $path
    if ($item.PSIsContainer) { Write-Host "Skipped folder (zip it first): $path"; return }

    $size  = $item.Length
    $total = [Math]::Max(1, [Math]::Ceiling($size / $chunkSize))
    # Same file gives the same id, so a stopped upload carries on.
    $md5 = [System.Security.Cryptography.MD5]::Create()
    $seed = "$($item.Name)|$size|$($item.LastWriteTimeUtc.Ticks)|$chunkSize"
    $id = -join ($md5.ComputeHash([Text.Encoding]::UTF8.GetBytes($seed)) | ForEach-Object { $_.ToString('x2') })

    $r = Send-Form @{ action = 'status'; key = $key; uploadId = $id } $null 0
    if ($r.Code -eq 403) { Remove-Item $keyFile -ErrorAction SilentlyContinue; throw 'Wrong key. Send the file again and type the correct key.' }
    if ($r.Code -ne 200) { throw "Server said $($r.Code): $($r.Text)" }
    $have = 0L; [void][long]::TryParse($r.Text, [ref]$have)
    $index = [Math]::Min($total - 1, [Math]::Floor($have / $chunkSize))

    $newName = Get-NumberName $item.Extension
    $buffer = New-Object byte[] $chunkSize
    $stream = [System.IO.File]::Open($item.FullName, 'Open', 'Read', 'ReadWrite')
    try {
        $resumes = 0
        while ($index -lt $total) {
            $stream.Position = [long]$index * $chunkSize
            $count = 0
            while ($count -lt $chunkSize) {
                $n = $stream.Read($buffer, $count, $chunkSize - $count)
                if ($n -eq 0) { break }
                $count += $n
            }
            $fields = @{ action = 'chunk'; key = $key; uploadId = $id; index = $index; total = $total; chunk = $chunkSize; size = $size; name = $newName }
            $r = Send-Piece $fields $buffer $count
            if ($r.Code -eq 409 -and $r.Text -match '^RESUME:(\d+)' -and $resumes -lt 5) {
                $index = [Math]::Floor([long]$Matches[1] / $chunkSize); $resumes++; continue
            }
            if ($r.Code -ne 200) { throw "Server said $($r.Code): $($r.Text)" }
            $index++
            Write-Progress -Activity "Uploading $($item.Name)" -PercentComplete ([Math]::Min(100, 100 * $index / $total))
        }
        if ($r.Text -ne 'OK') { throw "The server did not finish the file: $($r.Text)" }
    } finally { $stream.Dispose() }

    Write-Progress -Activity "Uploading $($item.Name)" -Completed
    Write-Host "Done: $($item.Name) -> $newName"
}

try {
    if (-not $Files) { throw 'No file given. Right-click a file, then Send to.' }
    if (Test-Path $keyFile) {
        $key = (Get-Content $keyFile -TotalCount 1).Trim()
    } else {
        $key = (Read-Host 'Upload key (asked only the first time)').Trim()
        Set-Content -Path $keyFile -Value $key -Encoding utf8
    }
    foreach ($f in $Files) { Send-File $f $key }
    Write-Host "Files: $url"
} catch {
    Write-Host "Upload failed: $($_.Exception.Message)" -ForegroundColor Red
}
Read-Host 'Press Enter to close'
