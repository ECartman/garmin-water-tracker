Add-Type -AssemblyName System.Drawing
Add-Type @"
using System; using System.Text; using System.Collections.Generic; using System.Runtime.InteropServices;
public struct WindowRect { public int Left, Top, Right, Bottom; }
public struct ScreenPoint { public int X, Y; }
public static class Sim {
  delegate bool Visitor(IntPtr window, IntPtr data);
  [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr parent, Visitor visitor, IntPtr data);
  [DllImport("user32.dll")] static extern bool EnumWindows(Visitor visitor, IntPtr data);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window, out uint pid);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr window);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr window, StringBuilder text, int max);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr window, out WindowRect rect);
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr window, IntPtr dc, uint flags);
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] static extern bool ScreenToClient(IntPtr window, ref ScreenPoint point);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr window, uint message, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] public static extern IntPtr GetMenu(IntPtr window);
  [DllImport("user32.dll")] static extern int GetMenuItemCount(IntPtr menu);
  [DllImport("user32.dll")] static extern IntPtr GetSubMenu(IntPtr menu, int index);
  [DllImport("user32.dll")] static extern uint GetMenuItemID(IntPtr menu, int index);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetMenuString(IntPtr menu, uint item, StringBuilder text, int max, uint flags);
  public static string Title(IntPtr window) { var text = new StringBuilder(256); GetWindowText(window, text, 256); return text.ToString(); }
  public static List<IntPtr> TopWindows(uint wanted) { var found = new List<IntPtr>(); EnumWindows((w, d) => { uint pid; GetWindowThreadProcessId(w, out pid); if (pid == wanted && IsWindowVisible(w)) found.Add(w); return true; }, IntPtr.Zero); return found; }
  public static List<IntPtr> Children(IntPtr parent) { var found = new List<IntPtr>(); EnumChildWindows(parent, (w, d) => { found.Add(w); return true; }, IntPtr.Zero); return found; }
  public static void DumpMenu(IntPtr menu, string path, List<string> output) { for (int i = 0; i < GetMenuItemCount(menu); i++) { var text = new StringBuilder(256); GetMenuString(menu, (uint)i, text, 256, 0x400); var sub = GetSubMenu(menu, i); if (sub != IntPtr.Zero) DumpMenu(sub, path + "/" + text, output); else if (text.Length > 0) output.Add(GetMenuItemID(menu, i) + " " + path + "/" + text); } }
  public static void Tap(IntPtr top, int x, int y) { WindowRect r; GetWindowRect(top, out r); int sx = r.Left + x, sy = r.Top + y; IntPtr best = top; long area = long.MaxValue; foreach (var child in Children(top)) { WindowRect c; GetWindowRect(child, out c); long size = (long)(c.Right - c.Left) * (c.Bottom - c.Top); if (IsWindowVisible(child) && sx >= c.Left && sx < c.Right && sy >= c.Top && sy < c.Bottom && size <= area) { best = child; area = size; } } var p = new ScreenPoint { X = sx, Y = sy }; ScreenToClient(best, ref p); var l = (IntPtr)((p.Y << 16) | (p.X & 0xffff)); PostMessage(best, 0x200, IntPtr.Zero, l); PostMessage(best, 0x201, (IntPtr)1, l); System.Threading.Thread.Sleep(80); PostMessage(best, 0x202, IntPtr.Zero, l); }
}
"@
[void][Sim]::SetProcessDPIAware()
function Save-Window($window, $path) {
  $rect = New-Object WindowRect; [void][Sim]::GetWindowRect($window,[ref]$rect)
  $bitmap = New-Object Drawing.Bitmap ($rect.Right-$rect.Left),($rect.Bottom-$rect.Top)
  $graphics = [Drawing.Graphics]::FromImage($bitmap); $dc = $graphics.GetHdc(); [void][Sim]::PrintWindow($window,$dc,2); $graphics.ReleaseHdc($dc); $graphics.Dispose()
  $bitmap.Save($path); $bitmap.Dispose()
}
$window = (Get-Process -Name simulator).MainWindowHandle
function Save-Sheet($names, $path) {
  $sheet = New-Object Drawing.Bitmap (480*$names.Count),480; $graphics = [Drawing.Graphics]::FromImage($sheet); $slot = 0
  foreach ($name in $names) { $image = [Drawing.Image]::FromFile("$scratch\$name.png"); $graphics.DrawImage($image,(New-Object Drawing.Rectangle ($slot*480),0,480,480),(New-Object Drawing.Rectangle 87,243,480,480),'Pixel'); $image.Dispose(); $slot++ }
  $sheet.Save($path); $graphics.Dispose(); $sheet.Dispose()
}
