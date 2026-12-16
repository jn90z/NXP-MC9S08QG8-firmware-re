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
# Pure security classifier: a transport failure is never evidence of security.
# QG4 and QG8 share the 12-bit family identifier; confirm package marking separately.
function Get-Qg8SecurityState($First,$Second){
    if(!$First.TransportOk -or !$Second.TransportOk){return 'UNKNOWN'}
    $id1=(($First.SDIDH -band 15) -shl 8) -bor $First.SDIDL
    $id2=(($Second.SDIDH -band 15) -shl 8) -bor $Second.SDIDL
    if($id1 -ne 9 -or $id2 -ne 9 -or $First.FOPT -ne $Second.FOPT -or
       $First.FPROT -ne $Second.FPROT -or ($First.FOPT -band 0x3C)){return 'UNKNOWN'}
    if(($First.FOPT -band 3) -eq 2){return 'UNSECURED'}
    return 'SECURED'
}
if($SelfTest){
    $p=Join-Path ([IO.Path]::GetTempPath()) (([guid]::NewGuid().ToString())+'.s19')
    try{
        $b=New-Object byte[] 8192
        for($i=0;$i -lt 8192;$i++){$b[$i]=[byte]($i%251)}
        Write-S19 $b $p
        if((Hash (Read-Image $p)) -ne (Hash $b)){throw 'Round-trip failed'}
        # Exercise every FOPT value, plus transport and identity failures.
        $sample=@{TransportOk=$true;SDIDH=0;SDIDL=9;FOPT=2;FPROT=255}
        for($i=0;$i -lt 256;$i++){
            $sample.FOPT=$i
            $expected=if($i -band 0x3C){'UNKNOWN'}elseif(($i -band 3) -eq 2){'UNSECURED'}else{'SECURED'}
            if((Get-Qg8SecurityState $sample $sample) -ne $expected){throw "FOPT classifier failure: $i"}
        }
        $sample.FOPT=2
        $other=$sample.Clone();$other.TransportOk=$false
        if((Get-Qg8SecurityState $sample $other) -ne 'UNKNOWN'){throw 'Transport failure classification'}
        $other=$sample.Clone();$other.SDIDL=0
        if((Get-Qg8SecurityState $sample $other) -ne 'UNKNOWN'){throw 'Identity failure classification'}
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
$f.Text='HCS08 Firmware Utility v0.2.0'
$f.ClientSize=New-Object Drawing.Size(850,660)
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
$log.SetBounds(16,440,814,204);$f.Controls.Add($log)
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

# Native diagnostics use only documented USBDM API calls. No target-memory
# write, erase, unsecure or clock-trim API is exposed by this adapter.
function Initialize-Native {
    $p=[IO.Path]::GetFullPath($dll.Text)
    if (!(Test-Path -LiteralPath $p -PathType Leaf) -or [IO.Path]::GetExtension($p) -ne '.dll'){throw 'Select the installed USBDM native DLL.'}
    if ('Hcs08Native' -as [type]) {
        if ($script:loadedDll -ne $p){throw 'Restart the GUI to change native DLL.'}
        return
    }
    # Absolute DLL path; matching PowerShell and DLL architecture required.
    $escaped=$p.Replace('"','""')
    $source=@"
using System;
using System.Runtime.InteropServices;
public static class Hcs08Native {
    const string Library = @"$escaped";
    [DllImport(Library, CallingConvention=CallingConvention.StdCall)] public static extern uint USBDM_DLLVersion();
    [DllImport(Library, CallingConvention=CallingConvention.StdCall)] public static extern int USBDM_Init();
    [DllImport(Library, CallingConvention=CallingConvention.StdCall)] public static extern int USBDM_Exit();
    [DllImport(Library, CallingConvention=CallingConvention.StdCall)] public static extern int USBDM_FindDevices(out uint count);
    [DllImport(Library, CallingConvention=CallingConvention.StdCall)] public static extern int USBDM_Open(byte index);
    [DllImport(Library, CallingConvention=CallingConvention.StdCall)] public static extern int USBDM_Close();
    [DllImport(Library, CallingConvention=CallingConvention.StdCall)] public static extern int USBDM_SetTargetVdd(int mode);
    [DllImport(Library, CallingConvention=CallingConvention.StdCall)] public static extern int USBDM_SetTargetType(int target);
    [DllImport(Library, CallingConvention=CallingConvention.StdCall)] public static extern int USBDM_Connect();
    [DllImport(Library, CallingConvention=CallingConvention.StdCall)] public static extern int USBDM_ReadMemory(uint space, uint count, uint address, [Out] byte[] data);
    [DllImport(Library, CallingConvention=CallingConvention.StdCall)] public static extern IntPtr USBDM_GetErrorString(int code);
}
"@
    Add-Type -TypeDefinition $source
    $script:loadedDll=$p
}
function Check-Native([int]$Code,[string]$Operation){
    if($Code -ne 0){
        $detail=[Runtime.InteropServices.Marshal]::PtrToStringAnsi([Hcs08Native]::USBDM_GetErrorString($Code))
        throw "$Operation failed ($Code): $detail. No erase or unlock attempted."
    }
}
# Read each diagnostic register explicitly; never invoke a flash algorithm
# or request automatic recovery on a failed security check.
function Read-NativeSecuritySample {
    $sample=@{TransportOk=$false;SDIDH=0;SDIDL=0;FOPT=0;FPROT=0}
    foreach($reg in @(@{Name='SDIDH';Address=0x1806},@{Name='SDIDL';Address=0x1807},
                     @{Name='FOPT';Address=0x1821},@{Name='FPROT';Address=0x1824})){
        $data=New-Object byte[] 1
        Check-Native ([Hcs08Native]::USBDM_ReadMemory(1,1,$reg.Address,$data)) ("Read "+$reg.Name)
        $sample[$reg.Name]=$data[0]
    }
    $sample.TransportOk=$true
    return $sample
}
function Invoke-SecurityPreflight {
    $securityLabel.Text='Security: UNKNOWN'
    $a=Read-NativeSecuritySample
    $b=Read-NativeSecuritySample
    $state=Get-Qg8SecurityState $a $b
    $id=(($a.SDIDH -band 15) -shl 8) -bor $a.SDIDL
    $protection=if($state -eq 'UNKNOWN'){'UNKNOWN'}elseif($a.FPROT -band 1){'No block protection'}else{'Block protection enabled'}
    $securityLabel.Text="Security: $state | Flash: $protection"
    Log ('Security {0}; ID 0x{1:X3}; FOPT 0x{2:X2}/0x{3:X2}; FPROT 0x{4:X2}/0x{5:X2}' -f $state,$id,$a.FOPT,$b.FOPT,$a.FPROT,$b.FPROT)
    return $state
}
function Invoke-Native([switch]$Read,[switch]$Security){
    Initialize-Native
    $ver=[Hcs08Native]::USBDM_DLLVersion()
    if (($ver -shr 8) -ne 0x040C){throw ('Unsupported USBDM API version 0x{0:X}; expected 4.12.x' -f $ver)}
    if(($Read -or $Security) -and !$ack.Checked){throw 'Confirm external target power and wiring first.'}
    $f.Enabled=$false
    $initialized=$false;$opened=$false
    try{
        Check-Native ([Hcs08Native]::USBDM_Init()) 'Initialize'
        $initialized=$true
        [uint32]$count=0
        Check-Native ([Hcs08Native]::USBDM_FindDevices([ref]$count)) 'Enumerate probes'
        Log "Native USB probe count: $count (DLL version 0x$($ver.ToString('X')))"
        if(!$Read -and !$Security){return}
        $securityLabel.Text='Security: UNKNOWN'
        if($count -ne 1){throw 'Connect exactly one USBDM probe.'}
        Check-Native ([Hcs08Native]::USBDM_Open(0)) 'Open probe'
        $opened=$true
        Check-Native ([Hcs08Native]::USBDM_SetTargetVdd(0)) 'Disable probe power'
        Check-Native ([Hcs08Native]::USBDM_SetTargetType(1)) 'Select HCS08'
        # No automatic reset, power cycle or recovery. Stop on failed attach.
        Check-Native ([Hcs08Native]::USBDM_Connect()) 'Attach'
        $state=Invoke-SecurityPreflight
        if($Security){return}
        if($state -ne 'UNSECURED'){throw "Security $state; flash read refused."}
        $b=New-Object byte[] 8192
        for($offset=0;$offset -lt 8192;$offset+=128){
            $chunk=New-Object byte[] 128
            Check-Native ([Hcs08Native]::USBDM_ReadMemory(1,128,(0xE000+$offset),$chunk)) ('Read 0x{0:X4}' -f (0xE000+$offset))
            [Array]::Copy($chunk,0,$b,$offset,128)
        }
        if(@($b | Where-Object {$_ -ne 255}).Count -eq 0 -or @($b | Where-Object {$_ -ne 0}).Count -eq 0){throw 'Uniform read rejected.'}
        if(($b[0x1FBF] -band 3) -ne 2){throw 'Security byte not unsecured; refusing to accept dump.'}
        if((Invoke-SecurityPreflight) -ne 'UNSECURED'){throw 'Post-read security check failed; no image saved.'}
        $p=Join-Path $work ('read-'+[guid]::NewGuid().ToString()+'.bin')
        [IO.File]::WriteAllBytes($p,$b)
        $image.Text=$p
        Log "Native read candidate saved locally; SHA256 $(Hash $b). Repeat independently."
    }finally{
        if($opened){$rc=[Hcs08Native]::USBDM_Close();if($rc -ne 0){Log "Close returned $rc"}}
        if($initialized){$rc=[Hcs08Native]::USBDM_Exit();if($rc -ne 0){Log "Exit returned $rc"}}
        $f.Enabled=$true
    }
}
Label 'Native USBDM 4.12 DLL (experimental; match process architecture)' 16 340
$dll=Field 16 362 690
Button 'Browse' 720 358 110 {Browse $dll 'USBDM DLL|*.dll'}
Button 'Detect USB probe' 16 394 190 {Invoke-Native}
Button 'Native read (test)' 215 394 190 {
    if([Windows.Forms.MessageBox]::Show('Experimental: use a sacrificial target first. Debug attach can halt execution. No erase or automatic reset. Continue?','Native read','YesNo','Warning') -eq 'Yes'){Invoke-Native -Read}
}
Button 'Detect MCU security' 414 394 190 {
    if([Windows.Forms.MessageBox]::Show('Experimental native attach. Use an expendable target first. Continue?','Security detection','YesNo','Warning') -eq 'Yes'){Invoke-Native -Security}
}
$securityLabel=New-Object Windows.Forms.Label
$securityLabel.Text='Security: UNKNOWN'
$securityLabel.SetBounds(16,430,814,24)
$f.Controls.Add($securityLabel)
$log.SetBounds(16,460,814,184)

Log 'Ready. Original target: validated vendor read utility only; native read is experimental.'
[void]$f.ShowDialog()
$f.Dispose()
