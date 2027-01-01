# CyberLAB Toolbox for Linux

The everyday set-up jobs for Linux lab VMs in one Bash file: network address, remote access, services, accounts, disk space, time, updates, joining the lab's Windows domain, connecting a Windows shared folder. It shows what is going on with the VM in plain words, and says why something does not work. You steer it with the arrow keys, and it asks before every change. It is the sister of the [CyberLAB Toolbox for Windows](https://github.com/Exclusive-Networks-CyberLAB/WIN-CyberLAB-Tools).

![The main menu of the CyberLAB Toolbox for Linux](docs/images/main-menu.png)

**Version 1.9.0** | Tested on Ubuntu 24.04 and 26.04 (Server and Desktop), Kali 2026.3, Red Hat Enterprise Linux 9.0 and 10.3, Rocky Linux 9.9 and 10.3 ([details](docs/GUIDE.md#where-it-was-tested)) | One file, nothing to install | **[Read the guide](docs/GUIDE.md)** | **[Remote desktop (RDP)](docs/REMOTE-DESKTOP.md)** | **[Sample files for demos](docs/SAMPLE-FILES.md)**

## Start it

Open a terminal on the Linux VM and paste this line, the same one on every Linux. It downloads the newest version from GitHub into the folder you are in and starts it. `sudo` runs it as administrator and may ask for your password once. Nothing is installed:

```bash
U=https://raw.githubusercontent.com/Exclusive-Networks-CyberLAB/LNX-CyberLAB-Tools/main/cyberlab-toolbox.sh; if command -v curl >/dev/null; then curl -fsSLO $U; else wget -nv -O cyberlab-toolbox.sh $U; fi && sudo bash cyberlab-toolbox.sh
```

The file stays in that folder. To start it again, `sudo bash cyberlab-toolbox.sh` is enough.

**Security software blocks this line or reports it?** It can look malicious, because malware also downloads a script and runs it in one go. Then do it in two steps: download the file, then start it. For the download, use the first line below, or open [cyberlab-toolbox.sh](https://github.com/Exclusive-Networks-CyberLAB/LNX-CyberLAB-Tools/blob/main/cyberlab-toolbox.sh) in the browser and click **Download raw file**. The second line starts it, in the folder where the file is:

```bash
U=https://raw.githubusercontent.com/Exclusive-Networks-CyberLAB/LNX-CyberLAB-Tools/main/cyberlab-toolbox.sh; if command -v curl >/dev/null; then curl -fsSLO $U; else wget -nv -O cyberlab-toolbox.sh $U; fi
sudo bash cyberlab-toolbox.sh
```

Using it more often on the same VM? In the toolbox, choose **Toolbox > The cyberlab command** and take **Yes**. After that, `sudo cyberlab` starts it from any folder.

## What it can do

| Menu | What you do there |
| --- | --- |
| [System overview](docs/GUIDE.md#system-overview) | See system, memory, disks, network, time, people, services and updates on one page, with what needs attention first |
| [Network and firewall](docs/GUIDE.md#network-and-firewall) | Set a fixed or an automatic [address](docs/GUIDE.md#network), the DNS servers and the name of the computer. [Test a connection](docs/GUIDE.md#connection-test). Find out why [a name is not found](docs/GUIDE.md#a-name-is-not-found), [who can reach a program](docs/GUIDE.md#who-can-reach-this-program) on this VM, and whether [data arrives](docs/GUIDE.md#is-the-data-arriving) at a port |
| [Remote access](docs/GUIDE.md#remote-access) | Get a [desktop of the VM over RDP](docs/REMOTE-DESKTOP.md), in CloudShare or on your PC: the one it has, or a new one for a server that has none. Find out why nobody gets in over [SSH](docs/GUIDE.md#remote-sign-in-ssh), RDP or [VNC](docs/GUIDE.md#remote-desktop-vnc), and force it on with one key. Show the VM's [address on its sign-in screen](docs/GUIDE.md#address-on-the-sign-in-screen) |
| [Services and logs](docs/GUIDE.md#services-and-logs) | See which [services](docs/GUIDE.md#services) do not run, and why. Read [what happened on this VM](docs/GUIDE.md#what-happened-on-this-vm) in plain lines, [send the log to a SIEM](docs/GUIDE.md#send-the-logs-to-a-siem), and take a [last look before the demo](docs/GUIDE.md#last-check-before-the-demo) |
| [Users and passwords](docs/GUIDE.md#users-and-passwords) | Add or remove a person, set a password, give or take administrator rights, lock an account |
| [Disk space](docs/GUIDE.md#disk-space) | See how full the disks are and which folders take the space, and use the space after you made the disk bigger in the lab platform |
| [Time and time zone](docs/GUIDE.md#time-and-time-zone) | Set the time zone, switch synchronising on, use your own time server, for example the domain controller |
| [Updates and software](docs/GUIDE.md#updates-and-software) | Install updates and the usual tools (curl, git, unzip and more), restart the computer |
| [Windows domain, shared folder](docs/GUIDE.md#windows-domain-shared-folder) | [Join a Windows domain](docs/GUIDE.md#windows-domain) and choose who of the domain may sign in and who may use `sudo`, [connect a folder](docs/GUIDE.md#windows-shared-folder) that a Windows server shares, and fill a folder with [hundreds of realistic sample files](docs/SAMPLE-FILES.md) for a data-protection (DLP) demo |
| [Toolbox](docs/GUIDE.md#toolbox) | Put a change back, install the `cyberlab` command, [look for a newer version](docs/GUIDE.md#look-for-a-newer-version), read the log, make a support bundle |

| System overview | Connection test |
| --- | --- |
| ![System overview](docs/images/overview.png) | ![Connection test](docs/images/connection-test.png) |

| SSH does not work, and F repairs it | Over RDP: a [desktop](docs/REMOTE-DESKTOP.md) for a server that has none |
| --- | --- |
| ![Remote sign-in (SSH)](docs/images/ssh.png) | ![The Full desktop over RDP](docs/images/rdp-full.png) |

## Good to know

- **It asks first.** Nothing is changed without a question, and the question says what will be done. The pages that only show things change nothing.
- **You can go back.** Before the toolbox changes a settings file it keeps a copy, and **Toolbox > Put it back** undoes the change. A new address that nobody confirms is taken back by itself, so a wrong one does not lock you out.
- **Where it was tested.** In full on Ubuntu 24.04 and 26.04, Server and Desktop. Every page was also tried on Kali 2026.3, on Red Hat Enterprise Linux 9.0 and 10.3 and on Rocky Linux 9.9 and 10.3, including what needs a network, for example joining a Windows domain and a shared folder on a Windows server. [The guide](docs/GUIDE.md#where-it-was-tested) says what was done on which system. It runs on other Linux systems, too: it works with the programs that it finds there, and says so when one is missing. For RDP and VNC on Red Hat and Rocky Linux some programs come from outside the system: the question says so before anything is installed. RDP is not possible on version 10 of the two, and Red Hat Enterprise Linux 9 has to be newer than 9.0 for it.
- **Something went wrong?** The toolbox says what happened in plain words. **Toolbox > Support bundle** collects the state of the VM in one file that you can send. Passwords you type are never written to the log. The toolbox keeps none of them, with two exceptions: the VNC password, scrambled in a file of your own account, and the password of a shared folder that comes back after a restart, in a file that only root can read.

## Contact

Questions, bugs or ideas: hayden.loader@nextgen.group

Cheers,  
Hayden.
