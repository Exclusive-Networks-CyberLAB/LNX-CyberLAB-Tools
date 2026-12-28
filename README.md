# CyberLAB Toolbox for Linux

The everyday set-up jobs for Linux lab VMs in one Bash file, made for engineers who know Windows better than Linux: network address, remote access, accounts, disk space, time, updates, joining the lab's Windows domain, connecting a Windows shared folder. It shows what is going on with the VM in plain words. You steer it with the arrow keys, and it asks before every change. It is the sister of the [CyberLAB Toolbox for Windows](https://github.com/Exclusive-Networks-CyberLAB/WIN-CyberLAB-Tools).

![The main menu of the CyberLAB Toolbox for Linux](docs/images/main-menu.png)

**Version 1.1.0** | Tested on Ubuntu Server 24.04 ([other systems](docs/GUIDE.md#where-it-was-tested)) | One file, nothing to install | **[Read the guide](docs/GUIDE.md)**

## Start it

Sign in to the VM (SSH or the VM's console) and type these two lines. The first one downloads the toolbox from GitHub into the folder you are in, the second one starts it. `sudo` runs it as administrator and may ask for your password once:

```bash
curl -fsSLO https://raw.githubusercontent.com/Exclusive-Networks-CyberLAB/LNX-CyberLAB-Tools/main/cyberlab-toolbox.sh
sudo bash cyberlab-toolbox.sh
```

No internet on the VM? Download `cyberlab-toolbox.sh` on your Windows PC, copy it to the VM, and start it there with the second line. To copy it, type this in PowerShell, in the folder where the file is. `NAME` is your account on the VM, `ADDRESS` is the VM's address, and the colon at the end belongs to it:

```powershell
scp .\cyberlab-toolbox.sh NAME@ADDRESS:
```

WinSCP does the same with the mouse. If your lab platform has its own way to bring a file into a VM, an upload or a paste, that is fine too.

Using it more often on the same VM? In the toolbox, choose **Toolbox > The cyberlab command** and press **I**. After that, `sudo cyberlab` starts it from any folder.

## What it can do

| Menu | What you do there |
| --- | --- |
| [System overview](docs/GUIDE.md#system-overview) | See system, memory, disks, network, time, people and updates on one page, with what needs attention first |
| [Network](docs/GUIDE.md#network) | Give an adapter a fixed or an automatic address, set the DNS servers, rename the computer |
| [Remote access](docs/GUIDE.md#remote-access) | Find out why nobody gets in over [SSH](docs/GUIDE.md#remote-sign-in-ssh) or [VNC](docs/GUIDE.md#remote-desktop-vnc), and force it on with one key |
| [Connection test](docs/GUIDE.md#connection-test) | Find out why this computer cannot reach another one, and test one computer and one port |
| [Users and passwords](docs/GUIDE.md#users-and-passwords) | Add or remove a person, set a password, give or take administrator rights, lock an account |
| [Disk space](docs/GUIDE.md#disk-space) | See how full the disks are and which folders take the space, and use the space after you made the disk bigger in the lab platform |
| [Time and time zone](docs/GUIDE.md#time-and-time-zone) | Set the time zone, switch synchronising on, use your own time server, for example the domain controller |
| [Updates and software](docs/GUIDE.md#updates-and-software) | Install updates and the usual tools (curl, git, unzip and more), restart the computer |
| [Windows domain, shared folder](docs/GUIDE.md#windows-domain-shared-folder) | [Join a Windows domain](docs/GUIDE.md#windows-domain) and choose who of the domain may sign in, [connect a folder](docs/GUIDE.md#windows-shared-folder) that a Windows server shares |
| [Toolbox](docs/GUIDE.md#toolbox) | Put a change back, install the `cyberlab` command, read the log, make a support bundle |

| System overview | Connection test |
| --- | --- |
| ![System overview](docs/images/overview.png) | ![Connection test](docs/images/connection-test.png) |

| SSH does not work, and F repairs it | VNC on a server without a desktop |
| --- | --- |
| ![Remote sign-in (SSH)](docs/images/ssh.png) | ![Remote desktop (VNC)](docs/images/vnc.png) |

## Good to know

- **It asks first.** Nothing is changed without a question, and the question says what will be done. The pages that only show things change nothing.
- **You can go back.** Before the toolbox changes a settings file it keeps a copy, and **Toolbox > Put it back** undoes the change. A new address that nobody confirms is taken back by itself, so a wrong one does not lock you out.
- **Where it was tested.** In full on Ubuntu Server 24.04. On Kali 2026.3 every page was tried on a machine without a network, so not what needs one: updates, joining a Windows domain, a shared folder, a connection test to another computer. Other systems of the Debian family (other Ubuntu versions, Debian) get the same menu, but nothing was tried there, and network settings can only be changed where the system is set up like Ubuntu Server. On other Linux families the pages that only show things should work, and a job that cannot be done there says so and changes nothing.
- **Something went wrong?** The toolbox says what happened in plain words. **Toolbox > Support bundle** collects the state of the VM in one file that you can send. Passwords you type are never written to the log. The toolbox keeps none of them, except the VNC password: that one is kept scrambled in a file of your own account.
