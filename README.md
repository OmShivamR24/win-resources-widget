# 🖥️ Win-Resources-Widget

*My primary goal is to create a resource widget as lightweight as possible.*
An ultra-lightweight, native floating system resource monitor for **Windows 11**. Built purely with PowerShell and native Windows APIs (`kernel32.dll`, `dwmapi.dll`, & `psapi.dll`), it delivers an instant, always-on-top resource readout in the bottom-right corner without third-party apps, background services, or disk I/O overhead.

---

## ✨ Features

* **Zero-Lag Native Engine:** Uses `kernel32.dll` (`GlobalMemoryStatusEx`) and single-pass .NET process enumeration for sub-millisecond reads and instant dropdown expansion.
* **Ultra-Lightweight Footprint:** Runs purely in-memory with **~15 MB RAM**, **0.0% idle CPU**, and **zero disk reads/writes** after launch.
* **Two Distinct Display Modes:**
  * **Glass Pill Mode (Default):** Translucent dark slate background (`#18181B`) with Windows 11 native rounded corners, hairline border, and customizable opacity (`100%`, `85%`, `65%`, `45%`).
  * **Text-Only High-Contrast Mode:** Strips away the background and border completely, switching to bold **Electric Cyan** (`#00E5FF`), **Electric Orange** (`#FF6B00`), and **Neon Crimson** (`#FF0055`) text designed to remain sharp over both bright white documents and dark wallpapers.
* **Instant Click-to-Expand Top Processes:** Left-click (or tap) to immediately reveal the **Top 3 RAM** (and optionally **Top 3 CPU**) consumers. Process enumeration only runs while expanded.
* **One-Click RAM Trimming:** Flush stale cached working-set memory from background apps via `Trim Unused RAM` (`psapi.dll`).
* **100% Trackpad & Laptop Compliant:** Every feature is accessible via standard single-tap (`Left-Click`) and two-finger tap (`Right-Click`) menus.

---

## 📂 Project Structure

```text
win-resources-widget/
├── RAM_Monitor.ps1          # Core Windows Forms + Native Win32 widget script
├── Launch_RAM_Widget.vbs    # Silent wrapper to launch without a flashing console window
└── README.md                # Documentation
```

---

## 🚀 Setup & Installation

### 1. Manual Launch (Silent)
Double-click `Launch_RAM_Widget.vbs` to start the widget silently in the bottom-right corner of your screen.

*(For terminal debugging:)*
```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\RAM_Monitor.ps1
```

### 2. Run Automatically at Startup (Zero Console Flash)
1. Press **`Win + R`**, type `shell:startup`, and press **Enter**.
2. Create a shortcut to `Launch_RAM_Widget.vbs` (or copy the `.vbs` file directly) into the open **Startup** folder.

---

## 🎮 Controls Cheat Sheet

| Action | Laptop Trackpad / Mouse Trigger |
| :--- | :--- |
| **Expand / Collapse Top 3 Apps** | `Left-Click` (single tap) on the widget |
| **Free Unused Cached Memory** | `Right-Click` (two-finger tap) → **`Trim Unused RAM`** |
| **Toggle `RAM \| CPU` Dual View** | `Right-Click` → **`Show CPU Load`** *(also supports `Middle-Click`)* |
| **Switch to Frameless Neon Text** | `Right-Click` → **`Text-Only (No Background)`** |
| **Adjust Pill Transparency** | `Right-Click` → **`Opacity`** → Select **100%**, **85%**, **65%**, or **45%** |
| **Exit Widget** | `Right-Click` → **`Close Widget`** |

---

## ⚙️ Technical Notes

* **Stateless by Design:** Settings reset to lightweight defaults on reboot to eliminate config file parsing and SSD I/O.
* **ASCII-Safe Source:** Written exclusively with standard ASCII characters to guarantee compatibility across all Windows locales and PowerShell 5.1 encodings.
* **Customizing Screen Offset:** Adjust the `- 10` pixel offsets on the `$form.Location` line inside `RAM_Monitor.ps1` to nudge the widget closer to or further from the screen edges.
