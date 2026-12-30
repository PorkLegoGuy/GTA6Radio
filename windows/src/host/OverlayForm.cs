using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Web.Script.Serialization;
using System.Windows.Forms;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;
using Microsoft.Win32;

namespace ViceRadioWin
{
    public class OverlayForm : Form
    {
        private const int HK_TOGGLE_HUD = 9001;
        private const int HK_NEXT_STATION = 9002;
        private const int HK_PREV_STATION = 9003;
        private const int HK_PLAY_PAUSE = 9004;
        private const int HK_SWITCH_STYLE = 9005;
        private const int HK_PREV_GAME = 9006;
        private const int HK_NEXT_GAME = 9007;
        private const int HK_FAVORITES = 9008;
        private MiniPlayerForm mini;
        private Timer miniTimer;
        private ToolStripMenuItem miMini, miFavorites, miQuiet;
        private bool favoritesOpen;
        private bool favoritesRegistered;
        private string hotkeySignature;

        private const string WebView2BrowserArgs =
            "--autoplay-policy=no-user-gesture-required " +
            "--disable-background-networking " +
            "--disable-sync " +
            "--disable-translate " +
            "--disable-extensions " +
            "--no-first-run " +
            "--disable-features=msWebOOUI,msPdfOOUI,Translate,OptimizationHints,MediaRouter";

        private readonly string appDir;
        private readonly bool startMinimized;
        private readonly OggPackScanner scanner;
        private readonly LocalMediaServer server;
        private readonly JavaScriptSerializer json = new JavaScriptSerializer { MaxJsonLength = 16 * 1024 * 1024 };

        private AppConfig config;
        private WebView2 webView;
        private CoreWebView2Environment sharedWebViewEnv;
        private SettingsForm settingsForm;
        private NotifyIcon trayIcon;
        private ContextMenuStrip trayMenu;
        private ToolStripMenuItem miToggleHud;
        private ToolStripMenuItem miPlayPause;
        private ToolStripMenuItem miStyleGta6;
        private ToolStripMenuItem miStyleGta5;
        private ToolStripMenuItem miScreenRoot;
        private ToolStripMenuItem miStartup;

        private Timer watcherTimer;
        private Timer hideFinishTimer;

        private bool webReady = false;
        private bool hudVisible = false;
        private bool disclaimerPending = false;
        private bool pointerOnControls = false;
        private bool isQuitting = false;
        private bool isPlaying = false;
        private int cachedMinScreenTop = 0;
        private DateTime? topEdgeEnteredAt = null;
        private DateTime lastInteractionAt = DateTime.UtcNow;
        private Screen activeScreen = null;

        // Hold-to-show hotkey state machine (1:1 in-game hold & release feel)
        private bool pendingHoldSummon = false;
        private bool activeHoldSession = false;
        private uint heldSummonMod = 0;
        private uint heldSummonVk = 0;
        private DateTime holdStartedAt = DateTime.MinValue;
        private const int HoldSummonThresholdMs = 170;

        private bool IsSummonHotkeyHeld()
        {
            if (heldSummonVk == 0 || !NativeShell.IsKeyPressed(heldSummonVk)) return false;
            if ((heldSummonMod & NativeShell.MOD_ALT) != 0 && !NativeShell.IsKeyPressed(0x12)) return false;
            if ((heldSummonMod & NativeShell.MOD_CONTROL) != 0 && !NativeShell.IsKeyPressed(0x11)) return false;
            if ((heldSummonMod & NativeShell.MOD_SHIFT) != 0 && !NativeShell.IsKeyPressed(0x10)) return false;
            return true;
        }

        public OverlayForm(string appDir, bool startMinimized)
        {
            this.appDir = appDir;
            this.config = ConfigStore.Load();
            this.startMinimized = startMinimized || (config.gameModeEnabled && config.disclaimerAccepted);
            this.scanner = new OggPackScanner();

            string uiRoot = Path.Combine(appDir, "ui");
            string assetsRoot = Path.Combine(appDir, "assets");
            this.server = new LocalMediaServer(
                uiRoot,
                assetsRoot,
                scanner,
                delegate { return this.config; },
                delegate(Dictionary<string, object> patch)
                {
                    // 主界面、托盘和设置窗口共用一个配置，只合并本次修改的字段。
                    this.Invoke((MethodInvoker)delegate
                    {
                        var fields = json.Deserialize<Dictionary<string, object>>(json.Serialize(config));
                        foreach (var field in patch)
                        {
                            if (field.Key != "miniX" && field.Key != "miniY" && fields.ContainsKey(field.Key))
                                fields[field.Key] = field.Value;
                        }
                        config = json.ConvertToType<AppConfig>(fields);
                        ConfigStore.Save(config);
                        RegisterAllHotkeys();
                        if (favoritesOpen && !config.favoritesWheelEnabled) HideHud();
                        UpdateMiniPlayer();
                        RefreshCachedScreenTop();
                        SyncTrayMenuLabels();
                        UpdateWatcherCadence();
                        if (hudVisible)
                        {
                            activeScreen = ResolvePreferredScreen();
                            ApplyFullscreenBounds(activeScreen);
                            NativeShell.ApplyFullscreenBlurBehind(this.Handle, true, config.backdropDim);
                        }
                        string syncPayload = json.Serialize(new Dictionary<string, object> { { "type", "config-sync" }, { "config", config } });
                        BroadcastJson(syncPayload);
                    });
                },
                delegate(string msgJson) { BroadcastJson(msgJson); }
            );
            this.server.Start();

            InitializeWindow();
            InitializeTray();
            InitializeTimers();
            RefreshCachedScreenTop();
            SystemEvents.DisplaySettingsChanged += OnDisplaySettingsChanged;
        }

        private void OnDisplaySettingsChanged(object sender, EventArgs e)
        {
            if (this.IsDisposed) return;
            try
            {
                this.BeginInvoke((MethodInvoker)delegate
                {
                    RefreshCachedScreenTop();
                    UpdateMiniPlayer();
                    SyncTrayMenuLabels();
                    if (hudVisible)
                    {
                        ApplyFullscreenBounds(ResolvePreferredScreen());
                    }
                    BroadcastJson(json.Serialize(new Dictionary<string, object>
                    {
                        { "type", "screens-changed" },
                        { "screens", NativeShell.GetScreenDescriptors() }
                    }));
                });
            }
            catch { }
        }

        private Screen ResolvePreferredScreen()
        {
            return NativeShell.ResolveTargetScreen(config != null ? config.targetScreen : "primary");
        }

        private void RefreshCachedScreenTop()
        {
            try
            {
                if (config != null && !string.Equals(config.targetScreen, "cursor", StringComparison.OrdinalIgnoreCase))
                {
                    Screen target = ResolvePreferredScreen();
                    if (target != null)
                    {
                        cachedMinScreenTop = target.Bounds.Top;
                        return;
                    }
                }
                int minTop = int.MaxValue;
                foreach (Screen s in Screen.AllScreens)
                {
                    if (s.Bounds.Top < minTop) minTop = s.Bounds.Top;
                }
                cachedMinScreenTop = (minTop == int.MaxValue) ? 0 : minTop;
            }
            catch { cachedMinScreenTop = 0; }
        }

        protected override CreateParams CreateParams
        {
            get
            {
                CreateParams cp = base.CreateParams;
                cp.ExStyle |= NativeShell.WS_EX_TOOLWINDOW | NativeShell.WS_EX_TOPMOST;
                return cp;
            }
        }

        protected override bool ShowWithoutActivation { get { return startMinimized && !hudVisible; } }

        private void InitializeWindow()
        {
            this.Text = "Vice Radio HUD";
            this.FormBorderStyle = FormBorderStyle.None;
            this.TopMost = true;
            this.ShowInTaskbar = false;
            this.StartPosition = FormStartPosition.Manual;
            this.BackColor = Color.Black;

            string icoPath = Path.Combine(appDir, "assets", "ViceRadio.ico");
            if (File.Exists(icoPath))
            {
                try { this.Icon = new Icon(icoPath); } catch { }
            }

            webView = new WebView2();
            webView.Dock = DockStyle.Fill;
            webView.DefaultBackgroundColor = Color.Transparent;
            this.Controls.Add(webView);

            this.Load += OverlayForm_Load;
            this.FormClosing += OverlayForm_FormClosing;
            if (startMinimized && config.disclaimerAccepted)
            {
                // 首次显示由系统触发，先放在屏幕外，避免初始化时闪过全屏窗口。
                Location = new Point(-32000, -32000);
                Shown += delegate { if (!hudVisible) NativeShell.ShowWindow(Handle, NativeShell.SW_HIDE); };
            }
            else ApplyFullscreenBounds(Screen.PrimaryScreen);
        }

        private async void OverlayForm_Load(object sender, EventArgs e)
        {
            NativeShell.ApplyFullscreenBlurBehind(this.Handle, true, config.backdropDim);
            RegisterAllHotkeys();
            SyncTrayMenuLabels();

            if (startMinimized && config.disclaimerAccepted)
            {
                NativeShell.ShowWindow(this.Handle, NativeShell.SW_HIDE);
            }

            try
            {
                string loaderDir = NativeShell.ResolveWebView2LoaderDir(appDir);
                if (!string.IsNullOrEmpty(loaderDir))
                {
                    CoreWebView2Environment.SetLoaderDllFolderPath(loaderDir);
                }

                string userData = Path.Combine(ConfigStore.DataDir, "WebView2Data");
                var opts = new CoreWebView2EnvironmentOptions(WebView2BrowserArgs);
                sharedWebViewEnv = await CoreWebView2Environment.CreateAsync(null, userData, opts);
                await webView.EnsureCoreWebView2Async(sharedWebViewEnv);

                try { webView.CoreWebView2.MemoryUsageTargetLevel = CoreWebView2MemoryUsageTargetLevel.Low; } catch { }
                webView.CoreWebView2.Settings.AreDefaultContextMenusEnabled = false;
                webView.CoreWebView2.Settings.AreDevToolsEnabled = false;
                webView.CoreWebView2.Settings.IsStatusBarEnabled = false;
                webView.CoreWebView2.Settings.IsZoomControlEnabled = false;
                webView.CoreWebView2.WebMessageReceived += delegate(object ws, CoreWebView2WebMessageReceivedEventArgs we)
                {
                    HandleWebMessage(we.TryGetWebMessageAsString(), false);
                };
                webView.CoreWebView2.NavigationCompleted += delegate
                {
                    webReady = true;
                    if (startMinimized && config.disclaimerAccepted)
                    {
                        hudVisible = false;
                        NativeShell.ShowWindow(this.Handle, NativeShell.SW_HIDE);
                        UpdateWatcherCadence();
                        NativeShell.TrimProcessWorkingSet();
                    }
                };

                webView.Source = new Uri(server.BaseUrl + "/index.html");
            }
            catch (Exception ex)
            {
                MessageBox.Show(
                    "Vice Radio requires Microsoft Edge WebView2 Runtime.\n\n" + ex.Message,
                    "Vice Radio",
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Error
                );
                QuitApplication();
            }
        }

        protected override void OnPaintBackground(PaintEventArgs e)
        {
            e.Graphics.Clear(Color.FromArgb(0, 0, 0, 0));
        }

        private void OpenStandaloneSettings(bool desktop = false)
        {
            if (this.InvokeRequired)
            {
                this.BeginInvoke((MethodInvoker)delegate { OpenStandaloneSettings(desktop); });
                return;
            }
            if (hudVisible && !disclaimerPending) HideHud();
            if (settingsForm == null || settingsForm.IsDisposed)
            {
                string icoPath = Path.Combine(appDir, "assets", "ViceRadio.ico");
                settingsForm = new SettingsForm(
                    server.BaseUrl,
                    icoPath,
                    sharedWebViewEnv,
                    ResolvePreferredScreen(),
                    delegate(string raw) { HandleWebMessage(raw, true); },
                    delegate
                    {
                        settingsForm = null;
                        NativeShell.TrimProcessWorkingSet();
                    }
                );
            }
            settingsForm.ShowAndFocus();
            if (desktop) settingsForm.OpenDesktop();
        }

        private void ToggleFavorites()
        {
            if (!config.favoritesWheelEnabled || !webReady || !config.disclaimerAccepted) return;
            if (favoritesOpen && hudVisible) { HideHud(); return; }
            pendingHoldSummon = activeHoldSession = false;
            ShowHud(true, null);
            favoritesOpen = true;
            SendAction("favorites-wheel");
        }

        private void SaveDesktopSettings()
        {
            ConfigStore.Save(config);
            SyncTrayMenuLabels();
            UpdateWatcherCadence();
            UpdateMiniPlayer();
            BroadcastJson(json.Serialize(new Dictionary<string, object> { { "type", "config-sync" }, { "config", config } }));
        }

        private void UpdateMiniPlayer()
        {
            if (!webReady || !config.disclaimerAccepted || isQuitting || !config.miniPlayerEnabled)
            {
                if (mini != null) { mini.Dispose(); mini = null; }
                if (miniTimer != null) miniTimer.Stop();
                return;
            }
            bool created = mini == null;
            if (created)
            {
                mini = new MiniPlayerForm(delegate(string action)
                {
                    if (action == "settings") OpenStandaloneSettings(true);
                    else if (action == "hud") ShowHud(true, null);
                    else SendAction(action);
                }, delegate(Point p)
                {
                    config.miniX = p.X;
                    config.miniY = p.Y;
                    ConfigStore.Save(config);
                    UpdateMiniVisibility();
                });
                if (miniTimer == null)
                {
                    miniTimer = new Timer { Interval = 500 };
                    miniTimer.Tick += delegate { UpdateMiniVisibility(); };
                }
            }
            mini.Configure(config, ResolvePreferredScreen());
            miniTimer.Enabled = config.gameModeEnabled;
            UpdateMiniVisibility();
            if (created) SendToHud(new Dictionary<string, object> { { "type", "request-hud-state" } });
        }

        private void UpdateMiniVisibility()
        {
            if (mini == null || mini.IsDisposed || isQuitting) return;
            Screen screen = Screen.FromControl(mini);
            bool covered = ((hudVisible || (config.gameModeEnabled && hideFinishTimer.Enabled)) && activeScreen != null && activeScreen.DeviceName == screen.DeviceName)
                || (config.gameModeEnabled && NativeShell.IsForegroundFullscreenOnScreen(screen, Handle));
            if (covered && mini.Visible) mini.Hide();
            else if (!covered && !mini.Visible) mini.Show();
        }

        private void ShowAfterShortcut()
        {
            if (!config.gameModeEnabled && !favoritesOpen) ShowHud(true, null);
        }

        private void InitializeTray()
        {
            trayMenu = new ContextMenuStrip();
            trayMenu.ShowImageMargin = false;
            trayMenu.ShowCheckMargin = true;

            var miSettings = new ToolStripMenuItem("设置 / Settings", null, delegate { OpenStandaloneSettings(); });
            miToggleHud = new ToolStripMenuItem("", null, delegate { ToggleHud(); });
            miPlayPause = new ToolStripMenuItem("", null, delegate { SendAction("toggle-play"); });
            var miPrev = new ToolStripMenuItem("上一电台 / Prev Station", null, delegate { SendAction("prev-station"); });
            var miNext = new ToolStripMenuItem("下一电台 / Next Station", null, delegate { SendAction("next-station"); });

            miStyleGta6 = new ToolStripMenuItem("GTA VI 顶部横条", null, delegate { SwitchDisplayMode("gta6"); });
            miStyleGta5 = new ToolStripMenuItem("GTA V 全屏轮盘", null, delegate { SwitchDisplayMode("gta5"); });
            miScreenRoot = new ToolStripMenuItem("呼出屏幕 / Display");

            miStartup = new ToolStripMenuItem("开机自启动 / Startup", null, delegate
            {
                config.launchAtStartup = !config.launchAtStartup;
                ConfigStore.Save(config);
                SyncTrayMenuLabels();
                BroadcastJson(json.Serialize(new Dictionary<string, object> { { "type", "config-sync" }, { "config", config } }));
            });

            var miQuit = new ToolStripMenuItem("退出 / Quit", null, delegate { QuitApplication(); });

            miMini = new ToolStripMenuItem("", null, delegate { config.miniPlayerEnabled = !config.miniPlayerEnabled; SaveDesktopSettings(); });
            miQuiet = new ToolStripMenuItem("", null, delegate { config.gameModeEnabled = !config.gameModeEnabled; SaveDesktopSettings(); });
            miFavorites = new ToolStripMenuItem("", null, delegate { ToggleFavorites(); });
            trayMenu.Items.Add(miSettings);
            trayMenu.Items.Add(miMini);
            trayMenu.Items.Add(miQuiet);
            trayMenu.Items.Add(miFavorites);
            trayMenu.Items.Add(miToggleHud);
            trayMenu.Items.Add(new ToolStripSeparator());
            trayMenu.Items.Add(miPlayPause);
            trayMenu.Items.Add(miPrev);
            trayMenu.Items.Add(miNext);
            trayMenu.Items.Add(new ToolStripSeparator());
            trayMenu.Items.Add(miStyleGta6);
            trayMenu.Items.Add(miStyleGta5);
            trayMenu.Items.Add(miScreenRoot);
            trayMenu.Items.Add(new ToolStripSeparator());
            trayMenu.Items.Add(miStartup);
            trayMenu.Items.Add(new ToolStripSeparator());
            trayMenu.Items.Add(miQuit);

            trayIcon = new NotifyIcon();
            trayIcon.Icon = this.Icon ?? SystemIcons.Application;
            trayIcon.Text = "Vice Radio — 点击打开设置";
            trayIcon.ContextMenuStrip = trayMenu;
            trayIcon.Visible = true;
            // Left-click persistent tray icon directly opens standalone Settings window!
            trayIcon.MouseClick += delegate(object s, MouseEventArgs e)
            {
                if (e.Button == MouseButtons.Left)
                {
                    OpenStandaloneSettings();
                }
                else if (e.Button == MouseButtons.Middle)
                {
                    // Practical quick gesture: middle-clicking the tray icon toggles radio Play / Mute instantly!
                    SendAction("toggle-play");
                }
            };

            SyncTrayMenuLabels();
        }

        private void SyncTrayMenuLabels()
        {
            bool zh = config.language == "zh";
            miToggleHud.Text = (zh ? "呼出 / 隐藏电台 HUD" : "Show / Hide Radio HUD") + "  (" + config.hotkeyToggleHud + ")";
            miPlayPause.Text = (isPlaying ? (zh ? "关闭广播" : "Mute Radio") : (zh ? "开启广播" : "Play Radio")) + "  (" + config.hotkeyPlayPause + ")";
            miStyleGta6.Checked = (config.displayMode == "gta6");
            miStyleGta5.Checked = (config.displayMode == "gta5");
            miStartup.Checked = config.launchAtStartup;
            miMini.Text = zh ? "迷你播放器" : "Mini player";
            miMini.Checked = config.miniPlayerEnabled;
            miQuiet.Text = zh ? "游戏免打扰" : "Game mode";
            miQuiet.Checked = config.gameModeEnabled;
            miFavorites.Visible = config.favoritesWheelEnabled;
            miFavorites.Text = (zh ? "跨作品收藏轮盘" : "Favorites wheel") + (favoritesRegistered ? "   " + config.hotkeyFavorites : "");

            if (miScreenRoot != null)
            {
                miScreenRoot.Text = zh ? "呼出屏幕" : "HUD Monitor";
                miScreenRoot.DropDownItems.Clear();
                string curSpec = string.IsNullOrWhiteSpace(config.targetScreen) ? "primary" : config.targetScreen;
                var screens = NativeShell.GetScreenDescriptors();

                var miPrimary = new ToolStripMenuItem(
                    zh ? "屏幕 1（主屏幕 · 默认）" : "Screen 1 (Primary · Default)",
                    null,
                    delegate { SwitchTargetScreen("primary"); }
                );
                miPrimary.Checked = curSpec.Equals("primary", StringComparison.OrdinalIgnoreCase);
                miScreenRoot.DropDownItems.Add(miPrimary);

                var miCursor = new ToolStripMenuItem(
                    zh ? "跟随鼠标所在屏幕" : "Follow Mouse Monitor",
                    null,
                    delegate { SwitchTargetScreen("cursor"); }
                );
                miCursor.Checked = curSpec.Equals("cursor", StringComparison.OrdinalIgnoreCase);
                miScreenRoot.DropDownItems.Add(miCursor);

                if (screens.Count > 1)
                {
                    miScreenRoot.DropDownItems.Add(new ToolStripSeparator());
                    foreach (ScreenDescriptor sd in screens)
                    {
                        string spec = sd.id;
                        string label = (zh ? ("固定：屏幕 " + sd.number) : ("Pin: Screen " + sd.number))
                            + (sd.isPrimary ? (zh ? "（主屏）" : " (Primary)") : "")
                            + "  [" + sd.width + "×" + sd.height + "]";
                        var item = new ToolStripMenuItem(label, null, delegate { SwitchTargetScreen(spec); });
                        item.Checked = curSpec.Equals(spec, StringComparison.OrdinalIgnoreCase);
                        miScreenRoot.DropDownItems.Add(item);
                    }
                }
            }
        }

        private void SwitchTargetScreen(string spec)
        {
            config.targetScreen = string.IsNullOrWhiteSpace(spec) ? "primary" : spec;
            UpdateMiniPlayer();
            UpdateMiniPlayer();
            ConfigStore.Save(config);
            RefreshCachedScreenTop();
            SyncTrayMenuLabels();
            if (hudVisible)
            {
                ShowHud(true, ResolvePreferredScreen());
            }
            BroadcastJson(json.Serialize(new Dictionary<string, object> { { "type", "config-sync" }, { "config", config } }));
        }

        private void InitializeTimers()
        {
            watcherTimer = new Timer();
            watcherTimer.Interval = 120;
            watcherTimer.Tick += WatcherTimer_Tick;

            hideFinishTimer = new Timer();
            hideFinishTimer.Interval = 240;
            hideFinishTimer.Tick += delegate
            {
                hideFinishTimer.Stop();
                if (!hudVisible && !disclaimerPending)
                {
                    // Keep DWM acrylic & WebView2 surface intact (only SW_HIDE) to guarantee ZERO black flash!
                    NativeShell.ShowWindow(this.Handle, NativeShell.SW_HIDE);
                    UpdateMiniVisibility();
                    NativeShell.TrimProcessWorkingSet();
                    UpdateWatcherCadence();
                }
            };
        }

        /// <summary>
        /// Adaptive ultra-low-CPU polling:
        /// - 0 Hz (stopped) when hidden without top-edge trigger
        /// - ~8 Hz (120 ms) when hidden with GTA VI top-edge trigger enabled
        /// - 4 Hz (250 ms) when HUD is visible in normal auto-hide mode
        /// - 60 Hz (16 ms) ONLY during active hold-to-show or top-edge hotzone dwell
        /// </summary>
        private void UpdateWatcherCadence()
        {
            if (watcherTimer == null || isQuitting) return;

            if (config.gameModeEnabled) topEdgeEnteredAt = null;
            int desiredInterval = 0;
            if (pendingHoldSummon || activeHoldSession || topEdgeEnteredAt.HasValue)
            {
                desiredInterval = 16;
            }
            else if (hudVisible)
            {
                desiredInterval = (config.autoHideEnabled && !disclaimerPending) ? 250 : 0;
            }
            else if (!config.gameModeEnabled && config.displayMode == "gta6" && config.topEdgeTriggerEnabled)
            {
                desiredInterval = 120;
            }

            if (desiredInterval <= 0)
            {
                if (watcherTimer.Enabled) watcherTimer.Stop();
            }
            else
            {
                if (watcherTimer.Interval != desiredInterval) watcherTimer.Interval = desiredInterval;
                if (!watcherTimer.Enabled) watcherTimer.Start();
            }
        }

        private void WatcherTimer_Tick(object sender, EventArgs e)
        {
            if (!webReady || isQuitting) return;

            // 1. Handle Hold-to-Show & Release-to-Hide state machine (exact in-game radio wheel feel)
            if (pendingHoldSummon)
            {
                if (!IsSummonHotkeyHeld())
                {
                    // Released before hold threshold -> cancel without showing
                    pendingHoldSummon = false;
                    heldSummonMod = 0;
                    heldSummonVk = 0;
                    UpdateWatcherCadence();
                }
                else if ((DateTime.UtcNow - holdStartedAt).TotalMilliseconds >= HoldSummonThresholdMs)
                {
                    pendingHoldSummon = false;
                    activeHoldSession = true;
                    ShowHud(true, null);
                }
                return;
            }

            if (activeHoldSession)
            {
                if (!IsSummonHotkeyHeld())
                {
                    activeHoldSession = false;
                    heldSummonMod = 0;
                    heldSummonVk = 0;
                    // Commit hovered wheel station on key release, then hide smoothly!
                    SendToHud(new Dictionary<string, object> { { "type", "commit-on-release" } });
                    HideHud();
                }
                return;
            }

            if (!hudVisible)
            {
                // Top-edge hover summon ONLY enabled in GTA VI horizontal mode (GTA V wheel is hotkey-only)
                if (!config.gameModeEnabled && config.displayMode == "gta6" && config.topEdgeTriggerEnabled)
                {
                    Point pt = NativeShell.GetMousePosition();
                    bool followCursor = string.Equals(config.targetScreen, "cursor", StringComparison.OrdinalIgnoreCase);
                    if (!followCursor && pt.Y > cachedMinScreenTop + 20 && !topEdgeEnteredAt.HasValue)
                    {
                        return;
                    }
                    if (followCursor && pt.Y > cachedMinScreenTop + 20 && Screen.AllScreens.Length == 1 && !topEdgeEnteredAt.HasValue)
                    {
                        return;
                    }

                    Screen scr = followCursor ? Screen.FromPoint(pt) : ResolvePreferredScreen();
                    if (scr == null) return;

                    int zoneWidth = (int)(scr.Bounds.Width * (config.topEdgeTriggerWidthPct / 100.0));
                    int zoneLeft = scr.Bounds.Left + (scr.Bounds.Width - zoneWidth) / 2;
                    int zoneRight = zoneLeft + zoneWidth;

                    bool inTopHotzone = (pt.Y >= scr.Bounds.Top && pt.Y <= scr.Bounds.Top + 4) && (pt.X >= zoneLeft && pt.X <= zoneRight);
                    if (inTopHotzone)
                    {
                        // Fullscreen anti-mistouch: don't accidentally pop HUD from mouse hover while playing a fullscreen game or watching fullscreen video!
                        if (config.pauseInFullscreenExclusive && NativeShell.IsForegroundFullscreenOnScreen(scr, this.Handle))
                        {
                            topEdgeEnteredAt = null;
                            return;
                        }
                        if (!topEdgeEnteredAt.HasValue)
                        {
                            topEdgeEnteredAt = DateTime.UtcNow;
                            UpdateWatcherCadence();
                        }
                        else if ((DateTime.UtcNow - topEdgeEnteredAt.Value).TotalMilliseconds >= config.topEdgeHoverDelayMs)
                        {
                            topEdgeEnteredAt = null;
                            ShowHud(true, scr);
                        }
                    }
                    else if (topEdgeEnteredAt.HasValue)
                    {
                        topEdgeEnteredAt = null;
                        UpdateWatcherCadence();
                    }
                }
                else
                {
                    topEdgeEnteredAt = null;
                    UpdateWatcherCadence();
                }
                return;
            }

            // 2. Smart Auto-Hide while HUD is visible (NEVER hides during disclaimer or while pointer is on radio dial/bar!)
            if (disclaimerPending || !config.autoHideEnabled || pointerOnControls)
            {
                lastInteractionAt = DateTime.UtcNow;
                return;
            }

            if ((DateTime.UtcNow - lastInteractionAt).TotalMilliseconds >= config.autoHideDelayMs)
            {
                HideHud();
            }
        }

        public void ShowHud(bool activateWindow, Screen targetScreen)
        {
            if (this.InvokeRequired)
            {
                this.BeginInvoke((MethodInvoker)delegate { ShowHud(activateWindow, targetScreen); });
                return;
            }

            hideFinishTimer.Stop();
            RefreshCachedScreenTop();

            activeScreen = targetScreen ?? ResolvePreferredScreen();
            ApplyFullscreenBounds(activeScreen);

            hudVisible = true;
            UpdateMiniVisibility();
            lastInteractionAt = DateTime.UtcNow;
            UpdateWatcherCadence();

            NativeShell.ShowWindow(this.Handle, activateWindow ? NativeShell.SW_SHOW : NativeShell.SW_SHOWNOACTIVATE);
            if (activateWindow)
            {
                NativeShell.SetForegroundWindow(this.Handle);
                try { webView.Focus(); } catch { }
            }
            SendToHud(new Dictionary<string, object> { { "type", "hud-visibility" }, { "visible", true } });
        }

        public void HideHud()
        {
            if (this.InvokeRequired)
            {
                this.BeginInvoke((MethodInvoker)delegate { HideHud(); });
                return;
            }
            if (disclaimerPending && !isQuitting) return;
            if (!hudVisible) return;
            hudVisible = false;
            favoritesOpen = false;
            if (!config.gameModeEnabled) UpdateMiniVisibility();
            pointerOnControls = false;
            pendingHoldSummon = false;
            activeHoldSession = false;
            UpdateWatcherCadence();
            SendToHud(new Dictionary<string, object> { { "type", "hud-visibility" }, { "visible", false } });
            hideFinishTimer.Stop();
            hideFinishTimer.Start();
        }

        public void ToggleHud()
        {
            if (hudVisible) HideHud();
            else ShowHud(true, null);
        }

        private void ApplyFullscreenBounds(Screen scr)
        {
            if (scr == null) scr = Screen.PrimaryScreen;
            Rectangle b = scr.Bounds;
            if (this.Left != b.Left || this.Top != b.Top || this.Width != b.Width || this.Height != b.Height)
            {
                this.SetBounds(b.Left, b.Top, b.Width, b.Height);
            }
        }

        private void SwitchDisplayMode(string mode)
        {
            config.displayMode = mode;
            ConfigStore.Save(config);
            SyncTrayMenuLabels();
            UpdateWatcherCadence();
            BroadcastJson(json.Serialize(new Dictionary<string, object> { { "type", "config-sync" }, { "config", config } }));
        }

        private void RegisterAllHotkeys()
        {
            string signature = string.Join("|", config.hotkeyToggleHud, config.hotkeyNextStation, config.hotkeyPrevStation,
                config.hotkeyPlayPause, config.hotkeySwitchStyle, config.hotkeyPrevGame, config.hotkeyNextGame,
                config.favoritesWheelEnabled ? config.hotkeyFavorites : "");
            if (signature == hotkeySignature) return;
            hotkeySignature = signature;
            NativeShell.UnregisterHotKey(this.Handle, HK_TOGGLE_HUD);
            NativeShell.UnregisterHotKey(this.Handle, HK_NEXT_STATION);
            NativeShell.UnregisterHotKey(this.Handle, HK_PREV_STATION);
            NativeShell.UnregisterHotKey(this.Handle, HK_PLAY_PAUSE);
            NativeShell.UnregisterHotKey(this.Handle, HK_SWITCH_STYLE);
            NativeShell.UnregisterHotKey(this.Handle, HK_PREV_GAME);
            NativeShell.UnregisterHotKey(this.Handle, HK_NEXT_GAME);
            NativeShell.UnregisterHotKey(this.Handle, HK_FAVORITES);

            TryRegHotkey(HK_TOGGLE_HUD, config.hotkeyToggleHud);
            TryRegHotkey(HK_NEXT_STATION, config.hotkeyNextStation);
            TryRegHotkey(HK_PREV_STATION, config.hotkeyPrevStation);
            TryRegHotkey(HK_PLAY_PAUSE, config.hotkeyPlayPause);
            TryRegHotkey(HK_SWITCH_STYLE, config.hotkeySwitchStyle);
            TryRegHotkey(HK_PREV_GAME, config.hotkeyPrevGame);
            TryRegHotkey(HK_NEXT_GAME, config.hotkeyNextGame);
            favoritesRegistered = config.favoritesWheelEnabled && TryRegHotkey(HK_FAVORITES, config.hotkeyFavorites);
            SendFavoritesStatus();
        }

        private void SendFavoritesStatus()
        {
            if (settingsForm != null && !settingsForm.IsDisposed)
                settingsForm.PostJson(json.Serialize(new { type = "favorites-hotkey", ok = !config.favoritesWheelEnabled || favoritesRegistered }));
        }

        private bool TryRegHotkey(int id, string spec)
        {
            uint mod, vk;
            if (NativeShell.ParseHotkey(spec, out mod, out vk))
            {
                return NativeShell.RegisterHotKey(this.Handle, id, mod | NativeShell.MOD_NOREPEAT, vk);
            }
            return false;
        }

        protected override void WndProc(ref Message m)
        {
            if (m.Msg == NativeShell.WM_HOTKEY)
            {
                if (disclaimerPending)
                {
                    ShowHud(true, null);
                    return;
                }
                int id = m.WParam.ToInt32();
                if (id == HK_FAVORITES) { ToggleFavorites(); return; }
                if (id == HK_TOGGLE_HUD && favoritesOpen) { HideHud(); return; }
                if (id == HK_TOGGLE_HUD)
                {
                    if (config.holdToShowHotkey)
                    {
                        uint mod, vk;
                        if (NativeShell.ParseHotkey(config.hotkeyToggleHud, out mod, out vk) && vk != 0)
                        {
                            if (!hudVisible && !pendingHoldSummon)
                            {
                                heldSummonMod = mod;
                                heldSummonVk = vk;
                                holdStartedAt = DateTime.UtcNow;
                                pendingHoldSummon = true;
                                UpdateWatcherCadence();
                            }
                        }
                        else
                        {
                            ToggleHud();
                        }
                    }
                    else
                    {
                        ToggleHud();
                    }
                }
                else if (id == HK_NEXT_STATION)
                {
                    ShowAfterShortcut();
                    SendAction("next-station");
                }
                else if (id == HK_PREV_STATION)
                {
                    ShowAfterShortcut();
                    SendAction("prev-station");
                }
                else if (id == HK_PLAY_PAUSE)
                {
                    SendAction("toggle-play");
                }
                else if (id == HK_SWITCH_STYLE)
                {
                    string nextMode = (config.displayMode == "gta6") ? "gta5" : "gta6";
                    SwitchDisplayMode(nextMode);
                    ShowAfterShortcut();
                }
                else if (id == HK_PREV_GAME)
                {
                    ShowAfterShortcut();
                    SendAction("prev-game");
                }
                else if (id == HK_NEXT_GAME)
                {
                    ShowAfterShortcut();
                    SendAction("next-game");
                }
                return;
            }
            base.WndProc(ref m);
        }

        private void HandleWebMessage(string raw, bool fromSettings)
        {
            try
            {
                var msg = json.Deserialize<Dictionary<string, object>>(raw);
                if (msg == null || !msg.ContainsKey("type")) return;
                string type = Convert.ToString(msg["type"]);

                if (type == "ui-ready")
                {
                    webReady = true;
                    if (!config.disclaimerAccepted)
                    {
                        disclaimerPending = true;
                        ShowHud(true, null);
                        SendToHud(new Dictionary<string, object> { { "type", "show-disclaimer" } });
                    }
                    else if (!startMinimized && !config.gameModeEnabled)
                    {
                        ShowHud(true, null);
                    }
                    else
                    {
                        hudVisible = false;
                        NativeShell.ShowWindow(this.Handle, NativeShell.SW_HIDE);
                        UpdateWatcherCadence();
                        NativeShell.TrimProcessWorkingSet();
                    }
                    UpdateMiniPlayer();
                }
                else if (type == "open-favorites") ToggleFavorites();
                else if (type == "manage-favorites")
                {
                    OpenStandaloneSettings(true);
                }
                else if (type == "mini-reset")
                {
                    config.miniX = config.miniY = null;
                    SaveDesktopSettings();
                }
                else if (type == "mini-art" && !fromSettings && mini != null)
                {
                    mini.SetArt(Convert.ToString(msg["key"]), Convert.ToString(msg["png"]));
                }
                else if (type == "accept-disclaimer")
                {
                    disclaimerPending = false;
                    config.disclaimerAccepted = true;
                    UpdateMiniPlayer();
                    ConfigStore.Save(config);
                    lastInteractionAt = DateTime.UtcNow;
                    UpdateWatcherCadence();
                    BroadcastJson(json.Serialize(new Dictionary<string, object> { { "type", "config-sync" }, { "config", config } }));
                }
                else if (type == "user-activity")
                {
                    lastInteractionAt = DateTime.UtcNow;
                }
                else if (type == "pointer-on-hud")
                {
                    pointerOnControls = msg.ContainsKey("active") && Convert.ToBoolean(msg["active"]);
                    if (pointerOnControls) lastInteractionAt = DateTime.UtcNow;
                }
                else if (type == "hide-hud")
                {
                    HideHud();
                }
                else if (type == "open-settings")
                {
                    OpenStandaloneSettings();
                }
                else if (type == "set-volume")
                {
                    if (msg.ContainsKey("volume"))
                    {
                        config.volume = Convert.ToDouble(msg["volume"]);
                        SendToHud(new Dictionary<string, object> { { "type", "set-volume" }, { "volume", config.volume } });
                    }
                }
                else if (type == "set-sleep-timer")
                {
                    int mins = msg.ContainsKey("minutes") ? Convert.ToInt32(msg["minutes"]) : 0;
                    SendToHud(new Dictionary<string, object> { { "type", "set-sleep-timer" }, { "minutes", mins } });
                }
                else if (type == "sleep-timer-state")
                {
                    if (settingsForm != null && !settingsForm.IsDisposed && settingsForm.Visible)
                    {
                        settingsForm.PostJson(raw);
                    }
                }
                else if (type == "request-hud-state")
                {
                    SendFavoritesStatus();
                    SendToHud(new Dictionary<string, object> { { "type", "request-hud-state" } });
                }
                else if (type == "sync-remote")
                {
                    SendToHud(new Dictionary<string, object> { { "type", "sync-remote" } });
                }
                else if (type == "remote-sync-status" || type == "downloading-state")
                {
                    if (settingsForm != null && !settingsForm.IsDisposed && settingsForm.Visible)
                    {
                        settingsForm.PostJson(raw);
                    }
                }
                else if (type == "tune-station")
                {
                    string sid = msg.ContainsKey("stationId") ? Convert.ToString(msg["stationId"]) : "";
                    if (!string.IsNullOrEmpty(sid))
                    {
                        if (!fromSettings) ShowHud(true, null);
                        SendToHud(new Dictionary<string, object> { { "type", "tune-station" }, { "stationId", sid } });
                    }
                }
                else if (type == "move-custom-station")
                {
                    string cid = msg.ContainsKey("id") ? Convert.ToString(msg["id"]) : "";
                    int delta = msg.ContainsKey("delta") ? Convert.ToInt32(msg["delta"]) : 0;
                    MoveCustomStation(cid, delta);
                }
                else if (type == "dropped-paths")
                {
                    HandleDroppedPaths(msg);
                }
                else if (type == "remove-imported-files")
                {
                    if (config.importedFiles != null && config.importedFiles.Count > 0)
                    {
                        config.importedFiles.Clear();
                        ConfigStore.Save(config);
                        var scan = server.RescanLibrary();
                        BroadcastJson(json.Serialize(new Dictionary<string, object>
                        {
                            { "type", "pack-rescanned" },
                            { "config", config },
                            { "library", scan }
                        }));
                    }
                }
                else if (type == "cache-station")
                {
                    string sid = msg.ContainsKey("stationId") ? Convert.ToString(msg["stationId"]) : "";
                    SendToHud(new Dictionary<string, object> { { "type", "cache-station" }, { "stationId", sid } });
                }
                else if (type == "pick-pack-folder")
                {
                    IntPtr owner = (fromSettings && settingsForm != null && !settingsForm.IsDisposed) ? settingsForm.Handle : this.Handle;
                    PickAndAddPackFolder(owner);
                }
                else if (type == "add-pack-folder-path")
                {
                    string folder = msg.ContainsKey("path") ? Convert.ToString(msg["path"]) : "";
                    AddPackFolderPath(folder);
                }
                else if (type == "remove-pack-folder")
                {
                    string folder = msg.ContainsKey("path") ? Convert.ToString(msg["path"]) : "";
                    RemovePackFolderPath(folder);
                }
                else if (type == "pick-audio-files")
                {
                    IWin32Window owner = (fromSettings && settingsForm != null && !settingsForm.IsDisposed) ? (IWin32Window)settingsForm : this;
                    PickAndAddAudioFiles(owner);
                }
                else if (type == "pick-custom-station-folder")
                {
                    IntPtr owner = (fromSettings && settingsForm != null && !settingsForm.IsDisposed) ? settingsForm.Handle : this.Handle;
                    PickCustomStationFolder(owner);
                }
                else if (type == "pick-custom-station-logo")
                {
                    IWin32Window owner = (fromSettings && settingsForm != null && !settingsForm.IsDisposed) ? (IWin32Window)settingsForm : this;
                    PickCustomStationLogo(owner);
                }
                else if (type == "save-custom-station")
                {
                    SaveCustomStation(msg);
                }
                else if (type == "delete-custom-station")
                {
                    string cid = msg.ContainsKey("id") ? Convert.ToString(msg["id"]) : "";
                    DeleteCustomStation(cid);
                }
                else if (type == "preview-screen")
                {
                    string spec = msg.ContainsKey("targetScreen") ? Convert.ToString(msg["targetScreen"]) : config.targetScreen;
                    ShowHud(false, NativeShell.ResolveTargetScreen(spec));
                }
                else if (type == "open-folder")
                {
                    string path = msg.ContainsKey("path") ? Convert.ToString(msg["path"]) : ConfigStore.StationsDir;
                    if (!Directory.Exists(path)) path = ConfigStore.StationsDir;
                    try { Process.Start("explorer.exe", "\"" + path + "\""); } catch { }
                }
                else if (type == "open-external")
                {
                    string url = msg.ContainsKey("url") ? Convert.ToString(msg["url"]) : "";
                    if (url.StartsWith("https://", StringComparison.OrdinalIgnoreCase) ||
                        url.StartsWith("http://", StringComparison.OrdinalIgnoreCase) ||
                        url.StartsWith("mailto:", StringComparison.OrdinalIgnoreCase))
                    {
                        try { Process.Start(url); } catch { }
                    }
                }
                else if (type == "now-playing")
                {
                    isPlaying = msg.ContainsKey("isPlaying") && Convert.ToBoolean(msg["isPlaying"]);
                    string station = msg.ContainsKey("station") ? Convert.ToString(msg["station"]) : "Vice Radio";
                    string track = msg.ContainsKey("track") ? Convert.ToString(msg["track"]) : "";
                    if (mini != null && !fromSettings)
                    {
                        mini.SetTrack(station, track, msg.ContainsKey("artist") ? Convert.ToString(msg["artist"]) : "",
                            isPlaying, msg.ContainsKey("artKey") ? Convert.ToString(msg["artKey"]) : "");
                    }
                    string tip = isPlaying ? (station + " — " + track) : "Vice Radio (OFF)";
                    if (tip.Length > 63) tip = tip.Substring(0, 60) + "...";
                    trayIcon.Text = tip;
                    SyncTrayMenuLabels();
                    if (settingsForm != null && settingsForm.Visible)
                    {
                        settingsForm.PostJson(raw);
                    }
                }
                else if (type == "quit-app")
                {
                    QuitApplication();
                }
            }
            catch { }
        }

        private void PickAndAddPackFolder(IntPtr ownerHwnd)
        {
            string title = config.language == "zh" ? "选择自定义音频包目录" : "Select Audio Pack Folder";
            string selected = NativeShell.PickFolderModern(ownerHwnd, title);
            if (!string.IsNullOrWhiteSpace(selected))
            {
                AddPackFolderPath(selected);
            }
        }

        private void AddPackFolderPath(string path)
        {
            if (string.IsNullOrWhiteSpace(path)) return;
            string cleaned = path.Trim().Trim('"');
            if (!Directory.Exists(cleaned))
            {
                BroadcastJson(json.Serialize(new Dictionary<string, object>
                {
                    { "type", "import-feedback" },
                    { "ok", false },
                    { "message", config.language == "zh" ? ("目录不存在：" + cleaned) : ("Folder not found: " + cleaned) }
                }));
                return;
            }
            if (!config.packFolders.Exists(delegate(string s) { return s.Equals(cleaned, StringComparison.OrdinalIgnoreCase); }))
            {
                config.packFolders.Add(cleaned);
                ConfigStore.Save(config);
            }
            var scan = server.RescanLibrary();
            BroadcastJson(json.Serialize(new Dictionary<string, object>
            {
                { "type", "pack-rescanned" },
                { "config", config },
                { "library", scan }
            }));
        }

        private void RemovePackFolderPath(string path)
        {
            if (string.IsNullOrWhiteSpace(path)) return;
            config.packFolders.RemoveAll(delegate(string s) { return s.Equals(path, StringComparison.OrdinalIgnoreCase); });
            ConfigStore.Save(config);
            var scan = server.RescanLibrary();
            BroadcastJson(json.Serialize(new Dictionary<string, object>
            {
                { "type", "pack-rescanned" },
                { "config", config },
                { "library", scan }
            }));
        }

        private void PickAndAddAudioFiles(IWin32Window owner)
        {
            using (var ofd = new OpenFileDialog())
            {
                ofd.Multiselect = true;
                ofd.Filter = "Audio (*.ogg;*.oga;*.opus;*.m4a;*.mp3;*.wav;*.flac)|*.ogg;*.oga;*.opus;*.m4a;*.mp3;*.wav;*.flac|All Files (*.*)|*.*";
                ofd.Title = config.language == "zh" ? "选择音频文件" : "Select Audio Files";
                if (ofd.ShowDialog(owner) == DialogResult.OK && ofd.FileNames.Length > 0)
                {
                    foreach (string f in ofd.FileNames)
                    {
                        if (!config.importedFiles.Exists(delegate(string s) { return s.Equals(f, StringComparison.OrdinalIgnoreCase); }))
                        {
                            config.importedFiles.Add(f);
                        }
                    }
                    ConfigStore.Save(config);
                    var scan = server.RescanLibrary();
                    BroadcastJson(json.Serialize(new Dictionary<string, object>
                    {
                        { "type", "pack-rescanned" },
                        { "config", config },
                        { "library", scan }
                    }));
                }
            }
        }

        private void PickCustomStationFolder(IntPtr ownerHwnd)
        {
            string title = config.language == "zh" ? "选择自定义电台音频文件夹" : "Select Custom Station Audio Folder";
            string selected = NativeShell.PickFolderModern(ownerHwnd, title);
            if (!string.IsNullOrWhiteSpace(selected) && settingsForm != null && !settingsForm.IsDisposed)
            {
                int count = 0;
                try
                {
                    foreach (string f in Directory.GetFiles(selected, "*", SearchOption.AllDirectories))
                    {
                        string ext = Path.GetExtension(f).ToLowerInvariant();
                        if (ext == ".ogg" || ext == ".oga" || ext == ".opus" || ext == ".m4a" || ext == ".mp3" || ext == ".wav" || ext == ".flac" || ext == ".aac" || ext == ".mp4")
                        {
                            count++;
                        }
                    }
                }
                catch { }
                settingsForm.PostJson(json.Serialize(new Dictionary<string, object>
                {
                    { "type", "picked-custom-folder" },
                    { "path", selected },
                    { "suggestedName", Path.GetFileName(selected.TrimEnd('\\', '/')) },
                    { "audioCount", count }
                }));
            }
        }

        private void PickCustomStationLogo(IWin32Window owner)
        {
            using (var ofd = new OpenFileDialog())
            {
                ofd.Multiselect = false;
                ofd.Filter = "Images (*.png;*.webp;*.jpg;*.jpeg;*.gif;*.bmp;*.svg)|*.png;*.webp;*.jpg;*.jpeg;*.gif;*.bmp;*.svg|All Files (*.*)|*.*";
                ofd.Title = config.language == "zh" ? "选择电台台标图片" : "Select Station Logo Image";
                if (ofd.ShowDialog(owner) == DialogResult.OK && !string.IsNullOrWhiteSpace(ofd.FileName))
                {
                    if (settingsForm != null && !settingsForm.IsDisposed)
                    {
                        settingsForm.PostJson(json.Serialize(new Dictionary<string, object>
                        {
                            { "type", "picked-custom-logo" },
                            { "path", ofd.FileName }
                        }));
                    }
                }
            }
        }

        private void SaveCustomStation(Dictionary<string, object> msg)
        {
            string id = msg.ContainsKey("id") ? Convert.ToString(msg["id"]).Trim() : "";
            string name = msg.ContainsKey("name") ? Convert.ToString(msg["name"]).Trim() : "";
            string freq = msg.ContainsKey("frequency") ? Convert.ToString(msg["frequency"]).Trim() : "";
            string folder = msg.ContainsKey("folderPath") ? Convert.ToString(msg["folderPath"]).Trim().Trim('"') : "";
            string rawLogo = msg.ContainsKey("logoPath") ? Convert.ToString(msg["logoPath"]).Trim().Trim('"') : "";
            bool shuffle = !msg.ContainsKey("shuffle") || Convert.ToBoolean(msg["shuffle"]);

            if (string.IsNullOrWhiteSpace(folder) || !Directory.Exists(folder))
            {
                BroadcastJson(json.Serialize(new Dictionary<string, object>
                {
                    { "type", "custom-station-feedback" },
                    { "ok", false },
                    { "message", config.language == "zh" ? "音频文件夹不存在，请重新选择。" : "Audio folder does not exist." }
                }));
                return;
            }

            if (string.IsNullOrWhiteSpace(id))
            {
                id = "custom:" + Guid.NewGuid().ToString("N").Substring(0, 8);
            }
            else if (!id.StartsWith("custom:", StringComparison.OrdinalIgnoreCase))
            {
                id = "custom:" + id;
            }

            if (string.IsNullOrWhiteSpace(name))
            {
                name = Path.GetFileName(folder.TrimEnd('\\', '/'));
                if (string.IsNullOrWhiteSpace(name)) name = "Custom FM";
            }
            if (string.IsNullOrWhiteSpace(freq)) freq = "108.0 FM";

            string storedLogo = "";
            if (!string.IsNullOrWhiteSpace(rawLogo) && File.Exists(rawLogo))
            {
                try
                {
                    string safeId = id.Replace(":", "_");
                    string ext = Path.GetExtension(rawLogo);
                    if (string.IsNullOrEmpty(ext)) ext = ".png";
                    string dest = Path.Combine(ConfigStore.CustomLogosDir, safeId + "_" + DateTime.UtcNow.Ticks + ext.ToLowerInvariant());
                    if (!rawLogo.Equals(dest, StringComparison.OrdinalIgnoreCase))
                    {
                        // Remove older copied logo for same station ID
                        foreach (string old in Directory.GetFiles(ConfigStore.CustomLogosDir, safeId + "_*"))
                        {
                            try { if (!old.Equals(rawLogo, StringComparison.OrdinalIgnoreCase)) File.Delete(old); } catch { }
                        }
                        File.Copy(rawLogo, dest, true);
                        storedLogo = dest;
                    }
                    else
                    {
                        storedLogo = rawLogo;
                    }
                }
                catch
                {
                    storedLogo = rawLogo;
                }
            }

            if (config.customStations == null) config.customStations = new List<CustomStationConfig>();
            CustomStationConfig existing = config.customStations.Find(delegate(CustomStationConfig x)
            {
                return x != null && string.Equals(x.id, id, StringComparison.OrdinalIgnoreCase);
            });

            if (existing != null)
            {
                existing.name = name;
                existing.frequency = freq;
                existing.folderPath = folder;
                if (!string.IsNullOrEmpty(storedLogo) || string.IsNullOrEmpty(rawLogo))
                {
                    existing.logoPath = storedLogo;
                }
                existing.shuffle = shuffle;
            }
            else
            {
                config.customStations.Add(new CustomStationConfig
                {
                    id = id,
                    name = name,
                    frequency = freq,
                    folderPath = folder,
                    logoPath = storedLogo,
                    shuffle = shuffle
                });
            }

            ConfigStore.Save(config);
            var scan = server.RescanLibrary();
            BroadcastJson(json.Serialize(new Dictionary<string, object>
            {
                { "type", "custom-stations-updated" },
                { "config", config },
                { "library", scan },
                { "savedId", id }
            }));
        }

        private void DeleteCustomStation(string id)
        {
            if (string.IsNullOrWhiteSpace(id) || config.customStations == null) return;
            config.customStations.RemoveAll(delegate(CustomStationConfig x)
            {
                if (x != null && string.Equals(x.id, id, StringComparison.OrdinalIgnoreCase))
                {
                    if (!string.IsNullOrEmpty(x.logoPath) && x.logoPath.StartsWith(ConfigStore.CustomLogosDir, StringComparison.OrdinalIgnoreCase))
                    {
                        try { if (File.Exists(x.logoPath)) File.Delete(x.logoPath); } catch { }
                    }
                    return true;
                }
                return false;
            });
            config.favoriteStationIDs.Remove(id);
            ConfigStore.Save(config);
            var scan = server.RescanLibrary();
            BroadcastJson(json.Serialize(new Dictionary<string, object>
            {
                { "type", "custom-stations-updated" },
                { "config", config },
                { "library", scan }
            }));
        }

        private void MoveCustomStation(string id, int delta)
        {
            if (string.IsNullOrWhiteSpace(id) || delta == 0 || config.customStations == null) return;
            int idx = config.customStations.FindIndex(delegate(CustomStationConfig x)
            {
                return x != null && string.Equals(x.id, id, StringComparison.OrdinalIgnoreCase);
            });
            if (idx < 0) return;
            int targetIdx = idx + delta;
            if (targetIdx < 0 || targetIdx >= config.customStations.Count) return;

            CustomStationConfig tmp = config.customStations[idx];
            config.customStations[idx] = config.customStations[targetIdx];
            config.customStations[targetIdx] = tmp;

            ConfigStore.Save(config);
            BroadcastJson(json.Serialize(new Dictionary<string, object>
            {
                { "type", "custom-stations-updated" },
                { "config", config },
                { "reordered", true },
                { "library", server.GetLibrarySnapshot() }
            }));
        }

        private void HandleDroppedPaths(Dictionary<string, object> msg)
        {
            string target = msg.ContainsKey("target") ? Convert.ToString(msg["target"]) : "pack";
            var rawList = msg.ContainsKey("paths") ? msg["paths"] as System.Collections.ArrayList : null;
            if (rawList == null || rawList.Count == 0) return;

            if (target == "custom")
            {
                foreach (object item in rawList)
                {
                    string p = Convert.ToString(item);
                    if (string.IsNullOrWhiteSpace(p)) continue;
                    if (Directory.Exists(p))
                    {
                        int count = 0;
                        try
                        {
                            foreach (string f in Directory.GetFiles(p, "*", SearchOption.AllDirectories))
                            {
                                string ext = Path.GetExtension(f).ToLowerInvariant();
                                if (ext == ".ogg" || ext == ".oga" || ext == ".opus" || ext == ".m4a" || ext == ".mp3" || ext == ".wav" || ext == ".flac" || ext == ".aac" || ext == ".mp4") count++;
                            }
                        }
                        catch { }
                        if (settingsForm != null && !settingsForm.IsDisposed)
                        {
                            settingsForm.PostJson(json.Serialize(new Dictionary<string, object>
                            {
                                { "type", "picked-custom-folder" },
                                { "path", p },
                                { "suggestedName", Path.GetFileName(p.TrimEnd('\\', '/')) },
                                { "audioCount", count }
                            }));
                        }
                    }
                    else if (File.Exists(p))
                    {
                        string ext = Path.GetExtension(p).ToLowerInvariant();
                        if (ext == ".png" || ext == ".webp" || ext == ".jpg" || ext == ".jpeg" || ext == ".gif" || ext == ".bmp" || ext == ".svg")
                        {
                            if (settingsForm != null && !settingsForm.IsDisposed)
                            {
                                settingsForm.PostJson(json.Serialize(new Dictionary<string, object>
                                {
                                    { "type", "picked-custom-logo" },
                                    { "path", p }
                                }));
                            }
                        }
                    }
                }
                return;
            }

            // Pack drop target: add folders to packFolders and audio files to importedFiles
            bool changed = false;
            foreach (object item in rawList)
            {
                string p = Convert.ToString(item);
                if (string.IsNullOrWhiteSpace(p)) continue;
                if (Directory.Exists(p))
                {
                    if (!config.packFolders.Exists(delegate(string s) { return s.Equals(p, StringComparison.OrdinalIgnoreCase); }))
                    {
                        config.packFolders.Add(p);
                        changed = true;
                    }
                }
                else if (File.Exists(p))
                {
                    string ext = Path.GetExtension(p).ToLowerInvariant();
                    if (ext == ".ogg" || ext == ".oga" || ext == ".opus" || ext == ".m4a" || ext == ".mp3" || ext == ".wav" || ext == ".flac" || ext == ".aac" || ext == ".mp4")
                    {
                        if (!config.importedFiles.Exists(delegate(string s) { return s.Equals(p, StringComparison.OrdinalIgnoreCase); }))
                        {
                            config.importedFiles.Add(p);
                            changed = true;
                        }
                    }
                }
            }

            if (changed)
            {
                ConfigStore.Save(config);
                var scan = server.RescanLibrary();
                BroadcastJson(json.Serialize(new Dictionary<string, object>
                {
                    { "type", "pack-rescanned" },
                    { "config", config },
                    { "library", scan }
                }));
            }
        }

        private void SendAction(string action)
        {
            SendToHud(new Dictionary<string, object> { { "type", "host-action" }, { "action", action } });
        }

        private void SendToHud(object payload)
        {
            SendToHudRaw(json.Serialize(payload));
        }

        private void SendToHudRaw(string rawJson)
        {
            if (!webReady || webView == null || webView.CoreWebView2 == null) return;
            if (this.InvokeRequired)
            {
                this.BeginInvoke((MethodInvoker)delegate { SendToHudRaw(rawJson); });
                return;
            }
            try { webView.CoreWebView2.PostWebMessageAsString(rawJson); } catch { }
        }

        private void BroadcastJson(string rawJson)
        {
            SendToHudRaw(rawJson);
            if (settingsForm != null && !settingsForm.IsDisposed)
            {
                settingsForm.PostJson(rawJson);
            }
        }

        private void OverlayForm_FormClosing(object sender, FormClosingEventArgs e)
        {
            if (!isQuitting && e.CloseReason == CloseReason.UserClosing)
            {
                e.Cancel = true;
                HideHud();
                return;
            }
            CleanupAndExit();
        }

        private void QuitApplication()
        {
            isQuitting = true;
            CleanupAndExit();
            Application.Exit();
        }

        private void CleanupAndExit()
        {
            if (miniTimer != null) { miniTimer.Dispose(); miniTimer = null; }
            if (mini != null) { mini.Dispose(); mini = null; }
            try { SystemEvents.DisplaySettingsChanged -= OnDisplaySettingsChanged; } catch { }
            try { if (watcherTimer != null) watcherTimer.Stop(); } catch { }
            try { if (hideFinishTimer != null) hideFinishTimer.Stop(); } catch { }
            try
            {
                NativeShell.UnregisterHotKey(this.Handle, HK_TOGGLE_HUD);
                NativeShell.UnregisterHotKey(this.Handle, HK_NEXT_STATION);
                NativeShell.UnregisterHotKey(this.Handle, HK_PREV_STATION);
                NativeShell.UnregisterHotKey(this.Handle, HK_PLAY_PAUSE);
                NativeShell.UnregisterHotKey(this.Handle, HK_SWITCH_STYLE);
                NativeShell.UnregisterHotKey(this.Handle, HK_PREV_GAME);
                NativeShell.UnregisterHotKey(this.Handle, HK_NEXT_GAME);
                NativeShell.UnregisterHotKey(this.Handle, HK_FAVORITES);
            }
            catch { }
            try { if (settingsForm != null && !settingsForm.IsDisposed) { settingsForm.Close(); settingsForm.Dispose(); } } catch { }
            try { if (trayIcon != null) { trayIcon.Visible = false; trayIcon.Dispose(); } } catch { }
            try { if (server != null) server.Dispose(); } catch { }
        }
    }
}
