using System;
using System.Drawing;
using System.IO;
using System.Windows.Forms;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;
using Microsoft.Win32;

namespace ViceRadioWin
{
    /// <summary>
    /// Standalone normal Windows settings window opened from the persistent tray icon.
    /// Shares the exact CoreWebView2Environment with OverlayForm (preventing 0x8007139F black screen),
    /// scales properly for HiDPI monitors, and auto-adapts to Windows Dark / Light mode.
    /// </summary>
    public class SettingsForm : Form
    {
        private readonly string baseUrl;
        private readonly CoreWebView2Environment sharedEnv;
        private readonly Action<string> onWebMessage;
        private readonly Action onFormClosed;
        private WebView2 webView;
        private bool openDesktop;
        public void OpenDesktop()
        {
            openDesktop = !ready;
            if (ready) PostJson(new System.Web.Script.Serialization.JavaScriptSerializer().Serialize(new { type = "open-desktop" }));
        }

        private bool ready = false;
        private bool webInitialized = false;

        public SettingsForm(string baseUrl, string icoPath, CoreWebView2Environment sharedEnv, Screen preferredScreen, Action<string> onWebMessage, Action onFormClosed)
        {
            this.baseUrl = baseUrl;
            this.sharedEnv = sharedEnv;
            this.onWebMessage = onWebMessage;
            this.onFormClosed = onFormClosed;

            float dpi = NativeShell.GetDpiScale(IntPtr.Zero);
            bool dark = NativeShell.IsSystemDarkMode();

            this.Text = "Vice Radio — 设置";
            this.FormBorderStyle = FormBorderStyle.Sizable;
            this.AutoScaleMode = AutoScaleMode.None;
            int winW = (int)(860 * dpi);
            int winH = (int)(650 * dpi);
            this.MinimumSize = new Size((int)(720 * dpi), (int)(520 * dpi));
            this.ClientSize = new Size(winW, winH);
            if (preferredScreen != null)
            {
                Rectangle wa = preferredScreen.WorkingArea;
                this.StartPosition = FormStartPosition.Manual;
                this.Location = new Point(
                    wa.Left + Math.Max(0, (wa.Width - winW) / 2),
                    wa.Top + Math.Max(0, (wa.Height - winH) / 2)
                );
            }
            else
            {
                this.StartPosition = FormStartPosition.CenterScreen;
            }
            this.BackColor = dark ? Color.FromArgb(18, 16, 22) : Color.FromArgb(245, 245, 248);
            this.ShowInTaskbar = true;

            if (File.Exists(icoPath))
            {
                try { this.Icon = new Icon(icoPath); } catch { }
            }

            webView = new WebView2();
            webView.Dock = DockStyle.Fill;
            webView.DefaultBackgroundColor = this.BackColor;
            this.Controls.Add(webView);

            this.Load += SettingsForm_Load;
            // Dispose Settings WebView2 cleanly on close so it holds 0 MB RAM in the background!
            this.FormClosed += delegate
            {
                try { SystemEvents.UserPreferenceChanged -= OnSystemThemeChanged; } catch { }
                try { if (webView != null) { webView.Dispose(); webView = null; } } catch { }
                if (this.onFormClosed != null)
                {
                    try { this.onFormClosed(); } catch { }
                }
            };
            SystemEvents.UserPreferenceChanged += OnSystemThemeChanged;
            this.Disposed += delegate
            {
                try { SystemEvents.UserPreferenceChanged -= OnSystemThemeChanged; } catch { }
            };
        }

        private void OnSystemThemeChanged(object sender, UserPreferenceChangedEventArgs e)
        {
            if (this.IsDisposed || !this.IsHandleCreated) return;
            try
            {
                this.BeginInvoke((MethodInvoker)delegate
                {
                    ApplyCurrentTheme();
                });
            }
            catch { }
        }

        private void ApplyCurrentTheme()
        {
            bool dark = NativeShell.IsSystemDarkMode();
            NativeShell.ApplySystemThemeTitleBar(this.Handle);
            Color bg = dark ? Color.FromArgb(18, 16, 22) : Color.FromArgb(245, 245, 248);
            this.BackColor = bg;
            if (webView != null) webView.DefaultBackgroundColor = bg;
            PostJson("{\"type\":\"system-theme\",\"dark\":" + (dark ? "true" : "false") + "}");
        }

        private async void SettingsForm_Load(object sender, EventArgs e)
        {
            NativeShell.ApplySystemThemeTitleBar(this.Handle);
            if (webInitialized) return;
            webInitialized = true;

            try
            {
                CoreWebView2Environment env = sharedEnv;
                if (env == null)
                {
                    string userData = Path.Combine(ConfigStore.DataDir, "WebView2Data");
                    var opts = new CoreWebView2EnvironmentOptions("--autoplay-policy=no-user-gesture-required");
                    env = await CoreWebView2Environment.CreateAsync(null, userData, opts);
                }
                await webView.EnsureCoreWebView2Async(env);
                try { webView.CoreWebView2.MemoryUsageTargetLevel = CoreWebView2MemoryUsageTargetLevel.Low; } catch { }
                webView.CoreWebView2.Settings.AreDefaultContextMenusEnabled = false;
                webView.CoreWebView2.Settings.AreDevToolsEnabled = false;
                webView.CoreWebView2.Settings.IsStatusBarEnabled = false;
                webView.CoreWebView2.WebMessageReceived += delegate(object ws, CoreWebView2WebMessageReceivedEventArgs we)
                {
                    // Support native drag-and-drop of folders/images from Windows Explorer into Settings!
                    try
                    {
                        if (we.AdditionalObjects != null && we.AdditionalObjects.Count > 0)
                        {
                            var rawMsg = we.TryGetWebMessageAsString();
                            string dropTarget = (rawMsg != null && rawMsg.Contains("custom")) ? "custom" : "pack";
                            var paths = new System.Collections.Generic.List<string>();
                            foreach (object obj in we.AdditionalObjects)
                            {
                                var fileInfo = obj as CoreWebView2File;
                                if (fileInfo != null && !string.IsNullOrEmpty(fileInfo.Path))
                                {
                                    paths.Add(fileInfo.Path);
                                }
                            }
                            if (paths.Count > 0 && onWebMessage != null)
                            {
                                var ser = new System.Web.Script.Serialization.JavaScriptSerializer();
                                string payload = ser.Serialize(new System.Collections.Generic.Dictionary<string, object>
                                {
                                    { "type", "dropped-paths" },
                                    { "target", dropTarget },
                                    { "paths", paths }
                                });
                                onWebMessage(payload);
                                return;
                            }
                        }
                    }
                    catch { }
                    if (onWebMessage != null) onWebMessage(we.TryGetWebMessageAsString());
                };
                webView.CoreWebView2.NavigationCompleted += delegate
                {
                    ready = true;
                    if (openDesktop) OpenDesktop();
                    ApplyCurrentTheme();
                    PostJson("{\"type\":\"runtime-info\",\"arch\":\"" + NativeShell.GetCurrentProcessArchTag() + "\"}");
                };
                webView.Source = new Uri(baseUrl + "/settings.html");
            }
            catch (Exception ex)
            {
                MessageBox.Show("Failed to open Settings UI:\n" + ex.Message, "Vice Radio", MessageBoxButtons.OK, MessageBoxIcon.Error);
            }
        }

        public void PostJson(string rawJson)
        {
            if (!ready || webView == null || webView.CoreWebView2 == null) return;
            if (this.InvokeRequired)
            {
                this.BeginInvoke((MethodInvoker)delegate { PostJson(rawJson); });
                return;
            }
            try { webView.CoreWebView2.PostWebMessageAsString(rawJson); } catch { }
        }

        public void ShowAndFocus()
        {
            if (this.InvokeRequired)
            {
                this.BeginInvoke((MethodInvoker)delegate { ShowAndFocus(); });
                return;
            }
            if (!this.Visible) this.Show();
            if (this.WindowState == FormWindowState.Minimized) this.WindowState = FormWindowState.Normal;
            ApplyCurrentTheme();
            this.Activate();
            NativeShell.SetForegroundWindow(this.Handle);
            PostJson("{\"type\":\"refresh-settings\"}");
        }
    }
}
