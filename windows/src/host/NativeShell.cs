using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace ViceRadioWin
{
    public static class NativeShell
    {
        public const int WM_HOTKEY = 0x0312;
        public const int WS_EX_TOOLWINDOW = 0x00000080;
        public const int WS_EX_TOPMOST = 0x00000008;
        public const int SW_SHOWNOACTIVATE = 4;
        public const int SW_SHOW = 5;
        public const int SW_HIDE = 0;

        public const uint MOD_ALT = 0x0001;
        public const uint MOD_CONTROL = 0x0002;
        public const uint MOD_SHIFT = 0x0004;
        public const uint MOD_WIN = 0x0008;
        public const uint MOD_NOREPEAT = 0x4000;

        public const int DWMWA_USE_IMMERSIVE_DARK_MODE_OLD = 19;
        public const int DWMWA_USE_IMMERSIVE_DARK_MODE = 20;
        public const int DWMWA_WINDOW_CORNER_PREFERENCE = 33;
        public const int DWMWA_CAPTION_COLOR = 35;
        public const int DWMWA_TEXT_COLOR = 36;
        public const int DWMWCP_DONOTROUND = 1;

        [StructLayout(LayoutKind.Sequential)]
        public struct MARGINS
        {
            public int Left;
            public int Right;
            public int Top;
            public int Bottom;
        }

        [StructLayout(LayoutKind.Sequential)]
        public struct POINT
        {
            public int X;
            public int Y;
        }

        [StructLayout(LayoutKind.Sequential)]
        public struct RECT
        {
            public int Left;
            public int Top;
            public int Right;
            public int Bottom;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct AccentPolicy
        {
            public int AccentState;
            public int AccentFlags;
            public uint GradientColor;
            public int AnimationId;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct WindowCompositionAttributeData
        {
            public int Attribute;
            public IntPtr Data;
            public int SizeOfData;
        }

        [DllImport("dwmapi.dll")]
        public static extern int DwmExtendFrameIntoClientArea(IntPtr hwnd, ref MARGINS margins);

        [DllImport("dwmapi.dll")]
        public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);

        [DllImport("user32.dll")]
        private static extern int SetWindowCompositionAttribute(IntPtr hwnd, ref WindowCompositionAttributeData data);

        [DllImport("user32.dll")]
        public static extern bool RegisterHotKey(IntPtr hWnd, int id, uint fsModifiers, uint vk);

        [DllImport("user32.dll")]
        public static extern bool UnregisterHotKey(IntPtr hWnd, int id);

        [DllImport("user32.dll")]
        public static extern short GetAsyncKeyState(int vKey);

        public static bool IsKeyPressed(uint vk)
        {
            if (vk == 0) return false;
            return (GetAsyncKeyState((int)vk) & 0x8000) != 0;
        }

        [DllImport("user32.dll")]
        public static extern bool GetCursorPos(out POINT lpPoint);

        [DllImport("user32.dll")]
        public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);

        [DllImport("user32.dll")]
        public static extern bool SetForegroundWindow(IntPtr hWnd);

        [DllImport("user32.dll")]
        private static extern IntPtr GetForegroundWindow();

        [DllImport("user32.dll")]
        private static extern IntPtr GetDesktopWindow();

        [DllImport("user32.dll")]
        private static extern IntPtr GetShellWindow();

        [DllImport("user32.dll")]
        private static extern bool GetWindowRect(IntPtr hWnd, out RECT lpRect);

        [DllImport("user32.dll", CharSet = CharSet.Auto)]
        private static extern int GetClassName(IntPtr hWnd, System.Text.StringBuilder lpClassName, int nMaxCount);

        public static List<Screen> GetOrderedScreens()
        {
            var list = new List<Screen>();
            try
            {
                Screen[] all = Screen.AllScreens;
                if (all != null && all.Length > 0)
                {
                    list.AddRange(all);
                    // Screen 1 = PrimaryScreen first, then sorted left-to-right, top-to-bottom
                    list.Sort(delegate(Screen a, Screen b)
                    {
                        if (a.Primary != b.Primary) return a.Primary ? -1 : 1;
                        if (a.Bounds.Left != b.Bounds.Left) return a.Bounds.Left.CompareTo(b.Bounds.Left);
                        return a.Bounds.Top.CompareTo(b.Bounds.Top);
                    });
                }
            }
            catch { }
            if (list.Count == 0 && Screen.PrimaryScreen != null)
            {
                list.Add(Screen.PrimaryScreen);
            }
            return list;
        }

        public static List<ScreenDescriptor> GetScreenDescriptors()
        {
            var ordered = GetOrderedScreens();
            var result = new List<ScreenDescriptor>(ordered.Count);
            for (int i = 0; i < ordered.Count; i++)
            {
                Screen s = ordered[i];
                result.Add(new ScreenDescriptor
                {
                    id = "screen:" + i,
                    index = i,
                    number = i + 1,
                    isPrimary = s.Primary,
                    width = s.Bounds.Width,
                    height = s.Bounds.Height,
                    left = s.Bounds.Left,
                    top = s.Bounds.Top,
                    deviceName = s.DeviceName ?? ("DISPLAY" + (i + 1))
                });
            }
            return result;
        }

        public static Screen ResolveTargetScreen(string spec)
        {
            var ordered = GetOrderedScreens();
            if (ordered.Count == 0) return Screen.PrimaryScreen;

            if (!string.IsNullOrWhiteSpace(spec))
            {
                string trimmed = spec.Trim();
                if (trimmed.Equals("cursor", StringComparison.OrdinalIgnoreCase))
                {
                    return Screen.FromPoint(GetMousePosition());
                }
                if (trimmed.StartsWith("screen:", StringComparison.OrdinalIgnoreCase))
                {
                    int idx;
                    if (int.TryParse(trimmed.Substring(7).Trim(), out idx) && idx >= 0 && idx < ordered.Count)
                    {
                        return ordered[idx];
                    }
                }
            }
            // Default: Screen 1 (Primary monitor)
            return ordered[0];
        }

        public static bool IsForegroundFullscreenOnScreen(Screen scr, IntPtr ignoreHwnd)
        {
            if (scr == null) return false;
            try
            {
                IntPtr fg = GetForegroundWindow();
                if (fg == IntPtr.Zero || fg == ignoreHwnd || fg == GetDesktopWindow() || fg == GetShellWindow())
                {
                    return false;
                }
                var sb = new System.Text.StringBuilder(64);
                GetClassName(fg, sb, sb.Capacity);
                string cls = sb.ToString();
                if (cls == "Progman" || cls == "WorkerW" || cls == "Shell_TrayWnd" || cls == "Shell_SecondaryTrayWnd")
                {
                    return false;
                }
                RECT r;
                if (!GetWindowRect(fg, out r)) return false;
                Rectangle b = scr.Bounds;
                return r.Left <= b.Left && r.Top <= b.Top && r.Right >= b.Right && r.Bottom >= b.Bottom;
            }
            catch
            {
                return false;
            }
        }

        [DllImport("user32.dll")]
        public static extern bool SetProcessDpiAwarenessContext(IntPtr dpiContext);

        [DllImport("user32.dll")]
        public static extern bool SetProcessDPIAware();

        [DllImport("kernel32.dll")]
        private static extern IntPtr GetCurrentProcess();

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool SetProcessWorkingSetSizeEx(IntPtr hProcess, IntPtr dwMinimumWorkingSetSize, IntPtr dwMaximumWorkingSetSize, uint flags);

        public static string GetCurrentProcessArchTag()
        {
            try
            {
                Architecture arch = RuntimeInformation.ProcessArchitecture;
                if (arch == Architecture.Arm64) return "arm64";
                if (arch == Architecture.X64) return "x64";
                if (arch == Architecture.X86) return "x86";
                if (arch == Architecture.Arm) return "arm";
            }
            catch { }
            return IntPtr.Size == 8 ? "x64" : "x86";
        }

        public static string ResolveWebView2LoaderDir(string appDir)
        {
            try
            {
                string arch = GetCurrentProcessArchTag();
                string primary = Path.Combine(appDir, "runtimes", "win-" + arch, "native");
                if (File.Exists(Path.Combine(primary, "WebView2Loader.dll")))
                {
                    return primary;
                }
                string fallback = Path.Combine(appDir, "runtimes", "win-x64", "native");
                if (File.Exists(Path.Combine(fallback, "WebView2Loader.dll")))
                {
                    return fallback;
                }
            }
            catch { }
            return null;
        }

        public static void TrimProcessWorkingSet()
        {
            try
            {
                SetProcessWorkingSetSizeEx(GetCurrentProcess(), new IntPtr(-1), new IntPtr(-1), 0);
            }
            catch { }
        }

        public static void EnablePerMonitorDpiAwareness()
        {
            try
            {
                if (!SetProcessDpiAwarenessContext(new IntPtr(-4)))
                {
                    SetProcessDPIAware();
                }
            }
            catch
            {
                try { SetProcessDPIAware(); } catch { }
            }
        }

        [DllImport("user32.dll")]
        private static extern uint GetDpiForWindow(IntPtr hwnd);

        public static float GetDpiScale(IntPtr hwnd)
        {
            try
            {
                if (hwnd != IntPtr.Zero)
                {
                    uint dpi = GetDpiForWindow(hwnd);
                    if (dpi >= 96 && dpi <= 480) return dpi / 96.0f;
                }
            }
            catch { }
            try
            {
                using (Graphics g = Graphics.FromHwnd(IntPtr.Zero))
                {
                    if (g.DpiX >= 96f) return g.DpiX / 96.0f;
                }
            }
            catch { }
            return 1.0f;
        }

        public static bool IsSystemDarkMode()
        {
            try
            {
                using (var key = Microsoft.Win32.Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize"))
                {
                    if (key != null)
                    {
                        object v = key.GetValue("AppsUseLightTheme");
                        if (v != null) return Convert.ToInt32(v) == 0;
                    }
                }
            }
            catch { }
            return true;
        }

        public static void ApplySystemThemeTitleBar(IntPtr hwnd)
        {
            bool dark = IsSystemDarkMode();
            try
            {
                int val = dark ? 1 : 0;
                if (DwmSetWindowAttribute(hwnd, DWMWA_USE_IMMERSIVE_DARK_MODE, ref val, sizeof(int)) != 0)
                {
                    DwmSetWindowAttribute(hwnd, DWMWA_USE_IMMERSIVE_DARK_MODE_OLD, ref val, sizeof(int));
                }
                // Windows 11 explicit caption & text color (COLORREF = 0x00BBGGRR) so accent-colored titlebars don't clash
                int captionColor = dark ? 0x001E1518 : 0x00F6F4F3;
                int textColor = dark ? 0x00ECF0F2 : 0x001A1618;
                DwmSetWindowAttribute(hwnd, DWMWA_CAPTION_COLOR, ref captionColor, sizeof(int));
                DwmSetWindowAttribute(hwnd, DWMWA_TEXT_COLOR, ref textColor, sizeof(int));
            }
            catch { }
        }

        public static void ApplyFullscreenBlurBehind(IntPtr hwnd, bool enable, double dimAlpha)
        {
            try
            {
                var m = new MARGINS { Left = -1, Right = -1, Top = -1, Bottom = -1 };
                DwmExtendFrameIntoClientArea(hwnd, ref m);
                int pref = DWMWCP_DONOTROUND;
                DwmSetWindowAttribute(hwnd, DWMWA_WINDOW_CORNER_PREFERENCE, ref pref, sizeof(int));

                // ACCENT_ENABLE_ACRYLICBLURBEHIND = 4, ACCENT_DISABLED = 0
                byte a = (byte)Math.Max(18, Math.Min(200, (int)(dimAlpha * 255.0)));
                // ABGR format: alpha | blue | green | red
                uint color = ((uint)a << 24) | 0x00100C0B;
                var accent = new AccentPolicy
                {
                    AccentState = enable ? 4 : 0,
                    AccentFlags = enable ? 2 : 0,
                    GradientColor = enable ? color : 0,
                    AnimationId = 0
                };
                int size = Marshal.SizeOf(accent);
                IntPtr ptr = Marshal.AllocHGlobal(size);
                try
                {
                    Marshal.StructureToPtr(accent, ptr, false);
                    var data = new WindowCompositionAttributeData
                    {
                        Attribute = 19, // WCA_ACCENT_POLICY
                        Data = ptr,
                        SizeOfData = size
                    };
                    SetWindowCompositionAttribute(hwnd, ref data);
                }
                finally
                {
                    Marshal.FreeHGlobal(ptr);
                }
            }
            catch { }
        }

        public static Point GetMousePosition()
        {
            POINT pt;
            if (GetCursorPos(out pt)) return new Point(pt.X, pt.Y);
            return Cursor.Position;
        }

        public static bool ParseHotkey(string spec, out uint modifiers, out uint vk)
        {
            modifiers = 0;
            vk = 0;
            if (string.IsNullOrWhiteSpace(spec)) return false;

            string[] parts = spec.Split(new char[] { '+' }, StringSplitOptions.RemoveEmptyEntries);
            if (parts.Length == 0) return false;

            for (int i = 0; i < parts.Length; i++)
            {
                string tok = parts[i].Trim();
                string upper = tok.ToUpperInvariant();
                if (upper == "ALT") { modifiers |= MOD_ALT; continue; }
                if (upper == "CTRL" || upper == "CONTROL") { modifiers |= MOD_CONTROL; continue; }
                if (upper == "SHIFT") { modifiers |= MOD_SHIFT; continue; }
                if (upper == "WIN" || upper == "META") { modifiers |= MOD_WIN; continue; }

                vk = KeyNameToVk(upper);
            }
            return vk != 0;
        }

        private static uint KeyNameToVk(string key)
        {
            if (key.Length == 1)
            {
                char c = key[0];
                if (c >= 'A' && c <= 'Z') return (uint)c;
                if (c >= '0' && c <= '9') return (uint)c;
                if (c == '[') return 0xDB;
                if (c == ']') return 0xDD;
                if (c == ';') return 0xBA;
                if (c == ',') return 0xBC;
                if (c == '.') return 0xBE;
                if (c == '/') return 0xBF;
                if (c == '`') return 0xC0;
                if (c == '-') return 0xBD;
                if (c == '=') return 0xBB;
            }
            if (key == "LEFT" || key == "ARROWLEFT") return 0x25;
            if (key == "UP" || key == "ARROWUP") return 0x26;
            if (key == "RIGHT" || key == "ARROWRIGHT") return 0x27;
            if (key == "DOWN" || key == "ARROWDOWN") return 0x28;
            if (key == "SPACE") return 0x20;
            if (key == "TAB") return 0x09;
            if (key == "ENTER" || key == "RETURN") return 0x0D;
            if (key == "ESC" || key == "ESCAPE") return 0x1B;
            if (key == "BACKSPACE") return 0x08;
            if (key == "HOME") return 0x24;
            if (key == "END") return 0x23;
            if (key == "PAGEUP") return 0x21;
            if (key == "PAGEDOWN") return 0x22;
            if (key.StartsWith("F") && key.Length <= 3)
            {
                int fn;
                if (int.TryParse(key.Substring(1), out fn) && fn >= 1 && fn <= 24)
                {
                    return (uint)(0x70 + fn - 1);
                }
            }
            return 0;
        }

        public static string PickFolderModern(IntPtr ownerHwnd, string title)
        {
            try
            {
                var dialog = (IFileOpenDialog)new FileOpenDialogRCW();
                try
                {
                    uint options;
                    dialog.GetOptions(out options);
                    dialog.SetOptions(options | 0x00000020 | 0x00000040);
                    if (!string.IsNullOrEmpty(title)) dialog.SetTitle(title);

                    int hr = dialog.Show(ownerHwnd);
                    if (hr == 0)
                    {
                        IShellItem item;
                        dialog.GetResult(out item);
                        if (item != null)
                        {
                            try
                            {
                                IntPtr psz;
                                item.GetDisplayName(0x80058000, out psz);
                                if (psz != IntPtr.Zero)
                                {
                                    try { return Marshal.PtrToStringUni(psz); }
                                    finally { Marshal.FreeCoTaskMem(psz); }
                                }
                            }
                            finally { Marshal.ReleaseComObject(item); }
                        }
                    }
                    return null;
                }
                finally { Marshal.ReleaseComObject(dialog); }
            }
            catch
            {
                using (var fbd = new FolderBrowserDialog())
                {
                    fbd.Description = title;
                    if (fbd.ShowDialog() == DialogResult.OK) return fbd.SelectedPath;
                    return null;
                }
            }
        }

        [ComImport]
        [Guid("DC1C5A9C-E88A-4dde-A5A1-60F82A20AEF7")]
        private class FileOpenDialogRCW { }

        [ComImport]
        [Guid("42f85136-db7e-439c-85f1-e4075d135fc8")]
        [InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        private interface IFileOpenDialog
        {
            [PreserveSig] int Show([In] IntPtr parent);
            void SetFileTypes();
            void SetFileTypeIndex([In] uint iFileType);
            void GetFileTypeIndex(out uint piFileType);
            void Advise();
            void Unadvise([In] uint dwCookie);
            void SetOptions([In] uint fos);
            void GetOptions(out uint pfos);
            void SetDefaultFolder(IShellItem psi);
            void SetFolder(IShellItem psi);
            void GetFolder(out IShellItem ppsi);
            void GetCurrentSelection(out IShellItem ppsi);
            void SetFileName([In, MarshalAs(UnmanagedType.LPWStr)] string pszName);
            void GetFileName([MarshalAs(UnmanagedType.LPWStr)] out string pszName);
            void SetTitle([In, MarshalAs(UnmanagedType.LPWStr)] string pszTitle);
            void SetOkButtonLabel([In, MarshalAs(UnmanagedType.LPWStr)] string pszText);
            void SetFileNameLabel([In, MarshalAs(UnmanagedType.LPWStr)] string pszLabel);
            void GetResult(out IShellItem ppsi);
            void AddPlace(IShellItem psi, int alignment);
            void SetDefaultExtension([In, MarshalAs(UnmanagedType.LPWStr)] string pszDefaultExtension);
            void Close([MarshalAs(UnmanagedType.Error)] int hr);
            void SetClientGuid([In] ref Guid guid);
            void ClearClientData();
            void SetFilter(IntPtr pFilter);
        }

        [ComImport]
        [Guid("43826D1E-E718-42EE-BC55-A1E261C37BFE")]
        [InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        private interface IShellItem
        {
            void BindToHandler();
            void GetParent();
            void GetDisplayName([In] uint sigdnName, out IntPtr ppszName);
            void GetAttributes();
            void Compare();
        }
    }
}
