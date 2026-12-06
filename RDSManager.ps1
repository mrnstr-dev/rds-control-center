[CmdletBinding()]
param([string]$RecoverySid = '')
# Optional maintenance mode: only one explicitly authorized domain SID per process.
# Default launch remains read-only for FSLogix. No automatic account/LSA changes.
if ($RecoverySid -ne '' -and $RecoverySid -notmatch '^S-1-5-21-(?:[0-9]+-){3}[0-9]+$') { throw 'Invalid maintenance SID.' }

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName Microsoft.VisualBasic

[System.Windows.Forms.Application]::EnableVisualStyles()

# --- C# КЛАССЫ: DWM DARK TITLEBAR, КАРТОЧКИ И КАСТОМНЫЙ ТЕМНЫЙ РЕНДЕРЕР МЕНЮ ---
$csharpUiHelpers = @"
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Runtime.InteropServices;
using System.Windows.Forms;

public class DarkUI {
    [DllImport("dwmapi.dll")]
    private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);

    public static void UseImmersiveDarkMode(IntPtr handle) {
        try {
            int useDark = 1;
            DwmSetWindowAttribute(handle, 20, ref useDark, sizeof(int));
            DwmSetWindowAttribute(handle, 19, ref useDark, sizeof(int));
        } catch {}
    }

    public static GraphicsPath GetRoundedRect(Rectangle bounds, int radius) {
        int d = radius * 2;
        GraphicsPath path = new GraphicsPath();
        if (radius <= 0) { path.AddRectangle(bounds); return path; }
        path.AddArc(bounds.X, bounds.Y, d, d, 180, 90);
        path.AddArc(bounds.Right - d, bounds.Y, d, d, 270, 90);
        path.AddArc(bounds.Right - d, bounds.Bottom - d, d, d, 0, 90);
        path.AddArc(bounds.X, bounds.Bottom - d, d, d, 90, 90);
        path.CloseFigure();
        return path;
    }
}

public class KpiCardPanel : Panel {
    public string TitleText { get; set; }
    public string ValueText { get; set; }
    public string SubText   { get; set; }
    public Color AccentColor { get; set; }
    public Color SubColor    { get; set; }
    public Color NormalBg    { get; set; }
    public Color HoverBg     { get; set; }
    private bool isHovered = false;

    public KpiCardPanel() {
        this.DoubleBuffered = true;
        this.Cursor = Cursors.Hand;
    }

    protected override void OnMouseEnter(EventArgs e) {
        isHovered = true;
        this.Invalidate();
        base.OnMouseEnter(e);
    }

    protected override void OnMouseLeave(EventArgs e) {
        isHovered = false;
        this.Invalidate();
        base.OnMouseLeave(e);
    }

    protected override void OnPaint(PaintEventArgs e) {
        Graphics g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.ClearTypeGridFit;

        Rectangle rect = new Rectangle(0, 0, this.Width - 1, this.Height - 1);
        using (SolidBrush bgBrush = new SolidBrush(isHovered ? HoverBg : NormalBg)) {
            g.FillRectangle(bgBrush, this.ClientRectangle);
        }

        using (SolidBrush topBar = new SolidBrush(AccentColor)) {
            g.FillRectangle(topBar, 0, 0, this.Width, 4);
        }

        using (Pen borderPen = new Pen(isHovered ? AccentColor : Color.FromArgb(45, 58, 82), 1)) {
            g.DrawRectangle(borderPen, rect);
        }

        using (Font fTitle = new Font("Segoe UI Semibold", 8.5f, FontStyle.Bold))
        using (Font fVal   = new Font("Segoe UI", 18.5f, FontStyle.Bold))
        using (Font fSub   = new Font("Segoe UI Semibold", 8.5f, FontStyle.Regular)) {
            TextRenderer.DrawText(g, TitleText, fTitle, new Point(14, 11), Color.FromArgb(148, 163, 184));
            TextRenderer.DrawText(g, ValueText, fVal,   new Point(12, 28), Color.FromArgb(241, 245, 249));
            TextRenderer.DrawText(g, SubText,   fSub,   new Point(14, 66), SubColor);
        }
    }
}

public class DarkColorTable : ProfessionalColorTable {
    public override Color ToolStripDropDownBackground { get { return Color.FromArgb(15, 23, 42); } }
    public override Color ImageMarginGradientBegin    { get { return Color.FromArgb(15, 23, 42); } }
    public override Color ImageMarginGradientMiddle   { get { return Color.FromArgb(15, 23, 42); } }
    public override Color ImageMarginGradientEnd      { get { return Color.FromArgb(15, 23, 42); } }
    public override Color MenuBorder                  { get { return Color.FromArgb(51, 65, 85); } }
    public override Color MenuItemBorder              { get { return Color.FromArgb(56, 189, 248); } }
    public override Color MenuItemSelected            { get { return Color.FromArgb(30, 58, 138); } }
    public override Color SeparatorDark               { get { return Color.FromArgb(51, 65, 85); } }
    public override Color SeparatorLight              { get { return Color.FromArgb(30, 41, 59); } }
}

public class DarkMenuRenderer : ToolStripProfessionalRenderer {
    public DarkMenuRenderer() : base(new DarkColorTable()) {}
    protected override void OnRenderItemText(ToolStripItemTextRenderEventArgs e) {
        e.TextColor = e.Item.Selected ? Color.White : Color.FromArgb(226, 232, 240);
        base.OnRenderItemText(e);
    }
}
"@
Add-Type -TypeDefinition $csharpUiHelpers -ReferencedAssemblies System.Windows.Forms, System.Drawing

# --- ЦВЕТОВАЯ ПАЛИТРА ---
$clrBgMain      = [System.Drawing.Color]::FromArgb(11, 15, 25)
$clrBgSurface   = [System.Drawing.Color]::FromArgb(17, 24, 39)
$clrBgCard      = [System.Drawing.Color]::FromArgb(30, 41, 59)
$clrBgCardHover = [System.Drawing.Color]::FromArgb(42, 56, 80)
$clrBgInput     = [System.Drawing.Color]::FromArgb(15, 23, 42)
$clrBorder      = [System.Drawing.Color]::FromArgb(51, 65, 85)
$clrTextPrimary = [System.Drawing.Color]::FromArgb(241, 245, 249)
$clrTextMuted   = [System.Drawing.Color]::FromArgb(148, 163, 184)
$clrAccentBlue  = [System.Drawing.Color]::FromArgb(56, 189, 248)
$clrAccentGreen = [System.Drawing.Color]::FromArgb(34, 197, 94)
$clrAccentAmber = [System.Drawing.Color]::FromArgb(245, 158, 11)
$clrAccentPurp  = [System.Drawing.Color]::FromArgb(168, 85, 247)
$clrAccentRed   = [System.Drawing.Color]::FromArgb(239, 68, 68)

# --- RBAC policy (local configuration; server permissions remain authoritative) ---
$wtsSource = @'
using System;

// Native WTS API; no elevation, alternate credentials or permission bypass.
public static class RdsWts {
    [System.Runtime.InteropServices.StructLayout(System.Runtime.InteropServices.LayoutKind.Sequential)]
    private struct Entry { public int Id; public IntPtr Name; public int State; }
    [System.Runtime.InteropServices.StructLayout(System.Runtime.InteropServices.LayoutKind.Sequential, CharSet=System.Runtime.InteropServices.CharSet.Unicode)]
    private struct Info {
        public int State, Id, InBytes, OutBytes, InFrames, OutFrames, InCompressed, OutCompressed;
        [System.Runtime.InteropServices.MarshalAs(System.Runtime.InteropServices.UnmanagedType.ByValTStr, SizeConst=32)] public string Station;
        [System.Runtime.InteropServices.MarshalAs(System.Runtime.InteropServices.UnmanagedType.ByValTStr, SizeConst=17)] public string Domain;
        [System.Runtime.InteropServices.MarshalAs(System.Runtime.InteropServices.UnmanagedType.ByValTStr, SizeConst=21)] public string User;
        public long Connect, Disconnect, LastInput, Logon, Current;
    }
    [System.Runtime.InteropServices.DllImport("wtsapi32.dll", CharSet=System.Runtime.InteropServices.CharSet.Unicode, SetLastError=true)]
    private static extern IntPtr WTSOpenServerW(string host);
    [System.Runtime.InteropServices.DllImport("wtsapi32.dll")] private static extern void WTSCloseServer(IntPtr h);
    [System.Runtime.InteropServices.DllImport("wtsapi32.dll")] private static extern void WTSFreeMemory(IntPtr p);
    [System.Runtime.InteropServices.DllImport("wtsapi32.dll", SetLastError=true)] private static extern bool WTSEnumerateSessionsW(IntPtr h, int r, int v, out IntPtr p, out int n);
    [System.Runtime.InteropServices.DllImport("wtsapi32.dll", SetLastError=true)] private static extern bool WTSQuerySessionInformationW(IntPtr h, int id, int cls, out IntPtr p, out int n);
    [System.Runtime.InteropServices.DllImport("wtsapi32.dll", SetLastError=true)] private static extern bool WTSDisconnectSession(IntPtr h, int id, bool wait);
    [System.Runtime.InteropServices.DllImport("wtsapi32.dll", SetLastError=true)] private static extern bool WTSLogoffSession(IntPtr h, int id, bool wait);
    [System.Runtime.InteropServices.DllImport("wtsapi32.dll", CharSet=System.Runtime.InteropServices.CharSet.Unicode, SetLastError=true)]
    private static extern bool WTSSendMessageW(IntPtr h, int id, string title, int titleBytes, string msg, int msgBytes, int style, int timeout, out int response, bool wait);
    public sealed class Session {
        public int Id {get;set;} public int State {get;set;} public string User {get;set;} public string Domain {get;set;}
        public DateTime Logon {get;set;} public int Idle {get;set;}
    }
    private static System.ComponentModel.Win32Exception Error() { return new System.ComponentModel.Win32Exception(System.Runtime.InteropServices.Marshal.GetLastWin32Error()); }
    private static IntPtr Open(string host) { IntPtr h=WTSOpenServerW(host); if(h==IntPtr.Zero) throw Error(); return h; }
    private static string Text(IntPtr h,int id,int cls) {
        IntPtr p; int n;
        if(!WTSQuerySessionInformationW(h,id,cls,out p,out n)) throw Error();
        try { return p==IntPtr.Zero || n<2 ? "" : System.Runtime.InteropServices.Marshal.PtrToStringUni(p,n/2).TrimEnd('\0'); }
        finally { if(p!=IntPtr.Zero) WTSFreeMemory(p); }
    }
    private static Session Read(IntPtr h,int id) {
        string user=Text(h,id,5); if(String.IsNullOrWhiteSpace(user)) return null;
        string domain=Text(h,id,7);
        IntPtr p; int n;
        if(!WTSQuerySessionInformationW(h,id,24,out p,out n)) throw Error();
        try {
            if(p==IntPtr.Zero || n<System.Runtime.InteropServices.Marshal.SizeOf(typeof(Info))) throw new InvalidOperationException("Invalid WTS information size");
            Info i=(Info)System.Runtime.InteropServices.Marshal.PtrToStructure(p,typeof(Info));
            if(i.Id!=id || i.Logon<=0) throw new InvalidOperationException("Invalid WTS session identity");
            double idle=i.LastInput>=i.Logon && i.Current>=i.LastInput ? (i.Current-i.LastInput)/600000000.0 : -1;
            return new Session { Id=id, State=i.State, User=user, Domain=domain, Logon=DateTime.FromFileTime(i.Logon), Idle=idle>=0 && idle<=Int32.MaxValue ? (int)idle : -1 };
        } finally { if(p!=IntPtr.Zero) WTSFreeMemory(p); }
    }
    public static Session[] List(string host) {
        IntPtr h=Open(host), p=IntPtr.Zero;
        try {
            int n; if(!WTSEnumerateSessionsW(h,0,1,out p,out n)) throw Error();
            var list=new System.Collections.Generic.List<Session>();
            int size=System.Runtime.InteropServices.Marshal.SizeOf(typeof(Entry));
            for(int j=0;j<n;j++) {
                Entry e=(Entry)System.Runtime.InteropServices.Marshal.PtrToStructure(IntPtr.Add(p,j*size),typeof(Entry));
                if(e.Id<=0 || (e.State!=0 && e.State!=1 && e.State!=4)) continue;
                Session x=Read(h,e.Id); if(x!=null) list.Add(x);
            }
            return list.ToArray();
        } finally { if(p!=IntPtr.Zero) WTSFreeMemory(p); WTSCloseServer(h); }
    }
    // Audit-only enumeration: do not skip transitional session states as the UI list does.
    public static Session[] ListForProfileAudit(string host) {
        IntPtr h=Open(host), p=IntPtr.Zero;
        try {
            int n; if(!WTSEnumerateSessionsW(h,0,1,out p,out n)) throw Error();
            if(n<0 || (n>0 && p==IntPtr.Zero)) throw new InvalidOperationException("Invalid WTS enumeration");
            var list=new System.Collections.Generic.List<Session>();
            int size=System.Runtime.InteropServices.Marshal.SizeOf(typeof(Entry));
            for(int j=0;j<n;j++) {
                Entry e=(Entry)System.Runtime.InteropServices.Marshal.PtrToStructure(IntPtr.Add(p,j*size),typeof(Entry));
                if(e.Id<=0 || e.State==6) continue;
                string user=Text(h,e.Id,5);
                string domain=String.IsNullOrWhiteSpace(user) ? "" : Text(h,e.Id,7);
                list.Add(new Session { Id=e.Id, State=e.State, User=user, Domain=domain, Idle=-1 });
            }
            return list.ToArray();
        } finally { if(p!=IntPtr.Zero) WTSFreeMemory(p); WTSCloseServer(h); }
    }
    private static void Check(IntPtr h,int id,string user,string domain,DateTime logon) {
        Session x=Read(h,id);
        if(x==null || !String.Equals(x.User,user,StringComparison.OrdinalIgnoreCase) || !String.Equals(x.Domain,domain,StringComparison.OrdinalIgnoreCase) || x.Logon!=logon)
            throw new InvalidOperationException("Session changed; refresh the list.");
    }
    public static void Validate(string host,int id,string user,string domain,DateTime logon) {
        IntPtr h=Open(host); try { Check(h,id,user,domain,logon); } finally { WTSCloseServer(h); }
    }
    public static void Act(string host,int id,string user,string domain,DateTime logon,string operation,string msg) {
        IntPtr h=Open(host);
        try {
            Check(h,id,user,domain,logon);
            bool ok;
            if(operation=="disconnect") ok=WTSDisconnectSession(h,id,true);
            else if(operation=="logoff") ok=WTSLogoffSession(h,id,true);
            else if(operation=="message") { int response; string title="RDS Administration"; ok=WTSSendMessageW(h,id,title,title.Length*2,msg,msg.Length*2,0,60,out response,false); }
            else throw new ArgumentException("Unknown operation");
            if(!ok) throw Error();
        } finally { WTSCloseServer(h); }
    }
}
'@
Add-Type -TypeDefinition $wtsSource -ErrorAction Stop

$script:rbacFile = Join-Path $env:ProgramData 'RDSControlCenter\rbac.json'
$script:isFullAdmin = $false
$script:allowedBrokers = @()
$script:branchBrokers = @()
$script:hostsByBroker = @{}
$script:isDeveloper = $false
$script:roleName = 'Branch operator'

function Initialize-Rbac {
    $identity = [System.Security.Principal.WindowsIdentity]::GetCurrent()
    try {
        $principal = New-Object System.Security.Principal.WindowsPrincipal($identity)
        $policy = Get-Content -LiteralPath $script:rbacFile -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        if ($policy.SchemaVersion -ne 3 -or -not $policy.FullAdminSid -or -not $policy.Brokers -or -not $policy.BranchRoles) { throw 'Invalid RBAC policy' }
        $all = @($policy.Brokers | ForEach-Object {
            $name = ([string]$_).Trim().ToLowerInvariant()
            if ($name -notmatch '^[a-z0-9][a-z0-9-]*(\.[a-z0-9][a-z0-9-]*)+$') { throw 'Broker must be a DNS FQDN' }
            $name
        } | Select-Object -Unique)
        $seenHosts = @{}
        foreach ($broker in $all) {
            $entry = @($policy.Farms | Where-Object { $_.Broker -eq $broker })
            if ($entry.Count -ne 1 -or -not $entry[0].Hosts) { throw 'Missing farm host mapping' }
            $hosts = @($entry[0].Hosts | ForEach-Object {
                $name = ([string]$_).Trim().ToLowerInvariant()
                if ($name -notmatch '^[a-z0-9][a-z0-9-]*(\.[a-z0-9][a-z0-9-]*)+$' -or $seenHosts.ContainsKey($name)) { throw 'Invalid or duplicate RDSH host' }
                $seenHosts[$name] = $true
                $name
            })
            $script:hostsByBroker[$broker] = $hosts
        }
        $fullSid = New-Object System.Security.Principal.SecurityIdentifier([string]$policy.FullAdminSid)
        $allowed = @()
        $seen = @{}
        foreach ($role in $policy.BranchRoles) {
            $sid = New-Object System.Security.Principal.SecurityIdentifier([string]$role.GroupSid)
            if ($sid.Value -eq $fullSid.Value -or $seen.ContainsKey($sid.Value)) { throw 'Duplicate role SID' }
            $seen[$sid.Value] = $true
            if (-not $role.Brokers) { throw 'Empty branch scope' }
            foreach ($broker in $role.Brokers) {
                $name = ([string]$broker).Trim().ToLowerInvariant()
                if ($all -notcontains $name) { throw 'Unknown broker in branch scope' }
                if ($principal.IsInRole($sid)) { $allowed += $name }
            }
        }
        $script:branchBrokers = @($allowed | Select-Object -Unique)
        if ($policy.SchemaVersion -eq 3) {
            if (-not $policy.DeveloperSid) { throw 'Missing developer role SID' }
            $devSid = New-Object System.Security.Principal.SecurityIdentifier([string]$policy.DeveloperSid)
            if ($devSid.Value -eq $fullSid.Value -or $seen.ContainsKey($devSid.Value)) { throw 'Duplicate developer role SID' }
            $script:isDeveloper = $principal.IsInRole($devSid)
        }
        $script:isFullAdmin = $principal.IsInRole($fullSid)
        if ($script:isFullAdmin) {
            $script:roleName = 'Full administrator'
            $script:allowedBrokers = $all
        } elseif ($script:isDeveloper) {
            $script:allowedBrokers = $all
            $script:roleName = if ($script:branchBrokers.Count -gt 0) { '1C developer + branch operator' } else { '1C developer' }
        } else {
            $script:allowedBrokers = $script:branchBrokers
        }
        if ($script:allowedBrokers.Count -eq 0) { throw 'No authorized RDS farms' }
    } finally { $identity.Dispose() }
}

function Test-AllowedBroker([string]$broker) {
    return ($script:allowedBrokers -contains $broker.Trim().ToLowerInvariant())
}

function Test-BranchOperation([string]$broker) {
    return ($script:isFullAdmin -or ($script:branchBrokers -contains $broker))
}

function Assert-BranchOperations {
    if ($script:isFullAdmin -or $script:branchBrokers.Count -gt 0) { return $true }
    [void][System.Windows.Forms.MessageBox]::Show('Operation is restricted to branch or full administrators.', 'Access denied', 'OK', 'Warning')
    return $false
}

function Assert-FullAdmin {
    if ($script:isFullAdmin) { return $true }
    [void][System.Windows.Forms.MessageBox]::Show('Operation is restricted to full administrators.', 'Access denied', 'OK', 'Warning')
    return $false
}

function Test-SelectedSession($row) {
    try {
        $broker = [string]$row.Cells['BrokerHost'].Value
        $hostName = [string]$row.Cells['HostServerFQDN'].Value
        $sessionId = [int]$row.Cells['ID'].Value
        if (-not (Test-AllowedBroker $broker) -or $sessionId -le 0 -or $hostName -notmatch '^[a-zA-Z0-9][a-zA-Z0-9-]*(\.[a-zA-Z0-9][a-zA-Z0-9-]*)+$') { throw 'Invalid session scope' }
        if ($script:hostsByBroker[$broker] -notcontains $hostName) { throw 'Host outside configured farm' }
        [RdsWts]::Validate($hostName,$sessionId,[string]$row.Cells['Логин'].Value,[string]$row.Cells['WtsDomain'].Value,[datetime]$row.Cells['Время входа'].Value)
        return $true
    } catch {
        [void][System.Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Session validation failed', 'OK', 'Warning')
        return $false
    }
}

try { Initialize-Rbac } catch {
    [void][System.Windows.Forms.MessageBox]::Show("RBAC: $($_.Exception.Message)", 'Access denied', 'OK', 'Error')
    return
}

function Assert-FSLogixConfigAcl([string]$path,[bool]$directory) {
    $ErrorActionPreference='Stop'
    $item=Get-Item -LiteralPath $path -Force -ErrorAction Stop
    if ([bool]$item.PSIsContainer -ne $directory -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Unexpected configuration path type.' }
    $acl=Get-Acl -LiteralPath $path -ErrorAction Stop
    if ($acl.GetOwner([Security.Principal.SecurityIdentifier]).Value -notin @('S-1-5-32-544','S-1-5-18') -or ($directory -and -not $acl.AreAccessRulesProtected)) { throw 'Configuration owner or directory protection is not trusted.' }
    $rules=@($acl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier]))
    $seen=@{}
    foreach($r in $rules) {
        $sid=$r.IdentityReference.Value
        if ($r.AccessControlType -ne 'Allow' -or $sid -notin @('S-1-5-32-544','S-1-5-18','S-1-5-11')) { throw 'Unexpected configuration ACE.' }
        if ($seen.ContainsKey($sid)) { throw 'Duplicate configuration ACE.' }; $seen[$sid]=$true
        $want=if ($sid -eq 'S-1-5-11') { [Security.AccessControl.FileSystemRights]::ReadAndExecute -bor [Security.AccessControl.FileSystemRights]::Synchronize } else { [Security.AccessControl.FileSystemRights]::FullControl }
        if ($r.FileSystemRights -ne $want -or $r.PropagationFlags -ne 'None') { throw 'Unexpected configuration access mask.' }
        if ($directory -and ($r.IsInherited -or $r.InheritanceFlags -ne 'ContainerInherit, ObjectInherit')) { throw 'Unexpected directory inheritance.' }
        if (-not $directory -and $r.InheritanceFlags -ne 'None') { throw 'Unexpected file inheritance.' }
    }
    if ($seen.Count -ne 3) { throw 'Configuration ACL incomplete.' }
}
function Initialize-FSLogixSite {
    $ErrorActionPreference='Stop'
    $root=Join-Path $env:ProgramData 'RDSControlCenter'
    $path=Join-Path $root 'fslogix-site.json'
    Assert-FSLogixConfigAcl $root $true
    Assert-FSLogixConfigAcl $path $false
    $c=Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json -ErrorAction Stop
    $fqdn='^[a-z0-9][a-z0-9-]*(\.[a-z0-9][a-z0-9-]*)+$'
    if ($c.SchemaVersion -ne 1 -or $c.DomainDns -notmatch $fqdn -or $c.DomainNetbios -notmatch '^[A-Za-z0-9-]{1,15}$' -or $c.DomainSid -notmatch '^S-1-5-21-(?:[0-9]+-){2}[0-9]+$') { throw 'Invalid site domain settings.' }
    if ($c.ProfileShare -notmatch '^[A-Za-z0-9_-]+$' -or $c.SambaRoot -notmatch '^(/[A-Za-z0-9_-]+)+$' -or $c.ProfileUnc -notmatch '^\\\\[a-zA-Z0-9.-]+\\[A-Za-z0-9_-]+$') { throw 'Invalid profile path settings.' }
    $uncParts=$c.ProfileUnc.TrimStart('\').Split('\')
    if ($uncParts.Count -ne 2 -or $uncParts[1] -ine $c.ProfileShare -or @($c.SshHosts) -notcontains $uncParts[0]) { throw 'Profile UNC and approved server settings disagree.' }
    if (@($c.SshHosts).Count -lt 1 -or @($c.SshHosts | Where-Object { $_ -notmatch '^[a-z0-9][a-z0-9.-]{0,252}$' }).Count -ne 0 -or @($c.SshHosts) -notcontains $c.RecoveryHost -or @($c.SshHosts) -notcontains $c.DefaultHost) { throw 'Invalid storage server scope.' }
    if (@($c.Controllers).Count -lt 1 -or @($c.Controllers | Where-Object { $_ -notmatch $fqdn }).Count -ne 0 -or @($c.Controllers | Sort-Object -Unique).Count -ne @($c.Controllers).Count) { throw 'Invalid DC scope.' }
    if ($c.RecoveryOperator -notmatch ('^'+[regex]::Escape([string]$c.DomainNetbios)+'\\[A-Za-z0-9][A-Za-z0-9._-]{0,63}$') -or $c.RecoveryOperatorSid -notmatch ('^'+[regex]::Escape([string]$c.DomainSid)+'-[0-9]+$')) { throw 'Invalid recovery operator.' }
    $configured=@($script:allowedBrokers | ForEach-Object {$script:hostsByBroker[$_]} | Sort-Object -Unique)
    $map=@{}; $hosts=@{}
    foreach($n in @($c.Rdsh)) {
        $h=([string]$n.Host).ToLowerInvariant(); $ip=[string]$n.IP; $parsed=$null
        if ($h -notmatch $fqdn -or $ip -notmatch '^\d{1,3}(\.\d{1,3}){3}$' -or -not [Net.IPAddress]::TryParse($ip,[ref]$parsed) -or $parsed.ToString() -cne $ip -or $map.ContainsKey($ip) -or $hosts.ContainsKey($h)) { throw 'Invalid or duplicate RDSH site entry.' }
        $map[$ip]=$h; $hosts[$h]=$true
    }
    if ($hosts.Count -eq 0 -or $hosts.Count -ne $configured.Count -or @(Compare-Object -ReferenceObject $configured -DifferenceObject @($hosts.Keys)).Count -ne 0) { throw 'FSLogix site scope differs from RBAC topology.' }
    if ($RecoverySid -and $RecoverySid -notmatch ('^'+[regex]::Escape([string]$c.DomainSid)+'-[0-9]+$')) { throw 'Maintenance SID outside configured domain.' }
    $script:fsSite=$c; $script:fsKnownIps=$map; $script:fsExpectedHosts=@($hosts.Keys | Sort-Object)
}
$script:fsSite=$null
$script:fsSiteError='Not configured.'
if ($script:isFullAdmin) {
    try { Initialize-FSLogixSite; $script:fsSiteError='' } catch { $script:fsSiteError=$_.Exception.Message }
}
if ($RecoverySid -and $null -eq $script:fsSite) {
    [void][System.Windows.Forms.MessageBox]::Show(('FSLogix site: '+$script:fsSiteError),'Maintenance denied','OK','Error'); return
}

# --- ХРАНИЛИЩЕ НАСТРОЕК ---
$script:configDir    = Join-Path $env:APPDATA "RDSControlCenter"
$script:settingsFile = Join-Path $script:configDir "settings.json"
$script:credFile     = Join-Path $script:configDir "ssh_cred.xml"

if (-not (Test-Path $script:configDir)) {
    New-Item -ItemType Directory -Path $script:configDir -Force | Out-Null
}

$script:candidateBrokers = @()
$script:fslogixHost      = ""

function Load-AppSettings {
    if (Test-Path $script:settingsFile) {
        try {
            $cfg = Get-Content $script:settingsFile -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($cfg.Brokers) {
                $script:candidateBrokers = @($cfg.Brokers | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object { $_.Trim() })
            }
            if ($cfg.FSLogixHost) {
                $script:fslogixHost = [string]$cfg.FSLogixHost.Trim()
            }
        } catch {}
    }
}

function Save-AppSettings([string[]]$brokersList, [string]$fslHost) {
    if (-not $script:isFullAdmin) { throw 'Access denied' }
    $script:candidateBrokers = @($brokersList | Where-Object { -not [string]::IsNullOrWhiteSpace($_) -and (Test-AllowedBroker $_) } | ForEach-Object { $_.Trim().ToLowerInvariant() } | Select-Object -Unique)
    $script:fslogixHost = if ($null -ne $script:fsSite -and @($script:fsSite.SshHosts) -contains $fslHost.Trim()) { $fslHost.Trim() } elseif ($null -ne $script:fsSite) { [string]$script:fsSite.DefaultHost } else { "" }
    $obj = [PSCustomObject]@{
        Brokers     = $script:candidateBrokers
        FSLogixHost = $script:fslogixHost
    }
    $obj | ConvertTo-Json -Depth 3 | Set-Content -Path $script:settingsFile -Encoding UTF8
}

Load-AppSettings
$script:candidateBrokers = @($script:allowedBrokers)
if (-not $script:isFullAdmin -or $null -eq $script:fsSite) { $script:fslogixHost = '' } elseif (@($script:fsSite.SshHosts) -notcontains $script:fslogixHost) { $script:fslogixHost=[string]$script:fsSite.DefaultHost }

function Get-DefaultDomainPrefix {
    if (-not [string]::IsNullOrWhiteSpace($env:USERDOMAIN) -and $env:USERDOMAIN -ne $env:COMPUTERNAME) {
        return $env:USERDOMAIN
    }
    try {
        return ([System.DirectoryServices.ActiveDirectory.Domain]::GetCurrentDomain().Name.Split('.')[0].ToUpper())
    } catch {
        return $env:USERDOMAIN
    }
}

# Кэш пользователей AD
$script:adCache = @{}
function Get-AdUserInfo([string]$login) {
    if ([string]::IsNullOrWhiteSpace($login)) { return @{ FullName = ""; Dept = "" } }
    $cleanLogin = $login.Split('\')[-1].ToLower()
    if ($script:adCache.ContainsKey($cleanLogin)) { return $script:adCache[$cleanLogin] }

    $info = @{ FullName = $cleanLogin; Dept = "" }
    try {
        $searcher = [adsisearcher]"(&(objectCategory=person)(objectClass=user)(sAMAccountName=$cleanLogin))"
        [void]$searcher.PropertiesToLoad.AddRange(@("displayName", "name", "department", "title"))
        $searcher.PageSize = 1
        $res = $searcher.FindOne()
        if ($res) {
            $fn = if ($res.Properties["displayName"].Count -gt 0) { [string]$res.Properties["displayName"][0] }
                   elseif ($res.Properties["name"].Count -gt 0) { [string]$res.Properties["name"][0] }
                   else { $cleanLogin }
            $dept = if ($res.Properties["department"].Count -gt 0) { [string]$res.Properties["department"][0] } else { "" }
            $title = if ($res.Properties["title"].Count -gt 0) { [string]$res.Properties["title"][0] } else { "" }
            $deptStr = if ($dept -and $title) { "$dept  •  $title" } elseif ($dept) { $dept } else { $title }
            $info = @{ FullName = $fn; Dept = $deptStr }
        }
    } catch {}
    $script:adCache[$cleanLogin] = $info
    return $info
}

# --- ГЛАВНОЕ ОКНО (С ВЕРСИЕЙ 4.2 В ЗАГОЛОВКЕ) ---
$form = New-Object System.Windows.Forms.Form
$form.Text = "RDS & FSLogix Control Center v5.0-RC2 | $script:roleName | $([System.Security.Principal.WindowsIdentity]::GetCurrent().Name)"
$form.Size = New-Object System.Drawing.Size(1620, 860)
$form.MinimumSize = New-Object System.Drawing.Size(1360, 650)
$form.StartPosition = "CenterScreen"
$form.BackColor = $clrBgMain
$form.ForeColor = $clrTextPrimary
$form.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$form.KeyPreview = $true

$form.Add_HandleCreated({ [DarkUI]::UseImmersiveDarkMode($form.Handle) })
try {
    $exeIcon = [System.Drawing.Icon]::ExtractAssociatedIcon([System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName)
    if ($exeIcon) { $form.Icon = $exeIcon }
} catch {}

$toolTip = New-Object System.Windows.Forms.ToolTip
$toolTip.AutoPopDelay = 8000
$toolTip.InitialDelay = 300
$toolTip.ReshowDelay  = 200
$toolTip.ShowAlways   = $true

function New-ModernButton($text, $x, $y, $w, $h, $bgNorm, $bgHover) {
    $btn = New-Object System.Windows.Forms.Button
    $btn.Text = $text
    $btn.Location = New-Object System.Drawing.Point($x, $y)
    $btn.Size = New-Object System.Drawing.Size($w, $h)
    $btn.FlatStyle = "Flat"
    $btn.FlatAppearance.BorderSize = 1
    $btn.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(71, 85, 105)
    $btn.FlatAppearance.MouseOverBackColor = $bgHover
    $btn.FlatAppearance.MouseDownBackColor = $bgNorm
    $btn.BackColor = $bgNorm
    $btn.ForeColor = [System.Drawing.Color]::White
    $btn.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 8.5, [System.Drawing.FontStyle]::Bold)
    $btn.Cursor = [System.Windows.Forms.Cursors]::Hand
    return $btn
}

# --- ВЕРХНЯЯ ПАНЕЛЬ С АДАПТИВНЫМИ КАРТОЧКАМИ ---
$dashboardPanel = New-Object System.Windows.Forms.Panel
$dashboardPanel.Dock = "Top"
$dashboardPanel.Height = 108
$dashboardPanel.BackColor = $clrBgMain
$dashboardPanel.Padding = New-Object System.Windows.Forms.Padding(10, 10, 10, 6)

$kpiGrid = New-Object System.Windows.Forms.TableLayoutPanel
$kpiGrid.Dock = "Fill"
$kpiGrid.ColumnCount = 5
$kpiGrid.RowCount = 1
for ($c = 0; $c -lt 5; $c++) {
    [void]$kpiGrid.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle([System.Windows.Forms.SizeType]::Percent, 20)))
}
[void]$kpiGrid.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Percent, 100)))

function New-KpiCard($title, $initVal, $subText, $accentColor) {
    $card = New-Object KpiCardPanel
    $card.Dock        = "Fill"
    $card.Margin      = New-Object System.Windows.Forms.Padding(4, 0, 4, 0)
    $card.TitleText   = $title
    $card.ValueText   = $initVal
    $card.SubText     = $subText
    $card.AccentColor = $accentColor
    $card.SubColor    = $accentColor
    $card.NormalBg    = $clrBgCard
    $card.HoverBg     = $clrBgCardHover
    return $card
}

$fslDisp = if ($script:fslogixHost) { $script:fslogixHost } else { "Не задан" }

$cardTotal   = New-KpiCard "ВСЕГО СЕССИЙ"       "—"       "▸ Показать все сессии"                 $clrAccentBlue
$cardActive  = New-KpiCard "АКТИВНЫЕ СЕССИИ"    "—"       "● Подключены (фильтр)"            $clrAccentGreen
$cardDisc    = New-KpiCard "ОТКЛЮЧЕННЫЕ СЕССИИ" "—"       "○ Ждут переподключения"                $clrAccentAmber
$cardBrokers = New-KpiCard "ОПРОШЕНО RDSH"     "—"       "◈ Узлы RDSH (F4) / Коллекции (F6)"     $clrAccentPurp
$cardFslogix = New-KpiCard "FSLOGIX СЕРВЕР"     $fslDisp "⚡ Управление блокировками VHDX (F7)"   $clrAccentBlue

$kpiGrid.Controls.Add($cardTotal,   0, 0)
$kpiGrid.Controls.Add($cardActive,  1, 0)
$kpiGrid.Controls.Add($cardDisc,    2, 0)
$kpiGrid.Controls.Add($cardBrokers, 3, 0)
$kpiGrid.Controls.Add($cardFslogix, 4, 0)
$dashboardPanel.Controls.Add($kpiGrid)

# --- ПАНЕЛЬ ДЕЙСТВИЙ И ФИЛЬТРОВ ---
$toolPanel = New-Object System.Windows.Forms.Panel
$toolPanel.Dock = "Top"
$toolPanel.Height = 96
$toolPanel.BackColor = $clrBgSurface

# Ряд 1: Адаптивная сетка из 12 кнопок с горячими клавишами
$btnBarGrid = New-Object System.Windows.Forms.TableLayoutPanel
$btnBarGrid.Dock = "Top"
$btnBarGrid.Height = 46
$btnBarGrid.Padding = New-Object System.Windows.Forms.Padding(10, 6, 10, 2)
$btnBarGrid.ColumnCount = 12
$btnBarGrid.RowCount = 1

$colWeights = @(8.2, 9.5, 9.7, 8.8, 8.8, 7.9, 8.1, 8.4, 8.8, 8.1, 5.5, 8.2)
foreach ($w in $colWeights) {
    [void]$btnBarGrid.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle([System.Windows.Forms.SizeType]::Percent, $w)))
}
[void]$btnBarGrid.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Percent, 100)))

function New-BarButton($text, $tipText, $bgNorm, $bgHover) {
    $btn = New-ModernButton $text 0 0 100 34 $bgNorm $bgHover
    $btn.Dock = "Fill"
    $btn.Margin = New-Object System.Windows.Forms.Padding(3, 2, 3, 2)
    $toolTip.SetToolTip($btn, $tipText)
    return $btn
}

$btnRefresh       = New-BarButton "⟳ Обновить (F5)"     "F5 — Параллельный опрос всех ферм RDS"                                   ([System.Drawing.Color]::FromArgb(37, 99, 235))  ([System.Drawing.Color]::FromArgb(59, 130, 246))
$btnShadowControl = New-BarButton "▣ Управление (F2)"   "F2 — Теневое подключение с управлением без запроса согласия"             ([System.Drawing.Color]::FromArgb(5, 150, 105))  ([System.Drawing.Color]::FromArgb(16, 185, 129))
$btnShadowView    = New-BarButton "◉ Наблюдение (F3)"   "F3 — Теневое подключение в режиме просмотра без запроса"                 ([System.Drawing.Color]::FromArgb(13, 148, 136)) ([System.Drawing.Color]::FromArgb(20, 184, 166))
$btnNodes         = New-BarButton "◈ Узлы RDSH (F4)"    "F4 — Управление узлами сеансов RDSH (разрешение/запрет входа Drain Mode)" ([System.Drawing.Color]::FromArgb(30, 64, 175))  ([System.Drawing.Color]::FromArgb(59, 130, 246))
$btnCollections   = New-BarButton "★ Коллекции (F6)"    "F6 — Управление доменными группами доступа к коллекциям RDS"              ([System.Drawing.Color]::FromArgb(109, 40, 217)) ([System.Drawing.Color]::FromArgb(139, 92, 246))
$btnFSLogix       = New-BarButton "⚡ FSLogix (F7)"      "F7 — Менеджер блокировок контейнеров VHDX на сервере FSLogix"            ([System.Drawing.Color]::FromArgb(126, 34, 206)) ([System.Drawing.Color]::FromArgb(147, 51, 234))
$btnProcesses     = New-BarButton "⚙ Процессы (F8)"     "F8 — Диспетчер процессов выбранной пользовательской сессии"              ([System.Drawing.Color]::FromArgb(67, 56, 202))  ([System.Drawing.Color]::FromArgb(99, 102, 241))
$btnMsg           = New-BarButton "✉ Сообщение (F9)"    "F9 — Отправить всплывающее сообщение выбранным пользователям"            ([System.Drawing.Color]::FromArgb(3, 105, 161))  ([System.Drawing.Color]::FromArgb(14, 165, 233))
$btnDisconnect    = New-BarButton "⏸ Отключить (F10)"   "F10 — Отключить выбранные сессии с сохранением запущенных программ"      ([System.Drawing.Color]::FromArgb(180, 83, 9))   ([System.Drawing.Color]::FromArgb(217, 119, 6))
$btnLogoff        = New-BarButton "✖ Сбросить (F11)"    "F11 — Принудительный сброс (Logoff) выбранных сессий"                    ([System.Drawing.Color]::FromArgb(185, 28, 28))  ([System.Drawing.Color]::FromArgb(239, 68, 68))
$btnExport        = New-BarButton "⤓ CSV (^S)"          "Ctrl+S — Выгрузить текущую таблицу сессий в CSV (Excel)"                 ([System.Drawing.Color]::FromArgb(51, 65, 85))   ([System.Drawing.Color]::FromArgb(71, 85, 105))
$btnSettings      = New-BarButton "⚙ Настройки (F12)"   "F12 — Настройка списка брокеров RDS и сервера профилей FSLogix"           ([System.Drawing.Color]::FromArgb(30, 41, 59))   ([System.Drawing.Color]::FromArgb(71, 85, 105))

$btnBarGrid.Controls.Add($btnRefresh,       0, 0)
$btnBarGrid.Controls.Add($btnShadowControl, 1, 0)
$btnBarGrid.Controls.Add($btnShadowView,    2, 0)
$btnBarGrid.Controls.Add($btnNodes,         3, 0)
$btnBarGrid.Controls.Add($btnCollections,   4, 0)
$btnBarGrid.Controls.Add($btnFSLogix,       5, 0)
$btnBarGrid.Controls.Add($btnProcesses,     6, 0)
$btnBarGrid.Controls.Add($btnMsg,           7, 0)
$btnBarGrid.Controls.Add($btnDisconnect,    8, 0)
$btnBarGrid.Controls.Add($btnLogoff,        9, 0)
$btnBarGrid.Controls.Add($btnExport,        10, 0)
$btnBarGrid.Controls.Add($btnSettings,      11, 0)

# Ряд 2: Фильтры и поиск
$lblBroker = New-Object System.Windows.Forms.Label
$lblBroker.Text = "ФЕРМА:"
$lblBroker.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 8.5, [System.Drawing.FontStyle]::Bold)
$lblBroker.ForeColor = $clrTextMuted
$lblBroker.Location = New-Object System.Drawing.Point(14, 60)
$lblBroker.AutoSize = $true

$cbBrokers = New-Object System.Windows.Forms.ComboBox
$cbBrokers.DropDownStyle = "DropDownList"
$cbBrokers.FlatStyle = "Flat"
$cbBrokers.BackColor = $clrBgCard
$cbBrokers.ForeColor = $clrTextPrimary
$cbBrokers.Location = New-Object System.Drawing.Point(70, 56)
$cbBrokers.Size = New-Object System.Drawing.Size(210, 26)

function Update-BrokerComboList {
    $cbBrokers.Items.Clear()
    [void]$cbBrokers.Items.Add("Все брокеры")
    foreach ($b in $script:candidateBrokers) {
        [void]$cbBrokers.Items.Add($b.Split('.')[0])
    }
    $cbBrokers.SelectedIndex = 0
}
Update-BrokerComboList

$lblState = New-Object System.Windows.Forms.Label
$lblState.Text = "СТАТУС:"
$lblState.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 8.5, [System.Drawing.FontStyle]::Bold)
$lblState.ForeColor = $clrTextMuted
$lblState.Location = New-Object System.Drawing.Point(295, 60)
$lblState.AutoSize = $true

$cbState = New-Object System.Windows.Forms.ComboBox
$cbState.DropDownStyle = "DropDownList"
$cbState.FlatStyle = "Flat"
$cbState.BackColor = $clrBgCard
$cbState.ForeColor = $clrTextPrimary
$cbState.Location = New-Object System.Drawing.Point(355, 56)
$cbState.Size = New-Object System.Drawing.Size(165, 26)
[void]$cbState.Items.AddRange(@("Все сессии", "Подключенные", "Только Отключенные"))
$cbState.SelectedIndex = 0

$lblSearch = New-Object System.Windows.Forms.Label
$lblSearch.Text = "ПОИСК (Ctrl+F):"
$lblSearch.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 8.5, [System.Drawing.FontStyle]::Bold)
$lblSearch.ForeColor = $clrTextMuted
$lblSearch.Location = New-Object System.Drawing.Point(535, 60)
$lblSearch.AutoSize = $true

$searchBoxBorder = New-Object System.Windows.Forms.Panel
$searchBoxBorder.Location = New-Object System.Drawing.Point(638, 55)
$searchBoxBorder.Size = New-Object System.Drawing.Size(300, 27)
$searchBoxBorder.BackColor = $clrAccentBlue
$searchBoxBorder.Padding = New-Object System.Windows.Forms.Padding(1)

$searchInner = New-Object System.Windows.Forms.Panel
$searchInner.Dock = "Fill"
$searchInner.BackColor = $clrBgInput

$txtSearch = New-Object System.Windows.Forms.TextBox
$txtSearch.BorderStyle = "None"
$txtSearch.BackColor = $clrBgInput
$txtSearch.ForeColor = $clrTextPrimary
$txtSearch.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
$txtSearch.Location = New-Object System.Drawing.Point(8, 4)
$txtSearch.Size = New-Object System.Drawing.Size(258, 20)

$btnClearSearch = New-Object System.Windows.Forms.Label
$btnClearSearch.Text = "✕"
$btnClearSearch.ForeColor = $clrTextMuted
$btnClearSearch.BackColor = $clrBgInput
$btnClearSearch.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$btnClearSearch.Location = New-Object System.Drawing.Point(274, 4)
$btnClearSearch.Size = New-Object System.Drawing.Size(20, 18)
$btnClearSearch.Cursor = [System.Windows.Forms.Cursors]::Hand

$searchInner.Controls.AddRange(@($txtSearch, $btnClearSearch))
$searchBoxBorder.Controls.Add($searchInner)

$chkAutoRefresh = New-Object System.Windows.Forms.CheckBox
$chkAutoRefresh.Text = "Автообновление (30 сек)"
$chkAutoRefresh.ForeColor = $clrTextPrimary
$chkAutoRefresh.Location = New-Object System.Drawing.Point(955, 58)
$chkAutoRefresh.AutoSize = $true

$lblHint = New-Object System.Windows.Forms.Label
$lblHint.Text = ""
$btnTelemetry = New-ModernButton "CPU / RAM (Ctrl+M)" 1145 54 175 30 ([System.Drawing.Color]::FromArgb(30,64,175)) ([System.Drawing.Color]::FromArgb(59,130,246))
$btnTelemetry.Enabled = $script:isFullAdmin
$toolTip.SetToolTip($btnTelemetry,"Мониторинг узлов и топ сессий по ОЗУ — только чтение")
$lblHint.ForeColor = $clrTextMuted
$lblHint.Location = New-Object System.Drawing.Point(1145, 60)
$lblHint.AutoSize = $true

$toolPanel.Controls.AddRange(@(
    $btnBarGrid,
    $lblBroker, $cbBrokers, $lblState, $cbState, $lblSearch, $searchBoxBorder, $chkAutoRefresh, $btnTelemetry
))

# --- НИЖНИЙ СТАТУС-БАР ---
$statusPanel = New-Object System.Windows.Forms.Panel
$statusPanel.Dock = "Bottom"
$statusPanel.Height = 30
$statusPanel.BackColor = $clrBgSurface

$progressBar = New-Object System.Windows.Forms.Panel
$progressBar.Location = New-Object System.Drawing.Point(0, 0)
$progressBar.Size = New-Object System.Drawing.Size(0, 2)
$progressBar.BackColor = $clrAccentBlue

$lblStatus = New-Object System.Windows.Forms.Label
$lblStatus.Text = "Готов к работе"
$lblStatus.ForeColor = $clrTextMuted
$lblStatus.Location = New-Object System.Drawing.Point(14, 7)
$lblStatus.AutoSize = $true

$statusPanel.Controls.AddRange(@($progressBar, $lblStatus))

# --- ТАБЛИЦА СЕССИЙ ---
$gridPanel = New-Object System.Windows.Forms.Panel
$gridPanel.Dock = "Fill"
$gridPanel.Padding = New-Object System.Windows.Forms.Padding(14, 8, 14, 8)
$gridPanel.BackColor = $clrBgMain

$grid = New-Object System.Windows.Forms.DataGridView
$grid.Dock = "Fill"
$grid.AutoSizeColumnsMode = "Fill"
$grid.SelectionMode = "FullRowSelect"
$grid.MultiSelect = $true
$grid.ReadOnly = $true
$grid.AllowUserToAddRows = $false
$grid.AllowUserToOrderColumns = $true
$grid.RowHeadersVisible = $false
$grid.BackgroundColor = $clrBgSurface
$grid.BorderStyle = "None"
$grid.CellBorderStyle = "SingleHorizontal"
$grid.GridColor = [System.Drawing.Color]::FromArgb(30, 41, 59)
$grid.EnableHeadersVisualStyles = $false
$grid.ColumnHeadersBorderStyle = "None"
$grid.ColumnHeadersHeight = 40
$grid.ColumnHeadersDefaultCellStyle.BackColor = [System.Drawing.Color]::FromArgb(30, 41, 59)
$grid.ColumnHeadersDefaultCellStyle.ForeColor = $clrAccentBlue
$grid.ColumnHeadersDefaultCellStyle.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 9.5, [System.Drawing.FontStyle]::Bold)
$grid.ColumnHeadersDefaultCellStyle.SelectionBackColor = [System.Drawing.Color]::FromArgb(30, 41, 59)
$grid.RowTemplate.Height = 34
$grid.DefaultCellStyle.BackColor = [System.Drawing.Color]::FromArgb(15, 23, 42)
$grid.DefaultCellStyle.ForeColor = $clrTextPrimary
$grid.DefaultCellStyle.SelectionBackColor = [System.Drawing.Color]::FromArgb(30, 58, 138)
$grid.DefaultCellStyle.SelectionForeColor = [System.Drawing.Color]::White
$grid.AlternatingRowsDefaultCellStyle.BackColor = [System.Drawing.Color]::FromArgb(19, 28, 49)

$doubleBufferProp = $grid.GetType().GetProperty("DoubleBuffered", [System.Reflection.BindingFlags]"Instance,NonPublic")
if ($doubleBufferProp) { $doubleBufferProp.SetValue($grid, $true, $null) }

$gridPanel.Controls.Add($grid)

# --- КОНТЕКСТНОЕ МЕНЮ (ПКМ) ---
$ctxMenu = New-Object System.Windows.Forms.ContextMenuStrip
$ctxMenu.Renderer = New-Object DarkMenuRenderer
$ctxMenu.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
$miShadowCtrl = $ctxMenu.Items.Add("▣  Теневой доступ: Управление (F2)")
$miShadowView = $ctxMenu.Items.Add("◉  Теневой доступ: Наблюдение (F3)")
[void]$ctxMenu.Items.Add("-")
$miNodesMgr   = $ctxMenu.Items.Add("◈  Управление узлами сеансов RDSH (F4)...")
$miTelemetry = $ctxMenu.Items.Add("CPU / RAM (Ctrl+M)...")
$miTelemetry.Enabled = $script:isFullAdmin
$miColGroups  = $ctxMenu.Items.Add("★  Группы доступа к коллекциям (F6)...")
$miNodeAllow  = $ctxMenu.Items.Add("✔  Разрешить вход на этот сервер RDSH (Yes)")
$miNodeDrain  = $ctxMenu.Items.Add("⏸  Запретить новые входы на этот сервер RDSH (Drain)")
[void]$ctxMenu.Items.Add("-")
$miFSLogix    = $ctxMenu.Items.Add("⚡  Разблокировать VHDX на сервере FSLogix (F7)...")
$miProcesses  = $ctxMenu.Items.Add("⚙  Диспетчер процессов пользователя (F8)...")
$miSendMsg    = $ctxMenu.Items.Add("✉  Отправить сообщение (F9)...")
[void]$ctxMenu.Items.Add("-")
$miCopyUser   = $ctxMenu.Items.Add("◈  Скопировать логин и ФИО")
$miOpenC      = $ctxMenu.Items.Add("▸  Открыть диск C`$ на сервере RDSH")
[void]$ctxMenu.Items.Add("-")
$miDisconnect = $ctxMenu.Items.Add("⏸  Отключить сеанс — Disconnect (F10)")
$miLogoff     = $ctxMenu.Items.Add("✖  Сбросить сеанс — Logoff (F11)")
$grid.ContextMenuStrip = $ctxMenu
if (-not $script:isFullAdmin -and $script:branchBrokers.Count -eq 0) {
    foreach ($control in @($btnDisconnect, $btnLogoff, $btnExport, $miDisconnect, $miLogoff)) { $control.Enabled = $false }
}
if (-not $script:isFullAdmin) {
    foreach ($control in @($btnNodes, $btnCollections, $btnFSLogix, $btnProcesses, $btnSettings, $miNodesMgr, $miColGroups, $miNodeAllow, $miNodeDrain, $miFSLogix, $miProcesses, $miOpenC, $cardBrokers, $cardFslogix)) { $control.Enabled = $false }
    $cardFslogix.ValueText = 'Restricted'
    $cardFslogix.SubText = 'Full administrators only'
}

$form.Controls.AddRange(@($gridPanel, $toolPanel, $dashboardPanel, $statusPanel))

$script:table = $null
$script:isLoading = $false
$script:runspacePool = $null
$script:jobs = @()
$script:rdModuleLoaded = $false
$script:timer = New-Object System.Windows.Forms.Timer
$script:timer.Interval = 90

$script:autoTimer = New-Object System.Windows.Forms.Timer
$script:autoTimer.Interval = 30000

function Ensure-RDModule {
    if (-not $script:rdModuleLoaded) {
        Import-Module RemoteDesktop -ErrorAction SilentlyContinue
        $script:rdModuleLoaded = $true
    }
}

# --- ОКНО ПОИСКА И ВЫБОРА ГРУПП В ACTIVE DIRECTORY ---
function Select-AdGroupsDialog([System.Windows.Forms.Form]$parentForm) {
    $gForm = New-Object System.Windows.Forms.Form
    $gForm.Text = "Поиск и выбор доменных групп в Active Directory"
    $gForm.Size = New-Object System.Drawing.Size(760, 500)
    $gForm.StartPosition = "CenterParent"
    $gForm.BackColor = $clrBgMain
    $gForm.ForeColor = $clrTextPrimary
    $gForm.Font = New-Object System.Drawing.Font("Segoe UI", 9)
    $gForm.Add_HandleCreated({ [DarkUI]::UseImmersiveDarkMode($gForm.Handle) })

    $gTop = New-Object System.Windows.Forms.Panel
    $gTop.Dock = "Top"; $gTop.Height = 54
    $gTop.BackColor = $clrBgSurface

    $lblFilter = New-Object System.Windows.Forms.Label
    $lblFilter.Text = "Имя или описание группы:"
    $lblFilter.ForeColor = $clrTextMuted
    $lblFilter.Location = New-Object System.Drawing.Point(14, 18); $lblFilter.AutoSize = $true

    $txtFilter = New-Object System.Windows.Forms.TextBox
    $txtFilter.BackColor = $clrBgCard; $txtFilter.ForeColor = $clrTextPrimary; $txtFilter.BorderStyle = "FixedSingle"
    $txtFilter.Location = New-Object System.Drawing.Point(185, 14); $txtFilter.Size = New-Object System.Drawing.Size(260, 25)

    $btnFindAd = New-ModernButton "🔍 Найти в AD" 455 10 140 32 ([System.Drawing.Color]::FromArgb(37, 99, 235)) ([System.Drawing.Color]::FromArgb(59, 130, 246))
    $gTop.Controls.AddRange(@($lblFilter, $txtFilter, $btnFindAd))

    $gBot = New-Object System.Windows.Forms.Panel
    $gBot.Dock = "Bottom"; $gBot.Height = 50
    $gBot.BackColor = $clrBgSurface

    $btnSelectOk = New-ModernButton "✔ Добавить выбранные группы" 14  8 240 34 ([System.Drawing.Color]::FromArgb(5, 150, 105)) ([System.Drawing.Color]::FromArgb(16, 185, 129))
    $btnSelectCn = New-ModernButton "Отмена"                       265 8 110 34 ([System.Drawing.Color]::FromArgb(51, 65, 85))  ([System.Drawing.Color]::FromArgb(71, 85, 105))
    $lblGStat    = New-Object System.Windows.Forms.Label
    $lblGStat.ForeColor = $clrAccentBlue
    $lblGStat.Location = New-Object System.Drawing.Point(390, 16); $lblGStat.AutoSize = $true
    $gBot.Controls.AddRange(@($btnSelectOk, $btnSelectCn, $lblGStat))

    $gGrid = New-Object System.Windows.Forms.DataGridView
    $gGrid.Dock = "Fill"; $gGrid.AutoSizeColumnsMode = "Fill"
    $gGrid.SelectionMode = "FullRowSelect"; $gGrid.MultiSelect = $true
    $gGrid.ReadOnly = $true; $gGrid.AllowUserToAddRows = $false; $gGrid.RowHeadersVisible = $false
    $gGrid.BackgroundColor = $clrBgMain; $gGrid.BorderStyle = "None"
    $gGrid.CellBorderStyle = "SingleHorizontal"; $gGrid.GridColor = $clrBgCard
    $gGrid.EnableHeadersVisualStyles = $false; $gGrid.ColumnHeadersBorderStyle = "None"
    $gGrid.ColumnHeadersHeight = 34
    $gGrid.ColumnHeadersDefaultCellStyle.BackColor = $clrBgCard
    $gGrid.ColumnHeadersDefaultCellStyle.ForeColor = $clrAccentBlue
    $gGrid.DefaultCellStyle.BackColor = $clrBgSurface
    $gGrid.DefaultCellStyle.ForeColor = $clrTextPrimary
    $gGrid.DefaultCellStyle.SelectionBackColor = [System.Drawing.Color]::FromArgb(30, 58, 138)
    $gGrid.DefaultCellStyle.SelectionForeColor = [System.Drawing.Color]::White
    $gGrid.RowTemplate.Height = 28

    $gForm.Controls.AddRange(@($gGrid, $gTop, $gBot))
    $script:selectedAdGroups = @()
    $domPrefix = Get-DefaultDomainPrefix

    $DoSearchAdGroups = {
        $lblGStat.Text = "Поиск групп в Active Directory..."
        $gForm.Refresh()
        $q = $txtFilter.Text.Trim()
        $ldapFilter = if ([string]::IsNullOrWhiteSpace($q)) {
            "(objectCategory=group)"
        } else {
            "(&(objectCategory=group)(|(sAMAccountName=*$q*)(name=*$q*)(description=*$q*)))"
        }

        $dtG = New-Object System.Data.DataTable
        [void]$dtG.Columns.Add("Группа (ДОМЕН\Имя)", [string])
        [void]$dtG.Columns.Add("Описание (AD Description)", [string])

        try {
            $searcher = [adsisearcher]$ldapFilter
            [void]$searcher.PropertiesToLoad.AddRange(@("sAMAccountName", "description"))
            $searcher.PageSize = 300
            $results = $searcher.FindAll()
            foreach ($r in $results) {
                if ($r.Properties["sAMAccountName"].Count -gt 0) {
                    $sam = [string]$r.Properties["sAMAccountName"][0]
                    $desc = if ($r.Properties["description"].Count -gt 0) { [string]$r.Properties["description"][0] } else { "" }
                    $fullGrp = if ($domPrefix) { "$domPrefix\$sam" } else { $sam }
                    $row = $dtG.NewRow()
                    $row["Группа (ДОМЕН\Имя)"]        = $fullGrp
                    $row["Описание (AD Description)"] = $desc
                    $dtG.Rows.Add($row)
                }
            }
            $dtG.DefaultView.Sort = "[Группа (ДОМЕН\Имя)] ASC"
            $gGrid.DataSource = $dtG.DefaultView
            $lblGStat.Text = "Найдено групп: $($dtG.Rows.Count)"
        } catch {
            $lblGStat.Text = "Ошибка AD: $($_.Exception.Message)"
        }
    }

    $btnFindAd.Add_Click($DoSearchAdGroups)
    $txtFilter.Add_KeyDown({
        param($s, $e)
        if ($e.KeyCode -eq "Enter") { & $DoSearchAdGroups }
    })

    $btnSelectOk.Add_Click({
        if ($gGrid.SelectedRows.Count -eq 0) {
            [System.Windows.Forms.MessageBox]::Show("Выделите одну или несколько групп в таблице.", "Выбор групп", "OK", "Information")
            return
        }
        foreach ($sr in $gGrid.SelectedRows) {
            $script:selectedAdGroups += [string]$sr.Cells["Группа (ДОМЕН\Имя)"].Value
        }
        $gForm.DialogResult = "OK"
        $gForm.Close()
    })

    $gGrid.Add_CellDoubleClick({
        if ($gGrid.SelectedRows.Count -gt 0) {
            $script:selectedAdGroups += [string]$gGrid.SelectedRows[0].Cells["Группа (ДОМЕН\Имя)"].Value
            $gForm.DialogResult = "OK"
            $gForm.Close()
        }
    })

    $btnSelectCn.Add_Click({ $gForm.Close() })
    $gForm.Add_Shown($DoSearchAdGroups)
    [void]$gForm.ShowDialog($parentForm)
    return $script:selectedAdGroups
}

# --- МОДУЛЬ УПРАВЛЕНИЯ ГРУППАМИ ДОСТУПА К КОЛЛЕКЦИЯМ (F6) ---
$ShowCollectionGroupsManager = {
    if (-not (Assert-FullAdmin)) { return }
    if ($script:candidateBrokers.Count -eq 0) {
        & $ShowSettingsDialog
        return
    }

    $cgForm = New-Object System.Windows.Forms.Form
    $cgForm.Text = "Управление доступом к коллекциям RDS — Доменные группы пользователей (User Groups)"
    $cgForm.Size = New-Object System.Drawing.Size(1240, 620)
    $cgForm.StartPosition = "CenterParent"
    $cgForm.BackColor = $clrBgMain
    $cgForm.ForeColor = $clrTextPrimary
    $cgForm.Font = New-Object System.Drawing.Font("Segoe UI", 9)
    $cgForm.Add_HandleCreated({ [DarkUI]::UseImmersiveDarkMode($cgForm.Handle) })

    $cgTop = New-Object System.Windows.Forms.Panel
    $cgTop.Dock = "Top"; $cgTop.Height = 56
    $cgTop.BackColor = $clrBgSurface

    $lblCgFarm = New-Object System.Windows.Forms.Label
    $lblCgFarm.Text = "ФЕРМА:"
    $lblCgFarm.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 8.5, [System.Drawing.FontStyle]::Bold)
    $lblCgFarm.ForeColor = $clrTextMuted
    $lblCgFarm.Location = New-Object System.Drawing.Point(16, 19); $lblCgFarm.AutoSize = $true

    $cbCgFarm = New-Object System.Windows.Forms.ComboBox
    $cbCgFarm.DropDownStyle = "DropDownList"; $cbCgFarm.FlatStyle = "Flat"
    $cbCgFarm.BackColor = $clrBgCard; $cbCgFarm.ForeColor = $clrTextPrimary
    $cbCgFarm.Location = New-Object System.Drawing.Point(75, 15); $cbCgFarm.Size = New-Object System.Drawing.Size(175, 26)
    [void]$cbCgFarm.Items.Add("Все фермы")
    foreach ($b in $script:candidateBrokers) { [void]$cbCgFarm.Items.Add($b.Split('.')[0]) }
    $cbCgFarm.SelectedIndex = if ($cbBrokers.SelectedIndex -lt $cbCgFarm.Items.Count) { $cbBrokers.SelectedIndex } else { 0 }

    $btnCgRefresh = New-ModernButton "⟳ Обновить коллекции" 265 11 175 34 ([System.Drawing.Color]::FromArgb(37, 99, 235)) ([System.Drawing.Color]::FromArgb(59, 130, 246))

    $lblCgHint = New-Object System.Windows.Forms.Label
    $lblCgHint.Text = "Выберите коллекцию слева, чтобы добавить или удалить разрешенные группы пользователей справа"
    $lblCgHint.ForeColor = $clrTextMuted
    $lblCgHint.Location = New-Object System.Drawing.Point(460, 19); $lblCgHint.AutoSize = $true

    $cgTop.Controls.AddRange(@($lblCgFarm, $cbCgFarm, $btnCgRefresh, $lblCgHint))

    $cgStatusPanel = New-Object System.Windows.Forms.Panel
    $cgStatusPanel.Dock = "Bottom"; $cgStatusPanel.Height = 32
    $cgStatusPanel.BackColor = $clrBgSurface

    $lblCgStatus = New-Object System.Windows.Forms.Label
    $lblCgStatus.Text = "Загрузка коллекций..."
    $lblCgStatus.ForeColor = $clrAccentBlue
    $lblCgStatus.Location = New-Object System.Drawing.Point(16, 7); $lblCgStatus.AutoSize = $true
    $cgStatusPanel.Controls.Add($lblCgStatus)

    $rightPanel = New-Object System.Windows.Forms.Panel
    $rightPanel.Dock = "Right"; $rightPanel.Width = 460
    $rightPanel.BackColor = $clrBgSurface
    $rightPanel.Padding = New-Object System.Windows.Forms.Padding(14)

    $lblSelColTitle = New-Object System.Windows.Forms.Label
    $lblSelColTitle.Text = "ГРУППЫ ДОСТУПА ВЫБРАННОЙ КОЛЛЕКЦИИ:"
    $lblSelColTitle.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 9.5, [System.Drawing.FontStyle]::Bold)
    $lblSelColTitle.ForeColor = $clrAccentBlue
    $lblSelColTitle.Location = New-Object System.Drawing.Point(14, 12); $lblSelColTitle.AutoSize = $true

    $lblSelColSub = New-Object System.Windows.Forms.Label
    $lblSelColSub.Text = "Коллекция не выбрана"
    $lblSelColSub.ForeColor = $clrTextMuted
    $lblSelColSub.Location = New-Object System.Drawing.Point(14, 34); $lblSelColSub.AutoSize = $true

    $lstGroups = New-Object System.Windows.Forms.ListBox
    $lstGroups.BackColor = $clrBgInput
    $lstGroups.ForeColor = $clrTextPrimary
    $lstGroups.BorderStyle = "FixedSingle"
    $lstGroups.Font = New-Object System.Drawing.Font("Consolas", 10)
    $lstGroups.SelectionMode = "MultiExtended"
    $lstGroups.Location = New-Object System.Drawing.Point(14, 60)
    $lstGroups.Size = New-Object System.Drawing.Size(430, 260)

    $btnAddFromAd  = New-ModernButton "🔍 Найти и добавить из AD..." 14  330 235 34 ([System.Drawing.Color]::FromArgb(109, 40, 217)) ([System.Drawing.Color]::FromArgb(139, 92, 246))
    $btnRemoveGrp  = New-ModernButton "✖ Удалить выбранную"          259 330 185 34 ([System.Drawing.Color]::FromArgb(185, 28, 28))  ([System.Drawing.Color]::FromArgb(239, 68, 68))

    $lblManualGrp = New-Object System.Windows.Forms.Label
    $lblManualGrp.Text = "Или введите группу вручную (ДОМЕН\Группа):"
    $lblManualGrp.ForeColor = $clrTextMuted
    $lblManualGrp.Location = New-Object System.Drawing.Point(14, 376); $lblManualGrp.AutoSize = $true

    $txtManualGrp = New-Object System.Windows.Forms.TextBox
    $txtManualGrp.BackColor = $clrBgCard; $txtManualGrp.ForeColor = $clrTextPrimary; $txtManualGrp.BorderStyle = "FixedSingle"
    $txtManualGrp.Location = New-Object System.Drawing.Point(14, 398); $txtManualGrp.Size = New-Object System.Drawing.Size(295, 26)

    $btnAddManual = New-ModernButton "+ Добавить" 319 395 125 30 ([System.Drawing.Color]::FromArgb(51, 65, 85)) ([System.Drawing.Color]::FromArgb(71, 85, 105))

    $btnApplyGroups = New-ModernButton "✔ Сохранить права доступа на брокере" 14 440 430 38 ([System.Drawing.Color]::FromArgb(5, 150, 105)) ([System.Drawing.Color]::FromArgb(16, 185, 129))

    $rightPanel.Controls.AddRange(@(
        $lblSelColTitle, $lblSelColSub, $lstGroups,
        $btnAddFromAd, $btnRemoveGrp,
        $lblManualGrp, $txtManualGrp, $btnAddManual, $btnApplyGroups
    ))

    $cgGrid = New-Object System.Windows.Forms.DataGridView
    $cgGrid.Dock = "Fill"; $cgGrid.AutoSizeColumnsMode = "Fill"
    $cgGrid.SelectionMode = "FullRowSelect"; $cgGrid.MultiSelect = $false
    $cgGrid.ReadOnly = $true; $cgGrid.AllowUserToAddRows = $false
    $cgGrid.RowHeadersVisible = $false
    $cgGrid.BackgroundColor = $clrBgMain; $cgGrid.BorderStyle = "None"
    $cgGrid.CellBorderStyle = "SingleHorizontal"; $cgGrid.GridColor = $clrBgCard
    $cgGrid.EnableHeadersVisualStyles = $false; $cgGrid.ColumnHeadersBorderStyle = "None"
    $cgGrid.ColumnHeadersHeight = 38
    $cgGrid.ColumnHeadersDefaultCellStyle.BackColor = $clrBgCard
    $cgGrid.ColumnHeadersDefaultCellStyle.ForeColor = $clrAccentBlue
    $cgGrid.ColumnHeadersDefaultCellStyle.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 9.2, [System.Drawing.FontStyle]::Bold)
    $cgGrid.DefaultCellStyle.BackColor = $clrBgSurface
    $cgGrid.DefaultCellStyle.ForeColor = $clrTextPrimary
    $cgGrid.DefaultCellStyle.SelectionBackColor = [System.Drawing.Color]::FromArgb(30, 58, 138)
    $cgGrid.DefaultCellStyle.SelectionForeColor = [System.Drawing.Color]::White
    $cgGrid.AlternatingRowsDefaultCellStyle.BackColor = [System.Drawing.Color]::FromArgb(19, 28, 49)
    $cgGrid.RowTemplate.Height = 34

    $cgForm.Controls.AddRange(@($cgGrid, $rightPanel, $cgTop, $cgStatusPanel))
    $script:collectionsTable = $null

    $FilterCollections = {
        if (-not $script:collectionsTable) { return }
        if ($cbCgFarm.SelectedIndex -gt 0) {
            $selF = $cbCgFarm.SelectedItem.ToString()
            $script:collectionsTable.DefaultView.RowFilter = "Ферма = '$selF'"
        } else {
            $script:collectionsTable.DefaultView.RowFilter = ""
        }
        $lblCgStatus.Text = "Найдено коллекций сеансов: $($script:collectionsTable.DefaultView.Count)"
    }

    $SyncRightPanelWithSelectedRow = {
        $lstGroups.Items.Clear()
        if ($cgGrid.SelectedRows.Count -eq 0) {
            $lblSelColSub.Text = "Коллекция не выбрана"
            return
        }
        $r    = $cgGrid.SelectedRows[0]
        $farm = [string]$r.Cells["Ферма"].Value
        $col  = [string]$r.Cells["Коллекция"].Value
        $grps = [string]$r.Cells["Разрешенные группы (UserGroup)"].Value
        $lblSelColSub.Text = "Ферма: $farm   •   Коллекция: $col"

        if (-not [string]::IsNullOrWhiteSpace($grps)) {
            foreach ($g in ($grps -split ";")) {
                $trimmed = $g.Trim()
                if (-not [string]::IsNullOrWhiteSpace($trimmed)) {
                    [void]$lstGroups.Items.Add($trimmed)
                }
            }
        }
    }

    $LoadCollections = {
        $lblCgStatus.Text = "Параллельный опрос коллекций и групп доступа на всех брокерах..."
        $btnCgRefresh.Enabled = $false
        $cgForm.Refresh()

        $colWorker = {
            param([string]$brokerHost)
            $out = @()
            $tcp = New-Object System.Net.Sockets.TcpClient
            try {
                $ar = $tcp.BeginConnect($brokerHost, 135, $null, $null)
                if (-not $ar.AsyncWaitHandle.WaitOne(400, $false)) { return $out }
                $tcp.EndConnect($ar)
            } catch { return $out }
            finally { $tcp.Close() }

            try {
                Import-Module RemoteDesktop -ErrorAction Stop
                $colls = @(Get-RDSessionCollection -ConnectionBroker $brokerHost -ErrorAction Stop)
                foreach ($c in $colls) {
                    $ugList = @()
                    try {
                        $cfg = Get-RDSessionCollectionConfiguration -CollectionName $c.CollectionName -UserGroup -ConnectionBroker $brokerHost -ErrorAction Stop
                        if ($cfg -and $cfg.UserGroup) {
                            $ugList = @($cfg.UserGroup)
                        }
                    } catch {}

                    $hosts = @(Get-RDSessionHost -CollectionName $c.CollectionName -ConnectionBroker $brokerHost -ErrorAction SilentlyContinue)
                    $hostNames = @($hosts | ForEach-Object { $_.SessionHost.Split('.')[0] }) -join ", "

                    $out += [PSCustomObject]@{
                        FarmShort  = $brokerHost.Split('.')[0]
                        BrokerFQDN = $brokerHost
                        Collection = [string]$c.CollectionName
                        HostsStr   = $hostNames
                        GroupsStr  = ($ugList -join "; ")
                    }
                }
            } catch {}
            return $out
        }

        $pool = [runspacefactory]::CreateRunspacePool(1, [Math]::Max(1, $script:candidateBrokers.Count))
        $pool.Open()
        $cJobs = @()
        foreach ($b in $script:candidateBrokers) {
            $ps = [powershell]::Create()
            $ps.RunspacePool = $pool
            [void]$ps.AddScript($colWorker).AddArgument($b)
            $cJobs += [PSCustomObject]@{ PS = $ps; Handle = $ps.BeginInvoke() }
        }

        $dt = New-Object System.Data.DataTable
        [void]$dt.Columns.Add("Ферма", [string])
        [void]$dt.Columns.Add("Коллекция", [string])
        [void]$dt.Columns.Add("Узлы RDSH", [string])
        [void]$dt.Columns.Add("Разрешенные группы (UserGroup)", [string])
        [void]$dt.Columns.Add("BrokerHost", [string])

        foreach ($j in $cJobs) {
            try {
                $resItems = $j.PS.EndInvoke($j.Handle)
                foreach ($it in $resItems) {
                    if (-not $it) { continue }
                    $r = $dt.NewRow()
                    $r["Ферма"]                          = $it.FarmShort
                    $r["Коллекция"]                      = $it.Collection
                    $r["Узлы RDSH"]                      = $it.HostsStr
                    $r["Разрешенные группы (UserGroup)"] = $it.GroupsStr
                    $r["BrokerHost"]                     = $it.BrokerFQDN
                    $dt.Rows.Add($r)
                }
            } catch {}
            finally { $j.PS.Dispose() }
        }
        $pool.Close(); $pool.Dispose()

        $dt.DefaultView.Sort = "Ферма ASC, Коллекция ASC"
        $script:collectionsTable = $dt
        $cgGrid.DataSource = $script:collectionsTable.DefaultView
        if ($cgGrid.Columns.Contains("BrokerHost")) { $cgGrid.Columns["BrokerHost"].Visible = $false }
        if ($cgGrid.Columns.Contains("Ферма")) { $cgGrid.Columns["Ферма"].FillWeight = 45 }
        if ($cgGrid.Columns.Contains("Коллекция")) { $cgGrid.Columns["Коллекция"].FillWeight = 75 }
        if ($cgGrid.Columns.Contains("Узлы RDSH")) { $cgGrid.Columns["Узлы RDSH"].FillWeight = 85 }
        if ($cgGrid.Columns.Contains("Разрешенные группы (UserGroup)")) { $cgGrid.Columns["Разрешенные группы (UserGroup)"].FillWeight = 150 }

        $btnCgRefresh.Enabled = $true
        & $FilterCollections
        & $SyncRightPanelWithSelectedRow
    }

    $cgGrid.Add_SelectionChanged($SyncRightPanelWithSelectedRow)
    $cbCgFarm.Add_SelectedIndexChanged($FilterCollections)
    $btnCgRefresh.Add_Click($LoadCollections)

    $btnAddFromAd.Add_Click({
        if ($cgGrid.SelectedRows.Count -eq 0) {
            [System.Windows.Forms.MessageBox]::Show("Сначала выберите коллекцию в таблице слева.", "Внимание", "OK", "Information")
            return
        }
        $picked = Select-AdGroupsDialog $cgForm
        if ($picked -and $picked.Count -gt 0) {
            foreach ($g in $picked) {
                if (-not [string]::IsNullOrWhiteSpace($g) -and (-not $lstGroups.Items.Contains($g))) {
                    [void]$lstGroups.Items.Add($g)
                }
            }
        }
    })

    $btnAddManual.Add_Click({
        $val = $txtManualGrp.Text.Trim()
        if ([string]::IsNullOrWhiteSpace($val)) { return }
        if ($val -notmatch "\\") {
            $dp = Get-DefaultDomainPrefix
            if ($dp) { $val = "$dp\$val" }
        }
        if (-not $lstGroups.Items.Contains($val)) {
            [void]$lstGroups.Items.Add($val)
        }
        $txtManualGrp.Text = ""
    })

    $btnRemoveGrp.Add_Click({
        $selItems = @($lstGroups.SelectedItems)
        foreach ($item in $selItems) {
            $lstGroups.Items.Remove($item)
        }
    })

    $btnApplyGroups.Add_Click({
        if ($cgGrid.SelectedRows.Count -eq 0) { return }
        $r      = $cgGrid.SelectedRows[0]
        $col    = [string]$r.Cells["Коллекция"].Value
        $broker = [string]$r.Cells["BrokerHost"].Value

        $newGroups = [string[]]@($lstGroups.Items | ForEach-Object { [string]$_ })
        if ($newGroups.Count -eq 0) {
            [System.Windows.Forms.MessageBox]::Show("Список групп не может быть пустым! Добавьте хотя бы одну группу доступа.", "Ошибка", "OK", "Warning")
            return
        }

        $confirm = "Применить новый список групп доступа ($($newGroups.Count) шт.) для коллекции '$col' на брокере $broker?`n`n" + ($newGroups -join "`n")
        if ([System.Windows.Forms.MessageBox]::Show($confirm, "Сохранение групп доступа коллекции", "YesNo", "Question") -eq "Yes") {
            try {
                Ensure-RDModule
                $lblCgStatus.Text = "Применение групп для коллекции '$col' на $broker..."
                $cgForm.Refresh()
                Set-RDSessionCollectionConfiguration -CollectionName $col -UserGroup $newGroups -ConnectionBroker $broker -ErrorAction Stop
                [System.Windows.Forms.MessageBox]::Show("Группы доступа для коллекции '$col' успешно обновлены!", "Успешно", "OK", "Information")
                & $LoadCollections
            } catch {
                [System.Windows.Forms.MessageBox]::Show("Ошибка при сохранении групп коллекции:`n$($_.Exception.Message)", "Ошибка Set-RDSessionCollectionConfiguration", "OK", "Error")
            }
        }
    })

    $cgForm.Add_Shown($LoadCollections)
    [void]$cgForm.ShowDialog($form)
}

# --- ОКНО НАСТРОЕК ИНФРАСТРУКТУРЫ (F12) ---
$ShowSettingsDialog = {
    if (-not (Assert-FullAdmin)) { return }
    $sForm = New-Object System.Windows.Forms.Form
    $sForm.Text = "Настройки инфраструктуры — Брокеры RDS и Сервер FSLogix"
    $sForm.Size = New-Object System.Drawing.Size(620, 490)
    $sForm.StartPosition = "CenterParent"
    $sForm.FormBorderStyle = "FixedDialog"
    $sForm.MaximizeBox = $false; $sForm.MinimizeBox = $false
    $sForm.BackColor = $clrBgMain
    $sForm.ForeColor = $clrTextPrimary
    $sForm.Font = New-Object System.Drawing.Font("Segoe UI", 9)
    $sForm.Add_HandleCreated({ [DarkUI]::UseImmersiveDarkMode($sForm.Handle) })

    $lblBTitle = New-Object System.Windows.Forms.Label
    $lblBTitle.Text = "Список серверов RD Connection Broker (по одному FQDN или IP на строку):"
    $lblBTitle.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 9.5, [System.Drawing.FontStyle]::Bold)
    $lblBTitle.ForeColor = $clrAccentBlue
    $lblBTitle.Location = New-Object System.Drawing.Point(20, 18); $lblBTitle.AutoSize = $true

    $txtBrokersList = New-Object System.Windows.Forms.TextBox
    $txtBrokersList.Multiline = $true
    $txtBrokersList.ScrollBars = "Vertical"
    $txtBrokersList.BackColor = $clrBgCard
    $txtBrokersList.ForeColor = $clrTextPrimary
    $txtBrokersList.BorderStyle = "FixedSingle"
    $txtBrokersList.Font = New-Object System.Drawing.Font("Consolas", 10)
    $txtBrokersList.Location = New-Object System.Drawing.Point(20, 44)
    $txtBrokersList.Size = New-Object System.Drawing.Size(560, 185)
    $txtBrokersList.Text = ($script:candidateBrokers -join "`r`n")

    $btnAdDiscover = New-ModernButton "🔍 Найти серверы RDS/RDCB в Active Directory" 20 238 330 32 ([System.Drawing.Color]::FromArgb(30, 64, 175)) ([System.Drawing.Color]::FromArgb(59, 130, 246))
    $btnClearList  = New-ModernButton "Очистить список"                              360 238 140 32 ([System.Drawing.Color]::FromArgb(51, 65, 85))  ([System.Drawing.Color]::FromArgb(71, 85, 105))

    $lblFTitle = New-Object System.Windows.Forms.Label
    $lblFTitle.Text = "Сервер хранения контейнеров профилей FSLogix (Samba SSH — IP или FQDN):"
    $lblFTitle.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 9.5, [System.Drawing.FontStyle]::Bold)
    $lblFTitle.ForeColor = $clrAccentBlue
    $lblFTitle.Location = New-Object System.Drawing.Point(20, 290); $lblFTitle.AutoSize = $true

    $txtFslServer = New-Object System.Windows.Forms.TextBox
    $txtFslServer.BackColor = $clrBgCard
    $txtFslServer.ForeColor = $clrTextPrimary
    $txtFslServer.BorderStyle = "FixedSingle"
    $txtFslServer.Font = New-Object System.Drawing.Font("Consolas", 10.5)
    $txtFslServer.Location = New-Object System.Drawing.Point(20, 316)
    $txtFslServer.Size = New-Object System.Drawing.Size(560, 28)
    $txtFslServer.Text = $script:fslogixHost

    $lblNote = New-Object System.Windows.Forms.Label
    $lblNote.Text = "Настройки сохраняются локально в %APPDATA%\RDSControlCenter\settings.json"
    $lblNote.ForeColor = $clrTextMuted
    $lblNote.Location = New-Object System.Drawing.Point(20, 355); $lblNote.AutoSize = $true

    $btnSaveCfg   = New-ModernButton "✔ Сохранить и опросить фермы" 20  392 260 36 ([System.Drawing.Color]::FromArgb(5, 150, 105)) ([System.Drawing.Color]::FromArgb(16, 185, 129))
    $btnCancelCfg = New-ModernButton "Отмена"                       295 392 120 36 ([System.Drawing.Color]::FromArgb(51, 65, 85))  ([System.Drawing.Color]::FromArgb(71, 85, 105))

    $btnAdDiscover.Add_Click({
        try {
            $s = [adsisearcher]"(&(objectCategory=computer)(|(name=*RDCB*)(name=*RDS*)(name=*BROKER*)(servicePrincipalName=*TERMSRV*)))"
            [void]$s.PropertiesToLoad.Add("dNSHostName")
            $s.PageSize = 200
            $found = @()
            foreach ($r in $s.FindAll()) {
                if ($r.Properties["dNSHostName"].Count -gt 0) {
                    $h = [string]$r.Properties["dNSHostName"][0]
                    if ($h -match "RDCB|BROKER") { $found += $h }
                }
            }
            if ($found.Count -eq 0) {
                foreach ($r in $s.FindAll()) {
                    if ($r.Properties["dNSHostName"].Count -gt 0) {
                        $found += [string]$r.Properties["dNSHostName"][0]
                    }
                }
            }
            $found = @($found | Select-Object -Unique | Sort-Object)
            if ($found.Count -gt 0) {
                $existing = @($txtBrokersList.Text -split "`r?`n" | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
                $merged = @($existing + $found | Select-Object -Unique)
                $txtBrokersList.Text = ($merged -join "`r`n")
                [System.Windows.Forms.MessageBox]::Show("Найдено серверов в AD: $($found.Count)", "Поиск в Active Directory", "OK", "Information")
            } else {
                [System.Windows.Forms.MessageBox]::Show("Серверы с именем RDCB/Broker не найдены автоматически. Введите FQDN или IP брокеров вручную.", "Поиск в AD", "OK", "Information")
            }
        } catch {
            [System.Windows.Forms.MessageBox]::Show("Ошибка обращения к AD: $($_.Exception.Message)", "Ошибка", "OK", "Warning")
        }
    })

    $btnClearList.Add_Click({ $txtBrokersList.Text = "" })

    $btnSaveCfg.Add_Click({
        $lines = @($txtBrokersList.Text -split "`r?`n" | ForEach-Object { $_.Trim() } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        Save-AppSettings $lines $txtFslServer.Text
        Update-BrokerComboList
        $cardFslogix.ValueText = if ($script:fslogixHost) { $script:fslogixHost } else { "Не задан" }
        $cardFslogix.Invalidate()
        $sForm.DialogResult = "OK"
        $sForm.Close()
        & $StartLoadSessions
    })

    $btnCancelCfg.Add_Click({ $sForm.Close() })

    $sForm.Controls.AddRange(@($lblBTitle, $txtBrokersList, $btnAdDiscover, $btnClearList, $lblFTitle, $txtFslServer, $lblNote, $btnSaveCfg, $btnCancelCfg))
    [void]$sForm.ShowDialog($form)
}

# --- ФУНКЦИЯ ИЗМЕНЕНИЯ СТАТУСА ПОДКЛЮЧЕНИЙ К УЗЛУ RDSH ---
function Set-RdsNodeDrainState([string]$brokerFqdn, [string]$rdshFqdn, [string]$newState) {
    if (-not (Assert-FullAdmin) -or -not (Test-AllowedBroker $brokerFqdn)) { return $false }
    Ensure-RDModule
    $applied = $false
    try {
        Set-RDSessionHost -SessionHost $rdshFqdn -NewConnectionAllowed $newState -ConnectionBroker $brokerFqdn -ErrorAction Stop
        $applied = $true
    } catch {
        try {
            $drainVal = switch ($newState) {
                "Yes"            { 0 }
                "NotUntilReboot" { 1 }
                "No"             { 2 }
                default          { 0 }
            }
            $reg = [Microsoft.Win32.RegistryKey]::OpenRemoteBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, $rdshFqdn)
            $key = $reg.CreateSubKey("SYSTEM\CurrentControlSet\Control\Terminal Server")
            $key.SetValue("TSServerDrainMode", $drainVal, [Microsoft.Win32.RegistryValueKind]::DWord)
            $key.Close()

            $wmi = Get-WmiObject -Namespace "root\CIMV2\TerminalServices" -Class "Win32_TerminalServiceSetting" -ComputerName $rdshFqdn -Authentication PacketPrivacy -ErrorAction SilentlyContinue
            if ($wmi) {
                $wmi.SessionBrokerDrainMode = $drainVal
                [void]$wmi.Put()
            }
            $reg.Close()
            $applied = $true
        } catch {}
    }
    return $applied
}

# --- READ-ONLY RDSH TELEMETRY (Ctrl+M; FullAdmin only) ---
$telemetryWorker = {
    param([string]$target,[string]$broker)
    $ErrorActionPreference = 'Stop'
    $result = [pscustomobject]@{ Target=$target; Broker=$broker; Cpu=$null; RamTotal=$null; RamFree=$null; RamUsedPct=$null; DiskFree=$null; DiskTotal=$null; SessionCount=$null; Measured=$null; Sessions=@(); Errors=@(); WtsStable=$false; ProcessOK=$false }
    $before = $null; $after = $null
    try { $before = @([RdsWts]::List($target)) } catch { $result.Errors += ('WTS before: ' + $_.Exception.Message) }
    try {
        $option = New-PSSessionOption -OpenTimeout 10000 -OperationTimeout 20000 -CancelTimeout 5000
        $sample = @(Invoke-Command -ComputerName $target -SessionOption $option -ErrorAction Stop -ScriptBlock {
            $ErrorActionPreference = 'Stop'
            $x = [pscustomobject]@{ Computer=$env:COMPUTERNAME; Cpu=$null; RamTotal=$null; RamFree=$null; RamUsedPct=$null; DiskFree=$null; DiskTotal=$null; Measured=[datetime]::UtcNow; Groups=@(); ProcessOK=$false; Errors=@() }
            try {
                $c = @(Get-CimInstance -ClassName Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'" -OperationTimeoutSec 10 -ErrorAction Stop)
                if ($c.Count -ne 1 -or $null -eq $c[0].PercentProcessorTime -or $c[0].PercentProcessorTime -gt 100) { throw 'Invalid CPU counter' }
                $x.Cpu = [double]$c[0].PercentProcessorTime
            } catch { $x.Errors += ('CPU: ' + $_.Exception.Message) }
            try {
                $o = Get-CimInstance -ClassName Win32_OperatingSystem -OperationTimeoutSec 10 -ErrorAction Stop
                if ($null -eq $o.FreePhysicalMemory -or $o.TotalVisibleMemorySize -le 0 -or $o.FreePhysicalMemory -gt $o.TotalVisibleMemorySize) { throw 'Invalid RAM counters' }
                $x.RamTotal = [math]::Round($o.TotalVisibleMemorySize / 1MB,2)
                $x.RamFree = [math]::Round($o.FreePhysicalMemory / 1MB,2)
                $x.RamUsedPct = [math]::Round(100.0 * (1.0 - [double]$o.FreePhysicalMemory / [double]$o.TotalVisibleMemorySize),1)
            } catch { $x.Errors += ('RAM: ' + $_.Exception.Message) }
            try {
                $d = Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DeviceID='C:'" -OperationTimeoutSec 10 -ErrorAction Stop
                if ($null -eq $d.FreeSpace -or $d.Size -le 0 -or $d.FreeSpace -gt $d.Size) { throw 'Invalid disk counters' }
                $x.DiskFree = [math]::Round($d.FreeSpace / 1GB,2)
                $x.DiskTotal = [math]::Round($d.Size / 1GB,2)
            } catch { $x.Errors += ('Disk C: ' + $_.Exception.Message) }
            try {
                $processes = @(Get-CimInstance -ClassName Win32_Process -Property Name,ProcessId,SessionId,WorkingSetSize -OperationTimeoutSec 15 -ErrorAction Stop | Where-Object { $_.SessionId -gt 0 })
                $x.Groups = @(foreach ($g in ($processes | Group-Object SessionId)) {
                    $valid = @($g.Group | Where-Object { $null -ne $_.WorkingSetSize })
                    if ($valid.Count -ne $g.Count) { throw ('Missing WorkingSetSize for session ' + $g.Name) }
                    $top = $valid | Sort-Object WorkingSetSize -Descending | Select-Object -First 1
                    [pscustomobject]@{ Id=[int]$g.Name; Count=$g.Count; Mb=[math]::Round(($valid | Measure-Object WorkingSetSize -Sum).Sum / 1MB,1); Top=[string]$top.Name; TopMb=[math]::Round($top.WorkingSetSize / 1MB,1) }
                })
                $x.ProcessOK = $true
            } catch { $x.Errors += ('Processes: ' + $_.Exception.Message); $x.Groups=@() }
            $x.Measured = [datetime]::UtcNow
            $x
        })
        if ($sample.Count -ne 1 -or $sample[0].Computer -ine $target.Split('.')[0]) { throw 'Unexpected telemetry source' }
        $s = $sample[0]
        foreach ($name in @('Cpu','RamTotal','RamFree','RamUsedPct','DiskFree','DiskTotal','Measured','ProcessOK')) { $result.$name = $s.$name }
        $result.Errors += @($s.Errors | Where-Object { $_ })
    } catch { $result.Errors += ('WinRM: ' + $_.Exception.Message); $s=$null }
    try { $after = @([RdsWts]::List($target)); $result.SessionCount=$after.Count } catch { $result.Errors += ('WTS after: ' + $_.Exception.Message) }
    if ($null -ne $before -and $null -ne $after) {
        $result.WtsStable = $true
        $old = @{}; foreach ($q in $before) { $old[[int]$q.Id]=$q }
        $groups = @{}; if ($s -and $s.ProcessOK) { foreach ($g in $s.Groups) { $groups[[int]$g.Id]=$g } }
        foreach ($q in $after) {
            $prev = $old[[int]$q.Id]
            if (-not $prev -or $prev.User -ine $q.User -or $prev.Domain -ine $q.Domain -or $prev.Logon -ne $q.Logon) { $result.WtsStable=$false; continue }
            $g = $groups[[int]$q.Id]
            $state = switch ([int]$q.State) { 0 {'Active'} 1 {'Connected'} 4 {'Disconnected'} default {'Other'} }
            $result.Sessions += [pscustomobject]@{ User=($q.Domain+'\'+$q.User); Id=$q.Id; State=$state; Logon=$q.Logon; Mb=if($g){$g.Mb}else{$null}; Count=if($g){$g.Count}else{$null}; Top=if($g){$g.Top}else{''}; TopMb=if($g){$g.TopMb}else{$null} }
        }
        if ($before.Count -ne $after.Count) { $result.WtsStable=$false }
        if (-not $result.WtsStable) { $result.Errors += 'WTS sessions changed; unstable rows excluded' }
    } else { $result.Errors += 'Session attribution unavailable' }
    $result
}

function New-RdsTelemetryGrid {
    $g = New-Object System.Windows.Forms.DataGridView
    $g.Dock='Fill'; $g.ReadOnly=$true; $g.AllowUserToAddRows=$false; $g.AllowUserToDeleteRows=$false; $g.RowHeadersVisible=$false
    $g.AutoSizeColumnsMode='Fill'; $g.SelectionMode='FullRowSelect'; $g.MultiSelect=$false
    $g.BackgroundColor=$clrBgMain; $g.BorderStyle='None'; $g.GridColor=$clrBgCard; $g.EnableHeadersVisualStyles=$false
    $g.ColumnHeadersDefaultCellStyle.BackColor=$clrBgCard; $g.ColumnHeadersDefaultCellStyle.ForeColor=$clrAccentBlue
    $g.DefaultCellStyle.BackColor=$clrBgSurface; $g.DefaultCellStyle.ForeColor=$clrTextPrimary; $g.DefaultCellStyle.NullValue='Н/Д'
    $g.DefaultCellStyle.SelectionBackColor=[System.Drawing.Color]::FromArgb(30,58,138)
    $g.AlternatingRowsDefaultCellStyle.BackColor=[System.Drawing.Color]::FromArgb(19,28,49)
    $g.RowTemplate.Height=30; $g.ColumnHeadersHeight=40
    return ,$g
}

$ShowRdsTelemetry = {
    if (-not (Assert-FullAdmin)) { return }
    $targets = @(foreach ($b in $script:allowedBrokers) { if (Test-AllowedBroker $b) { foreach ($target in @($script:hostsByBroker[$b])) { [pscustomobject]@{Target=$target;Broker=$b} } } })
    if ($targets.Count -eq 0) { [void][System.Windows.Forms.MessageBox]::Show('Нет разрешённых узлов в RBAC.'); return }
    $mForm = New-Object System.Windows.Forms.Form
    $mForm.Text='Мониторинг RDSH — CPU / RAM (только чтение)'; $mForm.Size=New-Object System.Drawing.Size(1280,680); $mForm.MinimumSize=New-Object System.Drawing.Size(1000,460)
    $mForm.StartPosition='CenterParent'; $mForm.BackColor=$clrBgMain; $mForm.ForeColor=$clrTextPrimary; $mForm.Font=New-Object System.Drawing.Font('Segoe UI',9)
    $mForm.Add_HandleCreated({ [DarkUI]::UseImmersiveDarkMode($mForm.Handle) })
    $topPanel=New-Object System.Windows.Forms.Panel; $topPanel.Dock='Top'; $topPanel.Height=64; $topPanel.BackColor=$clrBgSurface
    $refreshMon=New-ModernButton 'Обновить CPU/RAM' 12 12 175 36 ([System.Drawing.Color]::FromArgb(37,99,235)) ([System.Drawing.Color]::FromArgb(59,130,246))
    $monInfo=New-Object System.Windows.Forms.Label; $monInfo.Location=New-Object System.Drawing.Point(200,9); $monInfo.Size=New-Object System.Drawing.Size(770,48); $monInfo.ForeColor=$clrTextMuted
    $monInfo.Text='Все разрешённые узлы. Сумма Working Set по процессам может повторно учитывать общие страницы памяти.'
    $topPanel.Controls.AddRange(@($refreshMon,$monInfo))
    $statusMon=New-Object System.Windows.Forms.Label; $statusMon.Dock='Bottom'; $statusMon.Height=32; $statusMon.ForeColor=$clrAccentBlue; $statusMon.Padding=New-Object System.Windows.Forms.Padding(10,6,0,0)
    $tabs=New-Object System.Windows.Forms.TabControl; $tabs.Dock='Fill'
    $hostPage=New-Object System.Windows.Forms.TabPage; $hostPage.Text='Узлы RDSH'; $hostPage.BackColor=$clrBgMain
    $ramPage=New-Object System.Windows.Forms.TabPage; $ramPage.Text='Топ сессий по ОЗУ'; $ramPage.BackColor=$clrBgMain
    $hostGrid=New-RdsTelemetryGrid; $ramGrid=New-RdsTelemetryGrid
    $hostPage.Controls.Add($hostGrid); $ramPage.Controls.Add($ramGrid); $tabs.TabPages.AddRange(@($hostPage,$ramPage))
    $mForm.Controls.AddRange(@($tabs,$topPanel,$statusMon))
    $hostTable=New-Object System.Data.DataTable; $ramTable=New-Object System.Data.DataTable
    foreach ($c in @('Ферма','Узел')) { [void]$hostTable.Columns.Add($c,[string]) }
    foreach ($c in @('CPU %','RAM всего (ГиБ)','RAM свободно (ГиБ)','RAM занято %','C: свободно (ГиБ)','C: всего (ГиБ)')) { [void]$hostTable.Columns.Add($c,[double]) }
    [void]$hostTable.Columns.Add('Сессии',[int]); [void]$hostTable.Columns.Add('Замер',[datetime]); [void]$hostTable.Columns.Add('Опрос',[string]); [void]$hostTable.Columns.Add('Ошибка',[string])
    foreach ($c in @('Ферма','Узел','Логин','Статус')) { [void]$ramTable.Columns.Add($c,[string]) }
    [void]$ramTable.Columns.Add('ID',[int]); [void]$ramTable.Columns.Add('Working Set (МиБ)',[double]); [void]$ramTable.Columns.Add('Процессов',[int]); [void]$ramTable.Columns.Add('Топ процесс',[string]); [void]$ramTable.Columns.Add('Топ (МиБ)',[double])
    [void]$ramTable.Columns.Add('Вход',[datetime]); [void]$ramTable.Columns.Add('Замер',[datetime])
    $hostGrid.BindingContext=$mForm.BindingContext; $ramGrid.BindingContext=$mForm.BindingContext
    $hostGrid.DataSource=$hostTable.DefaultView; $ramGrid.DataSource=$ramTable.DefaultView
    foreach ($c in @('CPU %','RAM всего (ГиБ)','RAM свободно (ГиБ)','RAM занято %','C: свободно (ГиБ)','C: всего (ГиБ)')) { $hostGrid.Columns[$c].DefaultCellStyle.Format='N1' }
    foreach ($c in @('Working Set (МиБ)','Топ (МиБ)')) { $ramGrid.Columns[$c].DefaultCellStyle.Format='N1' }
    $hostGrid.Columns['Ошибка'].FillWeight=170; $hostGrid.Columns['Ошибка'].Visible=$true
    $hostGrid.Columns['Замер'].DefaultCellStyle.Format='HH:mm:ss'; $ramGrid.Columns['Замер'].DefaultCellStyle.Format='HH:mm:ss'; $ramGrid.Columns['Вход'].DefaultCellStyle.Format='dd.MM HH:mm'
    $hostTable.DefaultView.Sort='Ферма ASC, Узел ASC'; $ramTable.DefaultView.Sort='[Working Set (МиБ)] DESC'
    $monState=[pscustomobject]@{Busy=$false; Pool=$null; Jobs=@(); Done=0; Errors=0; Started=[datetime]::Now}
    $monTimer=New-Object System.Windows.Forms.Timer; $monTimer.Interval=200
    $monTimer.Add_Tick({
        foreach ($job in @($monState.Jobs | Where-Object { -not $_.Done -and $_.Handle.IsCompleted })) {
            $job.Done=$true; $monState.Done++
            $r=$null
            try { $output=@($job.PS.EndInvoke($job.Handle)); if ($output.Count -ne 1 -or $output[0].Target -ine $job.Target) { throw 'Invalid worker response' }; $r=$output[0] } catch { $r=[pscustomobject]@{Target=$job.Target;Broker=$job.Broker;Errors=@($_.Exception.Message);Sessions=@();Measured=$null} } finally { $job.PS.Dispose() }
            $row=$hostTable.NewRow(); $row['Ферма']=$job.Broker.Split('.')[0]; $row['Узел']=$job.Target.Split('.')[0]
            $err=@($r.Errors | Where-Object { $_ }); if ($err.Count -gt 0) { $monState.Errors++ }
            $row['Опрос']=if(-not $r.Measured){'Ошибка'}elseif($err.Count){'Частично'}else{'OK'}; $row['Ошибка']=$err -join '; '
            $map=@{'CPU %'='Cpu';'RAM всего (ГиБ)'='RamTotal';'RAM свободно (ГиБ)'='RamFree';'RAM занято %'='RamUsedPct';'C: свободно (ГиБ)'='DiskFree';'C: всего (ГиБ)'='DiskTotal';'Сессии'='SessionCount'}
            foreach($key in $map.Keys){ $value=$r.($map[$key]); if($null -ne $value){$row[$key]=$value} }
            if($r.Measured){$row['Замер']=([datetime]$r.Measured).ToLocalTime()}; [void]$hostTable.Rows.Add($row)
            foreach($u in @($r.Sessions)){
                $rr=$ramTable.NewRow(); $rr['Ферма']=$row['Ферма']; $rr['Узел']=$row['Узел']; $rr['Логин']=$u.User; $rr['ID']=$u.Id; $rr['Статус']=$u.State; $rr['Вход']=$u.Logon; $rr['Топ процесс']=$u.Top
                if($null -ne $u.Mb){$rr['Working Set (МиБ)']=$u.Mb}; if($null -ne $u.Count){$rr['Процессов']=$u.Count}; if($null -ne $u.TopMb){$rr['Топ (МиБ)']=$u.TopMb}; if($r.Measured){$rr['Замер']=([datetime]$r.Measured).ToLocalTime()}; [void]$ramTable.Rows.Add($rr)
            }
        }
        $statusMon.Text="Опрос: $($monState.Done)/$($targets.Count) | Узлов с ошибками: $($monState.Errors) | Сессий в отчёте: $($ramTable.Rows.Count)"
        if ($monState.Done -ge $targets.Count) { $monTimer.Stop(); $monState.Pool.Close(); $monState.Pool.Dispose(); $monState.Pool=$null; $monState.Jobs=@(); $monState.Busy=$false; $refreshMon.Enabled=$true; $statusMon.Text += " | Завершено: $(Get-Date -Format HH:mm:ss)" }
    })
    $loadMon={
        if ($monState.Busy -or -not (Assert-FullAdmin)) { return }
        $monState.Busy=$true; $refreshMon.Enabled=$false; $monState.Done=0; $monState.Errors=0; $monState.Jobs=@(); $hostTable.Clear(); $ramTable.Clear()
        try { $monState.Pool=[runspacefactory]::CreateRunspacePool(1,[math]::Min(6,$targets.Count)); $monState.Pool.Open() } catch { if($monState.Pool){$monState.Pool.Dispose(); $monState.Pool=$null}; $monState.Busy=$false; $refreshMon.Enabled=$true; $statusMon.Text='Ошибка запуска опроса: '+$_.Exception.Message; return }
        foreach ($t in $targets) {
            $ps=$null
            try { $ps=[powershell]::Create(); $ps.RunspacePool=$monState.Pool; [void]$ps.AddScript($telemetryWorker.ToString()).AddArgument($t.Target).AddArgument($t.Broker); $monState.Jobs += [pscustomobject]@{PS=$ps;Handle=$ps.BeginInvoke();Target=$t.Target;Broker=$t.Broker;Done=$false} } catch { if($ps){$ps.Dispose()}; $monState.Done++; $monState.Errors++; $row=$hostTable.NewRow(); $row['Ферма']=$t.Broker.Split('.')[0]; $row['Узел']=$t.Target.Split('.')[0]; $row['Опрос']='Ошибка'; $row['Ошибка']=$_.Exception.Message; [void]$hostTable.Rows.Add($row) }
        }
        $statusMon.Text="Опрос $($targets.Count) узлов..."; $monTimer.Start()
    }
    $refreshMon.Add_Click($loadMon); $mForm.Add_Shown($loadMon)
    $mForm.Add_FormClosing({param($sender,$e) if($monState.Busy){$e.Cancel=$true; $statusMon.Text='Опрос ещё выполняется; дождитесь завершения запросов.'}})
    try { [void]$mForm.ShowDialog($form) } finally { $monTimer.Stop(); $monTimer.Dispose(); $mForm.Dispose(); $hostTable.Dispose(); $ramTable.Dispose() }
}

# --- МОДУЛЬ УПРАВЛЕНИЯ УЗЛАМИ СЕАНСОВ RDSH (F4) ---
$ShowNodesManager = {
    if (-not (Assert-FullAdmin)) { return }
    if ($script:candidateBrokers.Count -eq 0) {
        & $ShowSettingsDialog
        return
    }

    $nForm = New-Object System.Windows.Forms.Form
    $nForm.Text = "Управление узлами сеансов RDSH (Разрешение / Запрет новых подключений)"
    $nForm.Size = New-Object System.Drawing.Size(1240, 600)
    $nForm.StartPosition = "CenterParent"
    $nForm.BackColor = $clrBgMain
    $nForm.ForeColor = $clrTextPrimary
    $nForm.Font = New-Object System.Drawing.Font("Segoe UI", 9)
    $nForm.Add_HandleCreated({ [DarkUI]::UseImmersiveDarkMode($nForm.Handle) })

    $nTop = New-Object System.Windows.Forms.Panel
    $nTop.Dock = "Top"; $nTop.Height = 58
    $nTop.BackColor = $clrBgSurface

    $lblNFarm = New-Object System.Windows.Forms.Label
    $lblNFarm.Text = "ФЕРМА:"
    $lblNFarm.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 8.5, [System.Drawing.FontStyle]::Bold)
    $lblNFarm.ForeColor = $clrTextMuted
    $lblNFarm.Location = New-Object System.Drawing.Point(16, 19); $lblNFarm.AutoSize = $true

    $cbNFarm = New-Object System.Windows.Forms.ComboBox
    $cbNFarm.DropDownStyle = "DropDownList"
    $cbNFarm.FlatStyle = "Flat"
    $cbNFarm.BackColor = $clrBgCard; $cbNFarm.ForeColor = $clrTextPrimary
    $cbNFarm.Location = New-Object System.Drawing.Point(75, 15); $cbNFarm.Size = New-Object System.Drawing.Size(155, 26)
    [void]$cbNFarm.Items.Add("Все фермы")
    foreach ($b in $script:candidateBrokers) { [void]$cbNFarm.Items.Add($b.Split('.')[0]) }
    $cbNFarm.SelectedIndex = if ($cbBrokers.SelectedIndex -lt $cbNFarm.Items.Count) { $cbBrokers.SelectedIndex } else { 0 }

    $btnNRefresh = New-ModernButton "⟳ Обновить узлы"               242 12 140 34 ([System.Drawing.Color]::FromArgb(37, 99, 235))  ([System.Drawing.Color]::FromArgb(59, 130, 246))
    $btnNAllow   = New-ModernButton "✔ Разрешить вход (Yes)"        390 12 185 34 ([System.Drawing.Color]::FromArgb(5, 150, 105))  ([System.Drawing.Color]::FromArgb(16, 185, 129))
    $btnNReboot  = New-ModernButton "⏸ Запретить до ребута (Drain)" 583 12 225 34 ([System.Drawing.Color]::FromArgb(180, 83, 9))   ([System.Drawing.Color]::FromArgb(217, 119, 6))
    $btnNDeny    = New-ModernButton "✖ Полный запрет (No)"          816 12 190 34 ([System.Drawing.Color]::FromArgb(185, 28, 28))  ([System.Drawing.Color]::FromArgb(239, 68, 68))
    $btnNColGrp  = New-ModernButton "★ Группы коллекций..."         1014 12 185 34 ([System.Drawing.Color]::FromArgb(109, 40, 217)) ([System.Drawing.Color]::FromArgb(139, 92, 246))

    $nTop.Controls.AddRange(@($lblNFarm, $cbNFarm, $btnNRefresh, $btnNAllow, $btnNReboot, $btnNDeny, $btnNColGrp))

    $nStatusPanel = New-Object System.Windows.Forms.Panel
    $nStatusPanel.Dock = "Bottom"; $nStatusPanel.Height = 32
    $nStatusPanel.BackColor = $clrBgSurface

    $lblNStatus = New-Object System.Windows.Forms.Label
    $lblNStatus.Text = "Опрос брокеров..."
    $lblNStatus.ForeColor = $clrAccentBlue
    $lblNStatus.Location = New-Object System.Drawing.Point(16, 7); $lblNStatus.AutoSize = $true
    $nStatusPanel.Controls.Add($lblNStatus)

    $nGrid = New-Object System.Windows.Forms.DataGridView
    $nGrid.Dock = "Fill"; $nGrid.AutoSizeColumnsMode = "Fill"
    $nGrid.SelectionMode = "FullRowSelect"; $nGrid.MultiSelect = $true
    $nGrid.ReadOnly = $true; $nGrid.AllowUserToAddRows = $false
    $nGrid.RowHeadersVisible = $false
    $nGrid.BackgroundColor = $clrBgMain
    $nGrid.BorderStyle = "None"
    $nGrid.CellBorderStyle = "SingleHorizontal"
    $nGrid.GridColor = $clrBgCard
    $nGrid.EnableHeadersVisualStyles = $false
    $nGrid.ColumnHeadersBorderStyle = "None"
    $nGrid.ColumnHeadersHeight = 38
    $nGrid.ColumnHeadersDefaultCellStyle.BackColor = $clrBgCard
    $nGrid.ColumnHeadersDefaultCellStyle.ForeColor = $clrAccentBlue
    $nGrid.ColumnHeadersDefaultCellStyle.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 9.2, [System.Drawing.FontStyle]::Bold)
    $nGrid.DefaultCellStyle.BackColor = $clrBgSurface
    $nGrid.DefaultCellStyle.ForeColor = $clrTextPrimary
    $nGrid.DefaultCellStyle.SelectionBackColor = [System.Drawing.Color]::FromArgb(30, 58, 138)
    $nGrid.DefaultCellStyle.SelectionForeColor = [System.Drawing.Color]::White
    $nGrid.AlternatingRowsDefaultCellStyle.BackColor = [System.Drawing.Color]::FromArgb(19, 28, 49)
    $nGrid.RowTemplate.Height = 34

    $dbProp = $nGrid.GetType().GetProperty("DoubleBuffered", [System.Reflection.BindingFlags]"Instance,NonPublic")
    if ($dbProp) { $dbProp.SetValue($nGrid, $true, $null) }

    $nGrid.Add_CellPainting({
        param($s, $e)
        if ($e.RowIndex -lt 0 -or $e.ColumnIndex -lt 0) { return }
        if ($nGrid.Columns[$e.ColumnIndex].Name -eq "Новые подключения") {
            $e.PaintBackground($e.ClipBounds, $true)
            $val = [string]$e.Value
            $g = $e.Graphics
            $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias

            $pillW = [Math]::Min(220, $e.CellBounds.Width - 12)
            $pillH = 22
            $pillX = $e.CellBounds.X + 6
            $pillY = $e.CellBounds.Y + [int](($e.CellBounds.Height - $pillH) / 2)
            $rect  = New-Object System.Drawing.Rectangle($pillX, $pillY, $pillW, $pillH)

            if ($val -match "Разрешены") {
                $bgB  = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(20, 83, 45))
                $penB = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(34, 197, 94), 1)
                $txtC = [System.Drawing.Color]::FromArgb(134, 239, 172)
            } elseif ($val -match "До перезагрузки") {
                $bgB  = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(120, 53, 15))
                $penB = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(245, 158, 11), 1)
                $txtC = [System.Drawing.Color]::FromArgb(253, 230, 138)
            } else {
                $bgB  = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(127, 29, 29))
                $penB = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(239, 68, 68), 1)
                $txtC = [System.Drawing.Color]::FromArgb(254, 202, 202)
            }

            $path = [DarkUI]::GetRoundedRect($rect, 10)
            $g.FillPath($bgB, $path)
            $g.DrawPath($penB, $path)
            [System.Windows.Forms.TextRenderer]::DrawText(
                $g, $val,
                (New-Object System.Drawing.Font("Segoe UI Semibold", 8.5, [System.Drawing.FontStyle]::Bold)),
                $rect, $txtC,
                [System.Windows.Forms.TextFormatFlags]::HorizontalCenter -bor [System.Windows.Forms.TextFormatFlags]::VerticalCenter
            )
            $path.Dispose(); $bgB.Dispose(); $penB.Dispose()
            $e.Handled = $true
        }
    })

    $nForm.Controls.AddRange(@($nGrid, $nTop, $nStatusPanel))
    $script:nodesTable = $null

    $FilterNodes = {
        if (-not $script:nodesTable) { return }
        if ($cbNFarm.SelectedIndex -gt 0) {
            $selF = $cbNFarm.SelectedItem.ToString()
            $script:nodesTable.DefaultView.RowFilter = "Ферма = '$selF'"
        } else {
            $script:nodesTable.DefaultView.RowFilter = ""
        }
        $lblNStatus.Text = "Показано узлов RDSH: $($script:nodesTable.DefaultView.Count) из $($script:nodesTable.Rows.Count)"
    }

    $LoadNodes = {
        $lblNStatus.Text = "Параллельный опрос узлов сеансов RDSH по всем фермам..."
        $btnNRefresh.Enabled = $false
        $nForm.Refresh()

        $nodeWorker = {
            param([string]$brokerHost)
            $list = @()
            $tcp = New-Object System.Net.Sockets.TcpClient
            try {
                $ar = $tcp.BeginConnect($brokerHost, 135, $null, $null)
                if (-not $ar.AsyncWaitHandle.WaitOne(400, $false)) { return $list }
                $tcp.EndConnect($ar)
            } catch { return $list }
            finally { $tcp.Close() }

            try {
                Import-Module RemoteDesktop -ErrorAction Stop
                $colls = @(Get-RDSessionCollection -ConnectionBroker $brokerHost -ErrorAction SilentlyContinue)
                if ($colls.Count -gt 0) {
                    foreach ($c in $colls) {
                        $hosts = @(Get-RDSessionHost -CollectionName $c.CollectionName -ConnectionBroker $brokerHost -ErrorAction SilentlyContinue)
                        foreach ($h in $hosts) {
                            $list += [PSCustomObject]@{
                                FarmShort  = $brokerHost.Split('.')[0]
                                BrokerFQDN = $brokerHost
                                Collection = [string]$c.CollectionName
                                HostShort  = [string]$h.SessionHost.Split('.')[0]
                                HostFQDN   = [string]$h.SessionHost
                                RawMode    = [string]$h.NewConnectionAllowed
                            }
                        }
                    }
                } else {
                    $hosts = @(Get-RDSessionHost -ConnectionBroker $brokerHost -ErrorAction SilentlyContinue)
                    foreach ($h in $hosts) {
                        $list += [PSCustomObject]@{
                            FarmShort  = $brokerHost.Split('.')[0]
                            BrokerFQDN = $brokerHost
                            Collection = [string]$h.CollectionName
                            HostShort  = [string]$h.SessionHost.Split('.')[0]
                            HostFQDN   = [string]$h.SessionHost
                            RawMode    = [string]$h.NewConnectionAllowed
                        }
                    }
                }
            } catch {}
            return $list
        }

        $pool = [runspacefactory]::CreateRunspacePool(1, [Math]::Max(1, $script:candidateBrokers.Count))
        $pool.Open()
        $nJobs = @()
        foreach ($b in $script:candidateBrokers) {
            $ps = [powershell]::Create()
            $ps.RunspacePool = $pool
            [void]$ps.AddScript($nodeWorker).AddArgument($b)
            $nJobs += [PSCustomObject]@{ PS = $ps; Handle = $ps.BeginInvoke() }
        }

        $dt = New-Object System.Data.DataTable
        [void]$dt.Columns.Add("Ферма", [string])
        [void]$dt.Columns.Add("Коллекция", [string])
        [void]$dt.Columns.Add("Сервер RDSH", [string])
        [void]$dt.Columns.Add("FQDN узла", [string])
        [void]$dt.Columns.Add("Новые подключения", [string])
        [void]$dt.Columns.Add("Всего сессий", [int])
        [void]$dt.Columns.Add("Активных", [int])
        [void]$dt.Columns.Add("Отключенных", [int])
        [void]$dt.Columns.Add("BrokerHost", [string])

        foreach ($j in $nJobs) {
            try {
                $items = $j.PS.EndInvoke($j.Handle)
                foreach ($it in $items) {
                    if (-not $it) { continue }
                    $dispMode = switch ($it.RawMode) {
                        "Yes"            { "● Разрешены (Yes)" }
                        "NotUntilReboot" { "⏸ До перезагрузки (Drain)" }
                        "No"             { "✖ Запрещены (No)" }
                        default          { $it.RawMode }
                    }

                    $totS = 0; $actS = 0; $dscS = 0
                    if ($script:table) {
                        $matched = @($script:table.Select("HostServerFQDN = '$($it.HostFQDN)'"))
                        $totS = $matched.Count
                        foreach ($m in $matched) {
                            if ($m["Статус"] -eq "Отключен") { $dscS++ } else { $actS++ }
                        }
                    }

                    $r = $dt.NewRow()
                    $r["Ферма"]             = $it.FarmShort
                    $r["Коллекция"]         = if ($it.Collection) { $it.Collection } else { "—" }
                    $r["Сервер RDSH"]       = $it.HostShort
                    $r["FQDN узла"]         = $it.HostFQDN
                    $r["Новые подключения"] = $dispMode
                    $r["Всего сессий"]      = $totS
                    $r["Активных"]          = $actS
                    $r["Отключенных"]       = $dscS
                    $r["BrokerHost"]        = $it.BrokerFQDN
                    $dt.Rows.Add($r)
                }
            } catch {}
            finally { $j.PS.Dispose() }
        }
        $pool.Close(); $pool.Dispose()

        if ($dt.Rows.Count -eq 0 -and $script:table -and $script:table.Rows.Count -gt 0) {
            $seenHosts = @{}
            foreach ($sr in $script:table.Rows) {
                $hFqdn = [string]$sr["HostServerFQDN"]
                if (-not $seenHosts.ContainsKey($hFqdn)) {
                    $seenHosts[$hFqdn] = $true
                    $drainStatus = "● Разрешены (Yes)"
                    try {
                        $reg = [Microsoft.Win32.RegistryKey]::OpenRemoteBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, $hFqdn)
                        $key = $reg.OpenSubKey("SYSTEM\CurrentControlSet\Control\Terminal Server")
                        if ($key) {
                            $dv = $key.GetValue("TSServerDrainMode")
                            if ($dv -eq 1) { $drainStatus = "⏸ До перезагрузки (Drain)" }
                            elseif ($dv -eq 2) { $drainStatus = "✖ Запрещены (No)" }
                            $key.Close()
                        }
                        $reg.Close()
                    } catch {}

                    $matched = @($script:table.Select("HostServerFQDN = '$hFqdn'"))
                    $actS = @($matched | Where-Object { $_["Статус"] -ne "Отключен" }).Count
                    $r = $dt.NewRow()
                    $r["Ферма"]             = [string]$sr["Ферма"]
                    $r["Коллекция"]         = "RDS Farm"
                    $r["Сервер RDSH"]       = [string]$sr["Сервер RDSH"]
                    $r["FQDN узла"]         = $hFqdn
                    $r["Новые подключения"] = $drainStatus
                    $r["Всего сессий"]      = $matched.Count
                    $r["Активных"]          = $actS
                    $r["Отключенных"]       = ($matched.Count - $actS)
                    $r["BrokerHost"]        = [string]$sr["BrokerHost"]
                    $dt.Rows.Add($r)
                }
            }
        }

        $dt.DefaultView.Sort = "Ферма ASC, [Сервер RDSH] ASC"
        $script:nodesTable = $dt
        $nGrid.DataSource = $script:nodesTable.DefaultView
        if ($nGrid.Columns.Contains("BrokerHost")) { $nGrid.Columns["BrokerHost"].Visible = $false }
        if ($nGrid.Columns.Contains("Новые подключения")) { $nGrid.Columns["Новые подключения"].FillWeight = 135 }

        $btnNRefresh.Enabled = $true
        & $FilterNodes
    }

    $ApplyNodeStateChange = {
        param([string]$targetMode, [string]$modeTitle)
        if ($nGrid.SelectedRows.Count -eq 0) {
            [System.Windows.Forms.MessageBox]::Show("Выберите один или несколько серверов RDSH в таблице.", "Управление узлами", "OK", "Information")
            return
        }

        $hostsList = @()
        foreach ($sr in $nGrid.SelectedRows) { $hostsList += [string]$sr.Cells["Сервер RDSH"].Value }

        $confirmMsg = "Установить режим '$modeTitle' для выбранных серверов RDSH ($($hostsList -join ', '))?"
        if ([System.Windows.Forms.MessageBox]::Show($confirmMsg, "Изменение режима подключений RDSH", "YesNo", "Question") -eq "Yes") {
            $lblNStatus.Text = "Применение режима '$modeTitle'..."
            $nForm.Refresh()
            $okCount = 0
            foreach ($sr in $nGrid.SelectedRows) {
                $bHost = [string]$sr.Cells["BrokerHost"].Value
                $hFqdn = [string]$sr.Cells["FQDN узла"].Value
                if (Set-RdsNodeDrainState $bHost $hFqdn $targetMode) { $okCount++ }
            }
            & $LoadNodes
            $lblNStatus.Text = "Режим успешно изменен для $okCount из $($hostsList.Count) узлов."
        }
    }

    $cbNFarm.Add_SelectedIndexChanged($FilterNodes)
    $btnNRefresh.Add_Click($LoadNodes)
    $btnNAllow.Add_Click({ & $ApplyNodeStateChange "Yes" "Разрешены (Yes)" })
    $btnNReboot.Add_Click({ & $ApplyNodeStateChange "NotUntilReboot" "Запретить до перезагрузки (NotUntilReboot)" })
    $btnNDeny.Add_Click({ & $ApplyNodeStateChange "No" "Полный запрет (No)" })
    $btnNColGrp.Add_Click($ShowCollectionGroupsManager)

    $nForm.Add_Shown($LoadNodes)
    [void]$nForm.ShowDialog($form)
}

# --- КАСТОМНАЯ ОТРИСОВКА ПИЛЮЛЬ СТАТУСА И ПРОСТОЯ ---
$grid.Add_CellPainting({
    param($sender, $e)
    if ($e.RowIndex -lt 0 -or $e.ColumnIndex -lt 0) { return }
    $colName = $grid.Columns[$e.ColumnIndex].Name

    if ($colName -eq "Статус") {
        $e.PaintBackground($e.ClipBounds, $true)
        $val = [string]$e.Value
        $g = $e.Graphics
        $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias

        $pillW = [Math]::Min(108, $e.CellBounds.Width - 12)
        $pillH = 22
        $pillX = $e.CellBounds.X + 6
        $pillY = $e.CellBounds.Y + [int](($e.CellBounds.Height - $pillH) / 2)
        $rect  = New-Object System.Drawing.Rectangle($pillX, $pillY, $pillW, $pillH)

        if ($val -eq "Активен" -or $val -eq "Подключен") {
            $bgB  = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(20, 83, 45))
            $penB = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(34, 197, 94), 1)
            $txtC = [System.Drawing.Color]::FromArgb(134, 239, 172)
            $disp = "● $val"
            if ($val -eq "Подключен") {
                $bgB.Dispose(); $penB.Dispose()
                $bgB = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(30, 58, 138))
                $penB = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(59, 130, 246), 1)
                $txtC = [System.Drawing.Color]::FromArgb(191, 219, 254)
            }
        } else {
            $bgB  = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(30, 41, 59))
            $penB = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(71, 85, 105), 1)
            $txtC = [System.Drawing.Color]::FromArgb(148, 163, 184)
            $disp = "○ Отключен"
        }

        $path = [DarkUI]::GetRoundedRect($rect, 10)
        $g.FillPath($bgB, $path)
        $g.DrawPath($penB, $path)
        [System.Windows.Forms.TextRenderer]::DrawText(
            $g, $disp,
            (New-Object System.Drawing.Font("Segoe UI Semibold", 8.5, [System.Drawing.FontStyle]::Bold)),
            $rect, $txtC,
            [System.Windows.Forms.TextFormatFlags]::HorizontalCenter -bor [System.Windows.Forms.TextFormatFlags]::VerticalCenter
        )
        $path.Dispose(); $bgB.Dispose(); $penB.Dispose()
        $e.Handled = $true
    }
    elseif ($colName -eq "Простой (мин)") {
        $idleVal = 0
        if ([int]::TryParse([string]$e.Value, [ref]$idleVal) -and $idleVal -ge 60) {
            $e.PaintBackground($e.ClipBounds, $true)
            $g = $e.Graphics
            $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias

            $pillW = [Math]::Min(86, $e.CellBounds.Width - 12)
            $pillH = 20
            $pillX = $e.CellBounds.X + 6
            $pillY = $e.CellBounds.Y + [int](($e.CellBounds.Height - $pillH) / 2)
            $rect  = New-Object System.Drawing.Rectangle($pillX, $pillY, $pillW, $pillH)

            $bgB  = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(120, 53, 15))
            $penB = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(245, 158, 11), 1)
            $path = [DarkUI]::GetRoundedRect($rect, 8)
            $g.FillPath($bgB, $path)
            $g.DrawPath($penB, $path)
            [System.Windows.Forms.TextRenderer]::DrawText(
                $g, "$idleVal мин",
                (New-Object System.Drawing.Font("Segoe UI Semibold", 8.5, [System.Drawing.FontStyle]::Bold)),
                $rect, [System.Drawing.Color]::FromArgb(253, 230, 138),
                [System.Windows.Forms.TextFormatFlags]::HorizontalCenter -bor [System.Windows.Forms.TextFormatFlags]::VerticalCenter
            )
            $path.Dispose(); $bgB.Dispose(); $penB.Dispose()
            $e.Handled = $true
        }
    }
})

# --- FSLOGIX: VHDX diagnostics ---
function Get-FSLogixLocalPath([string]$targetHost, [string]$kind) {
    $targetHost = $targetHost.Trim().ToLowerInvariant()
    if ($targetHost -notmatch '^[a-z0-9][a-z0-9.-]{0,252}$') { throw 'Некорректный адрес сервера FSLogix.' }
    if ($kind -notin @('cred','trust')) { throw 'Invalid FSLogix local file type.' }
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $hash = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($targetHost))).Replace('-','').ToLowerInvariant()
    } finally { $sha.Dispose() }
    $extension = if ($kind -eq 'cred') { 'xml' } else { 'txt' }
    return (Join-Path $script:configDir ("fslogix_{0}_{1}.{2}" -f $kind,$hash,$extension))
}

function ConvertFrom-SambaLockJson([string]$jsonText) {
    if ([string]::IsNullOrWhiteSpace($jsonText)) { throw 'Samba вернула пустой ответ, состояние контейнеров неизвестно.' }
    $doc = ConvertFrom-Json -InputObject $jsonText -ErrorAction Stop
    if ($doc -isnot [pscustomobject] -or $null -eq $doc.PSObject.Properties['open_files'] -or $doc.open_files -isnot [pscustomobject]) {
        throw 'Некорректный JSON Samba: отсутствует объект open_files.'
    }
    $records = [System.Collections.Generic.List[object]]::new()
    $pidCounts = @{}
    $totalHandles = 0
    $totalInvalidTimes = 0
    foreach ($file in $doc.open_files.PSObject.Properties) {
        $path = [string]$file.Name
        if ($path -notmatch '\.vhdx?$') { continue }
        if ($file.Value -isnot [pscustomobject] -or $file.Value.opens -isnot [pscustomobject]) {
            throw 'Некорректный JSON Samba: отсутствует объект opens для VHD/VHDX.'
        }
        $opens = @($file.Value.opens.PSObject.Properties)
        if ($opens.Count -eq 0) { throw 'Некорректный JSON Samba: VHD/VHDX без открытых дескрипторов.' }
        $pids = @()
        $uids = @()
        $modes = @()
        $times = @()
        $invalidTimes = @()
        foreach ($entry in $opens) {
            $o = $entry.Value
            $smbPid = [string]$o.server_id.pid
            $shareId = [string]$o.share_file_id
            $uniqueId = [string]$o.server_id.unique_id
            $uid = [string]$o.uid
            if ($smbPid -notmatch '^[1-9][0-9]*$' -or $shareId -notmatch '^[0-9]+$' -or $uniqueId -notmatch '^[0-9]+$' -or $uid -notmatch '^[0-9]+$') {
                throw 'Некорректная идентификация открытого дескриптора Samba.'
            }
            if ($o.access_mask.WRITE_DATA -isnot [bool] -or $o.access_mask.APPEND_DATA -isnot [bool]) {
                throw 'Некорректная маска доступа Samba.'
            }
            $opened = [DateTimeOffset]::MinValue
            $rawTime = [string]$o.opened_at
            if ($rawTime -cmatch '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,7})?(?:Z|[+-]\d{2}:\d{2})$' -and [DateTimeOffset]::TryParse($rawTime,[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::None,[ref]$opened)) {
                $times += $opened
            } else {
                # Display unknown instead of inventing a time or losing the entire list.
                # Keep the original value visible in the read-only diagnostic.
                $shownTime = $rawTime -replace '[\x00-\x1F\x7F]', '?'
                if ($shownTime.Length -gt 160) { $shownTime = $shownTime.Substring(0,160) + '...' }
                if ([string]::IsNullOrWhiteSpace($shownTime)) { $shownTime = '<empty>' }
                $invalidTimes += $shownTime
                $totalInvalidTimes++
            }
            $pids += $smbPid
            $uids += $uid
            if ($o.access_mask.WRITE_DATA -or $o.access_mask.APPEND_DATA) { $modes += 'RDWR' }
            else { $modes += 'RDONLY' }
        }
        $pids = @($pids | Sort-Object -Unique)
        foreach ($smbPid in $pids) {
            if (-not $pidCounts.ContainsKey($smbPid)) { $pidCounts[$smbPid] = 0 }
            $pidCounts[$smbPid]++
        }
        $name = ($path -split '/')[-1]
        $guessedUser = [IO.Path]::GetFileNameWithoutExtension($name)
        if ($name -match '^Profile_(.+)\.vhdx?$') { $guessedUser = $Matches[1] }
        elseif ($name -match '^ODFC_(.+)\.vhdx?$') { $guessedUser = $Matches[1] }
        $timeValid = ($invalidTimes.Count -eq 0 -and $times.Count -eq $opens.Count)
        $displayTime = 'Н/Д'
        if ($timeValid) {
            $firstOpened = ($times | Sort-Object | Select-Object -First 1)
            $displayTime = $firstOpened.ToLocalTime().ToString('yyyy-MM-dd HH:mm:ss zzz',[Globalization.CultureInfo]::InvariantCulture)
        }
        $totalHandles += $opens.Count
        $records.Add([pscustomobject]@{
            Path=$path
            User=$guessedUser
            Pids=$pids
            Uids=@($uids | Sort-Object -Unique)
            Mode=(@($modes | Sort-Object -Unique) -join ' + ')
            OpenedAt=$displayTime
            OpenedAtValid=$timeValid
            InvalidOpenedAt=@($invalidTimes)
            HandleCount=$opens.Count
            MaxContainersPerPid=0
        })
    }
    foreach ($record in $records) {
        $record.MaxContainersPerPid = [int](($record.Pids | ForEach-Object { $pidCounts[$_] } | Measure-Object -Maximum).Maximum)
    }
    return [pscustomobject]@{
        Rows=@($records.ToArray())
        HandleCount=$totalHandles
        InvalidTimeCount=$totalInvalidTimes
        Timestamp=[string]$doc.timestamp
    }
}

function Get-FSLogixSnapshot([string]$targetHost, [System.Management.Automation.PSCredential]$cred, [bool]$fullStatus = $false) {
    if (-not $script:isFullAdmin) { throw 'Access denied.' }
    if ($null -eq $cred) { throw 'Не заданы учетные данные SSH.' }
    $targetHost = $targetHost.Trim().ToLowerInvariant()
    if ($null -eq $script:fsSite -or @($script:fsSite.SshHosts) -notcontains $targetHost) { throw 'FSLogix server not approved by site configuration.' }
    # Requires Posh-SSH 4.0.0 (SSH.NET 2025.1).
    Import-Module Posh-SSH -RequiredVersion 4.0.0 -ErrorAction Stop
    $trustPath = Get-FSLogixLocalPath $targetHost 'trust'
    $isNewPin = -not (Test-Path -LiteralPath $trustPath)
    if ($isNewPin) {
        $pin = [Microsoft.VisualBasic.Interaction]::InputBox(
            "Введите SHA256-отпечаток ключа ED25519 сервера $targetHost, проверенный через доверенную консоль сервера. Не принимайте неизвестный ключ автоматически.",
            'Проверка SSH-ключа FSLogix','').Trim()
    } else {
        $pin = (Get-Content -LiteralPath $trustPath -Raw -ErrorAction Stop).Trim()
    }
    if ($pin -cnotmatch '^SHA256:[A-Za-z0-9+/]{43}$') {
        throw 'Требуется проверенный SHA256-отпечаток ED25519 (в формате OpenSSH).'
    }
    # Isolated trusted-host store: do not inherit previously auto-accepted keys.
    $trust = New-SSHMemoryTrustedHostStore -ErrorAction Stop
    [void](New-SSHTrustedHost -HostName $targetHost -Fingerprint ($pin.Substring(7)) -HostKeyName 'ssh-ed25519' -TrustedHostStore $trust -ErrorAction Stop)
    $sess = $null
    $cmd = $null
    $stdin = $null
    $secretBytes = $null
    $plain = $null
    try {
        $sess = New-SSHSession -ComputerName $targetHost -Credential $cred -TrustedHostStore $trust -ErrorOnUntrusted -Encoding ([Text.Encoding]::UTF8) -ConnectionTimeout 10 -ErrorAction Stop
        if ($null -eq $sess -or -not $sess.Session.IsConnected) { throw 'SSH-соединение не установлено.' }
        # The command is fixed; no filename, PID, password or user input is interpolated.
        if ($cred.UserName -ceq 'root') {
            $command = if ($fullStatus) { '/usr/bin/env TZ=UTC /usr/bin/smbstatus --json' } else { '/usr/bin/env TZ=UTC /usr/bin/smbstatus -L --json' }
            $cmd = $sess.Session.CreateCommand($command)
            $cmd.CommandTimeout = [TimeSpan]::FromSeconds(30)
            [void]$cmd.Execute()
        } else {
            $plain = $cred.GetNetworkCredential().Password
            if ($plain -match "[\r\n]") { throw 'Пароль sudo не должен содержать перевод строки.' }
            $secretBytes = [Text.Encoding]::UTF8.GetBytes($plain + "`n")
            $plain = $null
            $command = if ($fullStatus) { "sudo -k -S -p '' -- /usr/bin/env TZ=UTC /usr/bin/smbstatus --json" } else { "sudo -k -S -p '' -- /usr/bin/env TZ=UTC /usr/bin/smbstatus -L --json" }
            $cmd = $sess.Session.CreateCommand($command)
            $cmd.CommandTimeout = [TimeSpan]::FromSeconds(30)
            $task = $cmd.ExecuteAsync([Threading.CancellationToken]::None)
            if (-not $task.IsCompleted) {
                $stdin = $cmd.CreateInputStream()
                try {
                    $stdin.Write($secretBytes,0,$secretBytes.Length)
                    $stdin.Flush()
                } finally {
                    $stdin.Dispose()
                    $stdin = $null
                }
            }
            $task.GetAwaiter().GetResult()
        }
        if ($null -eq $cmd.ExitStatus -or $cmd.ExitStatus -ne 0) {
            throw ("smbstatus failed (exit {0}): {1}" -f $cmd.ExitStatus,$cmd.Error)
        }
        if (-not [string]::IsNullOrWhiteSpace($cmd.Error)) {
            throw ("smbstatus returned diagnostic output; snapshot rejected: {0}" -f $cmd.Error)
        }
        $snapshot = ConvertFrom-SambaLockJson $cmd.Result
        if ($fullStatus) { $snapshot | Add-Member -NotePropertyName RawDocument -NotePropertyValue (ConvertFrom-Json -InputObject $cmd.Result -ErrorAction Stop) }
        # Persist only a key that has been explicitly provided and used successfully.
        if ($isNewPin) {
            Set-Content -LiteralPath $trustPath -Value $pin -Encoding ASCII -ErrorAction Stop
        }
        return $snapshot
    } finally {
        if ($null -ne $secretBytes) { [Array]::Clear($secretBytes,0,$secretBytes.Length) }
        $plain = $null
        if ($null -ne $stdin) { try { $stdin.Dispose() } catch {} }
        if ($null -ne $cmd) { try { $cmd.Dispose() } catch {} }
        if ($null -ne $sess) { try { Remove-SSHSession -SSHSession $sess -ErrorAction Stop | Out-Null } catch { try { $sess.Session.Dispose() } catch {} } }
    }
}

function Request-FSLogixCredentials([string]$targetHost) {
    $cForm = New-Object System.Windows.Forms.Form
    $cForm.Text = "SSH Авторизация — $targetHost"
    $cForm.Size = New-Object System.Drawing.Size(430, 270)
    $cForm.StartPosition = "CenterParent"
    $cForm.FormBorderStyle = "FixedDialog"
    $cForm.MaximizeBox = $false; $cForm.MinimizeBox = $false
    $cForm.BackColor = $clrBgMain
    $cForm.ForeColor = $clrTextPrimary
    $cForm.Font = New-Object System.Drawing.Font("Segoe UI", 9)
    $cForm.Add_HandleCreated({ [DarkUI]::UseImmersiveDarkMode($cForm.Handle) })

    $l1 = New-Object System.Windows.Forms.Label
    $l1.Text = "Логин SSH (root или пользователь с sudo):"
    $l1.ForeColor = $clrTextMuted
    $l1.Location = New-Object System.Drawing.Point(20, 20); $l1.AutoSize = $true

    $tUser = New-Object System.Windows.Forms.TextBox
    $tUser.BackColor = $clrBgCard; $tUser.ForeColor = $clrTextPrimary; $tUser.BorderStyle = "FixedSingle"
    $tUser.Location = New-Object System.Drawing.Point(20, 42); $tUser.Size = New-Object System.Drawing.Size(370, 25)
    $tUser.Text = ""

    $l2 = New-Object System.Windows.Forms.Label
    $l2.Text = "Пароль SSH / sudo (шифруется Windows DPAPI):"
    $l2.ForeColor = $clrTextMuted
    $l2.Location = New-Object System.Drawing.Point(20, 80); $l2.AutoSize = $true

    $tPass = New-Object System.Windows.Forms.TextBox
    $tPass.BackColor = $clrBgCard; $tPass.ForeColor = $clrTextPrimary; $tPass.BorderStyle = "FixedSingle"
    $tPass.Location = New-Object System.Drawing.Point(20, 102); $tPass.Size = New-Object System.Drawing.Size(370, 25)
    $tPass.PasswordChar = '*'

    $chkSave = New-Object System.Windows.Forms.CheckBox
    $chkSave.Text = "Сохранить зашифрованным в профиле Windows"
    $chkSave.ForeColor = $clrTextPrimary
    $chkSave.Location = New-Object System.Drawing.Point(20, 140); $chkSave.AutoSize = $true
    $chkSave.Checked = $false

    $bOk     = New-ModernButton "Сохранить и подключиться" 20  178 230 34 ([System.Drawing.Color]::FromArgb(5, 150, 105)) ([System.Drawing.Color]::FromArgb(16, 185, 129))
    $bCancel = New-ModernButton "Отмена"                   260 178 130 34 ([System.Drawing.Color]::FromArgb(51, 65, 85))  ([System.Drawing.Color]::FromArgb(71, 85, 105))

    $script:credResult = $null
    $bOk.Add_Click({
        if ([string]::IsNullOrWhiteSpace($tUser.Text) -or [string]::IsNullOrWhiteSpace($tPass.Text)) {
            [System.Windows.Forms.MessageBox]::Show("Введите логин и пароль SSH.", "Внимание", "OK", "Warning")
            return
        }
        $secPass = ConvertTo-SecureString $tPass.Text -AsPlainText -Force
        $credObj = New-Object System.Management.Automation.PSCredential($tUser.Text.Trim(), $secPass)
        $bOk.Enabled = $false
        try {
            [void](Get-FSLogixSnapshot $targetHost $credObj)
            if ($chkSave.Checked) {
                $credPath = Get-FSLogixLocalPath $targetHost 'cred'
                $credObj | Export-Clixml -LiteralPath $credPath -Force -ErrorAction Stop
            }
        } catch {
            [void][System.Windows.Forms.MessageBox]::Show("Проверка SSH / sudo / JSON не пройдена:`n$($_.Exception.Message)", "FSLogix", "OK", "Error")
            return
        } finally { $bOk.Enabled = $true }
        $tPass.Clear()
        $script:credResult = $credObj
        $cForm.DialogResult = "OK"
        $cForm.Close()
    })
    $bCancel.Add_Click({ $cForm.Close() })

    $cForm.Controls.AddRange(@($l1, $tUser, $l2, $tPass, $chkSave, $bOk, $bCancel))
    [void]$cForm.ShowDialog($form)
    $result = $script:credResult
    $script:credResult = $null
    $cForm.Dispose()
    return $result
}

function Get-FSLogixCredential([string]$targetHost, [bool]$forcePrompt = $false) {
    $credPath = Get-FSLogixLocalPath $targetHost 'cred'
    if (-not $forcePrompt -and (Test-Path -LiteralPath $credPath)) {
        try {
            $saved = Import-Clixml -LiteralPath $credPath -ErrorAction Stop
            if ($saved -is [System.Management.Automation.PSCredential]) { return $saved }
        } catch {}
    }
    # Legacy ssh_cred.xml is intentionally not imported automatically:
    # it has no binding to a verified server.
    return (Request-FSLogixCredentials $targetHost)
}

# --- FSLogix RPC diagnostics; enumeration only ---
function Get-FSLogixRpcFiles([string]$targetHost) {
    if (-not $script:isFullAdmin) { throw 'Access denied.' }
    if ($null -eq $script:fsSite -or @($script:fsSite.SshHosts) -notcontains $targetHost -or $targetHost -notmatch '^[a-zA-Z0-9][a-zA-Z0-9.-]*$') { throw 'RPC server not approved.' }
    if (-not ('RdsFsRpcReader' -as [type])) {
        $rpcSource = @'
using System;
using System.Runtime.InteropServices;
using System.Collections.Generic;
public static class RdsFsRpcReader {
    [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
    public struct FileInfo3 {
        public uint FileId, Permissions, Locks;
        [MarshalAs(UnmanagedType.LPWStr)] public string Path;
        [MarshalAs(UnmanagedType.LPWStr)] public string UserName;
    }
    [DllImport("Netapi32.dll", CharSet=CharSet.Unicode)]
    private static extern uint NetFileEnum(string server, string path, string user, uint level, out IntPtr buffer, uint maxlen, out uint read, out uint total, ref UIntPtr resume);
    [DllImport("Netapi32.dll")] private static extern uint NetApiBufferFree(IntPtr buffer);
    public static FileInfo3[] List(string server) {
        var result = new List<FileInfo3>();
        var ids = new HashSet<uint>();
        var resumes = new HashSet<UIntPtr>();
        UIntPtr resume = UIntPtr.Zero;
        uint status;
        do {
            IntPtr buffer = IntPtr.Zero;
            uint read, total;
            try {
                status = NetFileEnum(server, null, null, 3, out buffer, uint.MaxValue, out read, out total, ref resume);
                if (status != 0 && status != 234) throw new System.ComponentModel.Win32Exception((int)status);
                if (read > 0 && buffer == IntPtr.Zero) throw new InvalidOperationException("Missing RPC buffer");
                if (status == 234 && (read == 0 || !resumes.Add(resume))) throw new InvalidOperationException("Incomplete RPC enumeration");
                int size = Marshal.SizeOf(typeof(FileInfo3));
                for (uint i = 0; i < read; i++) {
                    var f = (FileInfo3)Marshal.PtrToStructure(IntPtr.Add(buffer, checked((int)i * size)), typeof(FileInfo3));
                    if (String.IsNullOrEmpty(f.Path) || !ids.Add(f.FileId)) throw new InvalidOperationException("Invalid or duplicate RPC file record");
                    result.Add(f);
                }
            } finally { if (buffer != IntPtr.Zero) NetApiBufferFree(buffer); }
        } while (status == 234);
        return result.ToArray();
    }
}
'@
        Add-Type -TypeDefinition $rpcSource -ErrorAction Stop
    }
    return [RdsFsRpcReader]::List(('\\' + $targetHost))
}

function Get-FSLogixRpcDiagnostic([string]$targetHost, [System.Management.Automation.PSCredential]$cred, [string]$selectedPath) {
    if (-not $script:isFullAdmin) { throw 'Access denied.' }
    # Sequential snapshots are diagnostic only. They are NOT an atomic view.
    $before = Get-FSLogixSnapshot $targetHost $cred
    $rpc = @(Get-FSLogixRpcFiles $targetHost)
    $after = Get-FSLogixSnapshot $targetHost $cred
    $a = @($before.Rows | Where-Object { $_.Path -ceq $selectedPath })
    $b = @($after.Rows | Where-Object { $_.Path -ceq $selectedPath })
    if ($a.Count -ne 1 -or $b.Count -ne 1) { throw 'Контейнер исчез или изменился. Обновите список.' }
    if ($selectedPath -cnotmatch '^/[^\\:]+\.([vV][hH][dD][xX]?)$' -or ($selectedPath.Split('/') -contains '..') -or ($selectedPath.Split('/') -contains '.')) {
        throw 'Неизвестный формат пути Samba. RPC-сопоставление запрещено.'
    }
    # Verified Samba convention for this deployment: /path -> C:\path.
    # Preserve case; Linux paths are case-sensitive.
    $rpcPath = 'C:' + $selectedPath.Replace('/','\')
    $hits = @($rpc | Where-Object { $_.Path -ceq $rpcPath })
    $timeValid = ($a[0].OpenedAtValid -and $b[0].OpenedAtValid)
    $stable = ($timeValid -and $a[0].HandleCount -eq $b[0].HandleCount -and ($a[0].Pids -join ',') -ceq ($b[0].Pids -join ',') -and ($a[0].Uids -join ',') -ceq ($b[0].Uids -join ',') -and $a[0].OpenedAt -ceq $b[0].OpenedAt -and $a[0].Mode -ceq $b[0].Mode)
    $countMatch = ($hits.Count -eq $b[0].HandleCount)
    $ownerMatch = ($hits.Count -gt 0 -and @($hits | Where-Object { $_.UserName -ine $b[0].User }).Count -eq 0)
    $lines = @(
        "Samba: $selectedPath"
        "RPC: $rpcPath"
        "Дескрипторы Samba до / после: $($a[0].HandleCount) / $($b[0].HandleCount)"
        "Дескрипторы RPC: $($hits.Count)"
        "PID: $($b[0].Pids -join ', ')"
        "Время открытия подтверждено: $timeValid"
        "Некорректные значения до: $($a[0].InvalidOpenedAt -join '; ')"
        "Некорректные значения после: $($b[0].InvalidOpenedAt -join '; ')"
        "Стабильность сводных данных: $stable"
        "Совпадение числа дескрипторов: $countMatch"
        "Совпадение RPC-логина с именем файла: $ownerMatch"
        ''
    )
    foreach ($f in $hits) { $lines += "File ID: $($f.FileId) | User: $($f.UserName) | Perms: $($f.Permissions) | Locks: $($f.Locks)" }
    $lines += ''
    $lines += 'Раздел RPC: сам по себе не проверяет RDS-сессии и подключение VHDX. Закрытие файлов отключено.'
    return [pscustomobject]@{ Report=($lines -join "`r`n"); Matched=($stable -and $countMatch -and $ownerMatch) }
}

# --- Internal FSLogix recovery triage: diagnostics only, no close/detach ---
function Get-FSLogixRecoveryAssessment([int]$sessionCount, [int]$localCount, [int]$registryCount, [int]$uncertaintyCount) {
    # Classify evidence, never grant permission to mutate a profile.
    if ($sessionCount -gt 0) {
        $route = 'SESSION_PRESENT'; $next = 'User session exists; use normal sign-out if appropriate; do not unlock.'
    } elseif ($localCount -gt 0) {
        $route = 'RDSH_RECOVERY_CANDIDATE'; $next = 'Check sign-out completion, profile hive, FSLogix logs and exact mounted disk on named RDSH. Recover local state before SMB close.'
    } elseif ($registryCount -gt 0) {
        $route = 'REGISTRY_RESIDUE_CANDIDATE'; $next = 'Inspect FSLogix session registry and sign-out logs. Do not delete keys or close SMB files based on registry presence alone.'
    } else {
        $route = 'SMB_RESIDUE_CANDIDATE'; $next = 'If sign-out and absence of local attachment are independently verified, consider targeted RPC close in a controlled recovery operation.'
    }
    $status = if ($sessionCount -gt 0) { 'SESSION_PRESENT' } elseif ($uncertaintyCount -gt 0) { 'AUDIT_INCOMPLETE' } else { $route }
    return [pscustomobject]@{ Status=$status; Route=$route; Next=$next }
}
function Get-FSLogixSafetyDiagnostic([string]$targetHost, [System.Management.Automation.PSCredential]$cred, [string]$selectedPath) {
    if (-not $script:isFullAdmin) { throw 'Access denied.' }
    if ($null -eq $script:fsSite -or @($script:fsSite.SshHosts) -notcontains $targetHost) { throw 'FSLogix site scope unavailable.' }
    $expected=@($script:fsExpectedHosts)
    $configured=@($script:allowedBrokers | ForEach-Object {$script:hostsByBroker[$_]} | Sort-Object -Unique)
    if ($expected.Count -eq 0 -or $expected.Count -ne $configured.Count -or @(Compare-Object -ReferenceObject $expected -DifferenceObject $configured).Count -ne 0) { throw 'RBAC and FSLogix site scopes differ.' }
    $pattern='^'+[regex]::Escape([string]$script:fsSite.SambaRoot)+'/([^/\\:]+)_(S-1-5-21-(?:[0-9]+-){3}[0-9]+)/[Pp][Rr][Oo][Ff][Ii][Ll][Ee]_([^/\\:]+)\.[vV][hH][dD][xX]$'
    if ($selectedPath -cnotmatch $pattern) { throw 'Unsupported profile path; SID cannot be verified.' }
    $user = $Matches[1]; $sid = $Matches[2]; $fileUser = $Matches[3]
    if ($user -ine $fileUser -or $sid -notmatch ('^'+[regex]::Escape([string]$script:fsSite.DomainSid)+'-[0-9]+$')) { throw 'Profile name or domain SID differs.' }
    $account = (New-Object System.Security.Principal.SecurityIdentifier($sid)).Translate([System.Security.Principal.NTAccount]).Value
    if (($account -split '\\')[-1] -ine $user) { throw 'SID translation does not match profile username.' }
    $rpcDiag = Get-FSLogixRpcDiagnostic $targetHost $cred $selectedPath
    $blocks = [System.Collections.Generic.List[string]]::new()
    $evidence = [System.Collections.Generic.List[string]]::new()
    $sessionTotal = 0; $localTotal = 0; $registryTotal = 0
    $mountHosts = [System.Collections.Generic.List[string]]::new()
    $busyHosts = [System.Collections.Generic.List[string]]::new()
    $selectedClients = [System.Collections.Generic.List[string]]::new()
    $uncPath = [string]$script:fsSite.ProfileUnc + '\' + $selectedPath.Substring($script:fsSite.SambaRoot.Length+1).Replace('/','\')
    if (-not $rpcDiag.Matched) { $blocks.Add('Samba/RPC summary mismatch.') }
    $knownIps=$script:fsKnownIps
    $remoteErrors = @()
    $options = New-PSSessionOption -OpenTimeout 10000 -OperationTimeout 30000
    $audit = @(Invoke-Command -ComputerName $expected -ThrottleLimit 8 -SessionOption $options -ErrorAction Continue -ErrorVariable remoteErrors -ArgumentList $sid,$user,$uncPath -ScriptBlock {
        param([string]$targetSid,[string]$targetUser,[string]$targetPath)
        $ErrorActionPreference = 'Stop'
        $profiles = @(Get-CimInstance Win32_UserProfile | Where-Object { $_.Loaded -and -not $_.Special })
        $sessions = @(Get-ChildItem 'HKLM:\SOFTWARE\FSLogix\Profiles\Sessions' -ErrorAction Stop)
        $config = Get-ItemProperty 'HKLM:\SOFTWARE\FSLogix\Profiles' -ErrorAction Stop
        $appsKey = 'HKLM:\SOFTWARE\FSLogix\Apps'
        $cleanup = if (Test-Path -LiteralPath $appsKey -ErrorAction Stop) { (Get-ItemProperty -LiteralPath $appsKey -ErrorAction Stop).CleanupInvalidSessions } else { $null }
        $hiveLoaded = (Test-Path -LiteralPath ('Registry::HKEY_USERS\' + $targetSid) -ErrorAction Stop) -or (Test-Path -LiteralPath ('Registry::HKEY_USERS\' + $targetSid + '_Classes') -ErrorAction Stop)
        $service = (Get-Service frxsvc -ErrorAction Stop).Status.ToString()
        $disk = @(@('list vdisk','exit') | diskpart.exe)
        $diskCode = $LASTEXITCODE
        $frx = @(& 'C:\Program Files\FSLogix\Apps\frx.exe' list-redirects)
        $frxCode = $LASTEXITCODE
        # Any disk row containing this SID is a blocker; zero parsed rows is not proof of absence.
        $sidPattern = [regex]::Escape($targetSid) + '(?![0-9])'
        $userPattern = '\\Users\\' + [regex]::Escape($targetUser) + '(?:\\|\s|$)'
        [pscustomobject]@{
            Server=$env:COMPUTERNAME; Service=$service; Enabled=$config.Enabled
            VHDLocations=@($config.VHDLocations); CCDLocations=@($config.CCDLocations)
            CleanupInvalidSessions=$cleanup; HiveLoaded=[bool]$hiveLoaded
            LoadedHit=@($profiles | Where-Object { $_.SID -eq $targetSid }).Count
            RegistryHit=@($sessions | Where-Object { $_.PSChildName -eq $targetSid }).Count
            DiskHit=@($disk | Where-Object { $_ -match $sidPattern }).Count
            ExactDiskHit=@($disk | Where-Object { [string]$_ -match ('(?i)\s' + [regex]::Escape($targetPath) + '\s*$') }).Count
            RedirectHit=@($frx | Where-Object { $_ -match $sidPattern -or $_ -match $userPattern }).Count
            DiskCount=@($disk | Where-Object { $_ -match '\.vhdx?\s*$' }).Count
            RedirectCount=@($frx | Where-Object { $_ -match '=>\s+\\Device\\HarddiskVolume\d+\\Profile\s*$' }).Count
            TargetDiskLines=@($disk | Where-Object { $_ -match $sidPattern })
            TargetRedirectLines=@($frx | Where-Object { $_ -match $sidPattern -or $_ -match $userPattern })
            DiskExit=$diskCode; FrxExit=$frxCode; DiskLines=$disk.Count; FrxLines=$frx.Count
        }
    })
    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add("SID: $sid | $account")
    $lines.Add("RDSH WinRM: $($audit.Count) / $($expected.Count); errors: $($remoteErrors.Count)")
    $lines.Add('Server | WTS hits | Loaded | Registry | Disk hits | Redirect hits | Disk/FRX total | HKU | CleanupInvalidSessions')
    if ($remoteErrors.Count -gt 0 -or $audit.Count -ne $expected.Count) { $blocks.Add('Incomplete WinRM audit.') }
    foreach ($hostName in $expected) {
        $short = $hostName.Split('.')[0]
        $rows = @($audit | Where-Object { $_.Server -ieq $short -and $_.PSComputerName -ieq $hostName })
        $wtsCount = '?'
        try {
            $wts = @([RdsWts]::ListForProfileAudit($hostName))
            foreach ($transition in @($wts | Where-Object { $_.State -notin @(0,1,4) })) {
                $blocks.Add("${short}: transitional/unclassified WTS state $($transition.State), ID=$($transition.Id).")
            }
            foreach ($anonymous in @($wts | Where-Object { [string]::IsNullOrWhiteSpace($_.User) -and $_.State -in @(0,4) })) {
                $blocks.Add("${short}: WTS identity missing, ID=$($anonymous.Id).")
            }
            $wtsHits = @($wts | Where-Object { $_.User -ieq $user })
            $wtsCount = $wtsHits.Count
            if ($wtsCount -gt 0) {
                $sessionTotal += $wtsCount
                $evidence.Add("${short}: WTS user session found.")
                foreach ($hit in $wtsHits) {
                    $stateName = switch ([int]$hit.State) { 0 {'Active'} 1 {'Connected'} 4 {'Disconnected'} default { 'Unknown' } }
                    $lines.Add("WTS detail: $short | ID=$($hit.Id) | State=$stateName ($($hit.State)) | $($hit.Domain)\$($hit.User)")
                }
            }
        } catch { $blocks.Add("${short}: WTS query failed: $($_.Exception.Message)") }
        if ($rows.Count -ne 1) { $blocks.Add("${short}: missing/duplicate WinRM result."); $lines.Add("$short | $wtsCount | UNKNOWN"); continue }
        $r = $rows[0]
        $cleanupText = if ($null -eq $r.CleanupInvalidSessions) { 'default(0)' } else { [string]$r.CleanupInvalidSessions }
        $lines.Add("$short | $wtsCount | $($r.LoadedHit) | $($r.RegistryHit) | $($r.DiskHit) | $($r.RedirectHit) | $($r.DiskCount)/$($r.RedirectCount) | $($r.HiveLoaded) | $cleanupText")
        if ($r.Service -ne 'Running' -or $r.Enabled -ne 1 -or @($r.VHDLocations).Count -ne 1 -or [string]$r.VHDLocations[0] -ine $script:fsSite.ProfileUnc -or @($r.CCDLocations | Where-Object { $_ }).Count -gt 0) { $blocks.Add("${short}: unexpected FSLogix configuration.") }
        if ($null -eq $r.DiskExit -or $null -eq $r.FrxExit -or $r.DiskExit -ne 0 -or $r.FrxExit -ne 0 -or $r.DiskLines -lt 1 -or $r.FrxLines -lt 1) { $blocks.Add("${short}: incomplete disk/redirect output.") }
        if ($r.DiskHit -ne $r.ExactDiskHit -or $r.ExactDiskHit -gt 1) { $blocks.Add("${short}: ambiguous target disk path or multiple target disks.") }
        if ($r.ExactDiskHit -eq 1) { $mountHosts.Add($hostName) }
        if ($r.LoadedHit -gt 0 -or $r.HiveLoaded -eq $true -or $r.RedirectHit -gt 0) { $busyHosts.Add($hostName) }
        if ($r.DiskCount -ne $r.RedirectCount) {
            # A single exact target mount without redirects is the recovery scenario, not an inventory failure by itself.
            if ($r.ExactDiskHit -eq 1 -and $r.DiskHit -eq 1 -and $r.RedirectHit -eq 0 -and $r.LoadedHit -eq 0 -and -not $r.HiveLoaded -and $r.DiskCount -eq ($r.RedirectCount + 1)) {
                $evidence.Add("${short}: exact target disk accounts for the observed extra mount; no target redirect observed.")
            } else { $blocks.Add("${short}: unexplained disk/redirect count difference.") }
        }
        if ($r.LoadedHit -gt 0 -or $r.DiskHit -gt 0 -or $r.RedirectHit -gt 0 -or $r.HiveLoaded -eq $true) {
            $localTotal++
            $evidence.Add("${short}: local profile/disk evidence: Loaded=$($r.LoadedHit); HKU=$($r.HiveLoaded); Disk=$($r.DiskHit); Redirect=$($r.RedirectHit).")
            foreach ($diskLine in @($r.TargetDiskLines)) { $lines.Add("  Disk evidence: $diskLine") }
            foreach ($redirectLine in @($r.TargetRedirectLines)) { $lines.Add("  FRX evidence: $redirectLine") }
        }
        if ($r.RegistryHit -gt 0) { $registryTotal++; $evidence.Add("${short}: FSLogix session registry entry exists; may be stale.") }
    }
    # Full Samba snapshot includes sessions and tree connections; no inference from PID alone.
    $full = Get-FSLogixSnapshot $targetHost $cred $true
    $doc = $full.RawDocument
    if ($full.InvalidTimeCount -gt 0) {
        $blocks.Add("Samba snapshot contains $($full.InvalidTimeCount) invalid opened_at values.")
        foreach ($badRow in @($full.Rows | Where-Object { -not $_.OpenedAtValid })) {
            $lines.Add("Invalid opened_at: $($badRow.Path) | $($badRow.InvalidOpenedAt -join '; ')")
        }
    }
    if ($doc.sessions -isnot [pscustomobject] -or $doc.tcons -isnot [pscustomobject]) { throw 'Full Samba JSON lacks sessions/tcons.' }
    $clients = @($doc.tcons.PSObject.Properties | ForEach-Object { $_.Value } | Where-Object { $_.service -ceq $script:fsSite.ProfileShare })
    $lines.Add('Samba profiles clients:')
    foreach ($clientIp in @($clients | ForEach-Object { [string]$_.machine } | Sort-Object -Unique)) {
        if (-not $knownIps.ContainsKey($clientIp)) { $blocks.Add("Unknown SMB client: $clientIp"); $lines.Add("$clientIp : UNKNOWN") }
        else { $lines.Add("$clientIp : $($knownIps[$clientIp])") }
    }
    $file = $doc.open_files.PSObject.Properties[$selectedPath]
    if ($null -eq $file -or $file.Name -cne $selectedPath) { $blocks.Add('Selected file vanished or path changed.') }
    else {
        foreach ($entry in $file.Value.opens.PSObject.Properties) {
            $o = $entry.Value
            $matchesSmb = @($doc.sessions.PSObject.Properties | ForEach-Object { $_.Value } | Where-Object { [string]$_.server_id.pid -ceq [string]$o.server_id.pid -and [string]$_.server_id.unique_id -ceq [string]$o.server_id.unique_id -and [string]$_.uid -ceq [string]$o.uid -and $_.username -ieq $user })
            if ($matchesSmb.Count -ne 1) { $blocks.Add('Ambiguous/missing SMB session for selected handle.'); continue }
            $s = $matchesSmb[0]
            $trees = @($clients | Where-Object { [string]$_.session_id -ceq [string]$s.session_id -and [string]$_.server_id.pid -ceq [string]$o.server_id.pid -and [string]$_.server_id.unique_id -ceq [string]$o.server_id.unique_id -and $_.machine -ceq $s.remote_machine })
            $lines.Add("Handle $($entry.Name): $($s.username) @ $($s.remote_machine); matching trees: $($trees.Count)")
            if ($trees.Count -ne 1 -or -not $knownIps.ContainsKey([string]$s.remote_machine)) { $blocks.Add('Selected handle client not uniquely verified.') }
            else { $selectedClients.Add([string]$knownIps[[string]$s.remote_machine]) }
        }
    }
    $lines.Add(''); $lines.Add('RPC comparison (earlier non-atomic snapshots):'); $lines.Add($rpcDiag.Report)
    $assessment = Get-FSLogixRecoveryAssessment $sessionTotal $localTotal $registryTotal $blocks.Count
    $lines.Add(''); $lines.Add('Recovery assessment (NOT authorization):')
    $lines.Add("Status: $($assessment.Status)")
    $lines.Add("Observed route: $($assessment.Route)")
    $lines.Add("Next: $($assessment.Next)")
    $lines.Add("Session hits: $sessionTotal; RDSH with local evidence: $localTotal; RDSH with registry evidence: $registryTotal; audit uncertainties: $($blocks.Count)")
    $lines.Add(''); $lines.Add('Observed evidence:')
    if ($evidence.Count -eq 0) { $lines.Add('No local profile evidence observed; absence is not proven.') }
    else { foreach ($item in $evidence) { $lines.Add($item) } }
    $lines.Add(''); $lines.Add('Audit uncertainties:')
    if ($blocks.Count -eq 0) { $lines.Add('None detected by these limited checks.') }
    else { foreach ($block in $blocks) { $lines.Add($block) } }
    $lines.Add('Non-atomic read-only audit; this report is not authorization. Reconnects, enumeration gaps and stale data remain possible.')
    return [pscustomobject]@{ Report=($lines -join "`r`n"); BlockCount=$blocks.Count; Status=$assessment.Status; Route=$assessment.Route; User=$user; SID=$sid; Account=$account; UNC=$uncPath; SessionCount=$sessionTotal; RegistryCount=$registryTotal; MountHosts=@($mountHosts.ToArray()); BusyHosts=@($busyHosts.ToArray()); SelectedClients=@($selectedClients.ToArray() | Sort-Object -Unique); Servers=$expected }
}

# Local diagnostic reports only; not a tamper-resistant operational audit trail.
function Save-FSLogixDiagnosticReport([string]$targetHost, [string]$selectedPath, [datetimeoffset]$startedUtc, [string]$status, [string]$report) {
    if (-not $script:isFullAdmin) { throw 'Access denied.' }
    $localRoot = [Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if ([string]::IsNullOrWhiteSpace($localRoot)) { throw 'LocalApplicationData unavailable.' }
    $logDirectory = Join-Path (Join-Path $localRoot 'RDSControlCenter') 'FSLogix-Diagnostics'
    [void][IO.Directory]::CreateDirectory($logDirectory)
    $finishedUtc = [DateTimeOffset]::UtcNow
    $fileName = 'FSLogix-{0}-{1}.txt' -f $finishedUtc.ToString('yyyyMMddTHHmmssfffZ',[Globalization.CultureInfo]::InvariantCulture),([guid]::NewGuid().ToString('N'))
    $destination = Join-Path $logDirectory $fileName
    $temporary = $destination + '.tmp'
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    try { $operatorName = $identity.Name; $operatorSid = $identity.User.Value } finally { $identity.Dispose() }
    $body = @(
        'RDSControlCenter FSLogix recovery triage RC2'
        "Started UTC: $($startedUtc.ToUniversalTime().ToString('o'))"
        "Finished UTC: $($finishedUtc.ToString('o'))"
        "Operator: $operatorName | $operatorSid"
        "Workstation: $env:COMPUTERNAME"
        "FSLogix server: $targetHost"
        "Selected path: $selectedPath"
        "Status: $status"
        'Action: READ ONLY; file close disabled.'
        ''
        $report
    ) -join "`r`n"
    try {
        $encoding = New-Object System.Text.UTF8Encoding($true)
        $stream = [IO.File]::Open($temporary,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        try {
            $preamble = $encoding.GetPreamble(); $bytes = $encoding.GetBytes($body)
            $stream.Write($preamble,0,$preamble.Length); $stream.Write($bytes,0,$bytes.Length)
            $stream.Flush($true)
        } finally { $stream.Dispose() }
        [IO.File]::Move($temporary,$destination)
    } catch {
        if ([IO.File]::Exists($temporary)) { try { [IO.File]::Delete($temporary) } catch {} }
        throw
    }
    return $destination
}

# --- Protected recovery log writer ---
function Write-FSLogixRecoveryLog([IO.StreamWriter]$writer, [string]$message) {
    $writer.WriteLine(('{0} | {1}' -f [DateTimeOffset]::UtcNow.ToString('o'),$message))
    $writer.Flush()
    $writer.BaseStream.Flush($true)
}

# --- RC2: selected profile normal detach, explicit externally established maintenance window. ---
# RDP deny was tested, but SMB exclusion is not proven. The operator must independently establish it.
$script:fsMaintenanceRecoverySid = $RecoverySid
$script:fsSelectedDetachEnabled = ($null -ne $script:fsSite -and -not [string]::IsNullOrWhiteSpace($script:fsMaintenanceRecoverySid))
# Does NOT change AD, local user rights, GPO, ACL or Samba. Forced RPC close is not implemented.
$script:fsRecoveryLsaSource = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Security.Principal;
public static class RdsRecoveryLsa11 {
    [StructLayout(LayoutKind.Sequential)] struct Attr { public uint Length; public IntPtr Root,Name; public uint Attributes; public IntPtr Security,Quality; }
    [StructLayout(LayoutKind.Sequential)] struct UString { public ushort Length,MaximumLength; public IntPtr Buffer; }
    [DllImport("advapi32.dll")] static extern uint LsaOpenPolicy(IntPtr system, ref Attr attrs, uint access, out IntPtr policy);
    [DllImport("advapi32.dll")] static extern uint LsaEnumerateAccountRights(IntPtr policy, byte[] sid, out IntPtr rights, out uint count);
    [DllImport("advapi32.dll")] static extern uint LsaFreeMemory(IntPtr p);
    [DllImport("advapi32.dll")] static extern uint LsaClose(IntPtr p);
    [DllImport("advapi32.dll")] static extern uint LsaNtStatusToWinError(uint status);
    static void Check(uint status) { if(status!=0) throw new System.ComponentModel.Win32Exception((int)LsaNtStatusToWinError(status)); }
    public static string[] Rights(string text) {
        var sid=new SecurityIdentifier(text); byte[] bytes=new byte[sid.BinaryLength]; sid.GetBinaryForm(bytes,0);
        var a=new Attr(); a.Length=(uint)Marshal.SizeOf(typeof(Attr)); IntPtr h=IntPtr.Zero,p=IntPtr.Zero;
        try {
            Check(LsaOpenPolicy(IntPtr.Zero,ref a,0x800,out h)); uint count; uint status=LsaEnumerateAccountRights(h,bytes,out p,out count);
            if(status==0xc0000034) return new string[0]; Check(status);
            if(count>1000 || (count!=0 && p==IntPtr.Zero)) throw new InvalidOperationException("Invalid LSA buffer");
            var result=new List<string>(); int size=Marshal.SizeOf(typeof(UString));
            for(int i=0;i<count;i++) { var v=(UString)Marshal.PtrToStructure(IntPtr.Add(p,i*size),typeof(UString)); if(v.Buffer==IntPtr.Zero || v.Length%2!=0 || v.Length>v.MaximumLength) throw new InvalidOperationException("Invalid LSA string"); result.Add(Marshal.PtrToStringUni(v.Buffer,v.Length/2)); }
            return result.ToArray();
        } finally { if(p!=IntPtr.Zero)LsaFreeMemory(p); if(h!=IntPtr.Zero)LsaClose(h); }
    }
}
'@
$script:fsRecoveryWtsSource = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public static class RdsRecoveryWts11 {
 [StructLayout(LayoutKind.Sequential)] struct E {public int Id; public IntPtr Name; public int State;}
 public class S {public int Id,State; public string User;}
 [DllImport("wtsapi32.dll",SetLastError=true,CharSet=CharSet.Unicode)] static extern bool WTSEnumerateSessionsW(IntPtr h,int r,int v,out IntPtr p,out int n);
 [DllImport("wtsapi32.dll",SetLastError=true,CharSet=CharSet.Unicode)] static extern bool WTSQuerySessionInformationW(IntPtr h,int id,int c,out IntPtr p,out int n);
 [DllImport("wtsapi32.dll")] static extern void WTSFreeMemory(IntPtr p);
 static Exception Error(){return new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());}
 public static S[] List(){IntPtr p=IntPtr.Zero;int n;try{if(!WTSEnumerateSessionsW(IntPtr.Zero,0,1,out p,out n))throw Error();if(n<0||(n>0&&p==IntPtr.Zero))throw new InvalidOperationException();var list=new List<S>();int size=Marshal.SizeOf(typeof(E));for(int i=0;i<n;i++){var e=(E)Marshal.PtrToStructure(IntPtr.Add(p,checked(i*size)),typeof(E));if(e.Id<=0||e.State==6)continue;IntPtr q=IntPtr.Zero;int b;try{if(!WTSQuerySessionInformationW(IntPtr.Zero,e.Id,5,out q,out b))throw Error();if(b<0||(b>0&&q==IntPtr.Zero))throw new InvalidOperationException();list.Add(new S{Id=e.Id,State=e.State,User=q==IntPtr.Zero?"":Marshal.PtrToStringUni(q)});}finally{if(q!=IntPtr.Zero)WTSFreeMemory(q);}}return list.ToArray();}finally{if(p!=IntPtr.Zero)WTSFreeMemory(p);}}
}
'@
function Get-FSLogixAdmissionGate($diag) {
    $ErrorActionPreference = 'Stop'
    if (-not $script:isFullAdmin) { throw 'Access denied.' }
    if ($null -eq $script:fsSite -or $diag.SID -notmatch ('^'+[regex]::Escape([string]$script:fsSite.DomainSid)+'-[0-9]+$') -or @($diag.Servers).Count -ne @($script:fsExpectedHosts).Count -or @(Compare-Object -ReferenceObject $script:fsExpectedHosts -DifferenceObject @($diag.Servers)).Count -ne 0) { throw 'Invalid admission scope.' }
    $rows = @(Invoke-Command -ComputerName $diag.Servers -ThrottleLimit 8 -ErrorAction Stop -ArgumentList $diag.SID,$script:fsRecoveryLsaSource -ScriptBlock {
        param($sid,$source)
        $ErrorActionPreference='Stop'
        if (-not ('RdsRecoveryLsa11' -as [type])) { Add-Type -TypeDefinition $source -ErrorAction Stop }
        $rights=@([RdsRecoveryLsa11]::Rights($sid))
        [pscustomobject]@{ Server=$env:COMPUTERNAME; DenyRdp=($rights -contains 'SeDenyRemoteInteractiveLogonRight'); DenyLocal=($rights -contains 'SeDenyInteractiveLogonRight') }
    })
    if ($rows.Count -ne @($script:fsExpectedHosts).Count) { throw 'Incomplete LSA inventory.' }
    foreach ($server in $diag.Servers) {
        if (@($rows | Where-Object { $_.Server -ieq $server.Split('.')[0] -and $_.PSComputerName -ieq $server }).Count -ne 1) { throw 'Invalid LSA response identity.' }
    }
    # Account disabled on all known DCs; never modify it. Direct local denies are required separately.
    Import-Module ActiveDirectory -ErrorAction Stop
    $dcs=@(Get-ADDomainController -Filter * -Server $script:fsSite.DomainDns -ErrorAction Stop)
    $dcNames=@($dcs | ForEach-Object {$_.HostName.ToLowerInvariant()} | Sort-Object -Unique)
    if ($dcs.Count -ne @($script:fsSite.Controllers).Count -or @(Compare-Object -ReferenceObject @($script:fsSite.Controllers) -DifferenceObject $dcNames).Count -ne 0) { throw 'DC inventory differs from approved scope; admission not confirmed.' }
    $enabled=@(foreach($dc in $dcs) { $u=Get-ADUser -Identity $diag.SID -Server $dc.HostName -Properties Enabled -ErrorAction Stop; if ($u.Enabled -ne $false -or $u.SID.Value -ne $diag.SID) { $dc.HostName } })
    $missing=@($rows | Where-Object { $_.DenyRdp -ne $true -or $_.DenyLocal -ne $true })
    [pscustomobject]@{ Ready=($missing.Count -eq 0 -and $enabled.Count -eq 0); Rows=$rows; Missing=@($missing | ForEach-Object {$_.Server}); EnabledDCs=$enabled; DCCount=$dcs.Count }
}
function Get-FSLogixDetachBlockers($diag) {
    $reasons=[System.Collections.Generic.List[string]]::new()
    if ($script:fsSelectedDetachEnabled -and $diag.SID -ne $script:fsMaintenanceRecoverySid) { $reasons.Add('SID выбранного профиля отличается от SID окна обслуживания.'); }
    if ($diag.SessionCount -gt 0) { $reasons.Add('Есть RDS-сессия пользователя. Выполните штатный выход; Unlock запрещён.') }
    if ($diag.BlockCount -ne 0) { $reasons.Add('Диагностика неполная или есть неопределённости.') }
    if (@($diag.BusyHosts).Count -ne 0) { $reasons.Add('Загруженный профиль, HKU или FRX: ' + ($diag.BusyHosts -join ', ')) }
    if (@($diag.MountHosts).Count -ne 1) { $reasons.Add('Для штатного отмонтирования нужен один точно установленный RDSH с VHDX. При нуле — только SMB-остаток; принудительное закрытие рабочих файлов пока выключено.') }
    elseif (@($diag.SelectedClients).Count -ne 1 -or $diag.SelectedClients[0] -ine $diag.MountHosts[0]) { $reasons.Add('SMB-клиент не совпадает с RDSH, на котором обнаружен диск.') }
    $expectedPath=[string]$script:fsSite.ProfileUnc + '\' + $diag.User + '_' + $diag.SID + '\Profile_' + $diag.User + '.VHDX'
    if ($diag.UNC -ine $expectedPath -or $diag.User -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$' -or $diag.Account -ine ([string]$script:fsSite.DomainNetbios + '\' + $diag.User)) { $reasons.Add('Неподдерживаемый формат имени, пути или домена.') }
    # Registry residue alone is not a loaded profile. It is not deleted by this feature.
    return $reasons.ToArray()
}
# Dedicated protected log for mutation: no ordinary user access, no automatic elevation.
function Open-FSLogixRecoveryAudit([string]$id) {
    $ErrorActionPreference='Stop'
    $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
    try { if (-not ([Security.Principal.WindowsPrincipal]::new($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'Для рабочего восстановления требуется повышенный административный контекст для защищённого журнала. Обычная диагностика работает без него.' } } finally {$identity.Dispose()}
    $root=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::ProgramFiles)) 'RDSControlCenter-Recovery-Audit'
    $admins=[Security.Principal.SecurityIdentifier]::new('S-1-5-32-544'); $system=[Security.Principal.SecurityIdentifier]::new('S-1-5-18')
    if (-not [IO.Directory]::Exists($root)) {
        $acl=[Security.AccessControl.DirectorySecurity]::new(); $acl.SetAccessRuleProtection($true,$false); $acl.SetOwner($admins)
        foreach($who in @($admins,$system)) { $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($who,'FullControl','ContainerInherit,ObjectInherit','None','Allow')) }
        [void][IO.Directory]::CreateDirectory($root,$acl)
    }
    $item=Get-Item -LiteralPath $root -Force
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Audit directory is a reparse point.' }
    $acl=Get-Acl -LiteralPath $root
    if (-not $acl.AreAccessRulesProtected -or $acl.GetOwner([Security.Principal.SecurityIdentifier]).Value -notin @($admins.Value,$system.Value)) { throw 'Audit directory security is not confirmed.' }
    $rules=@($acl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier]))
    if ($rules.Count -ne 2 -or @($rules | Where-Object { $_.IdentityReference.Value -notin @($admins.Value,$system.Value) -or $_.AccessControlType -ne 'Allow' -or $_.FileSystemRights -ne 'FullControl' -or $_.InheritanceFlags -ne 'ContainerInherit, ObjectInherit' -or $_.PropagationFlags -ne 'None' }).Count -ne 0 -or @($rules | ForEach-Object {$_.IdentityReference.Value} | Sort-Object -Unique).Count -ne 2) { throw 'Unexpected audit directory ACL.' }
    $path=Join-Path $root ('Detach-' + $id + '.txt')
    $stream=[IO.File]::Open($path,'CreateNew','Write','Read')
    try { $writer=[IO.StreamWriter]::new($stream,[Text.UTF8Encoding]::new($true)); return [pscustomobject]@{Path=$path; Writer=$writer} } catch { $stream.Dispose(); throw }
}
function Invoke-FSLogixSelectedDetach([string]$targetHost,[System.Management.Automation.PSCredential]$cred,[string]$selectedPath,$initial) {
    $ErrorActionPreference='Stop'
    if (-not $script:fsSelectedDetachEnabled -or -not $script:isFullAdmin -or $targetHost -ine $script:fsSite.RecoveryHost -or $initial.SID -ne $script:fsMaintenanceRecoverySid) { throw 'Selected profile is outside the explicit maintenance scope.' }
    $id=[guid]::NewGuid().ToString('N'); $audit=Open-FSLogixRecoveryAudit $id; $w=$audit.Writer
    try {
        $operator=[Security.Principal.WindowsIdentity]::GetCurrent().Name
        if ($operator -ine $script:fsSite.RecoveryOperator -or [Security.Principal.WindowsIdentity]::GetCurrent().User.Value -ne $script:fsSite.RecoveryOperatorSid) { throw 'Recovery operator is outside the configured executor scope.' }
        Write-FSLogixRecoveryLog $w "START; selected=$selectedPath; operator=$operator; maintenance SID=$script:fsMaintenanceRecoverySid; external isolation confirmed by operator, not measured; normal detach only; no NetFileClose"
        $d=Get-FSLogixSafetyDiagnostic $targetHost $cred $selectedPath
        $reasons=@(Get-FSLogixDetachBlockers $d)
        if ($reasons.Count -ne 0 -or $d.SID -ne $initial.SID -or $d.UNC -cne $initial.UNC -or $d.MountHosts[0] -ine $initial.MountHosts[0]) { throw ('Fresh audit failed or identity changed: ' + ($reasons -join '; ')) }
        if ($d.Account -ieq $operator) { throw 'Cannot recover own profile.' }
        $gate=Get-FSLogixAdmissionGate $d
        if (-not $gate.Ready -or $d.SID -ne $script:fsMaintenanceRecoverySid) { throw 'Admission gate or maintenance SID is not confirmed; no detach.' }
        # Repeat live WTS checks after admission verification; fail closed on ambiguity.
        foreach($server in $d.Servers) {
            $sessions=@([RdsWts]::ListForProfileAudit($server))
            if (@($sessions | Where-Object { $_.User -ieq $d.User -or $_.State -notin @(0,1,4) -or ([string]::IsNullOrWhiteSpace($_.User) -and $_.State -in @(0,4)) }).Count -ne 0) { throw "WTS changed on $server; no detach." }
        }
        $server=$d.MountHosts[0]; $short=$server.Split('.')[0]; $path=$d.UNC
        # All interpolated values are passed as serialized data; no user path is interpolated as executable code.
        $payload=[pscustomobject]@{Path=$path; SID=$d.SID; User=$d.User; Server=$short; Operator=$operator; OperatorSid=$script:fsSite.RecoveryOperatorSid; ProfileUnc=$script:fsSite.ProfileUnc; Lsa=$script:fsRecoveryLsaSource; Wts= $script:fsRecoveryWtsSource}
        $data=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes(($payload | ConvertTo-Json -Compress -Depth 3)))
        $worker=@'
$ErrorActionPreference='Stop'
try {
    $d=ConvertFrom-Json ([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('__DATA__')))
    if ($env:COMPUTERNAME -ine $d.Server -or [Security.Principal.WindowsIdentity]::GetCurrent().Name -ine $d.Operator -or [Security.Principal.WindowsIdentity]::GetCurrent().User.Value -ne $d.OperatorSid) { exit 10 }
    if ($d.SID -notmatch '^S-1-5-21-(?:[0-9]+-){3}[0-9]+$' -or $d.User -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$') { exit 11 }
    $base=[string]$d.ProfileUnc + '\' + $d.User + '_' + $d.SID + '\Profile_' + $d.User
    if ($d.Path -ine ($base + '.VHDX')) { exit 11 }
    Add-Type -TypeDefinition $d.Lsa -ErrorAction Stop
    $r=@([RdsRecoveryLsa11]::Rights($d.SID)); if ($r -notcontains 'SeDenyRemoteInteractiveLogonRight' -or $r -notcontains 'SeDenyInteractiveLogonRight') { exit 12 }
    Add-Type -TypeDefinition $d.Wts -ErrorAction Stop
    $sessions=@([RdsRecoveryWts11]::List())
    if (@($sessions | Where-Object { $_.User -ieq $d.User -or $_.State -notin @(0,1,4) -or ([string]::IsNullOrWhiteSpace($_.User) -and $_.State -in @(0,4)) }).Count -ne 0) { exit 13 }
    if (@(Get-CimInstance Win32_UserProfile | Where-Object { $_.SID -eq $d.SID -and $_.Loaded }).Count -ne 0 -or (Test-Path -LiteralPath ('Registry::HKEY_USERS\' + $d.SID)) -or (Test-Path -LiteralPath ('Registry::HKEY_USERS\' + $d.SID + '_Classes'))) { exit 14 }
    $frx=@(& 'C:\Program Files\FSLogix\Apps\frx.exe' list-redirects); if ($LASTEXITCODE -ne 0 -or $frx.Count -lt 1) { exit 15 }
    if (@($frx | Where-Object { $_ -match ([regex]::Escape($d.SID) + '(?![0-9])') -or $_ -match ('\\Users\\' + [regex]::Escape($d.User) + '(?:\\|\s|$)') }).Count -ne 0) { exit 15 }
    $item=Get-Item -LiteralPath $d.Path; $dir=Get-Item -LiteralPath ([IO.Path]::GetDirectoryName($d.Path)); if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or ($dir.Attributes -band [IO.FileAttributes]::ReparsePoint) -or (Get-Acl -LiteralPath $d.Path).GetOwner([Security.Principal.SecurityIdentifier]).Value -ne $d.SID) { exit 16 }
    $disk=@(Storage\Get-DiskImage -ImagePath $d.Path); if ($disk.Count -ne 1 -or $disk[0].ImagePath -ine $d.Path -or $disk[0].Attached -ne $true) { exit 17 }
    Storage\Dismount-DiskImage -ImagePath $d.Path -ErrorAction Stop | Out-Null
    $disk=@(Storage\Get-DiskImage -ImagePath $d.Path); if ($disk.Count -ne 1 -or $disk[0].ImagePath -ine $d.Path -or $disk[0].Attached -ne $false) { exit 18 }
    exit 0
} catch { exit 20 }
'@
        $worker=$worker.Replace('__DATA__',$data)
        $encoded=[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($worker))
        # Task action command line limit; do not register an oversized or truncated command.
        if ($encoded.Length -gt 28000) { throw 'Worker too large for task action; no detach.' }
        $name='RDSManager-Selected-Detach-' + $id
        Write-FSLogixRecoveryLog $w "INTENT; DETACH; server=$server; task=$name; SID=$($d.SID); admission=$($d.Servers.Count)/$($d.Servers.Count); DCs=$($gate.DCCount)"
        $result=Invoke-Command -ComputerName $server -ErrorAction Stop -ArgumentList $short,$name,$encoded,$operator -ScriptBlock {
            param($hostExpected,$taskName,$code,$op)
            $ErrorActionPreference='Stop'
            if ($env:COMPUTERNAME -ine $hostExpected -or $taskName -notmatch '^RDSManager-Selected-Detach-[a-f0-9]{32}$' -or $op -notmatch '^[A-Za-z0-9-]+\\[A-Za-z0-9][A-Za-z0-9._-]{0,63}$') { throw 'Invalid task scope.' }
            $opPattern='^\s*>?\s*'+[regex]::Escape(($op -split '\\')[-1])+'\s+'; $q=@(quser.exe 2>&1 | ForEach-Object { "$_" }); if ($LASTEXITCODE -ne 0 -or @($q | Where-Object {$_ -match $opPattern}).Count -ne 1) { throw 'One existing configured operator session is required on the target RDSH.' }
            $action=New-ScheduledTaskAction -Execute (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') -Argument "-NoProfile -NonInteractive -EncodedCommand $code"
            $principal=New-ScheduledTaskPrincipal -UserId $op -LogonType Interactive -RunLevel Highest
            $settings=New-ScheduledTaskSettingsSet -ExecutionTimeLimit (New-TimeSpan -Minutes 2)
            $created=$false; $finished=$false
            try {
                Register-ScheduledTask -TaskName $taskName -Action $action -Principal $principal -Settings $settings | Out-Null; $created=$true
                $baseline=(Get-ScheduledTaskInfo -TaskName $taskName).LastRunTime; Start-ScheduledTask -TaskName $taskName
                $deadline=(Get-Date).AddSeconds(140)
                do { Start-Sleep -Milliseconds 500; $t=Get-ScheduledTask -TaskName $taskName; $i=Get-ScheduledTaskInfo -TaskName $taskName; if ($t.State -eq 'Ready' -and $i.LastRunTime -ne $baseline -and $i.LastTaskResult -ne 267009) { $finished=$true; break } } while ((Get-Date) -lt $deadline)
                if (-not $finished) { throw "Task outcome unknown; retained: $taskName" }
                [pscustomobject]@{ Code=[long]$i.LastTaskResult }
            } finally { if ($created -and $finished) { Unregister-ScheduledTask -TaskName $taskName -Confirm:$false } }
        }
        if (@($result).Count -ne 1 -or $result.Code -ne 0) { throw "Detach failed or unknown (task result=$($result.Code)); do not close SMB handles." }
        Write-FSLogixRecoveryLog $w 'DETACH command and local Attached=False confirmed'
        # Independent post-check. No forced close on any outcome.
        $rows=@(Invoke-Command -ComputerName $d.Servers -ThrottleLimit 8 -ErrorAction Stop -ArgumentList $d.SID,$d.User -ScriptBlock {
            param($sid,$user)
            $ErrorActionPreference='Stop'
            $disks=@(@('list vdisk','exit') | diskpart.exe); if ($LASTEXITCODE -ne 0 -or $disks.Count -lt 3) {throw 'DiskPart failed'}
            $frx=@(& 'C:\Program Files\FSLogix\Apps\frx.exe' list-redirects); if ($LASTEXITCODE -ne 0 -or $frx.Count -lt 1) {throw 'FRX failed'}
            [pscustomobject]@{Server=$env:COMPUTERNAME; Disk=@($disks | Where-Object {$_ -match ([regex]::Escape($sid)+'(?![0-9])')}).Count; Redirect=@($frx | Where-Object {$_ -match ([regex]::Escape($sid)+'(?![0-9])') -or $_ -match ('\\Users\\'+[regex]::Escape($user)+'(?:\\|\s|$)')}).Count; Loaded=@(Get-CimInstance Win32_UserProfile | Where-Object {$_.SID -eq $sid -and $_.Loaded}).Count; Hive=((Test-Path -LiteralPath ('Registry::HKEY_USERS\'+$sid)) -or (Test-Path -LiteralPath ('Registry::HKEY_USERS\'+$sid+'_Classes')))}
        })
        if ($rows.Count -ne @($d.Servers).Count) {throw 'Post-check incomplete'}
        foreach($h in $d.Servers) {
            $row=@($rows | Where-Object {$_.Server -ieq $h.Split('.')[0] -and $_.PSComputerName -ieq $h}); if ($row.Count -ne 1 -or $row[0].Disk -ne 0 -or $row[0].Redirect -ne 0 -or $row[0].Loaded -ne 0 -or $row[0].Hive -ne $false) {throw "Post-check state not clear: $h"}
            if (@([RdsWts]::ListForProfileAudit($h) | Where-Object {$_.User -ieq $d.User -or $_.State -notin @(0,1,4) -or ([string]::IsNullOrWhiteSpace($_.User) -and $_.State -in @(0,4))}).Count -ne 0) {throw "Post-check WTS not clear: $h"}
        }
        $rpcPath='C:'+$selectedPath.Replace('/','\')
        $a=Get-FSLogixSnapshot $targetHost $cred; $rpc=@(Get-FSLogixRpcFiles $targetHost | Where-Object {$_.Path -ieq $rpcPath}); $b=Get-FSLogixSnapshot $targetHost $cred
        $ca=@($a.Rows | Where-Object {$_.Path -ieq $selectedPath}).Count; $cb=@($b.Rows | Where-Object {$_.Path -ieq $selectedPath}).Count
        $postGate=Get-FSLogixAdmissionGate $d
        if (-not $postGate.Ready) { throw 'Admission changed during recovery. Outcome requires manual verification; keep maintenance isolation.' }
        $status=if ($ca -eq 0 -and $cb -eq 0 -and $rpc.Count -eq 0) {'RELEASED_OBSERVED'} else {'SMB_RESIDUE_OR_CHANGED'}
        Write-FSLogixRecoveryLog $w "END; result=$status; Samba rows=$ca/$cb; RPC handles=$($rpc.Count); no NetFileClose"
        return [pscustomobject]@{Status=$status; Log=$audit.Path}
    } catch { Write-FSLogixRecoveryLog $w ('END; FAIL_OR_INCOMPLETE; ' + $_.Exception.GetType().FullName); throw "Recovery not confirmed: $($_.Exception.Message)`nAudit: $($audit.Path)" } finally {$w.Dispose()}
}

# --- ОКНО УПРАВЛЕНИЯ FSLOGIX (F7) ---
$ShowFSLogixManager = {
    if (-not (Assert-FullAdmin)) { return }
    if ($null -eq $script:fsSite) { [void][System.Windows.Forms.MessageBox]::Show(('FSLogix site: '+$script:fsSiteError),'Configuration required','OK','Warning'); return }
    $initialUser = ""
    if ($grid.SelectedRows.Count -gt 0) {
        $initialUser = [string]$grid.SelectedRows[0].Cells["Логин"].Value
        $initialUser = $initialUser.Split('\')[-1]
    }

    if ([string]::IsNullOrWhiteSpace($script:fslogixHost)) {
        $inputHost = [Microsoft.VisualBasic.Interaction]::InputBox("Введите IP-адрес или FQDN сервера хранения профилей FSLogix (Samba SSH):", "Настройка сервера FSLogix", "")
        if ([string]::IsNullOrWhiteSpace($inputHost)) { return }
        Save-AppSettings $script:candidateBrokers $inputHost
        $cardFslogix.ValueText = $script:fslogixHost
        $cardFslogix.Invalidate()
    }

    $cred = Get-FSLogixCredential $script:fslogixHost $false
    if (-not $cred) { return }
    $fsState = @{ Credential = $cred; TotalHandles = 0; InvalidTimeCount = 0 }

    $fForm = New-Object System.Windows.Forms.Form
    $fForm.Text = "FSLogix VHDX Monitor — recovery RC2 ($script:fslogixHost)"
    $fForm.Size = New-Object System.Drawing.Size(1160, 580)
    $fForm.StartPosition = "CenterParent"
    $fForm.BackColor = $clrBgMain
    $fForm.ForeColor = $clrTextPrimary
    $fForm.Font = New-Object System.Drawing.Font("Segoe UI", 9)
    $fForm.Add_HandleCreated({ [DarkUI]::UseImmersiveDarkMode($fForm.Handle) })

    $fTop = New-Object System.Windows.Forms.Panel
    $fTop.Dock = "Top"; $fTop.Height = 96
    $fTop.BackColor = $clrBgSurface

    $lblSrv = New-Object System.Windows.Forms.Label
    $lblSrv.Text = "Сервер FSLogix:"
    $lblSrv.ForeColor = $clrTextMuted
    $lblSrv.Location = New-Object System.Drawing.Point(14, 19); $lblSrv.AutoSize = $true

    $txtSrv = New-Object System.Windows.Forms.TextBox
    $txtSrv.BackColor = $clrBgCard; $txtSrv.ForeColor = $clrTextPrimary; $txtSrv.BorderStyle = "FixedSingle"
    $txtSrv.Location = New-Object System.Drawing.Point(115, 16); $txtSrv.Size = New-Object System.Drawing.Size(145, 25)
    $txtSrv.Text = $script:fslogixHost
    $txtSrv.ReadOnly = $true

    $lblU = New-Object System.Windows.Forms.Label
    $lblU.Text = "Фильтр по логину:"
    $lblU.ForeColor = $clrTextMuted
    $lblU.Location = New-Object System.Drawing.Point(275, 19); $lblU.AutoSize = $true

    $txtU = New-Object System.Windows.Forms.TextBox
    $txtU.BackColor = $clrBgCard; $txtU.ForeColor = $clrTextPrimary; $txtU.BorderStyle = "FixedSingle"
    $txtU.Location = New-Object System.Drawing.Point(392, 16); $txtU.Size = New-Object System.Drawing.Size(150, 25)
    $txtU.Text = $initialUser

    $btnScan   = New-ModernButton "⟳ Опросить сервер"                555 12 155 34 ([System.Drawing.Color]::FromArgb(37, 99, 235))  ([System.Drawing.Color]::FromArgb(59, 130, 246))
    $btnUnlock = New-ModernButton "Причина блокировки VHDX" 718 12 245 34 ([System.Drawing.Color]::FromArgb(185, 28, 28))  ([System.Drawing.Color]::FromArgb(239, 68, 68))
    $btnCreds  = New-ModernButton "⚙ Пароль SSH"                     971 12 150 34 ([System.Drawing.Color]::FromArgb(51, 65, 85))   ([System.Drawing.Color]::FromArgb(71, 85, 105))

    $pilotButtonText = if ($script:fsSelectedDetachEnabled) { 'Unlock — отмонтировать' } else { 'Unlock — проверка допуска' }
    $btnPilot = New-ModernButton $pilotButtonText 718 52 245 34 ([System.Drawing.Color]::FromArgb(51, 65, 85)) ([System.Drawing.Color]::FromArgb(71, 85, 105))
    $lblPilot = New-Object System.Windows.Forms.Label
    $lblPilot.Text = if ($script:fsSelectedDetachEnabled) { 'RC2: обслуживание одного SID; только штатное отмонтирование.' } else { 'RC2: диагностика; изменение рабочих VHDX запрещено.' }
    $lblPilot.Location = New-Object System.Drawing.Point(16, 62); $lblPilot.AutoSize = $true
    $lblPilot.ForeColor = $clrTextMuted
    $btnUnlock.Enabled = $false
    $fTop.Controls.AddRange(@($lblSrv, $txtSrv, $lblU, $txtU, $btnScan, $btnUnlock, $btnCreds, $btnPilot, $lblPilot))

    $fStatusPanel = New-Object System.Windows.Forms.Panel
    $fStatusPanel.Dock = "Bottom"; $fStatusPanel.Height = 32
    $fStatusPanel.BackColor = $clrBgSurface

    $lblFStatus = New-Object System.Windows.Forms.Label
    $lblFStatus.Text = "Подключение к $script:fslogixHost..."
    $lblFStatus.ForeColor = $clrAccentBlue
    $lblFStatus.Location = New-Object System.Drawing.Point(16, 7); $lblFStatus.AutoSize = $true
    $fStatusPanel.Controls.Add($lblFStatus)

    $fGrid = New-Object System.Windows.Forms.DataGridView
    $fGrid.Dock = "Fill"; $fGrid.AutoSizeColumnsMode = "Fill"
    $fGrid.SelectionMode = "FullRowSelect"; $fGrid.MultiSelect = $true
    $fGrid.ReadOnly = $true; $fGrid.AllowUserToAddRows = $false
    $fGrid.RowHeadersVisible = $false
    $fGrid.BackgroundColor = $clrBgMain
    $fGrid.BorderStyle = "None"
    $fGrid.CellBorderStyle = "SingleHorizontal"
    $fGrid.GridColor = $clrBgCard
    $fGrid.EnableHeadersVisualStyles = $false
    $fGrid.ColumnHeadersBorderStyle = "None"
    $fGrid.ColumnHeadersHeight = 36
    $fGrid.ColumnHeadersDefaultCellStyle.BackColor = $clrBgCard
    $fGrid.ColumnHeadersDefaultCellStyle.ForeColor = $clrAccentBlue
    $fGrid.ColumnHeadersDefaultCellStyle.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 9, [System.Drawing.FontStyle]::Bold)
    $fGrid.DefaultCellStyle.BackColor = $clrBgSurface
    $fGrid.DefaultCellStyle.ForeColor = $clrTextPrimary
    $fGrid.DefaultCellStyle.SelectionBackColor = [System.Drawing.Color]::FromArgb(88, 28, 135)
    $fGrid.DefaultCellStyle.SelectionForeColor = [System.Drawing.Color]::White
    $fGrid.RowTemplate.Height = 30

    $fForm.Controls.AddRange(@($fGrid, $fTop, $fStatusPanel))

    $script:locksTable = $null

    $FilterLocks = {
        if ($null -eq $script:locksTable) { return }
        # Escape DataView LIKE metacharacters, including quotes and brackets.
        $escaped = New-Object System.Text.StringBuilder
        foreach ($ch in $txtU.Text.Trim().ToCharArray()) {
            switch ([string]$ch) {
                "'" { [void]$escaped.Append("''") }
                '%' { [void]$escaped.Append('[%]') }
                '*' { [void]$escaped.Append('[*]') }
                '[' { [void]$escaped.Append('[[]') }
                ']' { [void]$escaped.Append('[]]') }
                default { [void]$escaped.Append($ch) }
            }
        }
        $uFilter = $escaped.ToString()
        if ($uFilter.Length -gt 0) {
            $script:locksTable.DefaultView.RowFilter = "[Файл контейнера (VHDX)] LIKE '%$uFilter%' OR [Пользователь (по пути)] LIKE '%$uFilter%'"
        } else { $script:locksTable.DefaultView.RowFilter = '' }
        $lblFStatus.Text = "Открытых VHD/VHDX: $($script:locksTable.DefaultView.Count) из $($script:locksTable.Rows.Count); дескрипторов всего: $($fsState.TotalHandles) | Только чтение"
        if ($fsState.InvalidTimeCount -gt 0) {
            $lblFStatus.Text += " | Время Н/Д: $($fsState.InvalidTimeCount) дескр."
        }
    }

    $LoadLocks = {
        $curSrv = $txtSrv.Text.Trim()
        if ([string]::IsNullOrWhiteSpace($curSrv)) { return }
        if (-not (Assert-FullAdmin)) { return }
        $fGrid.DataSource = $null
        $script:locksTable = $null
        $fsState.TotalHandles = 0
        $fsState.InvalidTimeCount = 0
        $btnScan.Enabled = $false
        $btnCreds.Enabled = $false
        $btnUnlock.Enabled = $false
        $btnPilot.Enabled = $false
        $lblFStatus.ForeColor = $clrAccentBlue
        $lblFStatus.Text = "Запрос Samba JSON на $curSrv..."
        $fForm.Refresh()
        try {
            $snapshot = Get-FSLogixSnapshot $curSrv $fsState.Credential
            $dt = New-Object System.Data.DataTable
            [void]$dt.Columns.Add("PID (smbd)", [string])
            [void]$dt.Columns.Add("Пользователь (по пути)", [string])
            [void]$dt.Columns.Add("Режим", [string])
            [void]$dt.Columns.Add("Файл контейнера (VHDX)", [string])
            [void]$dt.Columns.Add("Время открытия", [string])
            [void]$dt.Columns.Add("Дескрипторы", [int])
            [void]$dt.Columns.Add("Макс. VHDX/PID", [int])
            foreach ($record in $snapshot.Rows) {
                $r = $dt.NewRow()
                $r["PID (smbd)"] = ($record.Pids -join ', ')
                $r["Пользователь (по пути)"] = $record.User
                $r["Режим"] = $record.Mode
                $r["Файл контейнера (VHDX)"] = $record.Path
                $r["Время открытия"] = $record.OpenedAt
                $r["Дескрипторы"] = $record.HandleCount
                $r["Макс. VHDX/PID"] = $record.MaxContainersPerPid
                [void]$dt.Rows.Add($r)
            }
            $fsState.TotalHandles = $snapshot.HandleCount
            $fsState.InvalidTimeCount = $snapshot.InvalidTimeCount
            $script:locksTable = $dt
            $fGrid.DataSource = $script:locksTable.DefaultView
            $fGrid.Columns["PID (smbd)"].FillWeight = 55
            $fGrid.Columns["Пользователь (по пути)"].FillWeight = 75
            $fGrid.Columns["Режим"].FillWeight = 70
            $fGrid.Columns["Файл контейнера (VHDX)"].FillWeight = 215
            $fGrid.Columns["Время открытия"].FillWeight = 100
            $fGrid.Columns["Дескрипторы"].FillWeight = 45
            $fGrid.Columns["Макс. VHDX/PID"].FillWeight = 65
            & $FilterLocks
            $btnUnlock.Enabled = ($dt.Rows.Count -gt 0)
        } catch {
            # Never display a stale or empty result as a successful poll.
            $fGrid.DataSource = $null
            $script:locksTable = $null
            $fsState.TotalHandles = 0
            $fsState.InvalidTimeCount = 0
            $lblFStatus.Text = "Ошибка опроса — состояние VHD/VHDX неизвестно."
            [void][System.Windows.Forms.MessageBox]::Show("Не удалось прочитать Samba JSON на $curSrv :`n$($_.Exception.Message)", "FSLogix", "OK", "Error")
        } finally {
            $btnScan.Enabled = $true
            $btnCreds.Enabled = $true
            $btnPilot.Enabled = ($txtSrv.Text.Trim() -ieq $script:fsSite.RecoveryHost -and $null -ne $script:locksTable -and $script:locksTable.Rows.Count -gt 0)
        }
    }

    $txtU.Add_TextChanged($FilterLocks)
    $btnScan.Add_Click($LoadLocks)
    $btnCreds.Add_Click({
        $newCred = Request-FSLogixCredentials ($txtSrv.Text.Trim())
        if ($newCred) {
            $fsState.Credential = $newCred
            & $LoadLocks
        }
    })
    $btnUnlock.Add_Click({
        if (-not (Assert-FullAdmin)) { return }
        if ($fGrid.SelectedRows.Count -ne 1) {
            [void][System.Windows.Forms.MessageBox]::Show('Выберите один контейнер.', 'RPC (read only)', 'OK', 'Information')
            return
        }
        $selectedPath = [string]$fGrid.SelectedRows[0].Cells['Файл контейнера (VHDX)'].Value
        $btnUnlock.Enabled = $false
        $btnScan.Enabled = $false
        $btnCreds.Enabled = $false
        $btnPilot.Enabled = $false
        $auditStarted = [DateTimeOffset]::UtcNow
        try {
            $lblFStatus.Text = "Проверка $($script:fsExpectedHosts.Count) RDSH, Samba и RPC (только чтение)..."
            $fForm.Refresh()
            $diag = Get-FSLogixSafetyDiagnostic ($txtSrv.Text.Trim()) $fsState.Credential $selectedPath
            $auditStatus = $diag.Status
            try {
                $reportPath = Save-FSLogixDiagnosticReport ($txtSrv.Text.Trim()) $selectedPath $auditStarted $auditStatus $diag.Report
                $reportFooter = "`r`n`r`nDiagnostic report saved: $reportPath"
            } catch {
                $reportFooter = "`r`n`r`nWARNING: diagnostic report NOT saved. $($_.Exception.Message)"
            }
            $reportForm = New-Object System.Windows.Forms.Form
            $reportForm.Text = 'FSLogix recovery triage — ' + $diag.Status
            $reportForm.Size = New-Object System.Drawing.Size(1000,700)
            $reportForm.StartPosition = 'CenterParent'
            $reportBox = New-Object System.Windows.Forms.TextBox
            $reportBox.Multiline = $true; $reportBox.ReadOnly = $true; $reportBox.ScrollBars = 'Both'; $reportBox.WordWrap = $false
            $reportBox.Dock = 'Fill'; $reportBox.Font = New-Object System.Drawing.Font('Consolas',10)
            $reportBox.Text = $diag.Report + $reportFooter
            $reportForm.Controls.Add($reportBox)
            try { [void]$reportForm.ShowDialog($fForm) } finally { $reportForm.Dispose() }
        } catch {
            $auditException = $_.Exception
            # Do not persist arbitrary exception text (it may contain sensitive transport data).
            try {
                $failureReport = 'Diagnostic did not complete. Exception type: ' + $auditException.GetType().FullName
                $failurePath = Save-FSLogixDiagnosticReport ($txtSrv.Text.Trim()) $selectedPath $auditStarted 'ERROR' $failureReport
                $failureFooter = "`r`n`r`nDiagnostic report saved: $failurePath"
            } catch { $failureFooter = "`r`n`r`nWARNING: diagnostic report NOT saved." }
            [void][System.Windows.Forms.MessageBox]::Show(($auditException.Message + $failureFooter), 'RPC (read only)', 'OK', 'Error')
        } finally {
            & $LoadLocks
        }
    })
    $btnPilot.Add_Click({
        if (-not (Assert-FullAdmin)) { return }
        if ($fGrid.SelectedRows.Count -ne 1) { [void][System.Windows.Forms.MessageBox]::Show($fForm,'Выберите один профиль.','Unlock','OK','Information'); return }
        $selectedPath=[string]$fGrid.SelectedRows[0].Cells['Файл контейнера (VHDX)'].Value
        $btnPilot.Enabled=$false; $btnUnlock.Enabled=$false; $btnScan.Enabled=$false; $btnCreds.Enabled=$false
        try {
            $lblFStatus.Text="Unlock: проверка выбранного профиля на $($script:fsExpectedHosts.Count) RDSH..."; $fForm.Refresh()
            $d=Get-FSLogixSafetyDiagnostic ($txtSrv.Text.Trim()) $fsState.Credential $selectedPath
            $reasons=@(Get-FSLogixDetachBlockers $d)
            $gateText='Проверка изоляции не требуется: состояние уже запрещает отмонтирование.'
            if ($reasons.Count -eq 0) {
                try { $g=Get-FSLogixAdmissionGate $d; $gateText="Прямой запрет локального и RDP-входа: $((@($script:fsExpectedHosts).Count-@($g.Missing).Count))/$(@($script:fsExpectedHosts).Count); DC: $($g.DCCount). Не подтверждено на: $($g.Missing -join ', '); активная учётная запись на DC: $($g.EnabledDCs -join ', ')"; if (-not $g.Ready) { $reasons+= 'Не подтверждена временная изоляция конкретного пользователя.' } } catch { $reasons+='Проверка изоляции не завершена.'; $gateText=$_.Exception.Message }
            }
            if ($reasons.Count -gt 0) {
                $message="Профиль: $($d.Account)`r`nСтатус: $($d.Status)`r`n`r`n"+($reasons -join "`r`n")+"`r`n`r`n$gateText`r`n`r`nИзменений не выполнено."
                [void][System.Windows.Forms.MessageBox]::Show($fForm,$message,'Unlock запрещён','OK','Warning'); return
            }
            if (-not $script:fsSelectedDetachEnabled) { [void][System.Windows.Forms.MessageBox]::Show($fForm,"Проверяемые условия допуска выполнены. Для штатного отмонтирования требуется запуск с параметром -RecoverySid и согласованное окно обслуживания. Прямой SMB-доступ должен быть исключён независимо.`r`n`r`n$gateText",'Unlock — только диагностика','OK','Information'); return }
            $answer=[System.Windows.Forms.MessageBox]::Show($fForm,"Отмонтировать только $($d.UNC) на $($d.MountHosts[0])?`r`n`r`nПодтвердите, что согласовано окно обслуживания именно этого SID и независимо исключены новые входы, прямые SMB-подключения (включая ранее открытые соединения) и другие способы доступа к этому профилю. Изоляция сохраняется до завершения и проверки результата. Программа не может доказать SMB-изоляцию. Проверки не атомарны. Принудительного закрытия SMB не будет.`r`n`r`n$gateText",'Штатное восстановление VHDX','YesNo','Warning',[System.Windows.Forms.MessageBoxDefaultButton]::Button2)
            if ($answer -ne [System.Windows.Forms.DialogResult]::Yes) { return }
            $lblFStatus.Text='Повторная проверка и штатное отмонтирование...'; $fForm.Refresh()
            $r=Invoke-FSLogixSelectedDetach ($txtSrv.Text.Trim()) $fsState.Credential $selectedPath $d
            [void][System.Windows.Forms.MessageBox]::Show($fForm,($r.Status+"`r`n"+$r.Log+"`r`nИзоляция не снимается автоматически."),'Результат восстановления','OK','Information')
        } catch { [void][System.Windows.Forms.MessageBox]::Show($fForm,$_.Exception.Message,'Unlock — не подтверждён','OK','Error') }
        finally { & $LoadLocks }
    })
    # Production NetFileClose remains disabled; no test-only functions retained.

    $fForm.Add_Shown($LoadLocks)
    [void]$fForm.ShowDialog($form)
}

# --- ФУНКЦИЯ ТЕНЕВОГО ПОДКЛЮЧЕНИЯ БЕЗ ЗАПРОСА (F2 / F3) ---
function Start-SilentShadow([bool]$withControl) {
    if ($grid.SelectedRows.Count -eq 0) { return }
    $row        = $grid.SelectedRows[0]
    if (-not (Test-SelectedSession $row)) { return }
    $sessId     = $row.Cells["ID"].Value
    $hostServer = $row.Cells["HostServerFQDN"].Value

    # Shadow consent policy is managed by server GPO, not by the client.
    $args = if ($withControl) {
        "/shadow:$sessId /v:$hostServer /control /noConsentPrompt"
    } else {
        "/shadow:$sessId /v:$hostServer /noConsentPrompt"
    }
    Start-Process "mstsc.exe" -ArgumentList $args
}

# --- ОКНО ДИСПЕТЧЕРА ПРОЦЕССОВ СЕССИИ (F8) ---
$ShowUserProcesses = {
    if (-not (Assert-FullAdmin)) { return }
    if ($grid.SelectedRows.Count -eq 0) { return }
    $row        = $grid.SelectedRows[0]
    $user       = $row.Cells["Логин"].Value
    $fio        = $row.Cells["ФИО (AD)"].Value
    $sessId     = [int]$row.Cells["ID"].Value
    $hostServer = $row.Cells["HostServerFQDN"].Value

    $pForm = New-Object System.Windows.Forms.Form
    $pForm.Text = "Процессы сессии: $fio ($user) — ID: $sessId на $hostServer"
    $pForm.Size = New-Object System.Drawing.Size(820, 520)
    $pForm.StartPosition = "CenterParent"
    $pForm.BackColor = $clrBgMain
    $pForm.ForeColor = $clrTextPrimary
    $pForm.Font = New-Object System.Drawing.Font("Segoe UI", 9)
    $pForm.Add_HandleCreated({ [DarkUI]::UseImmersiveDarkMode($pForm.Handle) })

    $pTop = New-Object System.Windows.Forms.Panel
    $pTop.Dock = "Top"; $pTop.Height = 50
    $pTop.BackColor = $clrBgSurface

    $btnPUpdate = New-ModernButton "⟳ Обновить"               12  8 120 34 ([System.Drawing.Color]::FromArgb(37, 99, 235)) ([System.Drawing.Color]::FromArgb(59, 130, 246))
    $btnPKill   = New-ModernButton "✖ Завершить процесс (Kill)" 140 8 210 34 ([System.Drawing.Color]::FromArgb(185, 28, 28)) ([System.Drawing.Color]::FromArgb(239, 68, 68))
    $lblPInfo   = New-Object System.Windows.Forms.Label
    $lblPInfo.ForeColor = $clrAccentBlue
    $lblPInfo.Location = New-Object System.Drawing.Point(365, 16); $lblPInfo.AutoSize = $true
    $pTop.Controls.AddRange(@($btnPUpdate, $btnPKill, $lblPInfo))

    $pGrid = New-Object System.Windows.Forms.DataGridView
    $pGrid.Dock = "Fill"; $pGrid.AutoSizeColumnsMode = "Fill"
    $pGrid.SelectionMode = "FullRowSelect"; $pGrid.ReadOnly = $true
    $pGrid.AllowUserToAddRows = $false; $pGrid.RowHeadersVisible = $false
    $pGrid.BackgroundColor = $clrBgMain
    $pGrid.BorderStyle = "None"
    $pGrid.CellBorderStyle = "SingleHorizontal"
    $pGrid.GridColor = $clrBgCard
    $pGrid.EnableHeadersVisualStyles = $false
    $pGrid.ColumnHeadersBorderStyle = "None"
    $pGrid.ColumnHeadersHeight = 36
    $pGrid.ColumnHeadersDefaultCellStyle.BackColor = $clrBgCard
    $pGrid.ColumnHeadersDefaultCellStyle.ForeColor = $clrAccentBlue
    $pGrid.ColumnHeadersDefaultCellStyle.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 9, [System.Drawing.FontStyle]::Bold)
    $pGrid.DefaultCellStyle.BackColor = $clrBgSurface
    $pGrid.DefaultCellStyle.ForeColor = $clrTextPrimary
    $pGrid.DefaultCellStyle.SelectionBackColor = [System.Drawing.Color]::FromArgb(30, 58, 138)
    $pGrid.DefaultCellStyle.SelectionForeColor = [System.Drawing.Color]::White
    $pGrid.RowTemplate.Height = 28

    $pForm.Controls.AddRange(@($pGrid, $pTop))

    $LoadProcs = {
        $lblPInfo.Text = "Запрос процессов с $hostServer..."
        $pForm.Refresh()
        $dt = New-Object System.Data.DataTable
        [void]$dt.Columns.Add("PID", [int])
        [void]$dt.Columns.Add("Имя процесса", [string])
        [void]$dt.Columns.Add("Память (МБ)", [double])
        [void]$dt.Columns.Add("Время запуска", [string])

        try {
            $procs = Get-WmiObject Win32_Process -ComputerName $hostServer -Filter "SessionId = $sessId" -ErrorAction Stop
            foreach ($p in $procs) {
                $r = $dt.NewRow()
                $r["PID"]          = [int]$p.ProcessId
                $r["Имя процесса"] = [string]$p.Name
                $r["Память (МБ)"]  = [math]::Round(($p.WorkingSetSize / 1MB), 1)
                $startStr = ""
                try { $startStr = $p.ConvertToDateTime($p.CreationDate).ToString("HH:mm:ss") } catch {}
                $r["Время запуска"] = $startStr
                $dt.Rows.Add($r)
            }
            $dt.DefaultView.Sort = "Память (МБ) DESC"
            $pGrid.DataSource = $dt.DefaultView
            $lblPInfo.Text = "Активных процессов в сессии: $($dt.Rows.Count)"
        } catch {
            $lblPInfo.Text = "Ошибка WMI: $($_.Exception.Message)"
        }
    }

    $btnPUpdate.Add_Click($LoadProcs)
    $btnPKill.Add_Click({
        if ($pGrid.SelectedRows.Count -eq 0) { return }
        $pidVal = [int]$pGrid.SelectedRows[0].Cells["PID"].Value
        $pName  = $pGrid.SelectedRows[0].Cells["Имя процесса"].Value
        if ([System.Windows.Forms.MessageBox]::Show("Принудительно завершить процесс '$pName' (PID: $pidVal)?", "Завершение процесса", "YesNo", "Warning") -eq "Yes") {
            try {
                $procObj = Get-WmiObject Win32_Process -ComputerName $hostServer -Filter "ProcessId = $pidVal" -ErrorAction Stop
                if ($procObj) { [void]$procObj.Terminate() }
            } catch {
                taskkill /S $hostServer /PID $pidVal /F | Out-Null
            }
            & $LoadProcs
        }
    })

    $pForm.Add_Shown($LoadProcs)
    [void]$pForm.ShowDialog($form)
}

# --- ФИЛЬТРАЦИЯ ---
$ApplyFilters = {
    if (-not $script:table) { return }
    $filters = @()

    if ($cbBrokers.SelectedIndex -gt 0) {
        $selectedBroker = $cbBrokers.SelectedItem.ToString().Split(' ')[0]
        $filters += "Ферма = '$selectedBroker'"
    }

    if ($cbState.SelectedIndex -eq 1) {
        $filters += "(Статус = 'Активен' OR Статус = 'Подключен')"
    } elseif ($cbState.SelectedIndex -eq 2) {
        $filters += "Статус = 'Отключен'"
    }

    $search = $txtSearch.Text.Trim().Replace("'", "''")
    if (-not [string]::IsNullOrWhiteSpace($search)) {
        $filters += "(Логин LIKE '%$search%' OR [ФИО (AD)] LIKE '%$search%' OR [Отдел / Должность] LIKE '%$search%' OR [Сервер RDSH] LIKE '%$search%' OR [IP брокера] LIKE '%$search%' OR Статус LIKE '%$search%')"
    }

    if ($filters.Count -gt 0) {
        $script:table.DefaultView.RowFilter = $filters -join " AND "
    } else {
        $script:table.DefaultView.RowFilter = ""
    }
    $lblStatus.Text = "Отображено сессий: $($script:table.DefaultView.Count) из $($script:table.Rows.Count)   |   Последнее обновление: $(Get-Date -Format 'HH:mm:ss')"
}

$cardTotal.Add_Click({ $cbState.SelectedIndex = 0 })
$cardActive.Add_Click({ $cbState.SelectedIndex = 1 })
$cardDisc.Add_Click({ $cbState.SelectedIndex = 2 })
$cardBrokers.Add_Click($ShowNodesManager)
$cardFslogix.Add_Click($ShowFSLogixManager)

# --- ПАРАЛЛЕЛЬНЫЙ ОПРОС БРОКЕРОВ ---
$brokerWorkerScript = {
    param([string]$brokerHost, [string[]]$hosts)
    $result = [PSCustomObject]@{ Broker=$brokerHost; Short=$brokerHost.Split('.')[0]; IP=''; Online=$false; HostsPolled=0; Sessions=@(); Errors=@() }
    try { $result.IP = ([System.Net.Dns]::GetHostAddresses($brokerHost) | Where-Object AddressFamily -eq InterNetwork | Select-Object -First 1).IPAddressToString } catch {}
    foreach ($hostName in $hosts) {
        try {
            $sessions = @([RdsWts]::List($hostName))
            $result.Online = $true
            $result.HostsPolled++
            foreach ($x in $sessions) {
                $state = switch ($x.State) { 0 {'Активен'} 1 {'Подключен'} 4 {'Отключен'} }
                $result.Sessions += [PSCustomObject]@{ UserName=$x.User; Domain=$x.Domain; HostShort=$hostName.Split('.')[0]; HostServerFQDN=$hostName; SessionState=$state; SessionID=$x.Id; CreateTime=$x.Logon; IdleMinutes=$x.Idle }
            }
        } catch { $result.Errors += "$hostName : $($_.Exception.Message)" }
    }
    return $result
}

$StartLoadSessions = {
    if ($script:isLoading) { return }
    $script:candidateBrokers = @($script:candidateBrokers | Where-Object { Test-AllowedBroker $_ })

    if ($script:candidateBrokers.Count -eq 0) {
        $lblStatus.Text = "Не задан список брокеров RDS. Нажмите '⚙ Настройки (F12)', чтобы добавить фермы."
        $cardTotal.ValueText   = "0";     $cardTotal.Invalidate()
        $cardActive.ValueText  = "0";     $cardActive.Invalidate()
        $cardDisc.ValueText    = "0";     $cardDisc.Invalidate()
        $cardBrokers.ValueText = "0 / 0"; $cardBrokers.Invalidate()
        return
    }

    $script:isLoading = $true
    $btnRefresh.Enabled = $false
    $btnRefresh.Text = "⟳ Загрузка..."
    $progressBar.Width = [int]($form.Width * 0.15)
    $lblStatus.Text = "Параллельный опрос брокеров (0 из $($script:candidateBrokers.Count))..."

    if (-not $script:isFullAdmin) {
        $cardFslogix.ValueText = "Restricted"
        $cardFslogix.SubText = "Full administrators only"
        $cardFslogix.Invalidate()
    } elseif (-not [string]::IsNullOrWhiteSpace($script:fslogixHost)) {
        try {
            $tcpF = New-Object System.Net.Sockets.TcpClient
            $arF  = $tcpF.BeginConnect($script:fslogixHost, 22, $null, $null)
            if ($arF.AsyncWaitHandle.WaitOne(150, $false)) {
                $cardFslogix.SubText  = "● SSH/Samba ОНЛАЙН (F7 — VHDX)"
                $cardFslogix.SubColor = $clrAccentGreen
            } else {
                $cardFslogix.SubText  = "○ Нет ответа SSH (F7 — вход)"
                $cardFslogix.SubColor = $clrAccentAmber
            }
            $tcpF.Close()
            $cardFslogix.Invalidate()
        } catch {}
    } else {
        $cardFslogix.ValueText = "Не задан"
        $cardFslogix.SubText   = "⚙ Нажмите F12 для настройки"
        $cardFslogix.SubColor  = $clrTextMuted
        $cardFslogix.Invalidate()
    }

    $script:runspacePool = [runspacefactory]::CreateRunspacePool(1, [Math]::Max(1, $script:candidateBrokers.Count))
    $script:runspacePool.Open()
    $script:jobs = @()

    foreach ($b in $script:candidateBrokers) {
        $ps = [powershell]::Create()
        $ps.RunspacePool = $script:runspacePool
        [void]$ps.AddScript($brokerWorkerScript).AddArgument($b).AddArgument([string[]]$script:hostsByBroker[$b])
        $script:jobs += [PSCustomObject]@{
            PS     = $ps
            Handle = $ps.BeginInvoke()
            Broker = $b
        }
    }
    $script:timer.Start()
}

$script:timer.Add_Tick({
    $doneCount = @($script:jobs | Where-Object { $_.Handle.IsCompleted }).Count
    $ratio = if ($script:jobs.Count -gt 0) { $doneCount / $script:jobs.Count } else { 1 }
    $progressBar.Width = [int]($form.Width * $ratio)
    $lblStatus.Text = "Параллельный опрос ферм ($doneCount из $($script:jobs.Count))..."

    if ($doneCount -lt $script:jobs.Count) { return }
    $script:timer.Stop()

    $newTable = New-Object System.Data.DataTable
    [void]$newTable.Columns.Add("Ферма", [string])
    [void]$newTable.Columns.Add("IP брокера", [string])
    [void]$newTable.Columns.Add("Логин", [string])
    [void]$newTable.Columns.Add("ФИО (AD)", [string])
    [void]$newTable.Columns.Add("Отдел / Должность", [string])
    [void]$newTable.Columns.Add("Сервер RDSH", [string])
    [void]$newTable.Columns.Add("Статус", [string])
    [void]$newTable.Columns.Add("ID", [int])
    [void]$newTable.Columns.Add("Время входа", [datetime])
    [void]$newTable.Columns.Add("Простой (мин)", [int])
    [void]$newTable.Columns.Add("BrokerHost", [string])
    [void]$newTable.Columns.Add("HostServerFQDN", [string])
    [void]$newTable.Columns.Add("WtsDomain", [string])
    $pollErrors = @()

    $onlineCount = 0
    $polledHosts = 0
    $totalHosts = 0
    foreach ($b in $script:candidateBrokers) { $totalHosts += @($script:hostsByBroker[$b]).Count }
    $activeCount = 0
    $discCount   = 0

    $newTable.BeginLoadData()

    for ($i = 0; $i -lt $script:jobs.Count; $i++) {
        $job = $script:jobs[$i]
        try {
            $res = $job.PS.EndInvoke($job.Handle) | Select-Object -First 1
            if ($res -and (Test-AllowedBroker ([string]$res.Broker))) {
                $pollErrors += @($res.Errors)
                $polledHosts += [int]$res.HostsPolled
                if ($res.IP -and ($i + 1) -lt $cbBrokers.Items.Count) {
                    $cbBrokers.Items[$i + 1] = "$($res.Short) ($($res.IP))"
                }
                if ($res.Online) {
                    $onlineCount++
                    foreach ($s in $res.Sessions) {
                        if ($script:hostsByBroker[$res.Broker] -notcontains $s.HostServerFQDN) { continue }
                        $ad = Get-AdUserInfo $s.UserName
                        if ($s.SessionState -eq "Отключен") { $discCount++ } else { $activeCount++ }

                        $row = $newTable.NewRow()
                        $row["Ферма"]             = $res.Short
                        $row["IP брокера"]        = $res.IP
                        $row["Логин"]             = $s.UserName
                        $row["ФИО (AD)"]          = $ad.FullName
                        $row["Отдел / Должность"] = $ad.Dept
                        $row["Сервер RDSH"]       = $s.HostShort
                        $row["Статус"]            = $s.SessionState
                        $row["ID"]                = $s.SessionID
                        $row["Время входа"]       = $s.CreateTime
                        if ($s.IdleMinutes -ge 0) { $row["Простой (мин)"] = $s.IdleMinutes } else { $row["Простой (мин)"] = [DBNull]::Value }
                        $row["BrokerHost"]        = $res.Broker
                        $row["HostServerFQDN"]    = $s.HostServerFQDN
                        $row["WtsDomain"] = $s.Domain
                        $newTable.Rows.Add($row)
                    }
                }
            }
        } catch { $pollErrors += "Worker $i : $($_.Exception.Message)" } finally {
            $job.PS.Dispose()
        }
    }

    $newTable.EndLoadData()
    if ($script:runspacePool) {
        $script:runspacePool.Close()
        $script:runspacePool.Dispose()
        $script:runspacePool = $null
    }
    $script:jobs = @()

    $newTable.DefaultView.Sort = "Ферма ASC, [ФИО (AD)] ASC"
    $script:table = $newTable
    $grid.DataSource = $script:table.DefaultView

    foreach ($hiddenCol in @("BrokerHost", "HostServerFQDN", "WtsDomain")) {
        if ($grid.Columns.Contains($hiddenCol)) { $grid.Columns[$hiddenCol].Visible = $false }
    }
    if ($grid.Columns.Contains("Время входа")) {
        $grid.Columns["Время входа"].DefaultCellStyle.Format = "dd.MM.yyyy HH:mm:ss"
    }
    if ($grid.Columns.Contains("Простой (мин)")) { $grid.Columns["Простой (мин)"].DefaultCellStyle.NullValue = "Н/Д" }
    if ($grid.Columns.Contains("ID")) { $grid.Columns["ID"].FillWeight = 42 }
    if ($grid.Columns.Contains("Статус")) { $grid.Columns["Статус"].FillWeight = 72 }

    $cardTotal.ValueText   = [string]$newTable.Rows.Count; $cardTotal.Invalidate()
    $cardActive.ValueText  = [string]$activeCount;         $cardActive.Invalidate()
    $cardDisc.ValueText    = [string]$discCount;           $cardDisc.Invalidate()
    $cardBrokers.ValueText = "$polledHosts / $totalHosts"; $cardBrokers.SubText = "Ферм с ответом: $onlineCount / $($script:candidateBrokers.Count)"; $cardBrokers.Invalidate()

    $progressBar.Width = 0
    $btnRefresh.Enabled = $true
    $btnRefresh.Text = "⟳ Обновить (F5)"
    $script:isLoading = $false

    & $ApplyFilters
    if ($pollErrors.Count -gt 0) { $lblStatus.Text += " | WTS errors: " + ($pollErrors -join "; ") }
})

# --- ОБРАБОТЧИКИ СОБЫТИЙ И ДЕЙСТВИЙ ---
$cbBrokers.Add_SelectedIndexChanged($ApplyFilters)
$cbState.Add_SelectedIndexChanged($ApplyFilters)
$txtSearch.Add_TextChanged($ApplyFilters)
$btnClearSearch.Add_Click({ $txtSearch.Text = "" })
$btnRefresh.Add_Click($StartLoadSessions)
$btnSettings.Add_Click($ShowSettingsDialog)

$chkAutoRefresh.Add_CheckedChanged({
    if ($chkAutoRefresh.Checked) { $script:autoTimer.Start() } else { $script:autoTimer.Stop() }
})
$script:autoTimer.Add_Tick({ & $StartLoadSessions })

$btnShadowControl.Add_Click({ Start-SilentShadow $true })
$btnShadowView.Add_Click({ Start-SilentShadow $false })
$miShadowCtrl.Add_Click({ Start-SilentShadow $true })
$miShadowView.Add_Click({ Start-SilentShadow $false })

$btnTelemetry.Add_Click($ShowRdsTelemetry)
$miTelemetry.Add_Click($ShowRdsTelemetry)
$btnNodes.Add_Click($ShowNodesManager)
$miNodesMgr.Add_Click($ShowNodesManager)

$btnCollections.Add_Click($ShowCollectionGroupsManager)
$miColGroups.Add_Click($ShowCollectionGroupsManager)

$miNodeAllow.Add_Click({
    if (-not (Assert-FullAdmin)) { return }
    if ($grid.SelectedRows.Count -eq 0) { return }
    $r      = $grid.SelectedRows[0]
    $hShort = $r.Cells["Сервер RDSH"].Value
    $hFqdn  = $r.Cells["HostServerFQDN"].Value
    $bFqdn  = $r.Cells["BrokerHost"].Value
    if ([System.Windows.Forms.MessageBox]::Show("Разрешить новые подключения пользователей к серверу $hShort ($hFqdn)?", "Разрешение входа на RDSH", "YesNo", "Question") -eq "Yes") {
        if (Set-RdsNodeDrainState $bFqdn $hFqdn "Yes") {
            [System.Windows.Forms.MessageBox]::Show("Новые подключения к узлу $hShort РАЗРЕШЕНЫ (Yes).", "Узел RDSH", "OK", "Information")
        }
    }
})

$miNodeDrain.Add_Click({
    if (-not (Assert-FullAdmin)) { return }
    if ($grid.SelectedRows.Count -eq 0) { return }
    $r      = $grid.SelectedRows[0]
    $hShort = $r.Cells["Сервер RDSH"].Value
    $hFqdn  = $r.Cells["HostServerFQDN"].Value
    $bFqdn  = $r.Cells["BrokerHost"].Value
    if ([System.Windows.Forms.MessageBox]::Show("Запретить новые подключения к серверу $hShort ($hFqdn) (режим Drain)?`n`nТекущие пользователи продолжат работу, а новые будут направляться на другие узлы фермы.", "Перевод RDSH в Drain Mode", "YesNo", "Warning") -eq "Yes") {
        if (Set-RdsNodeDrainState $bFqdn $hFqdn "No") {
            [System.Windows.Forms.MessageBox]::Show("Новые подключения к узлу $hShort ЗАПРЕЩЕНЫ (Drain Mode).", "Узел RDSH", "OK", "Information")
        }
    }
})

$btnFSLogix.Add_Click($ShowFSLogixManager)
$miFSLogix.Add_Click($ShowFSLogixManager)

$btnProcesses.Add_Click($ShowUserProcesses)
$miProcesses.Add_Click($ShowUserProcesses)

$DoDisconnect = {
    if (-not (Assert-BranchOperations)) { return }
    foreach ($selected in $grid.SelectedRows) {
        if (-not (Test-BranchOperation ([string]$selected.Cells['BrokerHost'].Value))) {
            [void][System.Windows.Forms.MessageBox]::Show('Selection contains a farm outside your administrative scope.', 'Access denied', 'OK', 'Warning')
            return
        }
    }
    if ($grid.SelectedRows.Count -eq 0) { return }
    $count = $grid.SelectedRows.Count
    if ([System.Windows.Forms.MessageBox]::Show("Отключить выбранные сессии ($count шт.)?`nПрограммы пользователей останутся запущенными.", "Отключение (F10)", "YesNo", "Question") -eq "Yes") {
        foreach ($r in $grid.SelectedRows) {
            if (-not (Test-SelectedSession $r)) { continue }
            $sessId     = [int]$r.Cells["ID"].Value
            $hostServer = $r.Cells["HostServerFQDN"].Value
            try {
                [RdsWts]::Act($hostServer,$sessId,[string]$r.Cells['Логин'].Value,[string]$r.Cells['WtsDomain'].Value,[datetime]$r.Cells['Время входа'].Value,'disconnect','')
            } catch {
                [void][System.Windows.Forms.MessageBox]::Show($_.Exception.Message, "Disconnect failed", "OK", "Error")
            }
        }
        & $StartLoadSessions
    }
}
$btnDisconnect.Add_Click($DoDisconnect)
$miDisconnect.Add_Click($DoDisconnect)

$DoLogoff = {
    if (-not (Assert-BranchOperations)) { return }
    foreach ($selected in $grid.SelectedRows) {
        if (-not (Test-BranchOperation ([string]$selected.Cells['BrokerHost'].Value))) {
            [void][System.Windows.Forms.MessageBox]::Show('Selection contains a farm outside your administrative scope.', 'Access denied', 'OK', 'Warning')
            return
        }
    }
    if ($grid.SelectedRows.Count -eq 0) { return }
    $count = $grid.SelectedRows.Count
    if ([System.Windows.Forms.MessageBox]::Show("Принудительно сбросить выбранные сессии ($count шт.)?`nНесохраненные данные будут потеряны!", "Сброс сессий (F11)", "YesNo", "Warning") -eq "Yes") {
        foreach ($r in $grid.SelectedRows) {
            if (-not (Test-SelectedSession $r)) { continue }
            $sessId     = [int]$r.Cells["ID"].Value
            $hostServer = $r.Cells["HostServerFQDN"].Value
            $broker     = $r.Cells["BrokerHost"].Value
            try {
                [RdsWts]::Act($hostServer,$sessId,[string]$r.Cells['Логин'].Value,[string]$r.Cells['WtsDomain'].Value,[datetime]$r.Cells['Время входа'].Value,'logoff','')
            } catch {
                [void][System.Windows.Forms.MessageBox]::Show($_.Exception.Message, "Logoff failed", "OK", "Error")
            }
        }
        & $StartLoadSessions
    }
}
$btnLogoff.Add_Click($DoLogoff)
$miLogoff.Add_Click($DoLogoff)

$DoSendMessage = {
    if ($grid.SelectedRows.Count -eq 0) { return }
    $count = $grid.SelectedRows.Count
    $msg = [Microsoft.VisualBasic.Interaction]::InputBox("Введите текст сообщения для выбранных пользователей ($count шт.):", "Отправка сообщения (F9)", "Уважаемые коллеги, пожалуйста, сохраните работу.")
    if ($msg) {
        foreach ($r in $grid.SelectedRows) {
            if (-not (Test-SelectedSession $r)) { continue }
            $sessId = [int]$r.Cells["ID"].Value
            $hostServer = $r.Cells["HostServerFQDN"].Value
            try {
                [RdsWts]::Act($hostServer,$sessId,[string]$r.Cells['Логин'].Value,[string]$r.Cells['WtsDomain'].Value,[datetime]$r.Cells['Время входа'].Value,'message',$msg)
            } catch {
                [void][System.Windows.Forms.MessageBox]::Show($_.Exception.Message, "Message failed", "OK", "Error")
            }
        }
    }
}
$btnMsg.Add_Click($DoSendMessage)
$miSendMsg.Add_Click($DoSendMessage)

$miCopyUser.Add_Click({
    if ($grid.SelectedRows.Count -gt 0) {
        $r = $grid.SelectedRows[0]
        $txt = "$($r.Cells['ФИО (AD)'].Value) ($($r.Cells['Логин'].Value)) — $($r.Cells['Сервер RDSH'].Value)"
        [System.Windows.Forms.Clipboard]::SetText($txt)
    }
})

$miOpenC.Add_Click({
    if (-not (Assert-FullAdmin)) { return }
    if ($grid.SelectedRows.Count -gt 0) {
        $hostServer = $grid.SelectedRows[0].Cells["HostServerFQDN"].Value
        Start-Process "explorer.exe" -ArgumentList "\\$hostServer\c$"
    }
})

$DoExportCsv = {
    if (-not (Assert-BranchOperations)) { return }
    if (-not $script:table -or $script:table.DefaultView.Count -eq 0) { return }
    $sfd = New-Object System.Windows.Forms.SaveFileDialog
    $sfd.Filter = "CSV файл (*.csv)|*.csv"
    $sfd.FileName = "RDS_Sessions_$(Get-Date -Format 'yyyy-MM-dd_HH-mm').csv"
    if ($sfd.ShowDialog() -eq "OK") {
        $lines = @("Ферма;IP брокера;Логин;ФИО;Отдел;Сервер RDSH;Статус;ID;Время входа;Простой (мин)")
        foreach ($drv in $script:table.DefaultView) {
            if (-not (Test-BranchOperation ([string]$drv['BrokerHost']))) { continue }
            $lines += "$($drv['Ферма']);$($drv['IP брокера']);$($drv['Логин']);$($drv['ФИО (AD)']);$($drv['Отдел / Должность']);$($drv['Сервер RDSH']);$($drv['Статус']);$($drv['ID']);$($drv['Время входа']);$($drv['Простой (мин)'])"
        }
        $lines | Set-Content -Path $sfd.FileName -Encoding UTF8
        [System.Windows.Forms.MessageBox]::Show("Отчет сохранен:`n$($sfd.FileName)", "Экспорт CSV", "OK", "Information")
    }
}
$btnExport.Add_Click($DoExportCsv)

$grid.Add_CellDoubleClick({
    param($sender, $e)
    if ($e.RowIndex -ge 0) { Start-SilentShadow $true }
})

# --- ГЛОБАЛЬНЫЕ ГОРЯЧИХ КЛАВИШИ ДЛЯ ВСЕХ КНОПОК ВЕРХНЕГО МЕНЮ ---
$form.Add_KeyDown({
    param($sender, $e)

    if ($e.Control) {
        switch ($e.KeyCode) {
            "M" { & $ShowRdsTelemetry; $e.Handled = $true; $e.SuppressKeyPress = $true }
            "F" {
                $txtSearch.Focus()
                $txtSearch.SelectAll()
                $e.Handled = $true
                $e.SuppressKeyPress = $true
            }
            "S" {
                & $DoExportCsv
                $e.Handled = $true
                $e.SuppressKeyPress = $true
            }
            "E" {
                & $DoExportCsv
                $e.Handled = $true
                $e.SuppressKeyPress = $true
            }
        }
        return
    }

    if (-not $e.Alt) {
        switch ($e.KeyCode) {
            "F2"  { Start-SilentShadow $true;  $e.Handled = $true; $e.SuppressKeyPress = $true }
            "F3"  { Start-SilentShadow $false; $e.Handled = $true; $e.SuppressKeyPress = $true }
            "F4"  { & $ShowNodesManager;       $e.Handled = $true; $e.SuppressKeyPress = $true }
            "F5"  { & $StartLoadSessions;      $e.Handled = $true; $e.SuppressKeyPress = $true }
            "F6"  { & $ShowCollectionGroupsManager; $e.Handled = $true; $e.SuppressKeyPress = $true }
            "F7"  { & $ShowFSLogixManager;     $e.Handled = $true; $e.SuppressKeyPress = $true }
            "F8"  { & $ShowUserProcesses;      $e.Handled = $true; $e.SuppressKeyPress = $true }
            "F9"  { & $DoSendMessage;          $e.Handled = $true; $e.SuppressKeyPress = $true }
            "F10" { & $DoDisconnect;           $e.Handled = $true; $e.SuppressKeyPress = $true }
            "F11" { & $DoLogoff;               $e.Handled = $true; $e.SuppressKeyPress = $true }
            "F12" { & $ShowSettingsDialog;     $e.Handled = $true; $e.SuppressKeyPress = $true }
            "Escape" {
                if ($txtSearch.Focused -and $txtSearch.Text.Length -gt 0) {
                    $txtSearch.Text = ""
                    $e.Handled = $true
                    $e.SuppressKeyPress = $true
                }
            }
        }
    }
})

$form.Add_FormClosing({
    $script:timer.Stop()
    $script:autoTimer.Stop()
    if ($script:runspacePool) {
        $script:runspacePool.Close()
        $script:runspacePool.Dispose()
    }
})

$form.Add_Shown({
    if ($script:candidateBrokers.Count -eq 0) {
        & $ShowSettingsDialog
    } else {
        & $StartLoadSessions
    }
})

[void]$form.ShowDialog()
