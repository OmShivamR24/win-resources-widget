## Part of the Win-Widgets Cooperative Suite
*My primary goal is to create a resource widget as lightweight as possible.*

All widgets in this suite share the **Win32 Spatial Cooperative Stacking Engine** (`EnumWindows` + `GetWindowRect`), allowing them to run simultaneously and stack vertically in the bottom-right corner without overlapping each other or third-party desktop overlays.

| Widget | Purpose | Footprint | Repository |
| :--- | :--- | :--- | :--- |
| **Win-Resources-Widget** | Live RAM, CPU, Network Speed (`DL/UL`), Ping & Top Processes | ~15 MB RAM | [View Repo](https://github.com/OmShivamR24/win-resources-widget) |
| **Win-Stay-Awake-Widget** | One-tap Caffeine toggle (`SetThreadExecutionState`) to prevent sleep/dimming | ~12 MB RAM | [View Repo](https://github.com/OmShivamR24/stay-awake-widget) |
| **Win-Pomodoro-Widget** | Minimalist `25:00` Focus & `5m/15m` Break countdown timer pill | ~12 MB RAM | [View Repo](https://github.com/OmShivamR24/focus-widget) |

# 🖥️ Win-Resources-Widget

An ultra-lightweight, native floating system resource monitor for **Windows 11**. Built purely with PowerShell and native Windows Win32 APIs (`user32.dll`, `gdi32.dll`, `kernel32.dll`, & `psapi.dll`), it delivers an instant, always-on-top resource readout in the bottom-right corner with zero third-party dependencies, background services, or disk I/O overhead.

---

## ✨ Key Features

* **True 32-Bit Per-Pixel Alpha Rendering:** Uses native `UpdateLayeredWindow` (`user32.dll`) to draw crisp, anti-aliased GDI+ vector typography with rounded corners—eliminating jagged edges and ensuring 100% reliable click detection across the entire widget bounds.
* **Ultra-Lightweight Footprint:** Runs purely in-memory with **~15 MB RAM**, **0.0% idle CPU**, and **zero disk reads/writes** after launch.
* **Zero-Lag Native Engine:** Queries `kernel32.dll` (`GlobalMemoryStatusEx`) for sub-millisecond memory reads and uses single-pass .NET process aggregation for instant dropdown expansion.
* **Two Distinct Display Modes:**
  * **Glass Pill Mode (Default):** Translucent dark slate rounded pill (`#18181B`) with a hairline border and nested opacity presets (`100%`, `85%`, `65%`, `45%`).
  * **Text-Only High-Contrast Mode:** Dissolves the background pill completely while retaining an invisible hit-box, rendering bold **Electric Cyan**, **Gold-Amber**, and **Neon Coral** text framed by a subtle dark contrast halo so it pops over both bright white documents and dark wallpapers.
* **Instant Click-to-Expand Top Processes:** Left-click (or single tap) to immediately reveal the **Top 3 RAM** (and optionally **Top 3 CPU**) consumers. Process enumeration runs strictly on demand when expanded.
* **One-Click RAM Trimming:** Flush stale cached working-set memory from background apps via `Trim Unused RAM` (`psapi.dll`).
* **100% Trackpad & Laptop Compliant:** Every action is accessible via standard single-tap (`Left-Click`) and two-finger tap (`Right-Click`) menus.

Smart Auto-Trim RAM Engine
* **Configurable Automatic Trimming (`Right-Click` -> `Auto-Trim RAM`):** Keeps memory usage in check without manual intervention using two independent triggers:
  * **High-Load Threshold Trigger:** Automatically flushes stale working-set memory (`psapi.dll` `EmptyWorkingSet`) when system RAM reaches **`>= 85%`** *(Recommended)* or **`>= 90%`**, protected by a **60-second cooldown** to prevent trim-and-reload loops.
  * **Periodic Interval Trigger:** Optionally trims unused cached memory on a fixed schedule (**Every 5, 15, 30, or 60 mins**).
* **Performance-Safe Design:** Disabled by default to preserve Windows' native standby cache; threshold-only mode avoids unnecessary SSD pagefile writes and active-app micro-stutters.

---

## 📂 Project Structure

```text
win-resources-widget/
├── RAM_Monitor.ps1          # Core Win32 Layered Window + GDI+ resource widget
├── Launch_RAM_Widget.vbs    # Silent wrapper to launch without a flashing console window
├── README.md                # Project documentation
└── LICENSE                  # MIT License
```

---

## 🚀 Setup & Installation

### 1. Manual Launch (Silent)
Double-click `Launch_RAM_Widget.vbs` to launch the widget silently in the bottom-right corner of your screen.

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
| **Expand / Collapse Top 3 Apps** | `Left-Click` (single tap) anywhere on the widget |
| **Free Unused Cached Memory** | `Right-Click` (two-finger tap) → **`Trim Unused RAM`** |
| **Toggle `RAM \| CPU` Dual View** | `Right-Click` → **`Show CPU Load`** *(also supports `Middle-Click`)* |
| **Switch to Frameless Neon Text** | `Right-Click` → **`Text-Only (No Background)`** |
| **Adjust Pill Transparency** | `Right-Click` → **`Opacity`** → Select **100%**, **85%**, **65%**, or **45%** |
| **Exit Widget** | `Right-Click` → **`Close Widget`** |

---

## ⚙️ Technical Notes

* **Stateless by Design:** Preferences reset to lightweight defaults on reboot to eliminate configuration file parsing and SSD I/O.
* **ASCII-Safe Source:** Written exclusively with standard ASCII characters to guarantee compatibility across all Windows locales and PowerShell 5.1 encodings.
* **Customizing Screen Offset:** Adjust the `- 10` pixel offsets on the `$x` and `$y` lines inside `RAM_Monitor.ps1` to nudge the widget closer to or further from the screen edges.

---

## 📄 License

Distributed under the MIT License. See `LICENSE` for more information.
