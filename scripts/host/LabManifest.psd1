@{
    # ModernHotel Catalyst Lab - data-driven description of the nested "on-premises" estate.
    # Edit this file (or override URLs) to change guests, sizes or media. All URLs marked UNVERIFIED should be
    # checked when Microsoft changes download links; every media item supports a list of fallback URLs.

    LabRoot      = 'C:\Lab'
    DataFolder   = 'Lab'          # created on the data disk, e.g. F:\Lab
    DomainSuffix = 'modernhotel.lab'

    Network = @{
        SwitchName    = 'LabNAT'
        NatName       = 'LabNAT'
        Prefix        = '192.168.10.0'
        PrefixLength  = 24
        Gateway       = '192.168.10.1'
        DnsForwarder  = '168.63.129.16'   # Azure-provided DNS, reached through the host
        # DHCP scope must contain the appliance reservation (.20); .21-.99 is excluded so the dynamic pool is .100-.199.
        DhcpStart     = '192.168.10.20'
        DhcpEnd       = '192.168.10.199'
        DhcpExcludeStart = '192.168.10.21'
        DhcpExcludeEnd   = '192.168.10.99'
    }

    # Nested guests. Order = build/install order (dependencies first).
    Guests = @(
        @{ Name = 'hotel-sql';   Os = 'Windows'; Image = 'WindowsServer2016'; IP = '192.168.10.13'; MemoryGB = 8; Cpu = 2; DiskGB = 80; Role = 'Sql' }
        @{ Name = 'hotel-pg';    Os = 'Linux';   Image = 'Ubuntu2204';        IP = '192.168.10.15'; MemoryGB = 4; Cpu = 2; DiskGB = 40; Role = 'Postgres' }
        @{ Name = 'hotel-files'; Os = 'Windows'; Image = 'WindowsServer2016'; IP = '192.168.10.16'; MemoryGB = 2; Cpu = 2; DiskGB = 80; Role = 'Files' }
        @{ Name = 'hotel-svc';   Os = 'Windows'; Image = 'WindowsServer2016'; IP = '192.168.10.12'; MemoryGB = 4; Cpu = 2; DiskGB = 80; Role = 'Svc' }
        @{ Name = 'hotel-web';   Os = 'Windows'; Image = 'WindowsServer2016'; IP = '192.168.10.11'; MemoryGB = 4; Cpu = 2; DiskGB = 80; Role = 'Web' }
        @{ Name = 'hotel-java';  Os = 'Linux';   Image = 'Ubuntu2204';        IP = '192.168.10.14'; MemoryGB = 4; Cpu = 2; DiskGB = 40; Role = 'Java' }
    )

    Appliance = @{
        Name       = 'azmigrate-appliance'
        MemoryGB   = 32
        Cpu        = 8
        IP         = '192.168.10.20'
        MacAddress = '00155D0A0A14'   # DHCP reservation -> 192.168.10.20
        Enabled    = $true
    }

    # Media downloaded by the host. Urls = ordered fallbacks. MinBytes guards against HTML error pages.
    Media = @{
        WindowsServer2016 = @{
            File = 'WindowsServer-eval.iso'
            # UNVERIFIED fwlinks (Microsoft Evaluation Center, en-US). 2016 first for the end-of-support story;
            # 2019 / 2022 are fallbacks if the 2016 link is retired. The chosen version is recorded in C:\Lab\state.json.
            Urls = @(
                'https://go.microsoft.com/fwlink/p/?LinkID=2195174&clcid=0x409&culture=en-us&country=US'
                'https://go.microsoft.com/fwlink/p/?LinkID=2195167&clcid=0x409&culture=en-us&country=US'
                'https://go.microsoft.com/fwlink/p/?LinkID=2195280&clcid=0x409&culture=en-us&country=US'
            )
            MinBytes = 4000000000
        }
        Ubuntu2204 = @{
            File     = 'jammy-server-cloudimg-amd64.img'
            Urls     = @('https://cloud-images.ubuntu.com/jammy/current/jammy-server-cloudimg-amd64.img')
            MinBytes = 400000000
        }
        QemuImg = @{
            File     = 'qemu-img-win-x64.zip'
            # Cloudbase build of qemu-img used to convert the Ubuntu qcow2 cloud image to VHDX (UNVERIFIED availability).
            Urls     = @('https://cloudbase.it/downloads/qemu-img-win-x64-2_3_0.zip')
            MinBytes = 1000000
        }
        SqlExpressSsei = @{
            File = 'SQLServer-SSEI-Expr.exe'
            # UNVERIFIED: SQL Server 2016 Express SSEI (end-of-support story). Fallbacks: SQL 2019 / 2022 Express.
            Urls = @(
                'https://download.microsoft.com/download/3/7/6/3767D272-76A1-4F31-8849-260BD37924E4/SQLServer2016-SSEI-Expr.exe'
                'https://go.microsoft.com/fwlink/?linkid=866658'
                'https://go.microsoft.com/fwlink/p/?linkid=2216019'
            )
            MinBytes = 1000000
        }
        DotNet48 = @{
            File     = 'ndp48-x86-x64-allos-enu.exe'
            Urls     = @('https://go.microsoft.com/fwlink/?linkid=2088631')
            MinBytes = 100000000
        }
        Appliance = @{
            File     = 'AzureMigrateAppliance-HyperV.zip'
            # Azure Catalyst (Azure Migrate) Hyper-V appliance VHD (~7.5 GB). Learn: tutorial-discover-hyper-v.
            Urls     = @('https://go.microsoft.com/fwlink/?linkid=2191848')
            MinBytes = 5000000000
            Sha256   = ''   # optional: paste the SHA256 published on Learn to enforce it
        }
    }

    # Pre-downloaded tools for later manual steps (C:\Lab\tools). Failures here are warnings, not fatal.
    Tools = @(
        @{ File = 'AzureSiteRecoveryProvider.exe';     Url = 'https://aka.ms/downloaddra' }
        @{ File = 'AzureMigrateCollector.zip';          Url = 'https://aka.ms/Migrate/DownloadCollector' }
        @{ File = 'AzureMigrateInstaller-Script.zip';   Url = 'https://go.microsoft.com/fwlink/?linkid=2191847' }
        @{ File = 'AzureMigrateInstaller-Physical.zip'; Url = 'https://go.microsoft.com/fwlink/?linkid=2140334' }
    )

    # Release assets published by .github/workflows/release.yml
    ReleaseAssets = @(
        'hotel-web-legacy.zip'
        'hotel-svc-legacy.zip'
        'hotel-db-sqlserver.sql'
        'loyalty.war'
        'loyalty-db-postgres.sql'
    )

    SmokeTests = @(
        @{ Name = 'hotel-web health';  Type = 'Http'; Url = 'http://192.168.10.11/health';                           Expect = 'OK' }
        @{ Name = 'hotel-web home';    Type = 'Http'; Url = 'http://192.168.10.11/';                                 Expect = 'Grand Azure Hotel' }
        @{ Name = 'hotel-svc health';  Type = 'Http'; Url = 'http://192.168.10.12/ReservationService.svc/rest/health'; Expect = '"status":"OK"' }
        @{ Name = 'hotel-java health'; Type = 'Http'; Url = 'http://192.168.10.14:8080/loyalty/actuator/health';     Expect = 'UP' }
        @{ Name = 'hotel-sql 1433';    Type = 'Tcp';  Host = '192.168.10.13'; Port = 1433 }
        @{ Name = 'hotel-pg 5432';     Type = 'Tcp';  Host = '192.168.10.15'; Port = 5432 }
        @{ Name = 'hotel-files 445';   Type = 'Tcp';  Host = '192.168.10.16'; Port = 445 }
    )
}
