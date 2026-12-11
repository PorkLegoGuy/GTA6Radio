using System;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Globalization;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Threading.Tasks;
using System.Windows.Forms;
using Microsoft.Win32;

namespace ViceRadioSetup
{
    internal static class SetupProgram
    {
        private const string AppName = "Vice Radio";
        private const string AppVersion = "1.0.16";
        private const string UninstallRegKey = @"Software\Microsoft\Windows\CurrentVersion\Uninstall\ViceRadio";
        private const string StartupRegKey = @"Software\Microsoft\Windows\CurrentVersion\Run";

        [DllImport("user32.dll")]
        private static extern bool SetProcessDpiAwarenessContext(IntPtr dpiContext);

        [DllImport("user32.dll")]
        private static extern bool SetProcessDPIAware();

        [DllImport("user32.dll")]
        private static extern uint GetDpiForWindow(IntPtr hwnd);

        [STAThread]
        private static void Main(string[] args)
        {
            try
            {
                if (!SetProcessDpiAwarenessContext(new IntPtr(-4))) SetProcessDPIAware();
            }
            catch
            {
                try { SetProcessDPIAware(); } catch { }
            }

            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);

            bool silent = false;
            bool uninstall = false;
            string customDir = null;

            for (int i = 0; i < args.Length; i++)
            {
                string a = args[i];
                if (a.Equals("/S", StringComparison.OrdinalIgnoreCase) || a.Equals("--silent", StringComparison.OrdinalIgnoreCase)) silent = true;
                else if (a.Equals("--uninstall", StringComparison.OrdinalIgnoreCase) || a.Equals("/U", StringComparison.OrdinalIgnoreCase)) uninstall = true;
                else if (a.StartsWith("--dir=", StringComparison.OrdinalIgnoreCase)) customDir = a.Substring(6).Trim('"');
            }

            if (uninstall)
            {
                RunUninstall(silent);
                return;
            }

            string existingDir = DetectExistingInstallDir();
            bool isUpgrade = !string.IsNullOrEmpty(existingDir);
            string defaultDir = customDir ?? existingDir ?? Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "Programs",
                "ViceRadio"
            );

            if (silent)
            {
                PerformInstall(defaultDir, true, false, false, null);
                return;
            }

            Application.Run(new InstallerForm(defaultDir, isUpgrade));
        }

        public static string DetectExistingInstallDir()
        {
            // 1. Check Uninstall Registry key (handles custom paths like D:\ViceRadio!)
            try
            {
                using (RegistryKey key = Registry.CurrentUser.OpenSubKey(UninstallRegKey))
                {
                    if (key != null)
                    {
                        string loc = key.GetValue("InstallLocation") as string;
                        if (!string.IsNullOrWhiteSpace(loc))
                        {
                            loc = loc.Trim().Trim('"').TrimEnd('\\');
                            if (Directory.Exists(loc) && File.Exists(Path.Combine(loc, "ViceRadio.exe")))
                            {
                                return loc;
                            }
                        }
                    }
                }
            }
            catch { }

            // 2. Check currently running ViceRadio process location
            try
            {
                foreach (var p in Process.GetProcessesByName("ViceRadio"))
                {
                    try
                    {
                        string exe = p.MainModule.FileName;
                        if (!string.IsNullOrWhiteSpace(exe))
                        {
                            string dir = Path.GetDirectoryName(exe);
                            if (!string.IsNullOrWhiteSpace(dir) && Directory.Exists(dir)) return dir;
                        }
                    }
                    catch { }
                }
            }
            catch { }

            // 3. Check Startup registry entry
            try
            {
                using (RegistryKey key = Registry.CurrentUser.OpenSubKey(StartupRegKey))
                {
                    if (key != null)
                    {
                        string cmd = key.GetValue("ViceRadio") as string;
                        if (!string.IsNullOrWhiteSpace(cmd))
                        {
                            string cleaned = cmd.Trim();
                            if (cleaned.StartsWith("\""))
                            {
                                int endQ = cleaned.IndexOf('"', 1);
                                if (endQ > 1) cleaned = cleaned.Substring(1, endQ - 1);
                            }
                            else
                            {
                                int sp = cleaned.IndexOf(' ');
                                if (sp > 0) cleaned = cleaned.Substring(0, sp);
                            }
                            string dir = Path.GetDirectoryName(cleaned);
                            if (!string.IsNullOrWhiteSpace(dir) && Directory.Exists(dir) && File.Exists(Path.Combine(dir, "ViceRadio.exe")))
                            {
                                return dir;
                            }
                        }
                    }
                }
            }
            catch { }

            // 4. Check Desktop shortcut target
            try
            {
                string desktopLnk = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), AppName + ".lnk");
                if (File.Exists(desktopLnk))
                {
                    Type shellType = Type.GetTypeFromProgID("WScript.Shell");
                    object shell = Activator.CreateInstance(shellType);
                    object sc = shellType.InvokeMember("CreateShortcut", BindingFlags.InvokeMethod, null, shell, new object[] { desktopLnk });
                    string target = sc.GetType().InvokeMember("TargetPath", BindingFlags.GetProperty, null, sc, null) as string;
                    Marshal.FinalReleaseComObject(sc);
                    Marshal.FinalReleaseComObject(shell);
                    if (!string.IsNullOrWhiteSpace(target) && File.Exists(target))
                    {
                        return Path.GetDirectoryName(target);
                    }
                }
            }
            catch { }

            return null;
        }

        public static float GetDpiScale(IntPtr hwnd)
        {
            try
            {
                if (hwnd != IntPtr.Zero)
                {
                    uint d = GetDpiForWindow(hwnd);
                    if (d >= 96 && d <= 480) return d / 96.0f;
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
                using (RegistryKey key = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize"))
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

        public static bool IsChinese()
        {
            return CultureInfo.CurrentUICulture.Name.StartsWith("zh", StringComparison.OrdinalIgnoreCase);
        }

        public static void StopRunningViceRadio()
        {
            try
            {
                foreach (var p in Process.GetProcessesByName("ViceRadio"))
                {
                    try { p.Kill(); p.WaitForExit(3000); } catch { }
                }
            }
            catch { }
        }

        public static void PerformInstall(string installDir, bool createDesktopShortcut, bool launchAtStartup, bool launchAfter, Action<int, string> onProgress)
        {
            bool zh = IsChinese();
            if (onProgress != null) onProgress(10, zh ? "正在关闭已运行的旧版本…" : "Stopping running instance...");
            StopRunningViceRadio();

            if (!Directory.Exists(installDir)) Directory.CreateDirectory(installDir);

            // Clean up legacy single-arch WebView2Loader.dll when upgrading to Universal x64+ARM64 layout
            try
            {
                string legacyLoader = Path.Combine(installDir, "WebView2Loader.dll");
                if (File.Exists(legacyLoader)) File.Delete(legacyLoader);
            }
            catch { }

            if (onProgress != null) onProgress(25, zh ? "正在解压文件…" : "Extracting files...");
            Assembly asm = Assembly.GetExecutingAssembly();
            using (Stream res = asm.GetManifestResourceStream("payload.zip"))
            {
                if (res == null) throw new Exception("Installer payload.zip missing!");
                using (ZipArchive zip = new ZipArchive(res, ZipArchiveMode.Read))
                {
                    int total = Math.Max(1, zip.Entries.Count);
                    int idx = 0;
                    foreach (ZipArchiveEntry entry in zip.Entries)
                    {
                        idx++;
                        string target = Path.Combine(installDir, entry.FullName.Replace('/', Path.DirectorySeparatorChar));
                        if (string.IsNullOrEmpty(entry.Name))
                        {
                            if (!Directory.Exists(target)) Directory.CreateDirectory(target);
                        }
                        else
                        {
                            string dir = Path.GetDirectoryName(target);
                            if (!Directory.Exists(dir)) Directory.CreateDirectory(dir);
                            entry.ExtractToFile(target, true);
                        }
                        if (onProgress != null && (idx % 5 == 0 || idx == total))
                        {
                            int pct = 25 + (int)(55.0 * idx / total);
                            onProgress(pct, zh ? ("正在安装：" + entry.Name) : ("Installing: " + entry.Name));
                        }
                    }
                }
            }

            string exePath = Path.Combine(installDir, "ViceRadio.exe");
            string icoPath = Path.Combine(installDir, "assets", "ViceRadio.ico");
            string uninstallerPath = Path.Combine(installDir, "Uninstall.exe");

            if (onProgress != null) onProgress(85, zh ? "正在创建快捷方式与卸载入口…" : "Creating shortcuts & uninstaller...");
            try
            {
                string selfExe = Process.GetCurrentProcess().MainModule.FileName;
                if (!selfExe.Equals(uninstallerPath, StringComparison.OrdinalIgnoreCase))
                {
                    File.Copy(selfExe, uninstallerPath, true);
                }
            }
            catch { }

            string startMenuDir = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.Programs),
                AppName
            );
            if (!Directory.Exists(startMenuDir)) Directory.CreateDirectory(startMenuDir);
            CreateShortcut(Path.Combine(startMenuDir, AppName + ".lnk"), exePath, installDir, icoPath, "Vice Radio");
            CreateShortcut(Path.Combine(startMenuDir, (zh ? "卸载 Vice Radio.lnk" : "Uninstall Vice Radio.lnk")), uninstallerPath, installDir, icoPath, "Uninstall Vice Radio", "--uninstall");

            if (createDesktopShortcut)
            {
                string desktop = Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory);
                CreateShortcut(Path.Combine(desktop, AppName + ".lnk"), exePath, installDir, icoPath, "Vice Radio");
            }

            if (launchAtStartup)
            {
                try
                {
                    using (RegistryKey key = Registry.CurrentUser.OpenSubKey(StartupRegKey, true))
                    {
                        if (key != null) key.SetValue("ViceRadio", "\"" + exePath + "\" --minimized");
                    }
                }
                catch { }
            }

            RegisterUninstaller(installDir, exePath, icoPath, uninstallerPath);

            if (onProgress != null) onProgress(100, zh ? "安装完成" : "Installation complete");

            if (launchAfter && File.Exists(exePath))
            {
                try
                {
                    Process.Start(new ProcessStartInfo
                    {
                        FileName = exePath,
                        WorkingDirectory = installDir,
                        UseShellExecute = true
                    });
                }
                catch { }
            }
        }

        private static void CreateShortcut(string lnkPath, string targetPath, string workDir, string iconPath, string description, string args = "")
        {
            try
            {
                Type shellType = Type.GetTypeFromProgID("WScript.Shell");
                object shell = Activator.CreateInstance(shellType);
                object shortcut = shellType.InvokeMember("CreateShortcut", BindingFlags.InvokeMethod, null, shell, new object[] { lnkPath });
                Type scType = shortcut.GetType();
                scType.InvokeMember("TargetPath", BindingFlags.SetProperty, null, shortcut, new object[] { targetPath });
                scType.InvokeMember("WorkingDirectory", BindingFlags.SetProperty, null, shortcut, new object[] { workDir });
                scType.InvokeMember("Description", BindingFlags.SetProperty, null, shortcut, new object[] { description });
                if (!string.IsNullOrEmpty(args))
                {
                    scType.InvokeMember("Arguments", BindingFlags.SetProperty, null, shortcut, new object[] { args });
                }
                if (File.Exists(iconPath))
                {
                    scType.InvokeMember("IconLocation", BindingFlags.SetProperty, null, shortcut, new object[] { iconPath + ",0" });
                }
                scType.InvokeMember("Save", BindingFlags.InvokeMethod, null, shortcut, null);
                Marshal.FinalReleaseComObject(shortcut);
                Marshal.FinalReleaseComObject(shell);
            }
            catch { }
        }

        private static void RegisterUninstaller(string installDir, string exePath, string icoPath, string uninstallerPath)
        {
            try
            {
                long totalKb = 0;
                foreach (string f in Directory.GetFiles(installDir, "*", SearchOption.AllDirectories))
                {
                    totalKb += new FileInfo(f).Length / 1024;
                }
                using (RegistryKey key = Registry.CurrentUser.CreateSubKey(UninstallRegKey))
                {
                    if (key == null) return;
                    key.SetValue("DisplayName", AppName);
                    key.SetValue("DisplayVersion", AppVersion);
                    key.SetValue("Publisher", "PorkLegoGuy");
                    key.SetValue("InstallLocation", installDir);
                    key.SetValue("DisplayIcon", File.Exists(icoPath) ? icoPath : exePath);
                    key.SetValue("UninstallString", "\"" + uninstallerPath + "\" --uninstall");
                    key.SetValue("EstimatedSize", (int)Math.Max(1024, totalKb), RegistryValueKind.DWord);
                    key.SetValue("NoModify", 1, RegistryValueKind.DWord);
                    key.SetValue("NoRepair", 1, RegistryValueKind.DWord);
                }
            }
            catch { }
        }

        private static void RunUninstall(bool silent)
        {
            bool zh = IsChinese();
            if (!silent)
            {
                var res = MessageBox.Show(
                    zh ? "确定要卸载 Vice Radio 吗？（本地音频包不会被删除）"
                       : "Uninstall Vice Radio? (Local audio packs will not be deleted.)",
                    AppName,
                    MessageBoxButtons.YesNo,
                    MessageBoxIcon.Question
                );
                if (res != DialogResult.Yes) return;
            }

            StopRunningViceRadio();

            string installDir = AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\');
            try
            {
                using (RegistryKey key = Registry.CurrentUser.OpenSubKey(UninstallRegKey))
                {
                    if (key != null)
                    {
                        string regLoc = key.GetValue("InstallLocation") as string;
                        if (!string.IsNullOrEmpty(regLoc)) installDir = regLoc.TrimEnd('\\');
                    }
                }
            }
            catch { }

            try { Registry.CurrentUser.DeleteSubKeyTree(UninstallRegKey, false); } catch { }
            try
            {
                using (RegistryKey k = Registry.CurrentUser.OpenSubKey(StartupRegKey, true))
                {
                    if (k != null && k.GetValue("ViceRadio") != null) k.DeleteValue("ViceRadio", false);
                }
            }
            catch { }

            try
            {
                string desktopLnk = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), AppName + ".lnk");
                if (File.Exists(desktopLnk)) File.Delete(desktopLnk);
            }
            catch { }
            try
            {
                string smDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Programs), AppName);
                if (Directory.Exists(smDir)) Directory.Delete(smDir, true);
            }
            catch { }

            try
            {
                Process.Start(new ProcessStartInfo
                {
                    FileName = "cmd.exe",
                    Arguments = "/C timeout /t 2 /nobreak >nul & rmdir /s /q \"" + installDir + "\"",
                    WindowStyle = ProcessWindowStyle.Hidden,
                    CreateNoWindow = true
                });
            }
            catch { }

            if (!silent)
            {
                MessageBox.Show(
                    zh ? "Vice Radio 已卸载。" : "Vice Radio has been uninstalled.",
                    AppName,
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Information
                );
            }
        }
    }

    internal class InstallerForm : Form
    {
        private readonly bool zh = SetupProgram.IsChinese();
        private readonly bool dark = SetupProgram.IsSystemDarkMode();
        private readonly bool isUpgrade;
        private readonly float scale;

        private TextBox txtPath;
        private CheckBox chkDesktop;
        private CheckBox chkStartup;
        private CheckBox chkLaunch;
        private Button btnInstall;
        private Button btnBrowse;
        private ProgressBar progressBar;
        private Label lblStatus;
        private Point dragStart;
        private bool dragging = false;

        private int S(int px) { return (int)Math.Round(px * scale); }
        private Font PxFont(string family, float px, FontStyle style = FontStyle.Regular)
        {
            return new Font(family, px * scale, style, GraphicsUnit.Pixel);
        }

        public InstallerForm(string defaultDir, bool isUpgrade)
        {
            this.isUpgrade = isUpgrade;
            this.scale = SetupProgram.GetDpiScale(IntPtr.Zero);

            this.Text = "Vice Radio Setup";
            this.FormBorderStyle = FormBorderStyle.None;
            this.StartPosition = FormStartPosition.CenterScreen;
            this.AutoScaleMode = AutoScaleMode.None;
            this.ClientSize = new Size(S(540), S(416));
            this.BackColor = dark ? Color.FromArgb(20, 17, 25) : Color.FromArgb(248, 248, 251);
            this.ForeColor = dark ? Color.FromArgb(242, 240, 236) : Color.FromArgb(24, 24, 30);
            this.DoubleBuffered = true;

            try
            {
                using (Stream s = Assembly.GetExecutingAssembly().GetManifestResourceStream("ViceRadio.ico"))
                {
                    if (s != null) this.Icon = new Icon(s);
                }
            }
            catch { }

            BuildUI(defaultDir);
        }

        private void BuildUI(string defaultDir)
        {
            Color bg = this.BackColor;
            Color inputBg = dark ? Color.FromArgb(30, 26, 38) : Color.White;
            Color inputFg = dark ? Color.White : Color.FromArgb(24, 24, 30);
            Color mutedFg = dark ? Color.FromArgb(168, 164, 180) : Color.FromArgb(95, 95, 108);
            Color btnSecBg = dark ? Color.FromArgb(44, 38, 56) : Color.FromArgb(232, 232, 238);

            // Top draggable banner (100% HiDPI scaled!)
            Panel header = new Panel { Dock = DockStyle.Top, Height = S(108), BackColor = Color.Transparent };
            header.Paint += delegate(object s, PaintEventArgs e)
            {
                using (var br = new LinearGradientBrush(header.ClientRectangle, Color.FromArgb(255, 79, 122), Color.FromArgb(139, 61, 255), 18f))
                {
                    e.Graphics.FillRectangle(br, header.ClientRectangle);
                }
                int fadeH = S(44);
                using (var fade = new LinearGradientBrush(new Rectangle(0, header.Height - fadeH, header.Width, fadeH), Color.Transparent, bg, 90f))
                {
                    e.Graphics.FillRectangle(fade, new Rectangle(0, header.Height - fadeH, header.Width, fadeH));
                }
            };
            header.MouseDown += delegate(object s, MouseEventArgs e) { if (e.Button == MouseButtons.Left) { dragging = true; dragStart = e.Location; } };
            header.MouseMove += delegate(object s, MouseEventArgs e) { if (dragging) this.Location = new Point(this.Left + e.X - dragStart.X, this.Top + e.Y - dragStart.Y); };
            header.MouseUp += delegate { dragging = false; };

            Button btnClose = new Button
            {
                Text = "✕",
                FlatStyle = FlatStyle.Flat,
                ForeColor = Color.White,
                BackColor = Color.FromArgb(72, 0, 0, 0),
                Font = PxFont("Segoe UI", 13f, FontStyle.Regular),
                Size = new Size(S(34), S(30)),
                Location = new Point(S(496), S(10)),
                Cursor = Cursors.Hand
            };
            btnClose.FlatAppearance.BorderSize = 0;
            btnClose.Click += delegate { this.Close(); };
            header.Controls.Add(btnClose);

            PictureBox pic = new PictureBox { Size = new Size(S(56), S(56)), Location = new Point(S(24), S(22)), SizeMode = PictureBoxSizeMode.Zoom, BackColor = Color.Transparent };
            try
            {
                using (Stream s = Assembly.GetExecutingAssembly().GetManifestResourceStream("AppIcon.png"))
                {
                    if (s != null) pic.Image = Image.FromStream(s);
                }
            }
            catch { }
            header.Controls.Add(pic);

            Label lblTitle = new Label
            {
                Text = "VICE RADIO",
                Font = PxFont("Segoe UI", 22f, FontStyle.Bold),
                ForeColor = Color.White,
                BackColor = Color.Transparent,
                AutoSize = false,
                Size = new Size(S(380), S(32)),
                Location = new Point(S(92), S(22))
            };
            Label lblSub = new Label
            {
                Text = zh ? "GTA VI / GTA V 桌面电台客户端 (x64 / ARM64)" : "GTA VI / GTA V Desktop Radio (x64 / ARM64)",
                Font = PxFont("Microsoft YaHei UI", 13f, FontStyle.Regular),
                ForeColor = Color.FromArgb(245, 242, 250),
                BackColor = Color.Transparent,
                AutoSize = false,
                Size = new Size(S(390), S(24)),
                Location = new Point(S(94), S(56))
            };
            header.Controls.Add(lblTitle);
            header.Controls.Add(lblSub);
            this.Controls.Add(header);

            int padX = S(26);
            int contentW = S(488);
            int y = S(124);

            Label lblDir = new Label
            {
                Text = isUpgrade
                    ? (zh ? "安装位置（已自动识别现有版本路径）：" : "Install Location (existing installation detected):")
                    : (zh ? "安装位置：" : "Install Location:"),
                Font = PxFont("Microsoft YaHei UI", 13f, FontStyle.Bold),
                AutoSize = false,
                Size = new Size(contentW, S(24)),
                Location = new Point(padX, y)
            };
            this.Controls.Add(lblDir);

            y += S(28);
            txtPath = new TextBox
            {
                Text = defaultDir,
                Location = new Point(padX, y),
                Size = new Size(S(392), S(30)),
                BackColor = inputBg,
                ForeColor = inputFg,
                BorderStyle = BorderStyle.FixedSingle,
                Font = PxFont("Consolas", 13f)
            };
            btnBrowse = new Button
            {
                Text = zh ? "浏览…" : "Browse…",
                Location = new Point(padX + S(402), y - S(1)),
                Size = new Size(S(86), S(30)),
                FlatStyle = FlatStyle.Flat,
                BackColor = btnSecBg,
                ForeColor = inputFg,
                Font = PxFont("Microsoft YaHei UI", 12.5f),
                Cursor = Cursors.Hand
            };
            btnBrowse.FlatAppearance.BorderColor = dark ? Color.FromArgb(75, 255, 255, 255) : Color.FromArgb(190, 190, 200);
            btnBrowse.Click += delegate
            {
                using (var fbd = new FolderBrowserDialog())
                {
                    fbd.SelectedPath = txtPath.Text;
                    if (fbd.ShowDialog(this) == DialogResult.OK)
                    {
                        string chosen = fbd.SelectedPath;
                        if (!chosen.EndsWith("ViceRadio", StringComparison.OrdinalIgnoreCase) && !File.Exists(Path.Combine(chosen, "ViceRadio.exe")))
                        {
                            chosen = Path.Combine(chosen, "ViceRadio");
                        }
                        txtPath.Text = chosen;
                    }
                }
            };
            this.Controls.Add(txtPath);
            this.Controls.Add(btnBrowse);

            y += S(46);
            Font chkFont = PxFont("Microsoft YaHei UI", 13f);
            chkDesktop = new CheckBox { Text = zh ? "创建桌面快捷方式" : "Create Desktop Shortcut", Checked = true, AutoSize = false, Size = new Size(contentW, S(26)), Location = new Point(padX, y), Font = chkFont };
            y += S(30);
            chkStartup = new CheckBox { Text = zh ? "开机自动静默启动（驻留系统托盘）" : "Launch silently at Windows Startup", Checked = false, AutoSize = false, Size = new Size(contentW, S(26)), Location = new Point(padX, y), Font = chkFont };
            y += S(30);
            chkLaunch = new CheckBox { Text = zh ? "安装完成后立即启动 Vice Radio" : "Launch Vice Radio after install", Checked = true, AutoSize = false, Size = new Size(contentW, S(26)), Location = new Point(padX, y), Font = chkFont };
            this.Controls.Add(chkDesktop);
            this.Controls.Add(chkStartup);
            this.Controls.Add(chkLaunch);

            y += S(38);
            lblStatus = new Label
            {
                Text = zh ? "快捷键 Alt+R 呼出电台 · 点击托盘图标打开设置" : "Alt+R to toggle Radio HUD • Click tray icon for Settings",
                Font = PxFont("Microsoft YaHei UI", 12f),
                ForeColor = mutedFg,
                AutoSize = false,
                Size = new Size(contentW, S(22)),
                Location = new Point(padX, y)
            };
            this.Controls.Add(lblStatus);

            y += S(26);
            progressBar = new ProgressBar
            {
                Location = new Point(padX, y),
                Size = new Size(contentW, S(12)),
                Minimum = 0,
                Maximum = 100,
                Visible = false
            };
            this.Controls.Add(progressBar);

            btnInstall = new Button
            {
                Text = isUpgrade
                    ? (zh ? "一键更新  Vice Radio" : "One-Click Update  Vice Radio")
                    : (zh ? "一键安装  Vice Radio" : "One-Click Install  Vice Radio"),
                Location = new Point(padX, S(346)),
                Size = new Size(contentW, S(46)),
                FlatStyle = FlatStyle.Flat,
                BackColor = Color.FromArgb(255, 79, 122),
                ForeColor = Color.White,
                Font = PxFont("Microsoft YaHei UI", 15f, FontStyle.Bold),
                Cursor = Cursors.Hand
            };
            btnInstall.FlatAppearance.BorderSize = 0;
            btnInstall.Click += BtnInstall_Click;
            this.Controls.Add(btnInstall);

            this.Paint += delegate(object s, PaintEventArgs e)
            {
                Color borderCol = dark ? Color.FromArgb(60, 255, 255, 255) : Color.FromArgb(50, 0, 0, 0);
                using (var pen = new Pen(borderCol, 1))
                {
                    e.Graphics.DrawRectangle(pen, 0, 0, this.ClientSize.Width - 1, this.ClientSize.Height - 1);
                }
            };
        }

        private async void BtnInstall_Click(object sender, EventArgs e)
        {
            string dir = txtPath.Text.Trim();
            if (string.IsNullOrWhiteSpace(dir)) return;

            btnInstall.Enabled = false;
            btnBrowse.Enabled = false;
            txtPath.Enabled = false;
            chkDesktop.Enabled = false;
            chkStartup.Enabled = false;
            chkLaunch.Enabled = false;
            progressBar.Visible = true;
            btnInstall.Text = zh ? "正在安装…" : "Installing…";

            bool desk = chkDesktop.Checked;
            bool start = chkStartup.Checked;
            bool launch = chkLaunch.Checked;

            try
            {
                await Task.Run(delegate
                {
                    SetupProgram.PerformInstall(dir, desk, start, launch, delegate(int pct, string msg)
                    {
                        this.BeginInvoke((MethodInvoker)delegate
                        {
                            progressBar.Value = Math.Max(0, Math.Min(100, pct));
                            lblStatus.Text = msg;
                        });
                    });
                });

                btnInstall.Text = zh ? "✓ 安装完成" : "✓ Installed";
                btnInstall.BackColor = Color.FromArgb(0, 170, 130);
                await Task.Delay(700);
                this.Close();
            }
            catch (Exception ex)
            {
                MessageBox.Show(ex.Message, "Vice Radio Setup", MessageBoxButtons.OK, MessageBoxIcon.Error);
                btnInstall.Enabled = true;
                btnBrowse.Enabled = true;
                txtPath.Enabled = true;
                btnInstall.Text = zh ? "重试安装" : "Retry Install";
            }
        }
    }
}
