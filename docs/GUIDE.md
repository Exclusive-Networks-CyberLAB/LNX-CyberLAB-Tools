# CyberLAB Toolbox for Linux: the guide

How to use every part of the toolbox, one menu item at a time. The short version is in the [README](../README.md).

- [Start it](#start-it)
- [Find your way around](#find-your-way-around)
- [I want to...](#i-want-to)
- The menu: [System overview](#system-overview) | [Network](#network) | [Remote access](#remote-access) | [Connection test](#connection-test) | [Users and passwords](#users-and-passwords) | [Disk space](#disk-space) | [Time and time zone](#time-and-time-zone) | [Updates and software](#updates-and-software) | [Windows domain, shared folder](#windows-domain-shared-folder) | [Toolbox](#toolbox)
- [Changing your mind: put things back](#changing-your-mind-put-things-back)
- [Start one job without the menu](#start-one-job-without-the-menu)
- [Where it was tested](#where-it-was-tested)
- [If something goes wrong](#if-something-goes-wrong)

## Start it

The toolbox is one file, `cyberlab-toolbox.sh`. You start it on a Linux lab VM and get a menu, like the CyberLAB Toolbox on Windows. It was tested in full on Ubuntu Server 24.04; [Where it was tested](#where-it-was-tested) says what to expect on other systems. You need an account that may use `sudo`, the Linux way to run a program as administrator.

Open a terminal on the VM and paste this line. It downloads the newest version from GitHub into the folder you are in and starts it. `sudo` may ask for your password once:

```bash
curl -fsSLO https://raw.githubusercontent.com/Exclusive-Networks-CyberLAB/LNX-CyberLAB-Tools/main/cyberlab-toolbox.sh && sudo bash cyberlab-toolbox.sh
```

The file stays in that folder. To start it again, `sudo bash cyberlab-toolbox.sh` is enough.

**Security software blocks this line or reports it?** It can look malicious, because malware also downloads a script and runs it in one go. Then do it in two steps: download the file, then start it. For the download, use the first line below, or open [cyberlab-toolbox.sh](https://github.com/Exclusive-Networks-CyberLAB/LNX-CyberLAB-Tools/blob/main/cyberlab-toolbox.sh) in the browser and click **Download raw file**. The second line starts it, in the folder where the file is:

```bash
curl -fsSLO https://raw.githubusercontent.com/Exclusive-Networks-CyberLAB/LNX-CyberLAB-Tools/main/cyberlab-toolbox.sh
sudo bash cyberlab-toolbox.sh
```

**Keep it on the VM.** In the toolbox choose **Toolbox > The cyberlab command** and press **I**. From then on it starts from any folder with:

```bash
sudo cyberlab
```

The toolbox needs nothing installed to start. Where a job needs an extra program, for example for a domain join, it says which and how big, and asks before installing.

Always start it from the file or with the installed command, as shown here. A network change is refused when the toolbox was not started from a file, because its safety net needs the file.

## Find your way around

![The main menu](images/main-menu.png)

The left side is the menu. The box on the right says what the highlighted item does. The second line of the screen shows the name of this computer, its system and its address. You can look around safely: nothing is changed without a question first, and the question says what will be done.

The number in front of an item opens it straight away. This is the main menu:

- **1** System overview
- **2** Network
- **3** Remote access, a small menu: **1** Remote sign-in (SSH), **2** Remote desktop (VNC)
- **4** Connection test
- **5** Users and passwords
- **6** Disk space
- **7** Time and time zone
- **8** Updates and software
- **9** Windows domain, shared folder, a small menu: **1** Windows domain, **2** Windows shared folder
- **0** Toolbox, a small menu: **1** Put it back, **2** The cyberlab command, **3** What the toolbox did (the log), **4** About, **5** Support bundle

| Key | What it does |
| --- | --- |
| Up / Down | Move the highlight in a menu, or scroll a page (Page Up, Page Down, Home and End work too) |
| Enter or Right | Open the highlighted item. Enter also closes a message |
| 0 to 9 | Open the item with that number straight away |
| A letter | On a page: do what the bottom line says for that letter |
| Esc or Left | Go back. Esc also gives up a question or a value you are typing, and nothing is changed then |
| Y / N | Answer a yes/no question. "Y" is enough, no Enter needed |
| Q | Leave the toolbox (in a menu) |

On a page, the bottom line lists the keys that do something there, for example "A set up an adapter". In the main menu, Esc asks whether you want to leave the toolbox, and Q leaves at once.

Pages use the same marks everywhere:

| Mark | Meaning |
| --- | --- |
| `[ OK ]` | Fine |
| `[INFO]` | Good to know |
| `[WARN]` | Look at this |
| `[FAIL]` | This stands in the way |
| `[ ?? ]` | The toolbox could not find out |

**Typing a value.** A suggested value may already stand in the field: **Enter** takes it. **Backspace** removes a character, and **Ctrl+U** empties the field. The arrow keys do not move the cursor in a field. A password shows as stars while you type. It is never written to the log. The toolbox keeps none, except the VNC password: that one is kept scrambled in a file of your own account.

**Lists you can search.** In a long list, for example the time zones, type a few letters to narrow the list, then press **Enter**.

**Questions.** A long text in a question scrolls with the arrow keys, and **Y** only counts once you have seen the end of it. Keys you press before a question is on the screen are thrown away, so a key pressed twice cannot answer the next question. If a key seems to be ignored, press it again.

**The window.** You can make the window bigger or smaller at any time. If it is too small, the toolbox says so: make the window larger and it draws again. It needs at least 60 columns and 14 lines. Do the frames look wrong in your program? Start the toolbox with `--ascii` for plain border lines, or with `--plain` for simple numbered lists. Both are in [Start one job without the menu](#start-one-job-without-the-menu).

## I want to...

| I want to... | Go to |
| --- | --- |
| get to know a VM I have not seen before | [System overview](#system-overview) |
| give the VM a fixed address | [Network](#network) |
| rename the VM | [Network](#network) |
| reach the VM with SSH, or find out why that fails | [Remote sign-in (SSH)](#remote-sign-in-ssh) |
| get a desktop of the VM on my PC | [Remote desktop (VNC)](#remote-desktop-vnc) |
| find out why the VM cannot reach another computer | [Connection test](#connection-test) |
| see whether a port on another computer is open | [Connection test](#connection-test) |
| add an account for a colleague, or set a new password | [Users and passwords](#users-and-passwords) |
| find out what fills the disk | [Disk space](#disk-space) |
| use the space after making the disk bigger | [Disk space](#disk-space) |
| set my time zone | [Time and time zone](#time-and-time-zone) |
| install updates, or tools like curl and git | [Updates and software](#updates-and-software) |
| join the lab's Windows domain | [Windows domain](#windows-domain) |
| get at the files on the Windows file server | [Windows shared folder](#windows-shared-folder) |
| undo a change | [Toolbox > Put it back](#put-it-back) |
| start the toolbox with a short command | [Toolbox > The cyberlab command](#the-cyberlab-command) |
| send somebody what they need to help me | [Toolbox > Support bundle](#support-bundle) |

## System overview

One page about this computer: first what needs attention, then system and version, memory, disks, network, time, remote sign-in, people and updates. It only reads and changes nothing. Start here when you do not know a VM yet.

![System overview](images/overview.png)

What needs attention is at the top, the worst first: for example a disk that is almost full, a clock that is not synchronised, a service that failed, or a restart that is waiting. If the page is longer than the window, **Page Down** and **Page Up** scroll it.

## Network

Shows the name of this computer and every adapter with its address, its gateway (the way out of this network), its DNS servers (they turn names into addresses) and its MAC address. An adapter that the toolbox set up is marked.

![The Network page](images/network.png)

- **A** sets up an adapter. If the VM has more than one adapter, you choose one first. Then you choose one of:
  - **Fixed address**: you type the address with the size of its network, like `10.0.0.11/24`, then the gateway and the DNS servers. Type `none` where there is none. `/24` means 255.255.255.0, and `/16` means 255.255.0.0.
  - **Automatic**: the DHCP server of the network gives the address. You can still name your own DNS servers, which is useful before a domain join.
  - **Take the toolbox's settings for this adapter away again**: offered only for an adapter that the toolbox set up. The adapter then works the way the system had it before.
- **H** renames the computer. A name has letters, digits and hyphens, at most 63. The name changes at once.

When you type your own DNS servers, the toolbox also asks for the search domain: the domain that is added to short names, like `lab.local`.

**A change of an adapter that nobody confirms is taken back by itself.** A wrong address can cut your own connection. So the toolbox first shows what it is going to do and waits for your yes. After the change it asks **"Keep them?"** Without a yes within the time shown, the old settings come back by themselves. The time is 60 seconds, or 120 seconds when you are connected through that adapter.

![The question after a network change](images/network-keep.png)

Are you connected through the adapter you change? Then your connection ends when the address changes. Connect to the new address within the time shown, start the toolbox again, and it asks you there. If you cannot get in, do nothing: the old address comes back by itself.

- If another computer already answers at the address you typed, the toolbox tells you and asks before it goes on.
- Rename a VM before you join it to a Windows domain, not after: the domain would keep the old name. A member of a Windows domain can have a name of 15 characters at most.
- The toolbox sets up adapters only on systems that are set up like Ubuntu Server, where a tool called netplan holds the network settings. On other systems the page still shows everything, and **A** says that it cannot change the network there. On Kali, where a program called NetworkManager runs the network, **A** names that program's own menu: `sudo nmtui`.

## Remote access

Two pages for the question "why can nobody get into this VM?" Choose **3** in the main menu, then **1** for SSH (a command line over the network) or **2** for VNC (a desktop over the network). Each page checks everything this computer needs, and **F** repairs it in one go.

Both pages speak for this computer only. When everything is `[ OK ]` and you still get no connection, the cause is outside: the address, the network, or the settings of the lab platform. **W** shows whether your try arrives here at all.

### Remote sign-in (SSH)

The first line is the result. It is green only when the service answers, the firewall of this computer lets the port in and your account may sign in. A line marked `[FAIL]` stands in the way, and it ends with "F repairs this" or says what you have to do yourself.

![Remote sign-in (SSH)](images/ssh.png)

- **F** forces it on. It shows a numbered list of everything it will do and what cannot be put back, asks once, and does it. It can install and start the service, open the SSH port in the firewall, switch sign-in with a password on, take your account off a list that keeps it out, unlock it, let addresses in again that were held after wrong passwords, and repair your key files.
- **P** switches sign-in with a password on or off. Switching it off while you are connected over SSH is safe: without your yes within two minutes, the old setting comes back by itself.
- **T** tries your password: one real sign-in from this computer to itself. So you know whether name and password are right, apart from the network.
- **W** waits one minute and shows every connection that arrives, in plain words: signed in, wrong password, unknown account. Connect from the other computer while it waits.
- **R** restarts the SSH service. Open connections stay open.
- **U** puts back what this page changed. If SSH only worked because of those changes, it stops working for new connections. An SSH service that was installed, new keys of this computer, a password you set and addresses that were let in again stay.

![The question of F: what the toolbox will do](images/ssh-force.png)

Good to know:

- If one of the firewall's rules refuses the port, **F** names that rule before it opens the port, and **U** brings the rule back.
- While the settings file of the service has a mistake, **F** and **R** do not start or restart it. The page shows the line with the mistake.
- The page never opens a sign-in for `root`. Use your own account and `sudo`. If the settings of this computer already let `root` in, **P** and **F** say so before they switch passwords on.
- An account whose password is kept in a Windows domain shows as `[ ?? ]`: this computer cannot check it.
- The firewall is never switched off, and SSH never moves to another port.

### Remote desktop (VNC)

VNC shows a desktop with windows and a mouse pointer in a VNC program on your PC, for example TigerVNC Viewer or RealVNC Viewer. Ubuntu Server comes without a desktop and without a VNC server. **F** sets up both.

![Remote desktop (VNC)](images/vnc.png)

- **F** forces it on. It lists what it will do, with the size of the download, and asks once. It installs a small desktop (Xfce) and a VNC server (TigerVNC) when they are missing, asks you for a VNC password, starts the server for your account, opens its port in the firewall and makes it start with the computer.
- **S** stops your VNC server, or starts it. Stopping closes the programs that are open in the VNC desktop.
- **P** sets a new VNC password. A server that already runs may still ask for the old one: press **S** twice, stop and start.
- **W** waits up to 60 seconds and shows every connection that arrives.
- **R** reads everything again.
- **U** puts back what this page changed and stops the server that **F** started. Installed programs stay, and so does a VNC password that replaced an older one.

Connect your VNC program to the address the page shows, for example `10.0.0.11:5901`, and type the VNC password.

| When F is done | In the VNC program on your PC |
| --- | --- |
| ![VNC is on: the address to connect to](images/vnc-on.png) | ![The desktop you get over VNC](images/vnc-desktop.png) |

Good to know:

- The VNC password is a password of its own, not the one of your account. It has at least 6 characters, and VNC only uses the first 8.
- What you see is a desktop of its own, not the picture on the screen of the VM.
- VNC is not encrypted. That is fine in a closed lab network. Across a network you do not trust, send it through SSH: type `ssh -L 5901:localhost:5901 NAME@ADDRESS` on your PC, then connect the VNC program to `localhost:5901`. The page shows the line for your VM.
- Start the toolbox over SSH or on the console of the VM, not in a window inside the VNC desktop. Stopping the desktop would close that window, and the toolbox with it.
- If one of the firewall's rules refuses the port, **F** names that rule before it opens the port, and **U** brings the rule back.
- No VNC server is started without a password or for `root`.

**On CloudShare.** Both pages end with what CloudShare's help says to check in the settings of the VM: "Allow SSH" or "Allow VNC" must be on there. The toolbox cannot see or change those settings.

## Connection test

Answers "why can this computer not reach X?" It runs five checks in order (adapters, gateway, DNS servers, names, internet) and names the most likely cause. In a closed lab network, "no internet" is shown as normal, not as an error.

![Connection test](images/connection-test.png)

- **T** tests one computer. Type its name or address and, if you like, one port: 22 for SSH, 3389 for Remote Desktop, 445 for shared folders, and so on. You get: is the name found, which way leads there, does it answer a ping, and is the port open, refused or silent.
- **R** runs the five checks again.

The page only reads. To see whether the internet is reachable, it asks the public address `1.1.1.1` and the name `connectivity-check.ubuntu.com`.

## Users and passwords

A table of the accounts for people: administrator or not, password set or not, last sign-in, signed in now.

![Users and passwords](images/users.png)

- **A** adds a person: sign-in name, full name, password, administrator or not.
- **P** sets a new password for somebody. The old one stops working at once.
- **S** switches administrator rights on or off. On Ubuntu and its relatives that is membership of the group `sudo`: its members may run commands as administrator after typing their own password.
- **L** locks or unlocks an account. A locked account cannot sign in. Its files stay.
- **D** removes a person. A second question asks whether the home folder with all its files is deleted too. **N** keeps the folder, and the account is removed all the same. Deleted files cannot be brought back.

A sign-in name has small letters and digits, for example `anna`. A password needs at least 8 characters, and you type it twice.

The toolbox never changes `root`, the built-in account that may do everything. It never lets you lock or remove your own account or the last administrator, or take their administrator rights away. And it never gives rights to an account with an empty password.

A `?` in the table means that the toolbox could not read that on this computer. On Kali this is the case for the last sign-in.

## Disk space

How full each file system is, and the disks of this computer. Linux has no drive letters: every file system shows up as a folder. The one on `/` is the main one, what C: is on Windows.

![Disk space](images/disk.png)

- **B** shows the biggest folders: where the space went. It only reads and deletes nothing.
- **R** looks for a new disk size. Use it after you made the disk of the VM larger in the lab platform. Linux then sees the new size without a restart.
- **G** grows a file system into the new space: partition, volume and file system in one go. Only growing is offered, never shrinking.

**The disk is full?** Press **B** first. If the disk is simply too small, make it larger in the lab platform, then press **R**, then **G**.

Growing works while the computer runs, and nothing is deleted. The toolbox cannot put it back afterwards, so take a snapshot of the VM first if you can. The page says for each file system whether it can grow, and if not, why.

## Time and time zone

The time, the time zone and whether a time server keeps the clock right. This matters in a lab: a domain sign-in fails when the clocks differ by more than five minutes.

![Time and time zone](images/time.png)

- **Z** sets the time zone. Type a few letters, for example `syd`, and pick.
- **S** switches synchronising on. The key is shown only while it is off or would not start again after a restart.
- **N** uses your own time server, for example the domain controller of the lab. To take it away again, press **N** once more and leave the field empty.

**N** works with the time service that comes with Ubuntu. With another time service the toolbox says so and changes nothing.

On a VMware VM the page also says whether VMware Tools sets this clock too.

## Updates and software

How many updates wait, how many of them are security updates, and whether a restart is waiting.

![Updates and software](images/updates.png)

- **U** installs all updates. It can take several minutes, and you see the output while it runs. It never moves the system to a new release.
- **C** reads the list of updates again.
- **T** installs the usual tools that are missing: curl, wget, git, vim, nano, htop, zip, unzip, jq, dig and nslookup, traceroute, tcpdump, tree, tmux, rsync and a few more. The page lists what is missing first.
- **R** restarts the computer. Everybody who is connected is cut off, and the VM is back in about a minute.

Updates and tools come from the package servers of the system. So the VM needs a way to the internet, or to a package server in your network. [Connection test](#connection-test) shows whether the internet is reachable.

If the connection drops while updates are being installed, the installation still runs to its end on the VM. Sign in again and look at this page.

## Windows domain, shared folder

Two pages for a lab with Windows servers. Choose **9** in the main menu, then **1** or **2**.

### Windows domain

Is this computer a member of a Windows domain (Active Directory), and if not, what does a join need? The page checks DNS, the domain controller and the clocks.

![The Windows domain page before a join](images/domain.png)

To join the lab's domain:

1. Open **Network**, press **A**, choose your adapter and **Automatic** (or **Fixed address**). Give the domain controller as DNS server and the domain as search domain, for example `10.0.0.10` and `lab.local`.
2. Open **Time and time zone**. The clock must be synchronised. **N** lets you use the domain controller as time server.
3. Open **Windows domain, shared folder > Windows domain** and press **J**. Type the name of the domain, like `lab.local`. Then type a domain account that may add computers, like `Administrator`, and its password. Missing programs are installed first, after a question that says how big they are.
4. Read the summary and press **Y**.
5. Should people of the domain sign in over SSH with their password? Then sign-in with a password must be switched on: **P** on [Remote sign-in (SSH)](#remote-sign-in-ssh).

One more key helps before or after a join:

- **F** uses the address that answers. It is shown only when the domain controller has several addresses and this computer cannot reach all of them.

Once the computer is a member:

- **P** sets who of the domain may sign in here: everybody, one group, or nobody.
- **A** gives administrator rights (sudo) to one group of the domain, like Domain Admins. They type their own password for sudo. The same key takes it away again.
- **T** looks up a domain account: does this computer know it, and which groups is it in.
- **L** leaves the domain. You are asked whether the computer account in the domain is deleted too.

People of the domain sign in with their name and the domain, for example `anna@lab.local`. Over SSH the address of the VM comes after that: `ssh anna@lab.local@10.0.0.11`. Their home folder is made at the first sign-in. The accounts of this computer keep working as before.

A join cannot be undone with Put it back. **L** is the way back.

### Windows shared folder

Connects a folder that a Windows server shares (`\\server\share`, like the S: drive of the lab) as a folder on this computer, by default below `/mnt`.

![The Windows shared folder page with one folder connected](images/shared-folder.png)

- **C** connects. You type the server and the share (or paste the whole `\\server\share`), a Windows account (`LAB\anna` or `anna@lab.local`) with its password, and the folder where it shows up. Then you say whether this computer may change files or only read them.
- **D** disconnects. The files on the server stay as they are.

Do you only want to copy things from there? Answer **N** at "May this computer change files there?"

The password is not stored, so a connection lasts until the computer restarts. After a restart: **C** again.

## Toolbox

| Line | What it does |
| --- | --- |
| Put it back | Shows the changes the toolbox made, newest first, and undoes the one you choose |
| The cyberlab command | Installs the toolbox on this computer, so that `sudo cyberlab` starts it from anywhere |
| What the toolbox did (the log) | The last lines of the log, newest first: every change the toolbox made, with date and time |
| About | Version, where the log and the saved copies are, other ways to start the toolbox |
| Support bundle | One file with the state of this computer, to send when you need help |

The log is the file `/var/log/cyberlab-toolbox.log`. The saved copies are in `/var/lib/cyberlab-toolbox`.

### Put it back

The changes the toolbox made, newest first. Choose one and confirm, and it is undone: the files it changed get their old content again. Anything else that was changed in those files since then is lost too.

![Put it back: the list of changes](images/put-it-back.png)

Not every change is in this list. [Changing your mind](#changing-your-mind-put-things-back) says which ones are not.

### The cyberlab command

**I** installs the toolbox on this computer. After that, anybody who may use `sudo` starts it from any folder with `sudo cyberlab`. **R** removes the command again. The log and the saved copies stay.

Do you have a newer `cyberlab-toolbox.sh`? Start that file and press **I** here: it replaces the installed one.

### Support bundle

One file with the state of this computer as text (system, network, services, the last errors), to send to a colleague or to support.

![Support bundle](images/support-bundle.png)

- **M** makes a bundle.
- **G** puts a copy into your home folder and shows the line that fetches it to your Windows PC.
- **D** deletes all bundles, the newest one and the copies in your home folder too.

Do you need help with a VM? Press **M**, then **G**, and send the file.

The toolbox does not collect passwords, keys, shell histories (the commands people typed) or the content of home folders. The page lists exactly what goes in. If a bundle leaves your company, look through it first: it holds the names of this computer, its accounts and its addresses, and a program may have written a secret into an error message.

The line that **G** shows is an `scp` command for PowerShell on your PC: it copies the file from the VM to the folder you are in. Type it as one line. The dot at its end belongs to it. It signs in to the VM the way SSH does. If it is refused or nothing answers, see [Remote sign-in (SSH)](#remote-sign-in-ssh).

The bundle is a packed folder. On Windows, 7-Zip opens it, or `tar -xf` and the name of the file in PowerShell.

## Changing your mind: put things back

Before the toolbox changes a settings file it keeps a copy. **Toolbox > Put it back** lists those changes, newest first, and puts the one you choose back. Examples are a network change you kept, a new computer name, the time zone and your own time server.

Some things cannot be put back that way: an installed program or update, a new, removed or locked account, administrator rights of an account, a password, synchronising that was switched on, a disk that was grown, a domain join, a connected shared folder. For most of these the question says so, and names the way back if there is one. For example, **D** removes an account you added, **L** leaves a domain again, and **D** disconnects a shared folder.

A network change has its own safety net. Without a yes to "Keep them?", the old settings come back by themselves. See [Network](#network).

Everything the toolbox did is written down: **Toolbox > What the toolbox did (the log)**.

## Start one job without the menu

`--run` opens one job directly. When you leave it, the toolbox ends:

```bash
sudo bash cyberlab-toolbox.sh --run overview
sudo bash cyberlab-toolbox.sh --run network
```

| Menu | Names for `--run` |
| --- | --- |
| System overview | `overview` |
| Network | `network` |
| Remote access | `ssh`, `vnc` |
| Connection test | `nettest` |
| Users and passwords | `users` |
| Disk space | `disk` |
| Time and time zone | `time` |
| Updates and software | `updates` |
| Windows domain, shared folder | `domain`, `share` |
| Toolbox | `putback`, `command`, `log`, `about`, `bundle` |

| Option | What it does |
| --- | --- |
| `--plain` | The same toolbox as numbered lists, without the coloured screen. For a console that shows the screen badly. You type each answer and press Enter. In a menu or on a page, Enter alone goes back |
| `--ascii` | The coloured screen with border lines made of plain characters like `+` and `-`. For a program in which the lines look wrong |
| `--list` | Shows the jobs and their short names |
| `--run NAME` | Opens one job directly, for example `--run network` |
| `--version` | Shows the version |

With the installed command it is shorter: `sudo cyberlab --run overview`.

## Where it was tested

**Which Linux.**

- **Ubuntu Server 24.04**: tested in full.
- **Kali 2026.3**: every page was tried, also what needs a network. Done there for real: a connection test to another computer, connecting and disconnecting a shared folder of a Windows server, reading the list of updates and installing the usual tools, renaming the computer, every job of Users and passwords, the time zone and your own time server, SSH and VNC with **F** and back again, the `cyberlab` command, a support bundle and Put it back. Not tried: installing all waiting updates.
  - Two things are not right on Kali in version 1.1.0, and the next version repairs both. Joining a Windows domain stops with "A program the join needs could not be installed". And **Updates and software** says "None of them is a security update", although Kali does not mark its security updates.
- **Other systems of the Debian family** (other Ubuntu versions, Debian): the same menu, but none of it was tried there. Network settings can only be changed where the system is set up like Ubuntu Server. Read each question before you say yes.
- **Other Linux families** (Red Hat, Rocky, SUSE and others): the pages that only show things should work. A job that cannot be done there says so and changes nothing.

On every system but Ubuntu 24.04 the toolbox says so before it shows the main menu.

**Which screen.** The toolbox was seen running in:

- the VM's own console screen (a VMware console), where it draws its frames with plain characters by itself
- SSH from a Windows console window, with Windows' own `ssh`
- SSH from Linux, also inside tmux, a program that keeps a session alive when the connection drops
- a terminal window on a Linux desktop (Kali's)

| In a terminal on Kali's desktop | On the console screen of the VM |
| --- | --- |
| ![The toolbox in a terminal on a desktop](images/desktop-terminal.png) | ![The toolbox on the console screen of the VM](images/console.png) |

It was not seen in Windows Terminal, in PuTTY, or in the SSH window that a lab platform offers in the browser. It was not tried on a VM in CloudShare yet. If the screen looks wrong in your program, start the toolbox with `--ascii` or `--plain`.

## If something goes wrong

- **"Window too small."** Make the window larger. The toolbox needs at least 60 columns and 14 lines, and it draws again by itself.
- **The frames or the colours look wrong.** Start the toolbox with `--ascii` or `--plain`. See [Start one job without the menu](#start-one-job-without-the-menu).
- **A table is cut off on the right.** Make the window wider. The pages are made for 80 columns or more.
- **A key seems to be ignored.** Keys pressed before a question is on the screen are thrown away on purpose. Press the key again.
- **"The CyberLAB toolbox needs administrator rights."** Started without `sudo`, the toolbox starts itself again with `sudo`, and that may ask for your password. If it cannot do that, it shows the line to type: `sudo bash cyberlab-toolbox.sh`.
- **My connection ended after a network change.** Connect to the new address within the time shown, start the toolbox again and answer its question. If you cannot get in, wait: the old address comes back by itself.
- **The connection dropped while updates were being installed.** The installation still runs to its end on the VM. Sign in again and look at [Updates and software](#updates-and-software).
- **"Not on this system yet."** The toolbox makes changes of this kind on Ubuntu and Debian systems only. Nothing was changed.
- **Updates or programs cannot be installed.** The VM needs a way to the internet, or to a package server in your network. [Connection test](#connection-test) shows whether the internet is reachable.
- **A domain join fails.** The message says why. The usual reasons: the DNS server of the VM is not a DNS server of the domain, the clocks differ by more than five minutes, or the account may not add computers.
- **SSH or `scp` to the VM is refused, or nothing answers.** Open the console of the VM, start the toolbox there and look at [Remote sign-in (SSH)](#remote-sign-in-ssh).
- **The toolbox says that it "stopped because of an internal error".** What it did until then is in its log, the file `/var/log/cyberlab-toolbox.log`. Start the toolbox again and look at the page you were on.
- **An error you do not understand.** The message says what happened and often what you can do. The details are in the log: **Toolbox > What the toolbox did (the log)**. Passwords you type are never written to it.
- **Still stuck?** Make a [support bundle](#support-bundle) and send it to a colleague or to support.
