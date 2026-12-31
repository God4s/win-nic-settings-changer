# win-nic-settings-changer

PowerShell skriptas Windows tinklo adapterio IPv4 nustatymams keisti: statinis adresas arba DHCP.

## Reikalavimai

- Windows 10 / 11, PowerShell 5.1 arba 7
- PowerShell paleistas **kaip administratorius** (Run as administrator)

Jei skriptų vykdymas uždraustas, tik šiam langui:

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
```

## Naudojimas

Adapterių sąrašas ir dabartiniai nustatymai:

```powershell
.\nic-settings-changer.ps1 -List
```

Statinis IPv4 adresas:

```powershell
.\nic-settings-changer.ps1 -InterfaceAlias "Ethernet" -IPAddress 192.168.1.50 -PrefixLength 24 -Gateway 192.168.1.1 -Dns 1.1.1.1,8.8.8.8
```

Grąžinti DHCP:

```powershell
.\nic-settings-changer.ps1 -InterfaceAlias "Ethernet" -Dhcp
```

Peržiūra be pakeitimų (parodo, ką darytų):

```powershell
.\nic-settings-changer.ps1 -InterfaceAlias "Ethernet" -IPAddress 192.168.1.50 -Gateway 192.168.1.1 -WhatIf
```

## Parametrai

| Parametras | Paskirtis | Numatyta |
|---|---|---|
| `-List` | parodo visus adapterius ir jų IPv4, šliuzą, DNS | |
| `-InterfaceAlias` | adapterio pavadinimas (iš `-List`) | privalomas keičiant |
| `-IPAddress` | statinis IPv4 adresas | |
| `-PrefixLength` | tinklo kaukė bitais (24 = 255.255.255.0) | 24 |
| `-Gateway` | numatytasis šliuzas | nėra |
| `-Dns` | DNS serveriai, atskirti kableliu | 1.1.1.1, 8.8.8.8 |
| `-Dhcp` | adresas ir DNS iš DHCP | |
| `-BackupPath` | kur išsaugoti senus nustatymus (JSON) | `backup-<adapteris>-<data>.json` šalia skripto |
| `-WhatIf` | tik parodo veiksmus | |

## Kaip veikia

1. Patikrina administratoriaus teises ir ar adapteris yra.
2. Dabartinius nustatymus išsaugo JSON faile, kad būtų galima grįžti atgal.
3. Pašalina senus IPv4 adresus ir numatytąjį maršrutą.
4. Statinis režimas: išjungia DHCP, nustato adresą, šliuzą ir DNS (`New-NetIPAddress`, `Set-DnsClientServerAddress`).
   DHCP režimas: įjungia DHCP, DNS grąžina automatiškai ir perkrauna adapterį.
5. Parodo naujus nustatymus.

## Patikrinti rankomis

```powershell
Get-NetIPConfiguration -InterfaceAlias "Ethernet"
ipconfig /all
```

## Linux: linux-nic-info.sh

Bash skriptas, kuris parodo Linux kompiuterio tinklo informaciją: sistemą, sąsajas (būsena, MAC, MTU, greitis), IPv4 ir IPv6 adresus, maršrutus ir numatytąjį šliuzą, DNS, `/etc/hosts`, NetworkManager (jei yra), ARP kaimynus ir klausomus prievadus.

Išbandyta: AlmaLinux 10, Ubuntu 24.04.

```bash
chmod +x linux-nic-info.sh
./linux-nic-info.sh
```

Jei nėra `ip` arba `ss` komandų:

```bash
sudo dnf install -y iproute
```

Ubuntu / Debian:

```bash
sudo apt install -y iproute2
```

## Windows skripto išbandymas

Skriptas automatiškai bandomas Windows Server 2022 su Windows PowerShell 5.1 ir PowerShell 7 (GitHub Actions, `.github/workflows/windows-test.yml`). Paleidžiamas `-List` ir 13 patikrų: `-WhatIf` nieko nekeičia, statinis adresas, šliuzas, DNS, atsarginė kopija, keli keitimai iš eilės, grąžinimas į DHCP, klaidingi duomenys.

Bandoma su virtualiu adapteriu. Su fiziniu Wi-Fi ar Ethernet adapteriu dar neišbandyta, todėl pirmą kartą naudokite `-WhatIf`.

Bandant rasta ir pataisyta:

- skriptas sustodavo, jei buvo adapteris be IPv4 sąsajos (pvz., priskirtas Hyper-V tiltui);
- pakeitus adresą kartais likdavo ir laikinas 169.254.x.x adresas.
