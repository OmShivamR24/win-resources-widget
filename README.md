
## Step 1: Create the Shortcut

1. Right-click an empty spot on your Desktop, hover over New, and click Shortcut.
2. Paste this exact command into the location box (replace YourUsername with your actual Windows account name):

Script : 
powershell.exe -WindowStyle Hidden -ExecutionPolicy Bypass -File "C:\Users\YourUsername\Desktop\RAM_Monitor.ps1"

3. Click Next, name it RAM Widget, and click Finish.


## Step 2: Run It

Double-click your new RAM Widget shortcut. The blue console window will stay completely hidden, and your floating numbers will appear in the top-left corner of your screen within 2 seconds.

## How to CLOSE

1. Hover over the number and press right click
OR
2. Press Left Click over the widget and press Alt+F4

--------------------------------------------------------------------------------------------------------------

## ✨ Interactive Features (v2.0 Update)

The widget now acts as an interactive mini-dashboard while keeping its ultra-lightweight footprint (~15 MB RAM, near-zero idle CPU).

### 1. Expandable Top 3 RAM Processes
* **Left-Click** anywhere on the pill (`[^]`) to smoothly expand the card upward and reveal the **Top 3 memory-consuming processes** currently running on your system (measured in MB).
* **Left-Click** again (`[v]`) to collapse it back into the compact single-line pill.
* *Performance Note:* Process querying only runs while the card is expanded, ensuring zero extra background overhead during normal use.

### 2. Live Opacity & Quick-Exit Menu
* **Right-Click** anywhere on the widget to open the quick-settings context menu:
  * **Opacity: 100% (Solid)** – Full contrast for bright environments
  * **Opacity: 85% (Balanced)** – Default subtle translucent look
  * **Opacity: 65% (Glass)** – Blends smoothly into your wallpaper or active windows
  * **Opacity: 45% (Ghost)** – Minimalist, barely-there overlay
  * **Close Widget** – Cleanly terminates the widget without needing Task Manager

### 3. Smart Status Indicators & Native Styling
* **Dynamic Color Thresholds:** Text automatically shifts from **Mint Green** (`< 65%`), to **Warm Amber** (`65% – 84%`), to **Soft Red** (`>= 85%`) based on real-time memory load.
* **Windows 11 DWM Integration:** Uses native Desktop Window Manager (`dwmapi.dll`) attributes for smooth rounded corners and a subtle hairline border.
* **ASCII-Safe Encoding:** Built purely with standard ASCII characters to prevent PowerShell parser/encoding errors across all Windows locales.

---

### Controls Cheat Sheet (Trackpad & Mouse Friendly)

| Action | Trigger |
| :--- | :--- |
| **Expand / Collapse Top Processes** | `Left-Click` (or single trackpad tap) on the widget |
| **Toggle `RAM | CPU` Dual View** | `Right-Click` (two-finger tap) -> **`Show CPU Load`** *(also supports `Middle-Click`)* |
| **Trim Unused Cached RAM** | `Right-Click` -> **`Trim Unused RAM`** |
| **Adjust Opacity / Close Widget** | `Right-Click` menu (active settings show a checkmark) |

