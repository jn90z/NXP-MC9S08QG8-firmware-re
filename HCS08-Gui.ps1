#Requires -Version 5.1
<#
.SYNOPSIS
HCS08 firmware preservation and replacement programming utility.
#>
param([switch]$SelfTest)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'

# Normalize full flash images; reject malformed, overlapping or incomplete data.
function Read-Image([string]$Path) {
    if ([IO.Path]::GetExtension($Path) -eq '.bin') {
        $b=[IO.File]::ReadAllBytes($Path)
    } else {
        $m=@{}
        foreach($line in [IO.File]::ReadAllLines($Path)) {
            $line=$line.Trim()
            if (!$line) {continue}
            if ($line -notmatch '^S[0-9][0-9A-Fa-f]+$' -or ($line.Length % 2)) {throw 'Invalid S-record'}
            $v=@(for($i=2;$i -lt $line.Length;$i+=2){[Convert]::ToByte($line.Substring($i,2),16)})
            if ($v.Count -lt 2 -or $v[0] -ne ($v.Count-1) -or ((($v | Measure-Object -Sum).Sum -band 255) -ne 255)) {throw 'S-record checksum or length error'}
            if ($line[1] -in '0','5','6','7','8','9'){continue}
            $n=switch($line[1]){'1'{2}'2'{3}'3'{4}default{throw 'Unsupported record'}}
            if ($v.Count -lt ($n+2)){throw 'Truncated record'}
            $a=[long]0
            for($j=1;$j -le $n;$j++){$a=$a*256+$v[$j]}
            for($j=$n+1;$j -lt $v.Count-1;$j++){
                if($a -lt 0xE000 -or $a -gt 0xFFFF){throw 'Outside QG8 flash'}
                if($m.ContainsKey([int]$a)){throw 'Overlapping records'}
                $m[[int]$a]=$v[$j];$a++
            }
        }
        if($m.Count -ne 8192){throw 'Complete 8192-byte flash image required'}
        $b=New-Object byte[] 8192
        for($i=0;$i -lt 8192;$i++){$b[$i]=$m[0xE000+$i]}
    }
    if($b.Length -ne 8192){throw 'Expected exactly 8192 bytes'}
    if(@($b | Where-Object {$_ -ne 255}).Count -eq 0 -or @($b | Where-Object {$_ -ne 0}).Count -eq 0){throw 'Uniform image; possible failed read'}
    return ,$b
}
function Write-S19([byte[]]$Bytes,[string]$Path){
    $lines=New-Object 'System.Collections.Generic.List[string]'
    $lines.Add('S0030000FC')
    for($i=0;$i -lt 8192;$i+=16){
        $a=0xE000+$i
        $v=@(19,($a -shr 8),($a -band 255))+@($Bytes[$i..($i+15)])
        $c=255-((($v | Measure-Object -Sum).Sum) -band 255)
        $lines.Add('S1'+(($v+@($c) | ForEach-Object {$_.ToString('X2')}) -join ''))
    }
    $lines.Add('S9030000FC')
    [IO.File]::WriteAllLines($Path,$lines.ToArray(),[Text.Encoding]::ASCII)
}
function Hash([byte[]]$Bytes){
    $h=[Security.Cryptography.SHA256]::Create()
    try{return ([BitConverter]::ToString($h.ComputeHash($Bytes))).Replace('-','')}finally{$h.Dispose()}
}
if($SelfTest){
    $p=Join-Path ([IO.Path]::GetTempPath()) (([guid]::NewGuid().ToString())+'.s19')
    try{
        $b=New-Object byte[] 8192
        for($i=0;$i -lt 8192;$i++){$b[$i]=[byte]($i%251)}
        Write-S19 $b $p
        if((Hash (Read-Image $p)) -ne (Hash $b)){throw 'Round-trip failed'}
        'Self-test passed'
    }finally{Remove-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue}
    return
}
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()
$work=Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'HCS08-Gui'
[void][IO.Directory]::CreateDirectory($work)
$f=New-Object Windows.Forms.Form
$f.Text='HCS08 Firmware Utility v0.1.0'
$f.ClientSize=New-Object Drawing.Size(850,560)
$f.StartPosition='CenterScreen'
$f.FormBorderStyle='FixedDialog'
$f.MaximizeBox=$false
function Label($t,$x,$y){
    $c=New-Object Windows.Forms.Label
    $c.Text=$t;$c.SetBounds($x,$y,810,24);$f.Controls.Add($c)
}
function Field($x,$y,$w,$v=''){
    $c=New-Object Windows.Forms.TextBox
    $c.SetBounds($x,$y,$w,25);$c.Text=$v;$f.Controls.Add($c);return $c
}
function Button($t,$x,$y,$w,$action){
    $c=New-Object Windows.Forms.Button
    $c.Text=$t;$c.SetBounds($x,$y,$w,32);$c.Tag=$action
    $c.Add_Click({param($sender,$e) try{& $sender.Tag}catch{[void][Windows.Forms.MessageBox]::Show($_.Exception.Message,'Operation failed')}})
    $f.Controls.Add($c)
}
function Find-Tool([string[]]$names){
    foreach($n in $names){
        $cmd=Get-Command $n -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if($cmd){return $cmd.Source}
    }
    foreach($root in @($env:ProgramFiles,[Environment]::GetEnvironmentVariable('ProgramFiles(x86)'))){
        if(!$root){continue}
        foreach($d in @(Get-ChildItem -LiteralPath $root -Directory -Filter '*USBDM*' -ErrorAction SilentlyContinue)){
            foreach($n in $names){
                $p=Get-ChildItem -LiteralPath $d.FullName -Recurse -File -Filter $n -ErrorAction SilentlyContinue | Select-Object -First 1
                if($p){return $p.FullName}
            }
        }
    }
    return ''
}
Label 'MC9S08QG8 | E000-FFFF | External target power only' 16 10
Label 'USBDM Memory Dump executable' 16 40
$dump=Field 16 62 690 (Find-Tool @('UsbdmMemoryDump.exe'))
Label 'USBDM Flash Programmer executable' 16 92
$prog=Field 16 114 690 (Find-Tool @('HCS08_FlashProgrammer.exe','UsbdmFlashProgrammer.exe','FlashProgrammer.exe'))
Label 'Local flash image (BIN or Motorola S-record)' 16 144
$image=Field 16 166 690
function Browse($field,$filter){
    $d=New-Object Windows.Forms.OpenFileDialog
    $d.Filter=$filter
    try{if($d.ShowDialog() -eq 'OK'){$field.Text=$d.FileName}}finally{$d.Dispose()}
}
Button 'Browse' 720 58 110 {Browse $dump 'Executable|*.exe'}
Button 'Browse' 720 110 110 {Browse $prog 'Executable|*.exe'}
Button 'Browse' 720 162 110 {Browse $image 'Flash images|*.bin;*.s19;*.srec;*.mot'}
$ack=New-Object Windows.Forms.CheckBox
$ack.Text='Verified wiring, measured target VDD, probe power OFF, only one probe connected.'
$ack.SetBounds(16,200,820,24);$f.Controls.Add($ack)
$replacement=New-Object Windows.Forms.CheckBox
$replacement.Text='Replacement target ONLY; original physically disconnected.'
$replacement.SetBounds(16,226,820,24);$f.Controls.Add($replacement)
$log=New-Object Windows.Forms.TextBox
$log.Multiline=$true;$log.ReadOnly=$true;$log.ScrollBars='Vertical'
$log.SetBounds(16,340,814,204);$f.Controls.Add($log)
function Log($t){$log.AppendText(("{0:HH:mm:ss} {1}" -f (Get-Date),$t)+[Environment]::NewLine)}
function Check-Tool($p){
    if(!(Test-Path -LiteralPath $p -PathType Leaf) -or [IO.Path]::GetExtension($p) -ne '.exe'){throw 'Select installed executable'}
    if(!$ack.Checked){throw 'Confirm wiring and power first'}
}
function Run-Flash($mode){
    Check-Tool $prog.Text
    if(!$replacement.Checked){throw 'Replacement target only'}
    $b=Read-Image $image.Text
    if(($b[0x1FBF] -band 3) -ne 2){throw 'Image security byte not unsecured; review separately'}
    if($mode -eq 'program'){
        if([Windows.Forms.MessageBox]::Show('This erases the replacement target. Is the original disconnected?','Destructive operation','YesNo','Warning') -ne 'Yes'){return}
    }
    $p=Join-Path $work (([guid]::NewGuid().ToString())+'.s19')
    $erase='None'
    if($mode -eq 'program'){$erase='Mass'}
    try{
        Write-S19 $b $p
        $argsLine="-target=HCS08 -device=MC9S08QG8 -erase=$erase -security=image -$mode "+'"'+$p+'"'
        Log "$mode started; SHA256 $(Hash $b)"
        $f.Enabled=$false
        $proc=Start-Process -FilePath $prog.Text -ArgumentList $argsLine -PassThru -Wait
        if($proc.ExitCode -ne 0){throw "USBDM exit code $($proc.ExitCode)"}
        Log "USBDM reported success ($mode); independent hardware validation required."
    }finally{
        $f.Enabled=$true;$replacement.Checked=$false
        Remove-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue
    }
}
Button 'Open read utility' 16 260 190 {
    Check-Tool $dump.Text
    if([Windows.Forms.MessageBox]::Show('Select HCS08, external power, E000-FFFF. Never erase or unsecure. Save two independent dumps.','Read workflow','YesNo','Information') -ne 'Yes'){return}
    $f.Enabled=$false
    try{Start-Process -FilePath $dump.Text -Wait;Log 'Read utility closed; select exported image for validation.'}finally{$f.Enabled=$true}
}
Button 'Validate / hash' 215 260 190 {
    $b=Read-Image $image.Text
    Log "8192 bytes; SHA256 $(Hash $b)"
    Log ('NVOPT: 0x{0:X2}; reset vector: 0x{1:X2}{2:X2}' -f $b[0x1FBF],$b[8190],$b[8191])
}
Button 'Compare two reads' 414 260 190 {
    $b=Read-Image $image.Text
    $d=New-Object Windows.Forms.OpenFileDialog
    $d.Filter='Flash images|*.bin;*.s19;*.srec;*.mot'
    try{
        if($d.ShowDialog() -ne 'OK'){return}
        if([IO.Path]::GetFullPath($d.FileName) -eq [IO.Path]::GetFullPath($image.Text)){throw 'Select a separate read file'}
        if((Hash $b) -ne (Hash (Read-Image $d.FileName))){throw 'Images differ'}
        Log 'Images match byte-for-byte.'
    }finally{$d.Dispose()}
}
Button 'Program replacement' 613 260 217 {Run-Flash 'program'}
Button 'Verify replacement' 16 300 190 {Run-Flash 'verify'}
Button 'Save local log' 215 300 190 {
    $p=Join-Path $work ('operation-'+[guid]::NewGuid().ToString()+'.log')
    [IO.File]::WriteAllText($p,$log.Text);Log 'Log saved locally.'
}
Button 'Open local folder' 414 300 190 {Start-Process explorer.exe -ArgumentList ('"'+$work+'"')}
Log 'Ready. Original target: read utility only.'
[void]$f.ShowDialog()
$f.Dispose()
