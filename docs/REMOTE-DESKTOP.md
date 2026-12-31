# Remote desktop (RDP)

Give a Linux VM a desktop that you open over RDP: in CloudShare, from a Windows PC or from another VM. The VM can be a plain server
with nothing but a command line. The toolbox installs what is missing, and everybody who signs in gets a desktop of their own.

![The Full desktop over RDP, with a terminal window and the file manager](images/rdp-full.png)

| At a glance | |
| --- | --- |
| Which desktop | Your choice: the one that the VM has already, a small one (Lite) or a big one (Full) |
| How long it takes | Mostly one to three minutes, and less than a minute when the VM keeps the desktop it has. Most of it is the download |
| What it needs | A VM with internet access, and an account with a password that may use `sudo` |
| Where it works | Ubuntu 24.04 and 26.04, Kali, Red Hat and Rocky Linux 9. Not on version 10 of the two: there is no RDP service for it |

You find the page in the menu **Remote access**: press **3**, then **2**. `sudo cyberlab --run rdp` opens it directly.

On this page:

- [Set it up](#set-it-up)
- [Which desktop?](#which-desktop)
- [Connect in CloudShare](#connect-in-cloudshare)
- [Connect from a Windows PC or another VM](#connect-from-a-windows-pc-or-another-vm)
- [The Lite and the Full desktop](#the-lite-and-the-full-desktop)
- [Change the desktop](#change-the-desktop)
- [No connection, or no desktop?](#no-connection-or-no-desktop)
- [A VM with a desktop of its own](#a-vm-with-a-desktop-of-its-own)
- [Red Hat and Rocky Linux](#red-hat-and-rocky-linux)
- [Good to know](#good-to-know)
- [Put it back](#put-it-back)

## Set it up

Start the toolbox on the console of the VM or over SSH, and open the page.

1. Press **F**.
2. Choose the desktop: **Only RDP**, **Lite** or **Full**. [Which desktop?](#which-desktop) says which one fits.
3. Read the question. It lists everything that will be done, with the size of the download. Take **Yes**.
4. Wait for the message "RDP is on". It names the address to connect to.

| The choice | When it is done |
| --- | --- |
| ![Which desktop should RDP show?](images/rdp-choice.png) | ![RDP is on: the address to connect to](images/rdp-on.png) |

You need no key after the Yes: the toolbox installs the programs, starts the RDP service, opens its port 3389 in the firewall of
this computer and makes it start with the computer.

- **Your account has no password?** RDP needs one, so **F** asks you for a new one.
- **The VM has no list of packages yet?** That is usual on a new VM. **F** offers to read it, and goes on from there.
- **An extra program cannot be had right now?** Then the desktop comes without it, and the question names it. To add it later, press
  **D** and choose the same desktop again.

## Which desktop?

| | Only RDP | Lite | Full |
| --- | --- | --- | --- |
| Take it when | the VM has a desktop that you want to keep, like Kali or Ubuntu Desktop | the VM is small, or you want a desktop that is quick | the VM has room, and you want more programs and effects |
| What you see | the desktop of the VM, as it is | Xfce with the CyberLAB look | KDE Plasma with the CyberLAB look |
| Programs | the ones that are there | terminal, file manager, web browser, editor, pictures, screenshots, task manager | the same, and documents, calculator, and settings for nearly everything |
| Download | about 1 MB | about 160 to 360 MB | about 490 to 670 MB |
| Space on the disk | a few MB | about 0.8 to 1.4 GB | about 1.7 to 2.5 GB |
| Memory in use after the sign-in | depends on the desktop | about 0.7 GB | about 1.2 GB |
| Good for a VM with | what its desktop needs | 2 GB of memory or more | 4 GB of memory or more |

The sizes are those of a server without any desktop. The question names the size for your VM.

- **Only RDP** is in the list when the VM has a desktop that RDP can show. Then it stands at the top.
- Is the VM short of memory or disk space for your choice? Then the question says so, and **No** is highlighted.
- Not sure? Take Lite. **D** changes it later.

## Connect in CloudShare

Choose **RDP** as the connection type of the VM. These settings have to fit. The end of the page lists them with the values of
your VM:

- In the settings of the VM, "Allow RDP" is on.
- The user name and the password that CloudShare has for the VM are the ones of the Linux account (**Edit environment > Edit users
  & access**). If you change the password on the VM, change it there, too.
- To open the VM with an account of a [Windows domain](GUIDE.md#windows-domain), add it to the domain in CloudShare as well (**Edit
  environment > Edit Domains**). CloudShare only takes a VM whose operating system is set to Windows there, so set it like that for
  this VM.
- Under **Edit Networks** > the adapter > **More Details**, "Internal IP" is the address that the VM really has, and "Inbound
  Access" is not "No Access".
- If any port is entered in the [list of allowed ports](GUIDE.md#cloudshare-the-list-of-allowed-ports), 3389 is in it too.

## Connect from a Windows PC or another VM

1. Start **Remote Desktop Connection** and type the address that the page shows.
2. It asks about the certificate, because the VM made it itself. That is normal here: go on with **Yes**.
3. A window **Login to ...** asks for the user name and the password when your program has not sent them along. Type the ones of
   the Linux account, and leave **Session** at **Xorg**.

Is the VM a member of a [Windows domain](GUIDE.md#windows-domain)? Then people of the domain can sign in as well. They type the
domain with their name, like `anna@lab.local` or `LAB\anna`, and their password in the domain. Some programs have a separate field
for the domain: that works, too. Leave it empty for an account of the VM itself.

## The Lite and the Full desktop

| Lite | Full |
| --- | --- |
| ![The Lite desktop with its menu](images/rdp-lite.png) | ![The Full desktop with its menu](images/rdp-full-menu.png) |

- **The menu** opens with the button at the bottom left. Type there to find a program.
- Next to it are the terminal, the file manager, the web browser and the editor.
- The folders Desktop, Documents, Downloads and so on are there from the first sign-in.
- Is the [cyberlab command](GUIDE.md#the-cyberlab-command) installed? Then the menu has the entry **CyberLAB Toolbox**.
- **Another background:** click the free desktop with the right button and open its settings (Lite: **Desktop Settings**, Full:
  **Desktop and Wallpaper**). Three CyberLAB pictures are there, or take one of your own.
- What you change in your desktop stays. Everybody has their own settings.

These desktops open over RDP only. The console of a VM without a desktop stays a command line.

## Change the desktop

Press **D** and choose another one. The toolbox asks, installs what is missing, and RDP shows the new desktop from the next sign-in
on. The programs of the old one stay installed, so you can change back quickly.

Is your own RDP desktop still open? Then the question says that it will be closed: save your work first. Other people keep their old
desktop until they sign out inside it. Closing the RDP window is not enough for that.

## No connection, or no desktop?

The first line of the page is the result. A line marked `[FAIL]` stands in the way, and **F** repairs it. Then there are three keys
to find out more:

- **T** tries your password: one real sign-in from this computer to itself, up to the desktop. So you know whether name, password
  and desktop are right, apart from the network. The desktop that opens for the test is closed again.
- **W** waits one minute and shows every connection that arrives, in plain words. Connect once more while it waits.
- **R** restarts the RDP service. RDP desktops that are open are closed for that, and work in them that is not saved is lost. The
  question names whose they are.

| What happens | What to do |
| --- | --- |
| Nothing opens, or the program says that the computer cannot be reached | Press **W** and connect again. Nothing arrives? Then the cause is outside the VM: the address, the network, or the settings above |
| The VM was restarted a moment ago | Wait a minute: the RDP service starts when the network is there |
| The sign-in window comes back every time | The name or the password is wrong. **T** shows whether the password is right |
| An account of a Windows domain is refused, but the accounts of the VM get in | Press **F**: it lets the accounts of the domain in, too. Who of them may sign in is set under menu **9 > 1** ([Windows domain](GUIDE.md#windows-domain)), **P** |
| "User does not exist, or could not be authenticated" or "login failed for user ..." with an account of a Windows domain | The password is wrong, or the name came without its domain: **W** says which. For the second, press **F** and connect again: RDP then uses the domain that the program sends. If it sends none, type the name like `anna@lab.local` |
| A desktop comes up and closes at once | Press **F**: it gives RDP a start file that stays |
| The old desktop comes instead of the new one | It is still open. Sign out inside it, then connect again |
| The program insists on a sign-in before the desktop opens (NLA) | The RDP service of the VM does not have that. Switch NLA off in the settings of that program |

## A VM with a desktop of its own

With **Only RDP** the desktop of the VM stays as it is, and only the RDP service is installed. Kali and Ubuntu Desktop 24.04 are
examples.

With **Lite** or **Full**, RDP shows the new desktop, and the screen of the VM keeps its own. You can be signed in at both at the
same time. On Ubuntu Desktop, Firefox closes in your RDP desktop when you sign out at the screen; everything else stays open.

**When RDP shows GNOME**, the desktop of Ubuntu Desktop and of many Red Hat and Rocky Linux systems, one thing is different: GNOME
can be open only once for each person.

- You are signed in at the screen of the VM and connect over RDP? RDP asks whether your desktop should move there. That closes the
  one at the screen, so save your work first.
- You sign in at the screen while your RDP desktop is open? The RDP desktop asks the same, and closes after 20 seconds without an
  answer. On Red Hat and Rocky Linux, the screen may then ask for the password once more.
- **Ubuntu 26.04:** its GNOME cannot be shown over RDP. Take Lite or Full.

GNOME has a remote desktop of its own (**Settings > System > Remote Desktop**), and it uses the same port. If "Remote Login" is on
there, **F** switches it off, after a question, and **U** switches it on again. If somebody shares their own desktop there ("Desktop
Sharing"), switch that off at the screen first, then press **F**.

## Red Hat and Rocky Linux

- **Version 9:** the RDP service and the two desktops come from EPEL, the extra packages that the Fedora project makes for Red Hat
  and its relatives. Red Hat gives no support for them. EPEL stays a package source, also after **U**. To take it away:
  `sudo dnf remove epel-release`
- **Full** needs one small package from CRB, a package source of the system that is usually switched off. It is used for this one
  installation and stays switched off.
- **Version 10:** there is no RDP service that the toolbox could install. The page says so, and names what works instead.

The question names every source, and nothing is installed without your yes.

## Good to know

- What you see is a desktop of its own, not the picture on the screen of the VM.
- The desktop stays open when you close the RDP window. The next sign-in comes back to it. To end it, sign out inside it.
- Start the toolbox on the console of the VM or over SSH, not in a window inside the RDP desktop. **R**, and mostly **F** and **U**
  too, would close that desktop. Then they refuse to run there.
- **F** never lets `root` in. If the settings of an RDP service that was there before let `root` in, the page says so.
- An account with an empty password is open to everybody over RDP. The page names such accounts: give them a password first, on the
  page **Users and passwords**.
- If you have chosen a desktop for RDP yourself, for example in a file `~/startwm.sh` or `~/.xsession`, the toolbox leaves that as
  it is. The page names the file.
- If one of the firewall's rules refuses the port, **F** names that rule before it opens the port, and **U** brings the rule back.
  With the firewall firewalld (Red Hat and Rocky Linux have it) such a rule always comes first, so there **F** leaves it alone.
- RDP and [VNC](GUIDE.md#remote-desktop-vnc) can run side by side.

## Put it back

Press **U**. It puts back what this page changed: a service that **F** switched on is switched off, the port is shut again, and the
files of the CyberLAB look go. RDP desktops that are open can be closed for that: then the question says so.

Installed programs stay, and so does a new password. [Put it back](GUIDE.md#put-it-back) in the menu **Toolbox** does the same.
