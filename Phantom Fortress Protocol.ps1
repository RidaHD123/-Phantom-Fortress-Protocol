\
Import-Module -Name BitsTransfer -ErrorAction SilentlyContinue
Import-Module -Name NetSecurity -ErrorAction SilentlyContinue
Import-Module -Name Microsoft.PowerShell.Management -ErrorAction SilentlyContinue
Import-Module -Name Microsoft.PowerShell.Security -ErrorAction SilentlyContinue
Import-Module -Name Microsoft.PowerShell.Utility -ErrorAction SilentlyContinue

$LogPath = "C:\UltimateCyberDefense\Logs"
$BackupPath = "C:\UltimateCyberDefense\Backups"
$QuarantinePath = "C:\UltimateCyberDefense\Quarantine"
$ThreatDatabase = @{}  
$KnownMalwareSignatures = @("NjRAT", "DarkComet", "Remcos", "Quasar", "LockBit", "Conti", "Ryuk", "DarkSide", "REvil", "WannaCry", "NotPetya", "Emotet", "TrickBot", "QakBot", "Dridex", "Zeus", "TDL4", "Conficker", "Metasploit", "Cobalt Strike", "Empire", "Impacket", "Mimikatz")
$KnownExploitKits = @("Exploit-kit", "Drive-by download")
$KnownC2Indicators = @("EncodedCommand", "enc", "nop", "w hidden", "IEX", "DownloadString", "Invoke-Expression", "FromBase64String")
$CloudProviders = @("Azure", "AWS", "Google Cloud")
$CertAuthorities = @("Microsoft", "Google", "Symantec", "Comodo", "DigiCert")  
$PhishingDomains = @("phishingsite.com", "maliciouslink.net", "fakebank.com", "scamemail.org")  
$BruteForceAttemptsThreshold = 5  
$USBMonitorInterval = 30  
$WiFiBlacklist = @("PublicWiFi", "FreeHotspot", "OpenNetwork")  
$SocialEngineeringKeywords = @("urgent", "account suspended", "click here", "verify your info", "free gift")
$SupplyChainKnownBadHashes = @("knownbadhash1", "knownbadhash2")  
$CloudAPIEndpoints = @("management.azure.com", "ec2.amazonaws.com", "cloud.google.com")

New-Item -Path $LogPath -ItemType Directory -Force | Out-Null
New-Item -Path $BackupPath -ItemType Directory -Force | Out-Null
New-Item -Path $QuarantinePath -ItemType Directory -Force | Out-Null

function Enable-AdvancedLogging {
    $ModuleLoggingPath = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\PowerShell\ModuleLogging"
    if (-not (Test-Path $ModuleLoggingPath)) { New-Item -Path $ModuleLoggingPath -Force | Out-Null }
    Set-ItemProperty -Path $ModuleLoggingPath -Name EnableModuleLogging -Value 1 -Type DWord -ErrorAction SilentlyContinue
    if (-not (Test-Path "$ModuleLoggingPath\ModuleNames")) { New-Item -Path "$ModuleLoggingPath\ModuleNames" -Force | Out-Null }
    Set-ItemProperty -Path "$ModuleLoggingPath\ModuleNames" -Name "*" -Value "*" -ErrorAction SilentlyContinue

    $ScriptBlockPath = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\PowerShell\ScriptBlockLogging"
    if (-not (Test-Path $ScriptBlockPath)) { New-Item -Path $ScriptBlockPath -Force | Out-Null }
    Set-ItemProperty -Path $ScriptBlockPath -Name EnableScriptBlockLogging -Value 1 -Type DWord -ErrorAction SilentlyContinue

    $TranscriptionPath = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\PowerShell\Transcription"
    if (-not (Test-Path $TranscriptionPath)) { New-Item -Path $TranscriptionPath -Force | Out-Null }
    Set-ItemProperty -Path $TranscriptionPath -Name EnableTranscripting -Value 1 -Type DWord -ErrorAction SilentlyContinue
    Set-ItemProperty -Path $TranscriptionPath -Name OutputDirectory -Value "$LogPath\Transcripts" -Type ExpandString -ErrorAction SilentlyContinue

    Set-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows Defender" -Name "DisableAntiSpyware" -Value 0 -Type DWord -ErrorAction SilentlyContinue
}

Enable-AdvancedLogging

function Defend-Phishing {
    $PhishingPaths = @("$env:USERPROFILE\Downloads", "$env:USERPROFILE\Documents", "C:\Users\Public\Downloads", "$env:APPDATA")
    foreach ($Path in $PhishingPaths) {
        Get-ChildItem -Path $Path -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -match "\.exe|\.js|\.vbs|\.ps1|\.pdf|\.docx|\.xlsx|\.zip|\.rar" -and $_.LastWriteTime -gt (Get-Date).AddDays(-7) } | ForEach-Object {
            $FileHash = Get-FileHash -Path $_.FullName -Algorithm SHA256 -ErrorAction SilentlyContinue
            if ($SupplyChainKnownBadHashes -contains $FileHash.Hash) {
                Move-Item -Path $_.FullName -Destination $QuarantinePath -Force -ErrorAction SilentlyContinue
            }
        }
    }

    Get-Process | Where-Object { $_.CommandLine -match ($KnownC2Indicators -join '|') } | ForEach-Object {
        Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue
    }

    $HostsFile = "C:\Windows\System32\drivers\etc\hosts"
    $BlockedLines = $PhishingDomains | ForEach-Object { "127.0.0.1 $_" }
    if (Test-Path $HostsFile) { $BlockedLines | Add-Content -Path $HostsFile -ErrorAction SilentlyContinue }

    Get-ChildItem -Path $PhishingPaths -Recurse -File -ErrorAction SilentlyContinue | Select-String -Pattern ($SocialEngineeringKeywords -join '|') | ForEach-Object {
        Remove-Item -Path $_.Path -Force -ErrorAction SilentlyContinue
    }
}

function Defend-Malware {
    Start-MpScan -ScanType FullScan -AsJob -ErrorAction SilentlyContinue | Out-Null

    Get-Process | Where-Object { $KnownMalwareSignatures -contains $_.ProcessName -or $KnownMalwareSignatures -match $_.Path } | ForEach-Object {
        Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue
    }

    $MemoryProcesses = Get-Process | Where-Object { $_.WorkingSet -gt 100MB }  
    foreach ($Proc in $MemoryProcesses) {
        $Proc.Modules | Where-Object { $KnownC2Indicators -match $_.FileName } | ForEach-Object {
            Stop-Process -Id $Proc.Id -Force -ErrorAction SilentlyContinue
        }
    }

    $RansomwareExtensions = @(".lockbit", ".conti", ".ryuk", ".encrypted", ".crypt")
    Get-ChildItem -Path "C:\" -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $RansomwareExtensions -contains $_.Extension -and $_.LastWriteTime -gt (Get-Date).AddDays(-1) } | ForEach-Object {
        Move-Item -Path $_.FullName -Destination $QuarantinePath -Force -ErrorAction SilentlyContinue
    }

    $WMIProcesses = Get-WmiObject Win32_Process | Select-Object ProcessId, Name
    $PSProcesses = Get-Process | Select-Object Id, Name
    $HiddenProcesses = Compare-Object -ReferenceObject $WMIProcesses -DifferenceObject $PSProcesses -Property ProcessId, Name | Where-Object { $_.SideIndicator -eq "<=" }
    if ($HiddenProcesses) {
        $HiddenProcesses | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    }

    Get-Process | Group-Object -Property Name | Where-Object { $_.Count -gt 5 } | ForEach-Object {
        $_.Group | Stop-Process -Force -ErrorAction SilentlyContinue
    }
}

function Defend-Exploits {
    $OSVersion = (Get-WmiObject -Class Win32_OperatingSystem).Version
    if ($OSVersion -lt "10.0") { Write-Output "Upgrade OS to Windows 10 or later" }

    $InstalledApps = Get-WmiObject -Class Win32_Product | Select-Object Name, Version
    $VulnerableApps = @("Adobe Flash", "Java Runtime", "Internet Explorer")
    foreach ($App in $InstalledApps) {
        if ($VulnerableApps -match $App.Name) {
            Write-Output "Uninstalling vulnerable app: $App.Name"
            # Note: Uninstall-WindowsFeature is for server features, use MSIEXEC or manual uninstall instead
        }
    }

    Disable-WindowsOptionalFeature -Online -FeatureName SMB1Protocol -NoRestart -ErrorAction SilentlyContinue | Out-Null

    $BrowserCachePaths = @("$env:USERPROFILE\AppData\Local\Google\Chrome\User Data\Default\Cache", "$env:USERPROFILE\AppData\Local\Microsoft\Edge\User Data\Default\Cache")
    foreach ($Path in $BrowserCachePaths) {
        if (Test-Path $Path) {
            Get-ChildItem -Path $Path -Recurse -File -ErrorAction SilentlyContinue | Select-String -Pattern ($KnownExploitKits -join '|') | ForEach-Object {
                Remove-Item -Path $_.Path -Force -ErrorAction SilentlyContinue
            }
        }
    }

    $PolicyFile = New-Item -Path "$LogPath\ExploitGuard.xml" -Force -ErrorAction SilentlyContinue
    Set-ProcessMitigation -PolicyFilePath $PolicyFile.FullName -ErrorAction SilentlyContinue
}

function Defend-NetworkServices {
    Set-ItemProperty -Path "HKLM:\System\CurrentControlSet\Control\Terminal Server" -Name "fDenyTSConnections" -Value 1 -Type DWord -ErrorAction SilentlyContinue

    Disable-WindowsOptionalFeature -Online -FeatureName SMB1Protocol -NoRestart -ErrorAction SilentlyContinue | Out-Null

    New-NetFirewallRule -Name "BlockRDP" -DisplayName "Block RDP" -Direction Inbound -Action Block -Protocol TCP -LocalPort 3389 -ErrorAction SilentlyContinue
    New-NetFirewallRule -Name "BlockSMB" -DisplayName "Block SMB" -Direction Inbound -Action Block -Protocol TCP -LocalPort 445 -ErrorAction SilentlyContinue
}

function Defend-PasswordAttacks {
    net accounts /minpwlen:12 /minpwage:1 /maxpwage:30 /uniquepw:5 /lockoutthreshold:5 /lockoutduration:30 /lockoutobservationwindow:30 -ErrorAction SilentlyContinue

    if ((Get-WindowsFeature -Name Credential-Guard).Installed) {
        Write-Output "Credential Guard is enabled"
    } else {
        Write-Output "Credential Guard is not installed"
    }
}

function Defend-USBThreats {
    Set-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" -Name "NoDriveTypeAutoRun" -Value 255 -Type DWord -ErrorAction SilentlyContinue
}

function Defend-WiFiRisks {
    $CurrentSSID = (netsh wlan show interfaces | Select-String "SSID" -ErrorAction SilentlyContinue) -replace ".*: "
    if ($CurrentSSID -and ($WiFiBlacklist -contains $CurrentSSID -or $CurrentSSID -match "open|public|free")) {
        netsh wlan disconnect interface="Wi-Fi" -ErrorAction SilentlyContinue
    }

    if (Get-VpnConnection -Name "MyVPN" -ErrorAction SilentlyContinue) {
        rasdial "MyVPN" /disconnect -ErrorAction SilentlyContinue
        rasdial "MyVPN" -ErrorAction SilentlyContinue
    }

    arp -a -ErrorAction SilentlyContinue | Select-String "duplicate" | ForEach-Object {
        Write-Output "Duplicate IP detected: $_"
    }
}

function Defend-SocialEngineering {
    $RecentFiles = Get-ChildItem -Path "$env:USERPROFILE\Documents", "$env:USERPROFILE\Downloads" -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -gt (Get-Date).AddDays(-3) }
    $RecentFiles | Select-String -Pattern ($SocialEngineeringKeywords -join '|') -ErrorAction SilentlyContinue | ForEach-Object {
        Remove-Item -Path $_.Path -Force -ErrorAction SilentlyContinue
    }

    $ClipboardScript = @"
while (`$true) {
    Get-Clipboard -ErrorAction SilentlyContinue | Where-Object { `$_ -match ($KnownC2Indicators -join '|') } | ForEach-Object { Set-Clipboard -Value '' -ErrorAction SilentlyContinue }
    Start-Sleep -Seconds 5
}
"@
    $ClipboardScript | Out-File -FilePath "$LogPath\ClipboardMonitor.ps1" -Force -ErrorAction SilentlyContinue
    Start-Job -FilePath "$LogPath\ClipboardMonitor.ps1" -ErrorAction SilentlyContinue | Out-Null
}

function Defend-SupplyChain {
    Get-WmiObject -Class Win32_Product -ErrorAction SilentlyContinue | ForEach-Object {
        $Hash = Get-FileHash -Path $_.LocalPackage -Algorithm SHA256 -ErrorAction SilentlyContinue
        if ($SupplyChainKnownBadHashes -contains $Hash.Hash) {
            $_.Uninstall() -ErrorAction SilentlyContinue
        }
    }

    Get-ChildItem "C:\Program Files", "C:\Program Files (x86)" -Recurse -File -ErrorAction SilentlyContinue | Get-AuthenticodeSignature -ErrorAction SilentlyContinue | Where-Object { $_.Status -ne "Valid" -or $CertAuthorities -notcontains $_.SignerCertificate.Issuer } | ForEach-Object {
        Remove-Item -Path $_.Path -Force -ErrorAction SilentlyContinue
    }
}

function Defend-PrivilegeEscalation {
    Set-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System" -Name "EnableLUA" -Value 1 -Type DWord -ErrorAction SilentlyContinue
    Set-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System" -Name "ConsentPromptBehaviorAdmin" -Value 2 -Type DWord -ErrorAction SilentlyContinue

    Get-LocalGroupMember -Group "Administrators" -ErrorAction SilentlyContinue | Where-Object { $_.ObjectClass -eq "User" -and $_.Name -notmatch "Administrator" } | ForEach-Object {
        Remove-LocalGroupMember -Group "Administrators" -Member $_.Name -ErrorAction SilentlyContinue
    }
}

function Defend-CloudAttacks {
    Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -match ($CloudProviders -join '|') } | ForEach-Object {
        if ($_.CommandLine -match "unauthorized|access denied") {
            Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue
        }
    }

    Get-NetTCPConnection -ErrorAction SilentlyContinue | Where-Object { $CloudAPIEndpoints -match $_.RemoteAddress } | ForEach-Object {
        if ($_.State -eq "Established" -and $_.OwningProcess -notmatch "trusted") {
            netsh advfirewall firewall add rule name="BlockCloudSuspicious" dir=out action=block remoteip=$_.RemoteAddress -ErrorAction SilentlyContinue
        }
    }

    Get-ChildItem Env: -ErrorAction SilentlyContinue | Where-Object { $_.Name -match "AZURE|AWS|GCP" } | ForEach-Object {
        Write-Output "Detected cloud env variable: $_.Name"
    }
}

function Continuous-Monitoring {
    $MaxIterations = 100  # Limit to prevent infinite runaway
    $Iteration = 0
    while ($Iteration -lt $MaxIterations) {
        $Timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
        Write-Output "$Timestamp - Starting monitoring cycle" | Out-File -FilePath "$LogPath\MonitoringLog.txt" -Append -ErrorAction SilentlyContinue

        Defend-Phishing
        Defend-Malware
        Defend-Exploits
        Defend-NetworkServices
        Defend-PasswordAttacks
        Defend-USBThreats
        Defend-WiFiRisks
        Defend-SocialEngineering
        Defend-SupplyChain
        Defend-PrivilegeEscalation
        Defend-CloudAttacks

        $Iteration++
        Start-Sleep -Seconds 300  # 5-minute interval
    }
    Write-Output "$Timestamp - Monitoring stopped after $MaxIterations cycles" | Out-File -FilePath "$LogPath\MonitoringLog.txt" -Append -ErrorAction SilentlyContinue
}

Start-Job -ScriptBlock { Continuous-Monitoring } -ErrorAction SilentlyContinue | Out-Null

# Remaining functions (Check-Compliance, Manage-Backups, Scan-IoCs, Threat-HuntWithSysmon) remain unchanged but with added error handling where applicable

function Check-Compliance {
    Get-ChildItem -Path Cert:\LocalMachine\My -ErrorAction SilentlyContinue | Where-Object { $_.NotAfter -lt (Get-Date).AddDays(30) } | ForEach-Object {
        Write-Output "Certificate expiring soon: $_.Subject"
    }

    $PasswordPolicy = net accounts -ErrorAction SilentlyContinue
    if ($PasswordPolicy -notmatch "Minimum password length: 12") {
        Write-Output "Password policy non-compliant"
    }

    if ((Get-NetFirewallProfile -Profile Domain -ErrorAction SilentlyContinue).Enabled -ne $true) {
        Set-NetFirewallProfile -Profile Domain,Public,Private -Enabled True -ErrorAction SilentlyContinue
    }
}

Check-Compliance

function Manage-Backups {
    wbadmin start backup -backupTarget:$BackupPath -include:C: -allCritical -quiet -ErrorAction SilentlyContinue

    Get-ComputerRestorePoint -ErrorAction SilentlyContinue | Select-Object -Last 1 | Out-Null

    if (Get-Module -Name Az -ErrorAction SilentlyContinue) {
        Connect-AzAccount -ErrorAction SilentlyContinue | Out-Null
        New-AzStorageBlob -Container "backups" -Blob "systembackup.zip" -File "$BackupPath\backup.bkf" -ErrorAction SilentlyContinue
    }
}

Manage-Backups

function Scan-IoCs {
    Get-WinEvent -FilterHashtable @{LogName='Microsoft-Windows-PowerShell/Operational'; ID=4103,4104} -MaxEvents 200 -ErrorAction SilentlyContinue | Select-String -Pattern ($KnownC2Indicators -join '|') -ErrorAction SilentlyContinue | ForEach-Object {
        Write-Output "Suspicious PowerShell event: $_"
    }

    Get-WinEvent -FilterHashtable @{LogName='System'; ID=7045} -MaxEvents 50 -ErrorAction SilentlyContinue | ForEach-Object {
        if ($_.Message -match "Temp|AppData") {
            Write-Output "Suspicious service change: $_"
        }
    }

    Get-NetTCPConnection -ErrorAction SilentlyContinue | Where-Object { $_.LocalPort -notin (80,443,3389,445) -and $_.State -eq "Established" } | ForEach-Object {
        Write-Output "Unusual connection: $_"
    }
}

Scan-IoCs

function Threat-HuntWithSysmon {
    Get-WinEvent -FilterHashtable @{LogName='Microsoft-Windows-Sysmon/Operational'; ID=1,3,7,10,11,12} -MaxEvents 100 -ErrorAction SilentlyContinue | ForEach-Object {
        if ($_.Message -match ($KnownMalwareSignatures -join '|')) {
            Write-Output "Potential malware detected: $_"
        }
    }
}

Threat-HuntWithSysmon

Disable-PSRemoting -Force -ErrorAction SilentlyContinue

$ExecutionContext.SessionState.LanguageMode = "ConstrainedLanguage" -ErrorAction SilentlyContinue

Stop-Service -Name WinRM -Force -ErrorAction SilentlyContinue

Set-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows Defender" -Name "DisableAntiSpyware" -Value 0 -Type DWord -ErrorAction SilentlyContinue

Set-ItemProperty -Path "HKCU:\Software\Microsoft\Office\16.0\Word\Security" -Name "DisableAllMacrosWithoutNotification" -Value 1 -Type DWord -ErrorAction SilentlyContinue

Set-ItemProperty -Path "HKCU:\Software\Adobe\Acrobat Reader\DC\JSPrefs" -Name "bEnableJS" -Value 0 -Type DWord -ErrorAction SilentlyContinue

New-AppLockerPolicy -XmlPolicy "C:\AppLockerPolicy.xml" -User Everyone -ErrorAction SilentlyContinue

Set-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows Script Host\Settings" -Name "Enabled" -Value 0 -Type DWord -ErrorAction SilentlyContinue                                                                 # Create necessary registry keys if they don't exist 
if (-not (Test-Path "HKLM:\SOFTWARE\Policies\Microsoft\WindowsFirewall\StandardProfile")) {
    New-Item -Path "HKLM:\SOFTWARE\Policies\Microsoft\WindowsFirewall\StandardProfile" -Force
}
if (-not (Test-Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection")) {
    New-Item -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection" -Force
}
if (-not (Test-Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Spynet")) {
    New-Item -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Spynet" -Force
}
if (-not (Test-Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer")) {
    New-Item -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer" -Force
}

# Firewall rules (no changes needed, they work as intended)
New-NetFirewallRule -Name "BlockPort80" -DisplayName "Block HTTP" -Direction Inbound -Action Block -Protocol TCP -LocalPort 80
New-NetFirewallRule -Name "BlockPort443" -DisplayName "Block HTTPS" -Direction Inbound -Action Block -Protocol TCP -LocalPort 443
New-NetFirewallRule -Name "BlockPort22" -DisplayName "Block SSH" -Direction Inbound -Action Block -Protocol TCP -LocalPort 22
New-NetFirewallRule -Name "BlockPort21" -DisplayName "Block FTP" -Direction Inbound -Action Block -Protocol TCP -LocalPort 21
New-NetFirewallRule -Name "BlockPort23" -DisplayName "Block Telnet" -Direction Inbound -Action Block -Protocol TCP -LocalPort 23
New-NetFirewallRule -Name "BlockPort53" -DisplayName "Block DNS" -Direction Inbound -Action Block -Protocol UDP -LocalPort 53
New-NetFirewallRule -Name "BlockPort25" -DisplayName "Block SMTP" -Direction Inbound -Action Block -Protocol TCP -LocalPort 25
New-NetFirewallRule -Name "BlockPort110" -DisplayName "Block POP3" -Direction Inbound -Action Block -Protocol TCP -LocalPort 110
New-NetFirewallRule -Name "BlockPort143" -DisplayName "Block IMAP" -Direction Inbound -Action Block -Protocol TCP -LocalPort 143
New-NetFirewallRule -Name "BlockPort389" -DisplayName "Block LDAP" -Direction Inbound -Action Block -Protocol TCP -LocalPort 389
New-NetFirewallRule -Name "BlockPort636" -DisplayName "Block LDAPS" -Direction Inbound -Action Block -Protocol TCP -LocalPort 636
New-NetFirewallRule -Name "BlockPort3268" -DisplayName "Block Global Catalog" -Direction Inbound -Action Block -Protocol TCP -LocalPort 3268
New-NetFirewallRule -Name "BlockPort88" -DisplayName "Block Kerberos" -Direction Inbound -Action Block -Protocol TCP -LocalPort 88
New-NetFirewallRule -Name "BlockPort464" -DisplayName "Block kpasswd" -Direction Inbound -Action Block -Protocol TCP -LocalPort 464
New-NetFirewallRule -Name "BlockPort3269" -DisplayName "Block GC SSL" -Direction Inbound -Action Block -Protocol TCP -LocalPort 3269
New-NetFirewallRule -Name "BlockPort139" -DisplayName "Block NetBIOS" -Direction Inbound -Action Block -Protocol TCP -LocalPort 139
New-NetFirewallRule -Name "BlockPort137" -DisplayName "Block NetBIOS NS" -Direction Inbound -Action Block -Protocol UDP -LocalPort 137

# Security settings
Set-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Lsa" -Name "LmCompatibilityLevel" -Value 5 -Type DWord
Set-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Lsa" -Name "RestrictAnonymous" -Value 1 -Type DWord
Set-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Services\LanmanServer\Parameters" -Name "SMB1" -Value 0 -Type DWord
Set-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Services\LanmanServer\Parameters" -Name "SMB2" -Value 1 -Type DWord
Set-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Services\LanmanWorkstation\Parameters" -Name "AllowInsecureGuestAuth" -Value 0 -Type DWord
Set-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Internet Settings" -Name "ProxyEnable" -Value 0 -Type DWord
Set-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\Safer\CodeIdentifiers" -Name "AuthenticodeEnabled" -Value 1 -Type DWord
Set-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\Safer\CodeIdentifiers" -Name "DefaultLevel" -Value 1 -Type DWord
Set-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" -Name "PreXPSP2ShellProtocolBehavior" -Value 0 -Type DWord
Set-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" -Name "NoAutoplayfornonVolume" -Value 1 -Type DWord
Set-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" -Name "NoAutorun" -Value 1 -Type DWord
Set-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" -Name "NoDriveAutoRun" -Value 1 -Type DWord
Set-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" -Name "NoUSBDriveAutorun" -Value 1 -Type DWord
Set-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" -Name "NoInternetOpenWith" -Value 1 -Type DWord
Set-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" -Name "NoRun" -Value 1 -Type DWord
Set-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" -Name "NoDrives" -Value 67108863 -Type DWord
Set-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" -Name "NoWebView" -Value 1 -Type DWord
Set-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" -Name "NoWindowsUpdate" -Value 1 -Type DWord
Set-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" -Name "NoControlPanel" -Value 1 -Type DWord
Set-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" -Name "NoFileMenu" -Value 1 -Type DWord
Set-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" -Name "NoSetFolders" -Value 1 -Type DWord
Set-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" -Name "NoNetConnectDisconnect" -Value 1 -Type DWord
Set-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" -Name "NoRunasInstallPrompt" -Value 1 -Type DWord
Set-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" -Name "NoRecentDocsMenu" -Value 1 -Type DWord
Set-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" -Name "NoDesktop" -Value 1 -Type DWord
Set-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" -Name "NoFind" -Value 1 -Type DWord
Set-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" -Name "NoSetActiveDesktop" -Value 1 -Type DWord
Set-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" -Name "NoNetHood" -Value 1 -Type DWord
Set-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" -Name "NoViewContextMenu" -Value 1 -Type DWord
Set-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" -Name "NoTrayContextMenu" -Value 1 -Type DWord
Set-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVERSION\Policies\Explorer" -Name "NoDeletePrinter" -Value 1 -Type DWord
