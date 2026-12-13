# Midas M32 for Q-SYS

![Version 1.1.1](docs/badges/version.svg) ![Q-SYS Designer 10.5.1 F6](docs/badges/designer.svg) [![License GPLv3](docs/badges/license.svg)](LICENSE)

Control Midas M32 faders, mutes, scenes and mix buses over OSC. Channel banks keep the stereo and mono masters visible as you move through the console.

[![Download Q-SYS ZIP](docs/badges/download.svg)](https://github.com/aronscolaro/qsys-midas-m32/raw/refs/heads/main/downloads/qsys-midas-m32.zip)　[SHA-256](downloads/SHA256SUMS.txt)　·　**Developed by Aron Scolaro**　·　[aronscolaro.com](https://aronscolaro.com)

![Midas M32 channels 1 to 8 and master faders offline](docs/images/midas-m32-01-channels.png)

Channels 1–8 with masters on the right. Meters stay offline until the M32 address is configured.

Set **M32 IP Address** in Properties and confirm synchronization. Start with a test channel before recalling a stored scene.

Extract the ZIP and install **Plugins/Midas-M32.qplugx**. Keep one installed copy per plugin ID.

## Panels and properties

Captured in Q-SYS Designer 10.5.1 on Windows in local emulation (F6).

<details>
<summary>Network properties</summary>

![M32 address and optional local interface fields](docs/images/midas-m32-properties.png)

</details>

<details>
<summary>Scenes and mute groups</summary>

![M32 mute groups and stored scene controls awaiting a connection](docs/images/midas-m32-02-scenes.png)

</details>

The **M32 OSC** plugin gives Q-SYS control of faders and mutes, with live feedback and console names, across all 32 input channels, 8 aux inputs, 8 FX returns (FX 1–4, L/R), 16 mix buses, 6 matrices, 8 DCAs, and the L/R and M/C masters. The **Scenes & Mute Groups** tab controls the six mute groups and recalls scenes stored on the console. The Q-SYS Core communicates directly with the M32 over OSC on UDP port 10023. [X32/M32 OSC protocol](https://x32ram.com/wp-content/uploads/download-files/X32-OSC.pdf)

## Install and connect

1. Extract the package and locate `Plugins/Midas-M32.qplugx`. On Windows, open it with Q-SYS Designer or copy it to `Documents\QSC\Q-Sys Designer\Plugins` and restart Designer. [Q-SYS custom plugin installation](https://support.qsys.com/application-notes/how-to-%7C-installing-custom-plugins-to-q-sys-designer)
2. Find **Midas → M32 OSC** under **Schematic Elements → Plugins** and drag it into the schematic. Set **M32 IP Address** to the IPv4 address shown under **SETUP → Network** on the console. [Midas M32 user manual](https://www.hisa-vizij.com/media/SlikeIT/Datoteke/Midas_M32_manual.pdf#page=30)
3. Leave **Local IP Address (optional)** blank for automatic interface selection, or enter a Q-SYS Core interface's IPv4 address to bind the socket to that interface. Allow UDP traffic to port 10023 on the M32 and replies to the Core's source port. [Q-SYS UDP socket API](https://help.qsys.com/Content/Control_Scripting/Using_Lua_in_Q-Sys/UdpSocket.htm)
4. Run the design and open the plugin panel. Once the status reads **Connected and synchronized**, use a test channel to verify fader and mute changes in both directions.

When replacing the earlier build in an existing design, check the values of both IP address properties after the update.

The plugin targets Q-SYS Lua 5.3 and the M32 firmware 4.x OSC protocol. Q-SYS 9.13.1 LTS and 10.0 include the Scripting Engine. For earlier versions, check the Core's scripting entitlement. [Q-SYS Lua environment](https://help.qsys.com/DeveloperHelp/Content/Getting_Started/Q-SYS_Core_OS_Environment_Overview.htm) · [Q-SYS 9.13.1 licensing](https://help.qsys.com/q-sys_9.13/Content/Release_Notes.htm) · [Q-SYS 10.0 licensing](https://support.qsys.com/en_US/licensing/faq-%7C-do-i-need-to-install-a-free-scriptinguci-license-on-a-core-running-q-sys-software-version-100-in-order-to-take-advantage-of-the-free-scripting-and-uci-functionality)

## Operate the mixer

- **Faders** follow the console curve. The panel displays the setting in dB and the pins use positions from 0 to 1, with 0.75 at 0 dB.
- **Signal meters** show the console's dBFS levels beside the faders. The header shows meter availability, and a meter clears when its stream stops reporting. DCA strips show fader gain and mute.
- **Mute** is active when the strip's own mute is engaged. DCAs and mute groups report their states through their own controls.
- **Scenes** use the console's slot number from 000 to 099. Enter the slot, wait for the **Available** indicator, then click **Recall Scene**. The plugin reports that it sent the command and refreshes the mixer state. Check **Show Control** on the M32 to verify the recall.
- **Resync** renews the feedback subscription and requests a fresh read of the console. On reconnection, the plugin reads each control before enabling it for writes.
- To build a **UCI**, copy controls from the plugin panel into your interface in Design mode. The master controls appear on every plugin tab. [Q-SYS UCI customization](https://help.qsys.com/Content/Schematic_Library/uci_customization.htm)

## Control pins

| Group | Pins | Use |
| --- | --- | --- |
| Network | Online, Synchronized, Status, Console, Resync | Use **Online** and **Synchronized** to qualify feedback in automation. |
| Input Channels, Aux Inputs, FX Returns, Mix Buses, Matrices, DCAs, Masters | Fader, Mute, Name | Fader and Mute are bidirectional. Name is an output. |
| Mute Groups | Group 1–6 | Bidirectional. Active means the mute group is engaged. |
| Scenes | Slot, Name, Available, Recall, Status | Set the slot, wait for **Available**, and trigger **Recall**. |

## Validation

The Lua 5.3 test covers panel geometry, the 73 meter channels and 246 mixer parameters, bidirectional updates, write readback, stale meter handling, reconnection and scene commands against a simulated console. An independent UDP loopback test verified both meter subscriptions and their renewal on the control socket. The Channels and Scenes panels were checked offline in Designer. Meter levels and commands still require a physical M32.

```sh
lua tests/simulate.lua
```

## License

The original software is licensed under the [GNU General Public License v3.0 only](LICENSE). See [NOTICE](NOTICE) for development attribution. When redistributing a version, preserve the notices and provide its corresponding source under GPLv3.
