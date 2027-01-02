Add-Type -AssemblyName PresentationFramework -ErrorAction Stop
try { Import-Module "$env:SystemRoot\System32\WindowsPowerShell\v1.0\Modules\ActiveDirectory\ActiveDirectory.psd1" -ErrorAction Stop }
catch {
    [Windows.MessageBox]::Show('Active Directory tools are unavailable. Verify RSAT and try again.',
        'Active Directory Investigation Console', 'OK', 'Error') | Out-Null
    return
}

$lookupCards = @(
    @('User', 'User Lookup', 'Exact user ID or email address', 256),
    @('Device', 'Device Lookup', 'Exact computer name', 64),
    @('Group', 'AD Group Lookup', 'Exact AD group identity', 256)
) | ForEach-Object {
@'
                    <TextBlock Text="{1}" FontSize="14" FontWeight="SemiBold"/>
                    <TextBlock Text="{2}" FontSize="11" Foreground="#64748B" Margin="0,4,0,8"/>
                    <DockPanel>
                        <Button x:Name="{0}Button" DockPanel.Dock="Right" Width="80" Content="Search" Margin="8,0,0,0" Style="{{StaticResource Primary}}"/>
                        <TextBox x:Name="{0}Input" Style="{{StaticResource Input}}" MaxLength="{3}"/>
                    </DockPanel>
'@ -f $_[0], $_[1], $_[2], $_[3]
}

$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Active Directory Investigation Console"
        Width="1040" Height="630" MinWidth="900" MinHeight="550"
        WindowStartupLocation="CenterScreen"
        Background="#F4F6F8" FontFamily="Segoe UI" FontSize="13">
    <Window.Resources>
        <Style x:Key="Card" TargetType="Border"><Setter Property="Background" Value="White"/><Setter Property="BorderBrush" Value="#D7DEE8"/><Setter Property="BorderThickness" Value="1"/><Setter Property="CornerRadius" Value="8"/><Setter Property="Padding" Value="22"/></Style>
        <Style x:Key="Input" TargetType="TextBox"><Setter Property="Height" Value="38"/><Setter Property="Padding" Value="10,7"/><Setter Property="BorderBrush" Value="#CBD5E1"/><Setter Property="VerticalContentAlignment" Value="Center"/></Style>
        <Style x:Key="Primary" TargetType="Button"><Setter Property="Height" Value="38"/><Setter Property="Background" Value="#2563EB"/><Setter Property="Foreground" Value="White"/><Setter Property="BorderThickness" Value="0"/><Setter Property="FontWeight" Value="SemiBold"/></Style>
        <Style x:Key="Secondary" TargetType="Button"><Setter Property="Height" Value="36"/><Setter Property="Padding" Value="15,0"/><Setter Property="Background" Value="White"/><Setter Property="BorderBrush" Value="#CBD5E1"/><Setter Property="Foreground" Value="#334155"/></Style>
    </Window.Resources>

    <Grid>
        <Grid.RowDefinitions><RowDefinition Height="88"/><RowDefinition Height="*"/></Grid.RowDefinitions>

        <Border Grid.Row="0" Background="White" BorderBrush="#D7DEE8" BorderThickness="0,0,0,1">
            <TextBlock Text="Active Directory Investigation Console" FontSize="23" FontWeight="SemiBold" Foreground="#0F172A"
                       HorizontalAlignment="Center" VerticalAlignment="Center"/>
        </Border>

        <Grid Grid.Row="1" Margin="28,22,28,28">
            <Grid.ColumnDefinitions><ColumnDefinition Width="370"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>

            <Border Grid.Column="0" Style="{StaticResource Card}">
                <StackPanel>
                    <TextBlock Text="LOOKUPS" FontSize="11" FontWeight="Bold" Foreground="#64748B" Margin="0,0,0,18"/>

                    <!-- LookupCards -->
                </StackPanel>
            </Border>

            <Border Grid.Column="1" Margin="20,0,0,0" Style="{StaticResource Card}">
                <Grid>
                    <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
                    <Grid>
                        <TextBlock Text="RESULT" FontSize="11" FontWeight="Bold" Foreground="#64748B"/>
                        <Border x:Name="StatusBadge" HorizontalAlignment="Right" Background="#F1F5F9" CornerRadius="12" Padding="11,4">
                            <TextBlock x:Name="StatusBadgeText" Text="READY" FontSize="10" FontWeight="Bold" Foreground="#475569"/>
                        </Border>
                    </Grid>
                    <TextBlock x:Name="ResultTitle" Grid.Row="1" Text="Ready for a lookup" Margin="0,22,0,10" FontSize="18" FontWeight="SemiBold"/>
                    <TextBox x:Name="ResultText" Grid.Row="2" IsReadOnly="True"
                             Text="Go Hunt."
                             TextWrapping="Wrap" VerticalScrollBarVisibility="Auto" Padding="14"
                             Background="#F8FAFC" BorderBrush="#D7DEE8" FontFamily="Consolas" FontSize="12.5"/>
                    <StackPanel Grid.Row="3" Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,16,0,0">
                        <Button x:Name="CopyButton" Content="Copy Result" IsEnabled="False" Style="{StaticResource Secondary}"/>
                        <Button x:Name="ClearButton" Content="Clear" Margin="8,0,0,0" Style="{StaticResource Secondary}"/>
                    </StackPanel>
                </Grid>
            </Border>
        </Grid>
    </Grid>
</Window>
'@.Replace('<!-- LookupCards -->', ($lookupCards -join '<Border Height="1" Background="#E2E8F0" Margin="0,19"/>'))

$window = [Windows.Markup.XamlReader]::Parse($xaml)

foreach ($name in 'UserInput', 'UserButton', 'DeviceInput', 'DeviceButton',
    'GroupInput', 'GroupButton', 'StatusBadge', 'StatusBadgeText',
    'ResultTitle', 'ResultText', 'CopyButton', 'ClearButton') {
    Set-Variable -Name $name -Value $window.FindName($name)
}

$brush = New-Object Windows.Media.BrushConverter
$styles = @{ Ready = @('#F1F5F9','#475569','READY'); Processing = @('#DBEAFE','#1D4ED8','SEARCHING'); Success = @('#DCFCE7','#166534','FOUND'); Warning = @('#FEF3C7','#92400E','REVIEW'); Error = @('#FEE2E2','#991B1B','ERROR') }
function Set-Result($State, $Title, $Text) {
    $style = $styles[$State]
    $StatusBadge.Background = $brush.ConvertFromString($style[0])
    $StatusBadgeText.Foreground = $brush.ConvertFromString($style[1])
    $StatusBadgeText.Text = $style[2]
    $ResultTitle.Text = $Title
    $ResultText.Text = $Text
    $CopyButton.IsEnabled = $State -eq 'Success'
}

function ConvertTo-LdapFilter([string]$Text) {
    $Text.Replace('\', '\5c').Replace('*', '\2a').Replace('(', '\28').Replace(')', '\29').Replace("`0", '\00')
}

$worker = {
    param($Kind, $Query)
    $ErrorActionPreference = 'Stop'
    Import-Module "$env:SystemRoot\System32\WindowsPowerShell\v1.0\Modules\ActiveDirectory\ActiveDirectory.psd1" -ErrorAction Stop
    function Get-OuInfo($dn) {
        $ous = @([regex]::Matches($dn, '(?:^|[,+])([^=,+]+)=((?:\\.|[^,+\\])*)') | Where-Object { $_.Groups[1].Value -ieq 'OU' } | ForEach-Object {
            [regex]::Replace($_.Groups[2].Value, '(?:\\[0-9a-fA-F]{2})+|\\(.)', {
                param($m)
                if ($m.Groups[1].Success) { return $m.Groups[1].Value }
                [Text.Encoding]::UTF8.GetString([byte[]]@([regex]::Matches($m.Value, '[0-9a-fA-F]{2}') | ForEach-Object { [Convert]::ToByte($_.Value, 16) }))
            })
        })
        if (-not $ous) { return @('Not available', 'Not available') }
        $path = @($ous); [array]::Reverse($path); @($ous[-1], ($path -join ' > '))
    }
    function ConvertTo-LdapFilter([string]$Text) {
        $Text.Replace('\', '\5c').Replace('*', '\2a').Replace('(', '\28').Replace(')', '\29').Replace("`0", '\00')
    }
    function Format-AdError($ErrorRecord) {
        $ex = $ErrorRecord.Exception
        if ($ex -is [Microsoft.ActiveDirectory.Management.ADServerDownException]) { return 'Domain controller unreachable.' }
        if ($ex -is [System.UnauthorizedAccessException]) { return 'Access denied by Active Directory.' }
        return 'Active Directory could not complete the lookup.'
    }
    switch ($Kind) {
        'User' {
            try {
                $escaped = ConvertTo-LdapFilter $Query
                $users = @(Get-ADUser -LDAPFilter "(|(sAMAccountName=$escaped)(mail=$escaped)(userPrincipalName=$escaped))" -Properties Department,mail -ResultSetSize 2 -ErrorAction Stop)
                if ($users.Count -ne 1) { return [pscustomobject]@{ State = 'Warning'; Title = 'User not found'; Text = 'No unique user matched that user or email address.' } }
                $user = $users[0]
                $department = if ($user.Department) { $user.Department } else { 'Not available' }
                $email = if ($user.mail) { $user.mail } else { 'Not available' }
                $ou = Get-OuInfo $user.DistinguishedName
                $text = "user             : $($user.SamAccountName)`r`nDepartment          : $department`r`nEmail               : $email"
                if ($ou[1] -ne 'Not available') { $text += "`r`nOU Path             : $($ou[1])" }
                return [pscustomobject]@{ State = 'Success'; Title = 'User found'; Text = $text }
            } catch {
                return [pscustomobject]@{ State = 'Error'; Title = 'User lookup failed'; Text = (Format-AdError $_) }
            }
        }
        'Device' {
            try {
                $clean = $Query.Trim()
                $short = ($clean -split '\.')[0].TrimEnd('$')
                $escClean = ConvertTo-LdapFilter $clean
                $escShort = ConvertTo-LdapFilter $short
                $filter = if ($clean.Contains('.')) { "(|(dNSHostName=$escClean)(name=$escShort)(sAMAccountName=$escShort`$))" } else { "(|(name=$escShort)(sAMAccountName=$escShort`$))" }
                $computers = @(Get-ADComputer -LDAPFilter $filter -ResultSetSize 2 -ErrorAction Stop)
                if ($computers.Count -eq 0) { return [pscustomobject]@{ State = 'Warning'; Title = 'Computer not found'; Text = 'No Active Directory computer matched that name.' } }
                if ($computers.Count -gt 1) { return [pscustomobject]@{ State = 'Warning'; Title = 'Multiple computers matched'; Text = 'Enter the exact computer name or FQDN.' } }
                $computer = $computers[0]
                $ou = Get-OuInfo $computer.DistinguishedName
                $text = "Computer Name       : $($computer.Name)`r`nPossible Department : $($ou[0])`r`nOU Path             : $($ou[1])`r`nDistinguished Name  : $($computer.DistinguishedName)"
                return [pscustomobject]@{ State = 'Success'; Title = 'Computer found'; Text = $text }
            } catch {
                return [pscustomobject]@{ State = 'Error'; Title = 'Computer lookup failed'; Text = (Format-AdError $_) }
            }
        }
        'Group' {
            try {
                $group = Get-ADGroup -Identity $Query -Properties DistinguishedName -ErrorAction Stop
                return [pscustomobject]@{ State = 'Success'; Title = 'AD Group found'; Text = $group.DistinguishedName }
            } catch [Microsoft.ActiveDirectory.Management.ADIdentityNotFoundException] {
                return [pscustomobject]@{ State = 'Warning'; Title = 'AD Group not found'; Text = 'No Active Directory group matched that identity.' }
            } catch {
                return [pscustomobject]@{ State = 'Error'; Title = 'AD Group lookup failed'; Text = (Format-AdError $_) }
            }
        }
    }
}

$timer = [Windows.Threading.DispatcherTimer]::new()
$timer.Interval = [TimeSpan]::FromMilliseconds(120)
$script:job = $null; $script:pendingJob = $null
function Set-ControlsEnabled([bool]$Enabled) {
    foreach ($button in @($UserButton, $DeviceButton, $GroupButton, $ClearButton)) { $button.IsEnabled = $Enabled }
}
function Start-Lookup([string]$Kind, [string]$Query) {
    if ($script:job) { return }
    Set-ControlsEnabled $false
    Set-Result Processing 'Searching Active Directory' 'Running read-only query...'
    try {
        $script:job = [PowerShell]::Create()
        $null = $script:job.AddScript($worker.ToString()).AddArgument($Kind).AddArgument($Query)
        $script:pendingJob = $script:job.BeginInvoke()
        $timer.Start()
    } catch {
        if ($script:job) { $script:job.Dispose(); $script:job = $null }
        Set-Result Error 'Lookup failed' 'Could not start the background Active Directory query.'
        Set-ControlsEnabled $true
    }
}
$timer.Add_Tick({
    if (-not $script:pendingJob.IsCompleted) { return }
    $timer.Stop()
    try {
        $out = @($script:job.EndInvoke($script:pendingJob)) | Select-Object -Last 1
        if ($out) { Set-Result $out.State $out.Title $out.Text }
        else { Set-Result Error 'Lookup failed' 'Active Directory did not return a result.' }
    } catch { Set-Result Error 'Lookup failed' 'Active Directory could not complete the lookup.' }
    finally { $script:job.Dispose(); $script:job = $null; $script:pendingJob = $null; Set-ControlsEnabled $true }
})

$UserButton.Add_Click({
    $value = $UserInput.Text.Trim()
    if (-not $value) { Set-Result Warning 'Input required' 'Enter a user or email address.'; return }
    Start-Lookup 'User' $value
})

$DeviceButton.Add_Click({
    $name = $DeviceInput.Text.Trim()
    if (-not $name) { Set-Result Warning 'Input required' 'Enter a computer name.'; return }
    Start-Lookup 'Device' $name
})

$GroupButton.Add_Click({
    $name = $GroupInput.Text.Trim()
    if (-not $name) { Set-Result Warning 'Input required' 'Enter an AD group identity.'; return }
    Start-Lookup 'Group' $name
})

$CopyButton.Add_Click({
    try { [Windows.Clipboard]::SetText($ResultText.Text) }
    catch { Set-Result Warning 'Clipboard busy' 'Could not copy to the Windows clipboard. Try again.' }
})

$ClearButton.Add_Click({
    $UserInput.Clear(); $DeviceInput.Clear(); $GroupInput.Clear()
    Set-Result Ready 'Ready for a lookup' 'Go Hunt.'
})

$window.Add_Closing({
    $timer.Stop()
    if ($script:job) { try { $script:job.Stop() } catch {}; $script:job.Dispose(); $script:job = $null }
})
$window.Add_ContentRendered({ $UserInput.Focus() | Out-Null })
[void]$window.ShowDialog()
