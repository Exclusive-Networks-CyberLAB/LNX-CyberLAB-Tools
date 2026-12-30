# CyberLAB Toolbox for Linux: the guide

How to use every part of the toolbox, one menu item at a time. The short version is in the [README](../README.md).

- [Start it](#start-it)
- [Find your way around](#find-your-way-around)
- [I want to...](#i-want-to)
- The menu: [System overview](#system-overview) | [Network and firewall](#network-and-firewall) | [Remote access](#remote-access) | [Services and logs](#services-and-logs) | [Users and passwords](#users-and-passwords) | [Disk space](#disk-space) | [Time and time zone](#time-and-time-zone) | [Updates and software](#updates-and-software) | [Windows domain, shared folder](#windows-domain-shared-folder) | [Toolbox](#toolbox)
- [Changing your mind: put things back](#changing-your-mind-put-things-back)
- [Start one job without the menu](#start-one-job-without-the-menu)
- [Where it was tested](#where-it-was-tested)
- [If something goes wrong](#if-something-goes-wrong)
- A guide of its own: [Sample files for demos](SAMPLE-FILES.md)

## Start it

The toolbox is one file, `cyberlab-toolbox.sh`. You start it on a Linux lab VM and get a menu, like the CyberLAB Toolbox on Windows. It was tested in full on Ubuntu 24.04 and 26.04; [Where it was tested](#where-it-was-tested) says what to expect on other systems. You need an account that may use `sudo`, the Linux way to run a program as administrator.

Open a terminal on the VM and paste this line, the same one on every Linux. It downloads the newest version from GitHub into the folder you are in and starts it. `sudo` may ask for your password once:

```bash
U=https://raw.githubusercontent.com/Exclusive-Networks-CyberLAB/LNX-CyberLAB-Tools/main/cyberlab-toolbox.sh; if command -v curl >/dev/null; then curl -fsSLO $U; else wget -nv -O cyberlab-toolbox.sh $U; fi && sudo bash cyberlab-toolbox.sh
```

The file stays in that folder. To start it again, `sudo bash cyberlab-toolbox.sh` is enough.

**Security software blocks this line or reports it?** It can look malicious, because malware also downloads a script and runs it in one go. Then do it in two steps: download the file, then start it. For the download, use the first line below, or open [cyberlab-toolbox.sh](https://github.com/Exclusive-Networks-CyberLAB/LNX-CyberLAB-Tools/blob/main/cyberlab-toolbox.sh) in the browser and click **Download raw file**. The second line starts it, in the folder where the file is:

```bash
U=https://raw.githubusercontent.com/Exclusive-Networks-CyberLAB/LNX-CyberLAB-Tools/main/cyberlab-toolbox.sh; if command -v curl >/dev/null; then curl -fsSLO $U; else wget -nv -O cyberlab-toolbox.sh $U; fi
sudo bash cyberlab-toolbox.sh
```

**Keep it on the VM.** In the toolbox choose **Toolbox > The cyberlab command** and press **I**. From then on it starts from any folder with:

```bash
sudo cyberlab
```

The toolbox needs only bash 4.2 or newer, which nearly every Linux has. Where a job needs an extra program, for example for a domain join, it says which and how big, and asks before installing.

Always start it from the file or with the installed command, as shown here. A network change is refused when the toolbox was not started from a file, because its safety net needs the file.

## Find your way around

![The main menu](images/main-menu.png)

The left side is the menu. The box on the right says what the highlighted item does. The second line of the screen shows the name of this computer, its system and its address. You can look around safely: nothing is changed without a question first, and the question says what will be done.

Where this guide says Red Hat, it means Rocky Linux as well.

The number in front of an item opens it straight away. This is the main menu:

- **1** System overview
- **2** Network and firewall, a small menu: **1** Network, **2** Connection test, **3** A name is not found, **4** Who can reach this program?, **5** Is the data arriving?
- **3** Remote access, a small menu: **1** Remote sign-in (SSH), **2** Remote desktop (RDP), **3** Remote desktop (VNC), **4** Address on the sign-in screen
- **4** Services and logs, a small menu: **1** Services, **2** What happened on this VM, **3** Send the logs to a SIEM, **4** Last check before the demo, **5** Sample files for demos
- **5** Users and passwords
- **6** Disk space
- **7** Time and time zone
- **8** Updates and software
- **9** Windows domain, shared folder, a small menu: **1** Windows domain, **2** Windows shared folder, **3** Sample files for demos
- **0** Toolbox, a small menu: **1** Put it back, **2** The cyberlab command, **3** What the toolbox did (the log), **4** About, **5** Support bundle, **6** Look for a newer version
- **Q** Leave the toolbox

| Key | What it does |
| --- | --- |
| Up / Down | Move the highlight in a menu, or scroll a page (Page Up, Page Down, Home and End work too) |
| Left / Right | On a page: choose an action in the bottom line. In a question: choose Yes or No. In a menu, Right opens the highlighted item |
| Enter | Do what is highlighted: open the item, start the action, give the answer. Enter also closes a message |
| Tab | Go to the next action of a page, or change between Yes and No |
| 0 to 9 | Open the item with that number straight away |
| A letter | On a page: start the action with that letter straight away |
| Y / N | Answer a yes/no question straight away |
| Esc or Left | Go back, or close a message. On a page, Left goes back when the first action is highlighted. Esc also gives up a question, a list or a value you are typing, and nothing is changed then |
| Backspace | Go back, in menus and on pages |
| Q | In a small menu: one step back. In the main menu: leave the toolbox |
| F1 or ? | Show the keys that work where you are. In a menu it also shows the whole text about the highlighted item |

On a page, the bottom line lists what you can do there, for example "A set up an adapter". One of these actions is highlighted: **Left** and **Right** choose another one, **Enter** starts it. Or press its letter. In the main menu, Esc asks whether you want to leave the toolbox, and Q leaves at once. While you are typing, **?** is a character like any other: use **F1** there.

Pages use the same marks everywhere:

| Mark | Meaning |
| --- | --- |
| `[ OK ]` | Fine |
| `[INFO]` | Good to know |
| `[WARN]` | Look at this |
| `[FAIL]` | This stands in the way |
| `[ ?? ]` | The toolbox could not find out |

**Typing a value.** A suggested value may already stand in the field, highlighted: **Enter** takes it, and what you type replaces it. To change only a part of it, first move the cursor there with **Left**, **Right**, **Home** or **End**. **Backspace** and **Delete** remove a character, and **Ctrl+U** empties the field. If a value cannot be used, the reason appears below it and your text stays, so you can correct it. On most pages your text also stands in the field at the next try, for example after a No. A password shows as stars while you type. It is never written to the log. The toolbox keeps none, with two exceptions: the VNC password, scrambled in a file of your own account, and the password of a shared folder that [comes back after a restart](#windows-shared-folder), in a file that only root can read.

**Lists you can search.** In a long list, for example the time zones, type one or more words, such as `new york`: only the lines with all of them stay. Choose one with **Up** and **Down**, then press **Enter** or **Right**. **Esc** or **Left** clears what you typed, and with nothing typed it gives up the list. In a list of ports with a line for another port, just type the number and press **Enter**, whether the list has it or not.

**Short lists, and lists with ticks.** In a short list every line has a number: press it, or use the arrow keys and **Enter**. In a list with ticks, **Space** or **Right** ticks a line or takes the tick away again, **Left** takes it away, and **Enter** takes all ticked lines. **Esc** gives up the list.

**Questions.** A question ends with two buttons, Yes and No. **Left** and **Right** choose one, **Enter** takes it. **Y** and **N** answer straight away, **Esc** gives up. No is highlighted first when a yes deletes something, cuts people off, takes rights away or goes against a warning. A long text scrolls with **Up** and **Down**, or with **Space** page by page. **Enter** says yes only when the whole question has been on the screen for about a second, and so does **Y** where No is highlighted first. Keys pressed before a question is there, a key held down and pasted text are thrown away. So nothing answers a question that you have not read yet. If a key seems to be ignored, wait a second and press it again.

**The window.** You can make the window bigger or smaller at any time. If it is too small, the toolbox says so: make the window larger and it draws again. It needs at least 60 columns and 14 lines. Do the frames look wrong in your program? Start the toolbox with `--ascii` for plain border lines, or with `--plain` for simple numbered lists. Both are in [Start one job without the menu](#start-one-job-without-the-menu).

## I want to...

| I want to... | Go to |
| --- | --- |
| get to know a VM I have not seen before | [System overview](#system-overview) |
| give the VM a fixed address | [Network](#network) |
| rename the VM | [Network](#network) |
| reach the VM with SSH, or find out why that fails | [Remote sign-in (SSH)](#remote-sign-in-ssh) |
| get a desktop of the VM in CloudShare, or on my PC | [Remote desktop (RDP)](#remote-desktop-rdp) |
| get a desktop with a VNC program of my own | [Remote desktop (VNC)](#remote-desktop-vnc) |
| open a port in CloudShare without shutting all the others | [CloudShare: the list of allowed ports](#cloudshare-the-list-of-allowed-ports) |
| see the address of the VM on its screen, without signing in | [Address on the sign-in screen](#address-on-the-sign-in-screen) |
| find out why the VM cannot reach another computer | [Connection test](#connection-test) |
| see whether a port on another computer is open | [Connection test](#connection-test) |
| find out why a name is not found, or leads to the wrong address | [A name is not found](#a-name-is-not-found) |
| find out why nobody can open a program or web page on this VM, or open its port | [Who can reach this program?](#who-can-reach-this-program) |
| find out what already uses a port ("address already in use") | [Who can reach this program?](#who-can-reach-this-program) |
| find out why logs or other data do not arrive | [Is the data arriving?](#is-the-data-arriving) |
| find out why a service does not run, and start it | [Services](#services) |
| see who signed in, and what was changed on the VM | [What happened on this VM](#what-happened-on-this-vm) |
| send the logs of the VM to a SIEM | [Send the logs to a SIEM](#send-the-logs-to-a-siem) |
| be sure that nothing gets in the way of a demo | [Last check before the demo](#last-check-before-the-demo) |
| have files with personal data for a DLP demo | [Sample files for demos](#sample-files-for-demos), with [a guide of its own](SAMPLE-FILES.md) |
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
| get the newest version of the toolbox | [Toolbox > Look for a newer version](#look-for-a-newer-version) |

## System overview

One page about this computer: first what needs attention, then system and version, memory, disks, network, time, remote sign-in, people and updates. It only reads and changes nothing. Start here when you do not know a VM yet.

![System overview](images/overview.png)

What needs attention is at the top, the worst first: for example a disk that is almost full, a clock that is not synchronised, a service that does not run as it should, or a restart that is waiting. If the page is longer than the window, **Page Down** and **Page Up** scroll it.

## Network and firewall

Everything between this VM and the other computers. Choose **2** in the main menu, then the number of the page.

### Network

Shows the name of this computer and every adapter with its address, its gateway (the way out of this network), its DNS servers (they turn names into addresses) and its MAC address. An adapter that the toolbox set up is marked.

![The Network page](images/network.png)

- **A** sets up an adapter. If the VM has more than one adapter, you choose one first. Then you choose one of:
  - **Fixed address**: you type the address with the size of its network, like `10.0.0.11/24`, then the gateway and the DNS servers. Where there is none, the field has to be empty: **Ctrl+U** empties it (with `--plain`, type `none`). `/24` means 255.255.255.0, and `/16` means 255.255.0.0.
  - **Automatic**: the DHCP server of the network gives the address. You can still name your own DNS servers.
  - **Take the toolbox's settings for this adapter away again**: offered only for an adapter that the toolbox set up. The adapter then works the way the system had it before.
- **H** renames the computer. A name has letters, digits and hyphens, at most 63. The name changes at once.

When you type your own DNS servers, the toolbox also asks for the search domain: the domain that is added to short names, like `lab.local`. A domain that ends in `.local` has to be typed there: without it Ubuntu does not ask the DNS servers for its names.

**A change of an adapter that nobody confirms is taken back by itself.** A wrong address can cut your own connection. So the toolbox first shows what it is going to do and waits for your yes. After the change it asks **"Keep them?"** Without a yes within the time shown, the old settings come back by themselves. The time is 60 seconds, or 120 seconds when you are connected over SSH through that adapter.

![The question after a network change](images/network-keep.png)

Are you connected through the adapter you change? Then your connection ends when the address changes. Connect to the new address within the time shown, start the toolbox again, and it asks you there. If you cannot get in, do nothing: the old address comes back by itself.

- If another computer already answers at the address you typed, the toolbox tells you and asks before it goes on.
- Rename a VM before you join it to a Windows domain, not after: the domain would keep the old name. A member of a Windows domain can have a name of 15 characters at most.
- **A** works on Ubuntu (Server and Desktop), Kali, Red Hat Enterprise Linux and Rocky Linux 9 and 10, and wherever netplan or NetworkManager runs the network. On a system that sets up its network in another way, the page still shows everything, and **A** says that it cannot change the network there.

### Connection test

Answers "why can this computer not reach X?" It runs five checks in order (adapters, gateway, DNS servers, names, internet) and names the most likely cause. In a closed lab network, "no internet" is shown as normal, not as an error.

![Connection test](images/connection-test.png)

- **T** tests one computer. Type its name or address, then choose a port from the list, for example 22 for SSH, or no port at all. A port that is not in the list: type its number there and press **Enter**. You get: is the name found, which way leads there, does it answer a ping, and is the port open, refused or silent. **T** on that page starts the next test.
- **R** runs the five checks again.

The page only reads. To see whether the internet is reachable, it asks the public address `1.1.1.1` and the name `connectivity-check.ubuntu.com`.

### A name is not found

Answers "why does this computer not find `dc01.lab.local`, or why does it get the wrong address?" The page opens with the name of this computer itself. **N** asks for the name or the address you are looking for.

The first line names the reason and, where there is one, the repair. Below it stands who says what: what the programs on this computer really get, and what each of its DNS servers says when it is asked by itself. (A DNS server turns names into addresses.)

- **N** looks for another name or address. A short name like `dc01` works too: the DNS servers are then asked for the full name.
- **F** repairs what this page can repair. It is there when an old line in the hosts file (this computer's own list of names) or an old answer is in the way, or when Ubuntu has moved to a DNS server that does not know the name. It asks first, puts a `#` in front of an old line, starts the name service of Ubuntu again and looks the name up once more. On Kali and Red Hat it only changes the hosts file.
- **R** asks again.
- **P** asks the public DNS server `1.1.1.1` once, after your yes. It is offered for names that can be known on the internet.
- **D** installs the small program `dig` when it is missing. Without it the DNS servers cannot be asked one by one.
- **U** brings the hosts file back as it was before **F**. What somebody changed in that file since then is lost.

Good to know:

- **Names that end in `.local`:** Ubuntu does not ask a DNS server for them unless their domain is typed as search domain. The page names the values: go to [Network](#network), press **A**, type the DNS server again, then the domain, like `lab.local`.
- **DNS servers that disagree:** Ubuntu stays with one DNS server until that one fails, and Kali and Red Hat take the first one that answers. So all DNS servers of a computer must know the same names. The page says which one to take out. It never changes DNS servers itself.
- **The name of this computer:** when no DNS server knows it, the page shows the command that makes the entry. It is run on the domain controller.
- **F** never offers the lines for `localhost` and for this computer itself. A line that the toolbox's [Windows domain](#windows-domain) page wrote is left to [Put it back](#put-it-back).
- While the name service starts again, no program on this computer can look up a name. That takes a moment and cannot be put back.
- On some VMs the program that set them up (cloud-init) writes the hosts file again at every start. The page says so when that is the case here.

### Who can reach this program?

Answers "my program runs, so why can nobody open it?" The page lists every program that waits for connections: its port, TCP or UDP, the program, service or container behind it, and for whom it listens. The first line says how many programs wait for other computers and what the firewall of this computer does with them.

![Who can reach this program?](images/ports.png)

- **P** picks a port: choose it in the list, or type its number there, also when the list does not have it. The page of that port starts with what stands in the way on this computer: nothing waits there, the program listens only for this computer itself, or the firewall. If a web page answers at the port, you also get the address for a browser.
- **F** opens the picked port in the firewall. Choose your lab network (suggested) or everybody. The question shows the rule before anything happens.
- **C** closes a port again that this page opened.
- **K** helps with the message "address already in use": choose the port from the list, or type another one, and the page names the program that holds it.
- **U** puts back everything this page changed.
- **R** reads everything again.

Good to know:

- "Nothing on this computer stands in the way" is not a promise. Whether the network or the lab platform lets a connection through cannot be seen from inside the VM. On CloudShare, look at its [list of allowed ports](#cloudshare-the-list-of-allowed-ports) first.
- **Open for the lab network only** lets in senders of that one network, over IPv4. Somebody who comes in through the external address of the lab platform may arrive with another address. If that person cannot get in, open the port for everybody. The rule keeps the network you chose, also when the VM moves to another one.
- **A program that listens only for this computer itself** is not blocked by the firewall. Its own settings decide that. The page shows an `ssh` line that brings a TCP port to another computer without changing anything here.
- **Ports of containers** (Docker, and Podman when root runs it) go past this firewall. The page says so and leaves them alone.
- "Could not be judged" means just that: another firewall program is on, or the program is reached over IPv6 only. The page then does not guess.
- Closing a port stops new connections. One that is already open runs on until it ends. If the firewall does not take the rule out, the page says so and shows the command that does it by hand.
- The ports of SSH and VNC are opened and closed on their own pages. (On Ubuntu, Debian and Kali with the firewall firewalld instead of ufw, the port of VNC can be opened here, too.) The port of RDP can be opened here as well, for example for the lab network only. The page that opened it also closes it. This page never switches the firewall on or off. If an older rule refuses or limits the port, **F** names it before it opens the port. The new rule goes above it, or takes its place when the older rule is for exactly this port, this kind (TCP or UDP) and these senders. **C** and **U** bring back a rule that had to give way.
- Red Hat has another firewall program, firewalld. An Ubuntu, Debian or Kali can have it, too. There a rule that refuses always comes first. So **F** opens nothing against such a rule: it names the rule, and you decide.

### Is the data arriving?

For the question "the other computer sends its logs to this VM, but nothing shows up". Choose **2** in the main menu, then **5**. First you pick the port: 514 or 6514 (the usual ports for logs), one of the ports on which this computer waits for others, or any other port: type its number in the list.

The page then shows which program listens on the port and what this computer's own firewall would do. Press **W** and let the other computer send something. The first line gives the result:

| What you read | What to do |
| --- | --- |
| It arrives, and a program listens for it | Nothing on the way. If the data is still missing, look at the log of that program |
| The firewall of this computer blocks it | **F** lets the sender in |
| No program listens for it, or only for TCP instead of UDP | Start the program (Services and logs > Services), or change the setting it names |
| Linux drops it, because there is no way back | Set the gateway in Network and firewall > Network |
| Nothing came in | Look at the sender, and at the network between the two. On CloudShare, look at its [list of allowed ports](#cloudshare-the-list-of-allowed-ports) first |

![Is the data arriving?](images/watch.png)

- **W** watches the port for 60 seconds and counts what comes in, by UDP and TCP. Any key stops it.
- **F** lets senders that were seen through the firewall. It appears only when the firewall program (ufw, on Red Hat firewalld) is on and refuses one of them. Are there several? Then tick them in the list with **Space** and press **Enter**. One question names every address before anything changes. Each sender gets one rule, for this port and this kind (UDP or TCP) only.
- **P** takes another port.
- **U** takes the firewall rules of this page for this port away again. A rule that had to give way comes back. A connection that is open already goes on until it ends.

Good to know:

- A minute in which nothing comes in proves nothing: many senders send only when something happens. **W** watches again.
- The page sees that a program listens. It cannot see whether the program can use the data.
- It shows addresses, ports and numbers, never the content of the data.
- It uses the program tcpdump. A security product on the VM may report that; the page says so before the first watch. If tcpdump is missing, **W** offers to install it. It stays installed afterwards.
- The sender's address of a UDP packet can be faked. Let in only senders you know.
- The port of a container goes past the firewall program, so the page does not blame the firewall there and **F** is not offered. Senders over IPv6, and firewall rules that somebody made in another way, are named but not judged.

## Remote access

Getting onto this VM from another computer. Choose **3** in the main menu, then:

- **1** for SSH: a command line over the network
- **2** for RDP: a desktop over the network, in CloudShare or from a Windows PC
- **3** for VNC: a desktop over the network, for a VNC program of your own
- **4** for the address on the sign-in screen

The first three answer the question "why can nobody get into this VM?": each checks everything this computer needs, and **F** repairs it in one go.

They speak for this computer only. When everything is `[ OK ]` and you still get no connection, the cause is outside: the address, the network, or the settings of the lab platform. **W** shows whether your try arrives here at all.

### CloudShare: the list of allowed ports

CloudShare has a list of allowed ports for each network adapter of a VM. The toolbox cannot see it, and nothing inside the VM shows it. You find it in CloudShare under **Edit Networks** > the adapter > **Advanced Mode** > **More Details**, in the fields **Allowed TCP Ports** and **Allowed UDP Ports**.

- **The list is empty (allow all):** it shuts nothing, and you do not have to enter anything, not even port 445 for shared folders between VMs in the same network.
- **One port is in the list**, for example 445: from then on, connections from outside get in **only** on the ports in the list. SSH and RDP stop too, until their ports are in it.

So leave the list empty, or enter every port that this VM needs, with commas, for example `22, 3389`. Then press **Save Changes**. Can the internet reach the VM (**Inbound Access: Public IP**)? Then CloudShare's help recommends the second: only the ports you need. The usual ones:

| Port | What for |
| --- | --- |
| 3389 | RDP, the remote desktop, to a Linux or a Windows VM |
| 22 | SSH |
| 5901 | VNC, with a VNC program of your own |
| 445 | Folders that this VM shares with your other VMs |
| 443, 80 | Web pages |

From the internet, a port also has to be one that CloudShare opens in your region, whatever this list says. CloudShare's help page "Inbound Access with Port Filtering" has these ports for each region. When the port you need is not among them, use another port or ask CloudShare's support. Port 445 is not open in any region, so a shared folder of a VM cannot be opened from your own PC over the internet, unless CloudShare's support opens it.

A connection worked before, and stopped after somebody opened another port in CloudShare? This list is the reason: add the port of that connection, or empty the list.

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
- On Red Hat, a rule of the firewall that refuses the port always comes first. **F** leaves it alone, and the page shows the command that takes it away.
- While the settings file of the service has a mistake, **F** and **R** do not start or restart it. The page shows the line with the mistake.
- The page never opens a sign-in for `root`. Use your own account and `sudo`. If the settings of this computer already let `root` in, **P** and **F** say so before they switch passwords on.
- An account whose password is kept in a Windows domain shows as `[ ?? ]`: this computer cannot check it.
- The firewall is never switched off, and SSH never moves to another port.
- In CloudShare, "Allow SSH" must be on in the settings of the VM. The end of the page lists what has to fit there.

### Remote desktop (RDP)

RDP is the remote desktop that Windows uses. It is also the way to a desktop in CloudShare: choose RDP as the connection type of the Linux VM. Everybody who signs in gets a desktop of their own, with the name and the password of their Linux account. **F** sets it up.

![Remote desktop (RDP)](images/rdp.png)

- **F** forces it on. It lists what it will do, with the size of the download, and asks once. It installs the RDP service (xrdp) and a small desktop (Xfce, on Red Hat and Rocky Linux IceWM) when they are missing, starts the service, opens its port 3389 in the firewall of this computer and makes it start with the computer. Has your account no password? Then **F** asks you for one. A new VM often has no list of packages yet: then **F** offers to read it first, and goes on from there.
- **T** tries your password: one real sign-in from this computer to itself, up to the desktop. So you know whether name and password are right, apart from the network. The desktop that opens for the test is closed again.
- **W** waits one minute and shows every connection that arrives, in plain words: it speaks RDP, signed in, wrong password. Connect from CloudShare or from the other computer while it waits.
- **R** restarts the RDP service. RDP desktops that are open are closed for that, and work in them that is not saved is lost. The question names whose they are.
- **U** puts back what this page changed. A service that **F** switched on is switched off again. RDP desktops that are open can be closed for that: then the question says so. Installed programs stay, and so does a new password.

| When F is done | The desktop you get over RDP |
| --- | --- |
| ![RDP is on: the address to connect to](images/rdp-on.png) | ![The desktop you get over RDP](images/rdp-desktop.png) |

**In CloudShare**, these settings have to fit. The end of the page lists them with the values of this VM:

- In the settings of the VM, "Allow RDP" is on. Then choose **RDP** as the connection type.
- The user name and the password that CloudShare has for the VM are the ones of the Linux account (**Edit environment > Edit users & access**). If you change the password on the VM, change it there, too.
- Under **Edit Networks** > the adapter > **More Details**, "Internal IP" is the address that the VM really has, and "Inbound Access" is not "No Access".
- If any port is entered in the [list of allowed ports](#cloudshare-the-list-of-allowed-ports), 3389 is in it too.

No desktop comes up in CloudShare? Press **W** on the console of the VM and connect once more. Then you see whether the connection gets as far as the VM, and what happens to it. (RDP from CloudShare's viewer was not tried from beginning to end yet.)

**From a Windows PC or another VM**, start Remote Desktop Connection and type the address that the page shows. It asks about the certificate, because the VM made it itself. That is normal here: go on with **Yes**.

A window **Login to ...** asks for the user name and the password when your program has not sent them along. Type the ones of the Linux account, and leave **Session** at **Xorg**.

Good to know:

- What you see is a desktop of its own, not the picture on the screen of the VM.
- The desktop stays open when you close the RDP window. The next sign-in comes back to it. To end it, log out inside it.
- Start the toolbox on the console of the VM or over SSH, not in a window inside the RDP desktop. **R**, and mostly **F** and **U** too, would close that desktop. Then they refuse to run there.
- Some programs insist on a sign-in before the desktop opens (NLA). The RDP service on the VM does not have that: switch NLA off in the settings of that program.
- **F** never lets `root` in. If the settings of an RDP service that was there before let `root` in, the page says so.
- If you have chosen a desktop for RDP yourself, for example in a file `~/startwm.sh` or `~/.xsession`, the toolbox leaves that as it is. The page names the file.
- If one of the firewall's rules refuses the port, **F** names that rule before it opens the port, and **U** brings the rule back. With the firewall firewalld (Red Hat and Rocky Linux have it) such a rule always comes first, so there **F** leaves it alone.
- RDP and VNC can run side by side.

**On a VM with its own desktop (GNOME)**, for example Ubuntu Desktop, RDP shows the small desktop. The screen of the VM keeps GNOME and its sign-in screen.

- You can be signed in at the screen of the VM and over RDP at the same time. On Ubuntu Desktop, signing out at the screen closes your RDP desktop, too.
- GNOME has a remote desktop of its own (**Settings > System > Remote Desktop**), and it uses the same port. If "Remote Login" is on there, **F** switches it off, after a question, and **U** switches it on again. If somebody shares their own desktop there ("Desktop Sharing"), switch that off at the screen first, then press **F**.

**On Red Hat and Rocky Linux 9**, the RDP service and the small desktop (IceWM) come from EPEL, the extra packages that the Fedora project makes for Red Hat and its relatives. The question says so, and nothing is installed without your yes. Red Hat gives no support for them. EPEL stays a package source, also after **U**. To take it away: `sudo dnf remove epel-release`

**On Red Hat and Rocky Linux 10** there is no RDP service that the toolbox could install. The page says so, and names what works instead.

### Remote desktop (VNC)

VNC is for a VNC program of your own, on your PC or on another VM. CloudShare's viewer no longer supports VNC: there, take [RDP](#remote-desktop-rdp).

It shows a desktop with windows and a mouse pointer. A good free program for the other side is TigerVNC Viewer ([tigervnc.org](https://tigervnc.org)). Ubuntu Server comes without a desktop and without a VNC server. **F** sets up both. What is different on Ubuntu 22.04 and newer with its own desktop (GNOME), and on Red Hat and Rocky Linux, stands below.

![Remote desktop (VNC)](images/vnc.png)

- **F** forces it on. It lists what it will do, with the size of the download, and asks once. It installs a small desktop (Xfce, on Red Hat and Rocky Linux IceWM) and a VNC server (TigerVNC) when they are missing, asks you for a VNC password, starts the server for your account, opens its port in the firewall and makes it start with the computer. A new VM often has no list of packages yet: then **F** offers to read it first, and goes on from there.
- **S** stops your VNC server, or starts it. Stopping closes the programs that are open in the VNC desktop.
- **P** sets a new VNC password. A server that already runs may still ask for the old one: press **S** twice, stop and start.
- **W** waits up to 60 seconds and shows every connection that arrives.
- **R** reads everything again.
- **U** puts back what this page changed for you and stops the server that **F** started. Installed programs stay, and so does a VNC password that replaced an older one. The VNC of another person on the same VM stays, too: **Toolbox > Put it back** lists every change.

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
- On an Ubuntu, Debian or Kali with the firewall firewalld instead of ufw, a rule that refuses the port always comes first. **F** leaves it alone, and the page shows the command that takes it away.
- If ufw and firewalld are both switched on, the page says so, and **F** leaves the firewall alone. Switch one of the two off, then press **F** again.
- A port that was open before **F** stays open after **U**.
- Logging out inside the VNC desktop ends the VNC server: **S** starts it again. On Kali the server goes on, but its window stays empty: press **S** twice, stop and start. On Ubuntu 22.04 and newer with its own desktop (GNOME) a new desktop comes by itself after a few seconds: connect again.
- No VNC server is started without a password or for `root`.

**On Ubuntu 22.04 and newer with its own desktop (GNOME).** The keys do the same there. This is different:

- VNC shows the small desktop Xfce. GNOME did not come up in VNC when that was tried on Ubuntu 24.04, and on Ubuntu 26.04 it cannot run there at all. **F** installs Xfce when it is missing. The screen of the VM keeps GNOME and its sign-in screen.
- You can be signed in at the screen of the VM and in VNC at the same time. For that **F** adds two lines to the sign-in file of the VNC server (`/etc/pam.d/tigervnc`). **U** takes them out again.
- When you sign out at the screen of the VM, your VNC desktop starts again: programs that are open in it are closed.
- While you are signed in at both, a few windows open at the screen of the VM, also when you work in VNC: the Terminal of GNOME, and the file dialogs of some programs.
- If you have chosen a desktop for VNC yourself, in a start file or in the settings of TigerVNC, the toolbox leaves that as it is. The page names the file. Then it works as on an Ubuntu without GNOME, and after a restart you stop the server with **S** before you sign in at the screen of the VM. A desktop that you choose after **F** counts once you have pressed **U**.

**On Red Hat and Rocky Linux.** The keys do the same on versions 9 and 10. This is different there:

- The small desktop (IceWM) comes from EPEL, the extra packages that the Fedora project makes for Red Hat and its relatives. Version 9 has a VNC server of its own, and **F** installs that one. Version 10 has none: there **F** installs the one of the TigerVNC project. Red Hat gives no support for what comes from EPEL or from the TigerVNC project. The question names each source, and nothing is installed without your yes.
- **F** needs the internet for what comes from outside. The rest comes from the package source of the VM: see [Updates and software](#updates-and-software).
- EPEL stays a package source, also after **U**. To take it away: `sudo dnf remove epel-release`
- On version 9 the VNC server gets its updates together with the system. On version 10 it does not.
- A rule of the firewall that refuses the port always comes first. **F** leaves it alone, and the page shows the command that takes it away.
- The VNC server for version 10 exists for 64-bit Intel and AMD processors only. On another computer **F** says so and changes nothing.

On a VM that has the desktop of the system itself (GNOME), this comes on top:

- VNC shows the small desktop (or another one that was installed already), and the screen of the VM keeps GNOME. You can be signed in at both at the same time. For that **F** adds two lines to the sign-in file of the VNC server (`/etc/pam.d/tigervnc`). **U** takes them out again. On version 10 GNOME does not run inside a VNC server at all.
- As long as you are signed in at the screen of the VM, the browser symbol in the bar of the small desktop does nothing. Open Firefox from the menu there.
- Your VNC server gets display :2, because the desktop at the screen of the VM uses display :1. The port is 5901 all the same. A second person gets the next display and another port: the page shows it.
- A VNC server that an older version of the toolbox set up can still have display :1. After a restart GNOME may be faster and take that one, and then VNC does not start. **F** moves the server to another display, and the port stays the same. **S** does that too, when it starts the server.
- If you set up VNC on display :1 by hand and GNOME has taken that display, **F** and **S** start your server on another one. For that they switch the service `vncserver@:1` off. Your line in the list of TigerVNC stays, and **U** switches the service on again.
- On version 9 GNOME can show the screen of the VM over VNC by itself, on port 5900 (**Settings > Sharing > Screen Sharing**). The toolbox leaves that alone and sets up your VNC server beside it.
- If somebody set up VNC with GNOME by hand on version 9, it stays like that. GNOME then does not let you sign in at the screen of the VM while your VNC server runs: stop it first with **S**.

**On CloudShare.** Its viewer no longer supports VNC, but a VNC program on another VM of the same environment connects to this one. For a VNC program outside of CloudShare, the port must be in CloudShare's [list of allowed ports](#cloudshare-the-list-of-allowed-ports), if any port is entered there.

### Address on the sign-in screen

Which address does this VM have, and how do I get in? This page puts the answer on the screen of the VM, where everybody can read it before signing in: the name, the address, how to connect with SSH, and one line of your own, for example `Log collector, lab 3`.

![Address on the sign-in screen](images/screen.png)

- **A** shows the address on the sign-in screen, and takes it off again. When the text is out of date, for example because SSH was switched off since, the page says so, and **A** writes it again.
- **E** writes your own line, at most 70 characters. It also stands at the end of the text after signing in, on the screen of the VM and over SSH. Empty means: no line.
- **V** shows what the screen looks like, before you change anything or afterwards, also with the lines that the system itself puts there.
- **T** takes the help links, the news and the lines about paid support out of the text that Ubuntu shows after signing in. Hints about updates and a needed restart stay. The page lists all parts of that text.

Good to know:

- Everybody who can see the screen can read the text. So never write a password into your line.
- A new address appears on the screen by itself, below the old one: the lowest one is right. So does a new name, when you rename the VM under [Network](#network). The line about SSH does not change by itself: open this page after you switched SSH on or off, or changed its port.
- As long as the VM has no address, `127.0.1.1` or nothing stands in its place.
- `NAME` in the line about SSH stands for an account of the VM. The line is there only when SSH is on.
- It is the address in the network of the VM. From outside, the lab platform may use another one.
- A copy of the VM shows its own name and address, but your line is copied as it is.
- On Ubuntu 26.04 and Kali the system can put a line of its own there, too: `Try contacting this VM's SSH server via 'ssh vsock%...' from host.` That line is meant for the computer that runs the VM. From everywhere else, use the line `To connect`.
- On a VM with a graphical sign-in screen, like Kali or Ubuntu Desktop, only the text screens show the address: press `Ctrl+Alt+F3`. **T** is not offered on Kali and Red Hat, because there is nothing to take out.

**Toolbox > Put it back** undoes each of these changes. What stands on the screen already cannot be taken back: it stays there until the screen is cleared.

## Services and logs

What runs in the background on this VM, and what it writes down. Choose **4** in the main menu, then the number of the page.

**5** opens the same page as **3** in the menu **Windows domain, shared folder**: [Sample files for demos](#sample-files-for-demos).

### Services

A service is a program that runs in the background, for example a web server or an agent. This page shows which services are switched on but do not run, and why. When all is well, it says so in one line.

![Services](images/services.png)

Below the result stand the services that a fresh installation of your system does not have (Ubuntu, Kali, Red Hat Enterprise Linux or Rocky Linux). That is usually what you or a product installed. For each one you see what it does now and whether it starts with the computer.

- **F** makes one service run. Choose it from the list. One question names every step: take a block away, switch it on, clear the error counter, start it. Then the page watches it for up to 15 seconds and tells you whether it stayed up, ended again (and why), or is still starting. Any key ends the look earlier.
- **R** restarts one service that runs, or tries one with a fault again. Who is connected to the service loses the connection for a moment.
- **U** puts back what the last **F** or **R** changed: the service stops again, does not start with the computer any more, or is blocked again, whichever it was before.
- **A** shows all services, also those of a fresh system.

![The question of F: the steps for this service](images/services-force.png)

Good to know:

- Many reasons come with the repair: a program file that is missing or may not be run, a script with Windows line ends, a missing account, folder or settings file, a port that another service has. Repair that first, then press **F**.
- "Somebody stopped it" is a warning, not an error: the service did not end by itself.
- A service that runs may still not do its work. The page only sees that its program runs.
- **F** never stops or switches off another service and never opens the firewall. [Connection test](#connection-test) shows whether a port can be reached from here.
- **F** and **R** leave SSH, VNC, RDP, the network, DNS, sign-in, the clock, the firewall, AppArmor and SELinux, the system log, the disks and the parts of Linux itself alone. A fault of theirs is still shown, with the page of the toolbox that deals with it when there is one.
- The restart of a service that was running cannot be put back, and neither can what a service did while it ran.
- Kali leaves network services off on purpose. **F** reminds you of that before it switches one on.
- On Red Hat, SELinux (a part of the system that limits what each program may do) can keep a service away from its files or its port. The page then names the command that repairs exactly that. SELinux stays on.
- Some old products bring only an old start script. On systems that do not use such scripts any more, the page names the product and says that it does not start by itself.
- In a container there are usually no services to manage. The page says so and stops.

### What happened on this VM

What this VM has written into its log, in plain lines, newest first: sign-ins and refused sign-ins (at the screen, over SSH or RDP, in the web console Cockpit), commands that were run as administrator, services that stopped, started, failed or start again and again, new, removed and changed accounts, programs that Linux ended because the memory ran out, and starts and stops of the computer. The page only reads. It changes nothing, and it never clears the log.

![What happened on this VM](images/events.png)

The first line counts what was recorded and names the newest event. "Nothing recorded" means that nothing of these kinds stands in the log. It does not mean that nothing happened.

- **T** chooses the time: the last 15 minutes, today, or the last 7 days.
- **N** narrows the list. Choose one kind, for example the refused sign-ins, or the last line to type the whole name of an account, a service or an address (`10.0.0.1` does not find `10.0.0.12`). The first line shows everything again.
- **W** watches for 60 seconds. Press it, do the step of your demo, and see what comes into the log. Any key stops.
- **H** says where a SIEM finds each kind of event on this VM: the journal or a file, the name of the program, and the words to search for. It also says what this VM does not record, for example which files were opened or what was typed in an administrator shell (`sudo -i`), and which package would record that.

Good to know:

- **A wrong password and a locked password look the same in the log.** So the page also says how the password of that account stands now. Users and passwords unlocks it.
- **`root` over SSH** is a case of its own: with the usual settings every password of `root` is refused, the right one too. Use your own account and `sudo`.
- **Passwords stay off the page.** Of a command you see only the name of the program. A name that does not exist on this VM is not shown either ("a name that does not exist here"), because people sometimes type their password there. In the log itself all of that can be read, and a SIEM receives it.
- **Linux does not write down who stopped a service.** The administrator command of the same moment, for example "anna used systemctl", is the hint.
- **Ubuntu 26.04 has a new `sudo` that writes less into the log.** A wrong password is listed without the command. A try by an account that is not an administrator, or of a command that the rules of `sudo` do not allow, leaves no line there, so the page cannot show it.
- **"The log ends here without a shutdown"** can be a power cut or a reset. A copy of a VM that was saved while it ran looks the same.
- A copy of a VM brings the log of its template along. Old lines can belong to the template.
- Red Hat keeps this log only until the next restart, unless somebody has changed that. The page says so. Older lines can stand in the files `/var/log/secure` and `/var/log/messages`.
- A job that starts, does its work and ends within a minute is not listed, nor are the small helpers of the system. A service that fails is always listed.

### Send the logs to a SIEM

A SIEM or log collector is a computer that keeps and watches the logs of many others. This page makes the VM send its system log there: who signs in, commands run with `sudo`, new accounts, messages of the services. The first line says whether it sends, where to, and, with TCP, whether the other computer confirms what it gets.

- **F** sets it up. It asks for the address of the SIEM, the port (514 is usual) and TCP or UDP, and then asks once more before anything changes. Later, **F** changes the address.
- **T** sends one test line with a code, for example `CYBERLAB-7F3A`. Look for that code in the SIEM. **T** also works before anything is set up.
- **U** ends the sending.

**TCP or UDP?** Take TCP if the SIEM can take it. The other computer then confirms every line, and lines wait on this VM while it is off (at most 100 MB). UDP gives no receipt, and lines are lost for the SIEM while it is off. Both sides must use the same.

The page also lists what the person at the SIEM must enter: the address and the name of this VM, the port, TCP or UDP, and the format (RFC 5424 with time zone).

What the test can tell you:

| The page says | What it means |
| --- | --- |
| The other computer confirmed it | The line arrived at the other computer. Whether the SIEM program reads it, only the SIEM shows |
| Refused | The other computer is on, but nothing listens on that port |
| No answer | It is off, the address is wrong, or a firewall drops the lines |
| Not confirmed | The connection stands, but nothing came back. The other computer may have been switched off a moment ago: try again in a minute |
| Sent, but UDP gives no receipt | Look for the code in the SIEM |

Before you switch it on:

- The lines travel **unencrypted**. A command run with `sudo` stands in them word for word, also a password that was typed in it.
- If you save the VM as a template, every copy sends to the same address under the same computer name. Press **U** before you save it if you do not want that.
- What was sent cannot be called back.

**U** ends the sending. Lines that were still waiting are then deleted and not sent; the log of the VM still has them. **Toolbox > Put it back** takes back what you choose there: the setting up (that also ends the sending), a change of the address, or the ending with **U** (then the VM sends again).

On Kali the program that sends the log (rsyslog) is missing at first. **F** offers to install it, which needs the internet. From then on it also writes text logs below `/var/log`. **U** ends the sending but leaves the program installed. Without the internet only **T** works there.

On Red Hat, SELinux lets this program send only to certain TCP ports, 514, 601 and 6514 among them. For another port, **F** asks whether this one port may be allowed, and **U** takes that away again. SELinux stays on. With UDP every port works.

### Last check before the demo

What this computer will do by itself next, what is not running, and a few short checks, on one page. Open it about half an hour before you start. Then there is still time to install updates yourself.

![Last check before the demo](images/last-check.png)

The first line says how many things there are to look at, and the most important one. When nothing is in the way, it says so. Every problem names the page that deals with it, or the command.

- **O** shows the lines to look at as a list. Choose one, and the page that deals with it opens. **O** is there only while there is something to look at.
- **N** opens [Updates and software](#updates-and-software). **U** there installs all waiting updates after a question that also says how much has to be downloaded. When you come back, everything is read again.

**What this computer does by itself next**

- Ubuntu installs security updates by itself, once a day at a time that changes. The page names that time, about how many updates wait, and whether the installation is overdue or at work right now. The time can move when the clock is set, for example after a pause of the VM.
- When an installation is at work, let it finish. The toolbox never cuts it off.
- Services that need it are restarted during such an installation. When the computer is set to restart as a whole afterwards, the page says that too.
- Kali and Red Hat have no automatic updates, unless somebody set them up.
- It also names a planned restart, the next update of snap programs, and timed jobs that start in the next two hours. The small ones that every fresh system has are left out.
- Jobs that a product starts by its own clock cannot be seen from here, and neither can the jobs of `cron`.

**What is not running**

- Services with a fault, with the reason. **F** on the page [Services](#services) can start most of them.
- Containers of Docker and Podman that are set to run always and do not. When Docker itself does not run, the page says so and does not ask it, because the question could start it. Podman starts its containers after a restart of the computer only when its service `podman-restart` is on, so the page says when it is off. Containers that a person runs without root are not seen.

**The short checks**

- Disk, memory, clock, a restart that is waiting, and who else is signed in.
- Whether the gateway (the way out of your network) and the name servers (DNS) answer, and in a Windows domain the domain controller.

**Good to know**

- The page itself changes nothing.
- An installation of updates cannot be put back, and the computer may wait for a restart afterwards. Ubuntu's own job still starts at its time, but should then find nothing to do.
- `[ ?? ]` means that something could not be read. It does not mean that all is well.

## Users and passwords

A table of the accounts for people: administrator or not, password set or not, last sign-in, signed in now.

![Users and passwords](images/users.png)

- **A** adds a person: sign-in name, full name, password, administrator or not.
- **P** sets a new password for somebody. The old one stops working at once.
- **S** switches administrator rights on or off. That is membership of the group `sudo`, on Red Hat of the group `wheel`: its members may run commands as administrator after typing their own password.
- **L** locks or unlocks an account. A locked account cannot sign in. Its files stay.
- **D** removes a person. A second question asks whether the home folder with all its files is deleted too. **N** keeps the folder, and the account is removed all the same. A mailbox that the account has on this computer goes or stays with the folder. Deleted files cannot be brought back.

A sign-in name has small letters and digits, for example `anna`. A password needs at least 8 characters, and you type it twice.

The toolbox never changes `root`, the built-in account that may do everything. It never lets you lock or remove your own account or the last administrator, or take their administrator rights away. And it never gives rights to an account with an empty password.

A `?` in the table means that the toolbox could not read that on this computer. Ubuntu 26.04 and Kali keep no list of the last sign-ins, so the page takes them from the log there. Then a `?` means that the log holds no sign-in of that account: there was none, or it is older than the log.

## Disk space

How full each file system is, and the disks of this computer. Every file system shows up as a folder. The one on `/` is the main one.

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
- **N** uses your own time server, for example the domain controller of the lab. To take it away again, press **N** once more and leave the field empty; on Red Hat and Ubuntu 26.04, use [Put it back](#put-it-back).

**N** works with the time services that come with Ubuntu, Kali and Red Hat (systemd-timesyncd and chrony). With another time service the toolbox says so and changes nothing.

On a VMware VM the page also says whether VMware Tools sets this clock too. With chrony as the time service, both together can keep the clock from being synchronised; the page then names the command that switches off the one of VMware Tools.

## Updates and software

How many updates wait, how many of them are security updates, and whether a restart is waiting.

![Updates and software](images/updates.png)

- **U** installs all updates. The question says how much has to be downloaded. It can take several minutes, and you see the output while it runs. It never moves the system to a new main version, for example from Ubuntu 24.04 to 26.04. On Red Hat and Rocky Linux it can bring the next minor release, for example from 10.3 to 10.4; the question says so.
- **C** reads the list of updates again.
- **T** installs the usual tools that are missing: curl, wget, git, vim, nano, htop, zip, unzip, jq, dig and nslookup, traceroute, tcpdump, tree, tmux, rsync and a few more. The page lists what is missing first.
- **R** restarts the computer. Everybody who is connected is cut off, and the VM is back in about a minute.

Updates and tools come from the package servers of the system. So the VM needs a way to the internet, or to a package server in your network. [Connection test](#connection-test) shows whether the internet is reachable.

A VM with Red Hat Enterprise Linux gets its packages only after it was registered with a Red Hat account, or when it has a package source of its own. When there is none, the page says so. The toolbox does not register a VM: that is `sudo subscription-manager register`, with your account. Rocky Linux needs no registration.

If the connection drops while updates are being installed, the installation still runs to its end on the VM. Sign in again and look at this page.

## Windows domain, shared folder

Three pages for a lab with Windows servers. Choose **9** in the main menu, then **1**, **2** or **3**.

### Windows domain

Is this computer a member of a Windows domain (Active Directory), and if not, what does a join need? The page checks DNS, the domain controller and the clocks.

![The Windows domain page before a join](images/domain.png)

To join the lab's domain:

1. Press **J** and type the name of the domain, like `lab.local`.
2. Does this computer not find the domain? Then J asks for the address of the domain controller, like `10.0.0.10`, and sets it as the DNS server after your yes. On the domain controller, the command `ipconfig` shows the address.
3. Say yes to what is missing: the programs for a join, the time from the domain controller when the clocks are more than five minutes apart, or a new name for this computer when it has more than 15 characters. J asks only for what this computer needs, and then goes on.
4. Type a domain account that may add computers, like `Administrator`, and its password.
5. Read the summary and press **Y**.
6. People of the domain sign in over SSH with their password. Does SSH on this computer accept no passwords? Then J offers to switch that on. You can also do it later, or switch it off again: **P** on [Remote sign-in (SSH)](#remote-sign-in-ssh).

Is this VM a copy of another one? Then give it a name of its own before the join: **H** on the page [Network](#network). The domain knows only one computer by each name, so the second one would take the place of the first. **J** tells you when that has happened.

Good to know about the DNS server:

- On Ubuntu the names of the domain are asked only there. All other names are asked at the DNS servers of the network as well, so the internet keeps working when the domain controller is switched off. It is only a little slower then.
- On Kali and Red Hat all names are asked there, those of the internet too. So the internet works on this computer only while the domain controller is switched on and finds these names itself. J tries that and tells you before you answer. The same is true for an Ubuntu whose adapters have no DNS server of their own.
- The domain controller of a closed lab does not find names of the internet? On it, **DNS Manager > (its name) > Properties > Forwarders** names a DNS server that does.
- **L** (leave the domain) takes it back.

One more key helps before or after a join:

- **F** uses the address that answers. It is shown only when the domain controller has several addresses and this computer cannot reach all of them.

Once the computer is a member:

- **P** sets who of the domain may sign in here: everybody, one group, or nobody.
- **A** gives administrator rights (sudo) to one group of the domain, like Domain Admins. They type their own password for sudo. The same key takes it away again.
- **T** looks up a domain account: does this computer know it, and which groups is it in.
- **L** leaves the domain and tidies up after the join. You are asked whether the computer account in the domain is deleted too. If **J** has switched on sign-in with a password over SSH, that stays on: **P** on [Remote sign-in (SSH)](#remote-sign-in-ssh) switches it off.

People of the domain sign in with their name and the domain, for example `anna@lab.local`. Over SSH the address of the VM comes after that: `ssh anna@lab.local@10.0.0.11`. Their home folder is made at the first sign-in. The accounts of this computer keep working as before.

A join cannot be undone with Put it back. **L** is the way back.

On Red Hat a join changes the sign-in settings of the whole computer. **L** brings the old ones back. Has somebody changed these settings by hand? Then **J** says so and does not join, so that nothing of it is lost. It also names the command that gives these changes up; after that, **J** joins.

### Windows shared folder

Connects a folder that a Windows server shares (`\\server\share`, like the S: drive of the lab) as a folder on this computer, by default below `/mnt`.

![The Windows shared folder page with one folder connected](images/shared-folder.png)

- **C** connects. You type the server and the share (or paste the whole `\\server\share`) and a Windows account (`LAB\anna` or `anna@lab.local`). Then you say whether the shared folder comes back after a restart, and type the password and the folder where it shows up. Last, you say whether this computer may change files or only read them.
- **D** disconnects. The files on the server stay as they are.

Do you only want to copy things from there? Answer **N** at "May this computer change files there?"

The server does not answer? Check its address and its firewall: on Windows, the rule "File and Printer Sharing" must be allowed. On CloudShare, leave the server's list of allowed ports empty: then port 445 gets through between VMs in the same network. Are there ports in it already? Then add 445. Never enter 445 alone: Remote Desktop to the server then stops, until 3389 is in the list too. See [CloudShare: the list of allowed ports](#cloudshare-the-list-of-allowed-ports).

**After a restart.** Your answer to the question "Shall ... come back after a restart?" decides:

- **Y**: this computer connects the shared folder by itself each time it starts, also when the server starts later. For that, the password is kept on this computer, in a file that only root can read. Every copy that is made of the VM (a template, a snapshot) holds that file, too.
- **N**: the connection lasts until the computer restarts, and the password is not kept. After a restart: **C** again.

**It did not come back, or the password was changed on the server.** The page says why it is not connected, and what helps. Press **C** and choose it in the list: the toolbox connects it again, and asks for the new password when the server refuses the old one. The new password is then kept for all shared folders of that account that come back after a restart. Is the shared folder still connected? Then **D** disconnects it, and **C** connects it with the new password.

A Windows server can lock an account after several wrong passwords. So this computer stops trying after three refused sign-ins, until its next start. Each start brings three more tries: type the new password before you restart the computer. Does the server refuse the right password, too? Then the account may be locked there already: whoever runs the server can unlock it.

**It should not come back any more.** **D** disconnects it and deletes the password. If it should stay connected until the next restart, use [Put it back](#put-it-back) instead.

### Sample files for demos

Fills a new folder with hundreds of realistic files of a made-up company, so that a data-protection (DLP) product has something to find: contracts, payslips, invoices, scans, photos, mails, lists and logs in 28 types of files. More than half of them hold personal data of made-up people, with 970 kinds of numbers from 129 countries. The rest is ordinary paperwork.

![A set of sample files is ready](images/sample-files.png)

- **C** makes a set. You choose the place, how many files and the country of the company. The place can also be a [shared folder of a Windows server](#windows-shared-folder), when it is connected.
- **D** deletes a set again: only files that the toolbox made and nobody has changed. [Put it back](#put-it-back) does the same.

You find the page twice, in the menus **Services and logs** and **Windows domain, shared folder**. Without the menu: `sudo cyberlab --run samples`.

**[Sample files for demos: the guide](SAMPLE-FILES.md)** has everything else: what is in a set, how to know what your product should find, which files to use for which demo, and which numbers there are for which country.

## Toolbox

| Line | What it does |
| --- | --- |
| Put it back | Shows the changes the toolbox made, newest first, and undoes the one you choose |
| The cyberlab command | Installs the toolbox on this computer, so that `sudo cyberlab` starts it from anywhere |
| What the toolbox did (the log) | The last lines of the log, newest first: every change the toolbox made, with date and time |
| About | Version, where the log and the saved copies are, other ways to start the toolbox |
| Support bundle | One file with the state of this computer, to send when you need help |
| Look for a newer version | Looks on GitHub whether there is a newer version, and updates your copy |

The log is the file `/var/log/cyberlab-toolbox.log`. The saved copies are in `/var/lib/cyberlab-toolbox`.

### Put it back

The changes the toolbox made, newest first. Choose one and confirm, and it is undone: the files it changed get their old content again. Anything else that was changed in those files since then is lost too.

![Put it back: the list of changes](images/put-it-back.png)

Not every change is in this list. [Changing your mind](#changing-your-mind-put-things-back) says which ones are not.

### The cyberlab command

**I** installs the toolbox on this computer. After that, anybody who may use `sudo` starts it from any folder with `sudo cyberlab`. **R** removes the command again. The log and the saved copies stay.

[Look for a newer version](#look-for-a-newer-version) updates the installed command. Do you have a newer `cyberlab-toolbox.sh` from somewhere else? Start that file and press **I** here: it replaces the installed one.

### Support bundle

One file with the state of this computer as text (system, network, services, the last errors), to send to a colleague or to support.

![Support bundle](images/support-bundle.png)

- **M** makes a bundle.
- **G** puts a copy into your home folder that belongs to you.
- **D** deletes all bundles, the newest one and the copies in your home folder too.

Do you need help with a VM? Press **M**, then **G**. On the desktop of the VM, attach the file from your home folder to your mail or ticket in the browser. A VM without a desktop: the page also shows the one line that fetches the file from another computer.

The toolbox does not collect passwords, keys, shell histories (the commands people typed) or the content of home folders. The page lists exactly what goes in. If a bundle leaves your company, look through it first: it holds the names of this computer, its accounts and its addresses, and a program may have written a secret into an error message.

The bundle is a packed folder. A double click opens it on a Linux desktop, 7-Zip opens it on Windows, and `tar -xf` with the name of the file works in a command window of both.

### Look for a newer version

When the toolbox starts, it looks on GitHub for a newer version, without making you wait. When there is one, a note stands at the top of the window. This page looks again and updates your copy.

- **U** downloads the new version, checks it, and asks before it replaces anything: the file you started and the installed command `cyberlab`. The question names every file. Then it offers to start the new version at once. **Toolbox > Put it back** brings the old one back.
- **D** shows the one line that downloads the new version by hand.

In a closed lab without a way to the internet, the page says that GitHub could not be reached. The toolbox works the same without it.

The look reads one public file. Nothing about this computer is sent. Add `--no-update-check` to the start line if the toolbox should not look by itself: `sudo bash cyberlab-toolbox.sh --no-update-check`.

## Changing your mind: put things back

Before the toolbox changes a settings file it keeps a copy. **Toolbox > Put it back** lists those changes, newest first, and puts the one you choose back. Examples are a network change you kept, a new computer name, the time zone and your own time server.

Some things cannot be put back that way: an installed program or update, a new, removed or locked account, administrator rights of an account, a password, synchronising that was switched on, a disk that was grown, a domain join, the connection to a shared folder, log lines that were sent to a SIEM. For most of these the question says so, and names the way back if there is one. For example, **D** removes an account you added, **L** leaves a domain again, and **D** disconnects a shared folder.

A shared folder that comes back after a restart is in the list. Putting that back deletes the password that is kept for it, and the shared folder does not come back any more. If it is connected right now, it stays connected until the next restart.

A set of [sample files](#sample-files-for-demos) is in the list, too. Putting it back deletes the files that nobody has changed.

What **F** set up for [RDP](#remote-desktop-rdp) or [VNC](#remote-desktop-vnc) is in the list as well. Putting it back can close desktops that are open: then the question says so. The installed programs stay.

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
| Network and firewall | `network`, `nettest`, `names`, `ports`, `watch` |
| Remote access | `ssh`, `rdp`, `vnc`, `screen` |
| Services and logs | `services`, `events`, `siem`, `lastcheck`, `samples` |
| Users and passwords | `users` |
| Disk space | `disk` |
| Time and time zone | `time` |
| Updates and software | `updates` |
| Windows domain, shared folder | `domain`, `share`, `samples` |
| Toolbox | `putback`, `command`, `log`, `about`, `bundle`, `update` |

| Option | What it does |
| --- | --- |
| `--plain` | The same toolbox as numbered lists, without the coloured screen. For a console that shows the screen badly. You type each answer and press Enter. In a menu or on a page, Enter alone goes back |
| `--ascii` | The coloured screen with border lines made of plain characters like `+` and `-`. For a program in which the lines look wrong |
| `--list` | Shows the jobs and their short names |
| `--run NAME` | Opens one job directly, for example `--run network` |
| `--no-update-check` | Does not look for a newer version at the start |
| `--version` | Shows the version |

With the installed command it is shorter: `sudo cyberlab --run overview`.

## Where it was tested

**Which Linux.**

- **Ubuntu 24.04 and 26.04, Server and Desktop**: tested in full.
- **Kali 2026.3**: every page was tried, also what needs a network. Not tried: installing all waiting updates.
- **Red Hat Enterprise Linux 9.0 and 10.3**: every page was tried, also what needs a network. Not tried: updates from Red Hat itself, because the VMs were not registered. Their packages came from the installation DVD. So RDP was not set up there either: its package needs a newer version 9 than 9.0.
- **Rocky Linux 9.9 and 10.3**: every page was tried, also what needs a network.
- **Other Linux systems**, for example Debian, other Ubuntu versions, AlmaLinux, Fedora or openSUSE: the toolbox runs there, too, but nobody has tried every page. It works with the programs that it finds, and says so when one is missing. Read each question before you say yes.

"What needs a network" means: joining a Windows domain, signing in with an account of the domain and leaving it again, a shared folder of a Windows server, sending the log to another computer, and SSH, RDP and VNC with **F** and back again. RDP was tried on Ubuntu, Kali and Rocky Linux 9.9, with real sign-ins from another VM, on Ubuntu also with Remote Desktop Connection of Windows. RDP and VNC beside the system's own desktop (GNOME) were tried on Ubuntu Desktop and Rocky Linux 9.9, VNC also on Red Hat Enterprise Linux 10.3.

**In CloudShare.** VNC from one VM of an environment to another was tried with TigerVNC Viewer, on Ubuntu 26.04 and Rocky Linux 9. RDP from CloudShare's viewer was not tried from beginning to end yet: only that its connection reaches the VM.

**Toolbox > About** says whether it was tested on the system that you use.

**Which screen.** The toolbox was seen running in:

- the VM's own console screen (a VMware console), where it draws its frames with plain characters by itself
- SSH from a Windows console window, with Windows' own `ssh`
- SSH from Linux, also inside tmux, a program that keeps a session alive when the connection drops
- a terminal window on a Linux desktop (Kali's)

| In a terminal on Kali's desktop | On the console screen of the VM |
| --- | --- |
| ![The toolbox in a terminal on a desktop](images/desktop-terminal.png) | ![The toolbox on the console screen of the VM](images/console.png) |

It was not seen in Windows Terminal, in PuTTY, or in the SSH window that a lab platform offers in the browser. If the screen looks wrong in your program, start the toolbox with `--ascii` or `--plain`.

## If something goes wrong

- **"Window too small."** Make the window larger. The toolbox needs at least 60 columns and 14 lines, and it draws again by itself.
- **The frames or the colours look wrong.** Start the toolbox with `--ascii` or `--plain`. See [Start one job without the menu](#start-one-job-without-the-menu).
- **A table is cut off on the right.** Make the window wider. The pages are made for 80 columns or more.
- **A key seems to be ignored.** Enter says yes only when the question has been on the screen for about a second. Keys pressed before that are thrown away on purpose. Press the key again.
- **"The CyberLAB toolbox needs administrator rights."** Started without `sudo`, the toolbox starts itself again with `sudo`, and that may ask for your password. If it cannot do that, it shows the line to type: `sudo bash cyberlab-toolbox.sh`.
- **My connection ended after a network change.** Connect to the new address within the time shown, start the toolbox again and answer its question. If you cannot get in, wait: the old address comes back by itself.
- **The connection dropped while updates were being installed.** The installation still runs to its end on the VM. Sign in again and look at [Updates and software](#updates-and-software).
- **Updates or programs cannot be installed.** The VM needs a way to the internet, or to a package server in your network. [Connection test](#connection-test) shows whether the internet is reachable. A VM with Red Hat Enterprise Linux has to be registered with Red Hat as well (Rocky Linux does not): see [Updates and software](#updates-and-software).
- **A domain join fails.** The message says why. The usual reasons: the domain controller is switched off, a firewall is in the way, or the account may not add computers.
- **No desktop of the VM in CloudShare, or Remote Desktop Connection does not get in.** Open the console of the VM or SSH, start the toolbox there and look at [Remote desktop (RDP)](#remote-desktop-rdp). **W** shows whether your try arrives at the VM at all.
- **SSH or `scp` to the VM is refused, or nothing answers.** Open the console of the VM, start the toolbox there and look at [Remote sign-in (SSH)](#remote-sign-in-ssh).
- **The toolbox says that it "stopped because of an internal error".** What it did until then is in its log, the file `/var/log/cyberlab-toolbox.log`. Start the toolbox again and look at the page you were on.
- **An error you do not understand.** The message says what happened and often what you can do. The details are in the log: **Toolbox > What the toolbox did (the log)**. Passwords you type are never written to it.
- **Still stuck?** Make a [support bundle](#support-bundle) and send it to a colleague or to support.
