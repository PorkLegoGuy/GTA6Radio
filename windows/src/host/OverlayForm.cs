using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Web.Script.Serialization;
using System.Windows.Forms;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

namespace ViceRadioWin
{
    public class OverlayForm : Form
    {
        private const int HK_TOGGLE_HUD = 9001;
        private const int HK_NEXT_STATION = 9002;
        private const int HK_PREV_STATION = 9003;
        private const int HK_PLAY_PAUSE = 9004;
        private const int HK_SWITCH_STYLE = 9005;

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
            this.startMinimized = startMinimized;
            this.config = ConfigStore.Load();
            this.scanner = new OggPackScanner();

            string uiRoot = Path.Combine(appDir, "ui");
            string assetsRoot = Path.Combine(appDir, "assets");
            this.server = new LocalMediaServer(
                uiRoot,
                assetsRoot,
                scanner,
                delegate { return this.config; },
                delegate(AppConfig updated)
                {
                    this.config = updated;
                    ConfigStore.Save(updated);
                    this.BeginInvoke((MethodInvoker)delegate
                    {
                        RegisterAllHotkeys();
                        SyncTrayMenuLabels();
                        UpdateWatcherCadence();
                        if (hudVisible)
                        {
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
        }

        private void RefreshCachedScreenTop()
        {
            try
            {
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
            ApplyFullscreenBounds(Screen.PrimaryScreen);
        }

        private async void OverlayForm_Load(object sender, EventArgs e)
        {
            NativeShell.ApplyFullscreenBlurBehind(this.Handle, true, config.backdropDim);
            RegisterAllHotkeys();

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

        private void OpenStandaloneSettings()
        {
            if (this.InvokeRequired)
            {
                this.BeginInvoke((MethodInvoker)delegate { OpenStandaloneSettings(); });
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
                    delegate(string raw) { HandleWebMessage(raw, true); },
                    delegate
                    {
                        settingsForm = null;
                        NativeShell.TrimProcessWorkingSet();
                    }
                );
            }
            settingsForm.ShowAndFocus();
        }

        private void InitializeTray()
        {
            trayMenu = new ContextMenuStrip();
            trayMenu.ShowImageMargin = false;

            var miSettings = new ToolStripMenuItem("设置 / Settings", null, delegate { OpenStandaloneSettings(); });
            miToggleHud = new ToolStripMenuItem("", null, delegate { ToggleHud(); });
            miPlayPause = new ToolStripMenuItem("", null, delegate { SendAction("toggle-play"); });
            var miPrev = new ToolStripMenuItem("上一电台 / Prev Station", null, delegate { SendAction("prev-station"); });
            var miNext = new ToolStripMenuItem("下一电台 / Next Station", null, delegate { SendAction("next-station"); });

            miStyleGta6 = new ToolStripMenuItem("GTA VI 顶部横条", null, delegate { SwitchDisplayMode("gta6"); });
            miStyleGta5 = new ToolStripMenuItem("GTA V 全屏轮盘", null, delegate { SwitchDisplayMode("gta5"); });

            miStartup = new ToolStripMenuItem("开机自启动 / Startup", null, delegate
            {
                config.launchAtStartup = !config.launchAtStartup;
                ConfigStore.Save(config);
                SyncTrayMenuLabels();
                BroadcastJson(json.Serialize(new Dictionary<string, object> { { "type", "config-sync" }, { "config", config } }));
            });

            var miQuit = new ToolStripMenuItem("退出 / Quit", null, delegate { QuitApplication(); });

            trayMenu.Items.Add(miSettings);
            trayMenu.Items.Add(miToggleHud);
            trayMenu.Items.Add(new ToolStripSeparator());
            trayMenu.Items.Add(miPlayPause);
            trayMenu.Items.Add(miPrev);
            trayMenu.Items.Add(miNext);
            trayMenu.Items.Add(new ToolStripSeparator());
            trayMenu.Items.Add(miStyleGta6);
            trayMenu.Items.Add(miStyleGta5);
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

            int desiredInterval = 0;
            if (pendingHoldSummon || activeHoldSession || topEdgeEnteredAt.HasValue)
            {
                desiredInterval = 16;
            }
            else if (hudVisible)
            {
                desiredInterval = (config.autoHideEnabled && !disclaimerPending) ? 250 : 0;
            }
            else if (config.displayMode == "gta6" && config.topEdgeTriggerEnabled)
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
                    ShowHud(true, Screen.FromPoint(NativeShell.GetMousePosition()));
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
                if (config.displayMode == "gta6" && config.topEdgeTriggerEnabled)
                {
                    Point pt = NativeShell.GetMousePosition();
                    // Fast-path: skip Screen.FromPoint allocation when cursor is nowhere near top edge
                    if (pt.Y > cachedMinScreenTop + 20 && !topEdgeEnteredAt.HasValue)
                    {
                        return;
                    }

                    Screen scr = Screen.FromPoint(pt);
                    int zoneWidth = (int)(scr.Bounds.Width * (config.topEdgeTriggerWidthPct / 100.0));
                    int zoneLeft = scr.Bounds.Left + (scr.Bounds.Width - zoneWidth) / 2;
                    int zoneRight = zoneLeft + zoneWidth;

                    bool inTopHotzone = (pt.Y <= scr.Bounds.Top + 4) && (pt.X >= zoneLeft && pt.X <= zoneRight);
                    if (inTopHotzone)
                    {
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

            activeScreen = targetScreen ?? Screen.FromPoint(NativeShell.GetMousePosition());
            ApplyFullscreenBounds(activeScreen);

            hudVisible = true;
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
            else ShowHud(true, Screen.FromPoint(NativeShell.GetMousePosition()));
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
            NativeShell.UnregisterHotKey(this.Handle, HK_TOGGLE_HUD);
            NativeShell.UnregisterHotKey(this.Handle, HK_NEXT_STATION);
            NativeShell.UnregisterHotKey(this.Handle, HK_PREV_STATION);
            NativeShell.UnregisterHotKey(this.Handle, HK_PLAY_PAUSE);
            NativeShell.UnregisterHotKey(this.Handle, HK_SWITCH_STYLE);

            TryRegHotkey(HK_TOGGLE_HUD, config.hotkeyToggleHud);
            TryRegHotkey(HK_NEXT_STATION, config.hotkeyNextStation);
            TryRegHotkey(HK_PREV_STATION, config.hotkeyPrevStation);
            TryRegHotkey(HK_PLAY_PAUSE, config.hotkeyPlayPause);
            TryRegHotkey(HK_SWITCH_STYLE, config.hotkeySwitchStyle);
        }

        private void TryRegHotkey(int id, string spec)
        {
            uint mod, vk;
            if (NativeShell.ParseHotkey(spec, out mod, out vk))
            {
                NativeShell.RegisterHotKey(this.Handle, id, mod | NativeShell.MOD_NOREPEAT, vk);
            }
        }

        protected override void WndProc(ref Message m)
        {
            if (m.Msg == NativeShell.WM_HOTKEY)
            {
                if (disclaimerPending)
                {
                    ShowHud(true, Screen.FromPoint(NativeShell.GetMousePosition()));
                    return;
                }
                int id = m.WParam.ToInt32();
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
                    ShowHud(true, Screen.FromPoint(NativeShell.GetMousePosition()));
                    SendAction("next-station");
                }
                else if (id == HK_PREV_STATION)
                {
                    ShowHud(true, Screen.FromPoint(NativeShell.GetMousePosition()));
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
                    ShowHud(true, Screen.FromPoint(NativeShell.GetMousePosition()));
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
                        ShowHud(true, Screen.PrimaryScreen);
                        SendToHud(new Dictionary<string, object> { { "type", "show-disclaimer" } });
                    }
                    else if (!startMinimized)
                    {
                        ShowHud(true, Screen.PrimaryScreen);
                    }
                    else
                    {
                        hudVisible = false;
                        NativeShell.ShowWindow(this.Handle, NativeShell.SW_HIDE);
                        UpdateWatcherCadence();
                        NativeShell.TrimProcessWorkingSet();
                    }
                }
                else if (type == "accept-disclaimer")
                {
                    disclaimerPending = false;
                    config.disclaimerAccepted = true;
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
                    SendToHud(new Dictionary<string, object> { { "type", "request-hud-state" } });
                }
                else if (type == "sync-remote")
                {
                    SendToHud(new Dictionary<string, object> { { "type", "sync-remote" } });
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
            try { if (watcherTimer != null) watcherTimer.Stop(); } catch { }
            try { if (hideFinishTimer != null) hideFinishTimer.Stop(); } catch { }
            try
            {
                NativeShell.UnregisterHotKey(this.Handle, HK_TOGGLE_HUD);
                NativeShell.UnregisterHotKey(this.Handle, HK_NEXT_STATION);
                NativeShell.UnregisterHotKey(this.Handle, HK_PREV_STATION);
                NativeShell.UnregisterHotKey(this.Handle, HK_PLAY_PAUSE);
                NativeShell.UnregisterHotKey(this.Handle, HK_SWITCH_STYLE);
            }
            catch { }
            try { if (settingsForm != null && !settingsForm.IsDisposed) { settingsForm.Close(); settingsForm.Dispose(); } } catch { }
            try { if (trayIcon != null) { trayIcon.Visible = false; trayIcon.Dispose(); } } catch { }
            try { if (server != null) server.Dispose(); } catch { }
        }
    }
}
