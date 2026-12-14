using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Web.Script.Serialization;
using Microsoft.Win32;

namespace ViceRadioWin
{
    public class AppConfig
    {
        public string language { get; set; }
        public string displayMode { get; set; } // "gta6" | "gta5"
        public string djCadence { get; set; }
        public bool staticSFXEnabled { get; set; }
        public bool djVoiceOverMixEnabled { get; set; }
        public bool autoVolumeLevelingEnabled { get; set; }
        public bool useGTAMusicFunSource { get; set; }
        public bool useCustomRemoteSource { get; set; }
        public string remoteManifestOrBaseURL { get; set; }
        public bool autoCacheEnabled { get; set; }
        public double volume { get; set; }
        public string lastGameID { get; set; }
        public string lastStationID { get; set; }
        public Dictionary<string, string> lastStationByGame { get; set; }
        public List<string> favoriteStationIDs { get; set; }
        public List<string> packFolders { get; set; }
        public List<string> importedFiles { get; set; }

        // Desktop Overlay & Hotkey Settings
        public bool topEdgeTriggerEnabled { get; set; } // Only applies in GTA VI horizontal mode
        public int topEdgeTriggerWidthPct { get; set; }
        public int topEdgeHoverDelayMs { get; set; }
        public bool autoHideEnabled { get; set; }
        public int autoHideDelayMs { get; set; }
        public bool holdToShowHotkey { get; set; }
        public double backdropDim { get; set; } // 0.15 .. 0.70
        public bool launchAtStartup { get; set; }
        public bool autoPlayOnLaunch { get; set; }

        // Global Hotkeys
        public string hotkeyToggleHud { get; set; }
        public string hotkeyNextStation { get; set; }
        public string hotkeyPrevStation { get; set; }
        public string hotkeyPlayPause { get; set; }
        public string hotkeySwitchStyle { get; set; }

        // In-HUD Station Switch Keys (shown in L1/R1 keycaps & usable while HUD is open)
        public string hudPrevKey { get; set; }
        public string hudNextKey { get; set; }
        public bool disclaimerAccepted { get; set; }

        public AppConfig()
        {
            bool isZh = CultureInfo.CurrentUICulture.Name.StartsWith("zh", StringComparison.OrdinalIgnoreCase);
            language = isZh ? "zh" : "en";
            displayMode = "gta6";
            djCadence = "authentic";
            staticSFXEnabled = true;
            djVoiceOverMixEnabled = true;
            autoVolumeLevelingEnabled = true;
            useGTAMusicFunSource = true;
            useCustomRemoteSource = false;
            remoteManifestOrBaseURL = "";
            autoCacheEnabled = false;
            volume = 0.85;
            lastGameID = "vi";
            lastStationID = "flash-fm";
            lastStationByGame = new Dictionary<string, string> { { "vi", "flash-fm" } };
            favoriteStationIDs = new List<string>();
            packFolders = new List<string>();
            importedFiles = new List<string>();

            topEdgeTriggerEnabled = true;
            topEdgeTriggerWidthPct = 55;
            topEdgeHoverDelayMs = 110;
            autoHideEnabled = true;
            autoHideDelayMs = 4500;
            holdToShowHotkey = true;
            backdropDim = 0.36;
            launchAtStartup = false;
            autoPlayOnLaunch = true;

            hotkeyToggleHud = "Alt+R";
            hotkeyNextStation = "Alt+Right";
            hotkeyPrevStation = "Alt+Left";
            hotkeyPlayPause = "Alt+P";
            hotkeySwitchStyle = "Alt+M";

            hudPrevKey = "ArrowLeft";
            hudNextKey = "ArrowRight";
            disclaimerAccepted = false;
        }
    }

    public static class ConfigStore
    {
        private static readonly object SyncLock = new object();
        private static readonly JavaScriptSerializer Json = new JavaScriptSerializer { MaxJsonLength = 32 * 1024 * 1024 };

        public static string DataDir
        {
            get
            {
                string dir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "ViceRadio");
                if (!Directory.Exists(dir)) Directory.CreateDirectory(dir);
                return dir;
            }
        }

        public static string StationsDir
        {
            get
            {
                string dir = Path.Combine(DataDir, "Stations");
                if (!Directory.Exists(dir)) Directory.CreateDirectory(dir);
                return dir;
            }
        }

        public static string CacheDir
        {
            get
            {
                string dir = Path.Combine(DataDir, "StationCache");
                if (!Directory.Exists(dir)) Directory.CreateDirectory(dir);
                return dir;
            }
        }

        public static string ConfigPath
        {
            get { return Path.Combine(DataDir, "config.json"); }
        }

        public static AppConfig Load()
        {
            lock (SyncLock)
            {
                try
                {
                    if (File.Exists(ConfigPath))
                    {
                        string raw = File.ReadAllText(ConfigPath);
                        AppConfig cfg = Json.Deserialize<AppConfig>(raw);
                        if (cfg != null)
                        {
                            Normalize(cfg);
                            return cfg;
                        }
                    }
                }
                catch { }
                AppConfig fresh = new AppConfig();
                Normalize(fresh);
                return fresh;
            }
        }

        public static void Save(AppConfig cfg)
        {
            lock (SyncLock)
            {
                Normalize(cfg);
                try
                {
                    string json = Json.Serialize(cfg);
                    string tmp = ConfigPath + ".tmp";
                    File.WriteAllText(tmp, json);
                    if (File.Exists(ConfigPath)) File.Delete(ConfigPath);
                    File.Move(tmp, ConfigPath);
                }
                catch { }
                ApplyStartupRegistry(cfg.launchAtStartup);
            }
        }

        public static void Normalize(AppConfig cfg)
        {
            if (cfg.favoriteStationIDs == null) cfg.favoriteStationIDs = new List<string>();
            if (cfg.packFolders == null) cfg.packFolders = new List<string>();
            if (cfg.importedFiles == null) cfg.importedFiles = new List<string>();
            if (string.IsNullOrEmpty(cfg.language)) cfg.language = "zh";
            if (cfg.displayMode != "gta6" && cfg.displayMode != "gta5") cfg.displayMode = "gta6";
            if (cfg.djCadence != "authentic" && cfg.djCadence != "frequent" && cfg.djCadence != "musicOnly") cfg.djCadence = "authentic";
            if (cfg.remoteManifestOrBaseURL == null) cfg.remoteManifestOrBaseURL = "";
            if (string.IsNullOrEmpty(cfg.lastGameID)) cfg.lastGameID = "vi";
            if (string.IsNullOrEmpty(cfg.lastStationID)) cfg.lastStationID = "flash-fm";
            if (cfg.lastStationByGame == null) cfg.lastStationByGame = new Dictionary<string, string> { { "vi", cfg.lastStationID } };
            if (cfg.volume < 0.0 || cfg.volume > 1.0) cfg.volume = 0.85;
            if (cfg.topEdgeTriggerWidthPct < 20 || cfg.topEdgeTriggerWidthPct > 100) cfg.topEdgeTriggerWidthPct = 55;
            if (cfg.topEdgeHoverDelayMs < 0 || cfg.topEdgeHoverDelayMs > 1500) cfg.topEdgeHoverDelayMs = 110;
            if (cfg.autoHideDelayMs < 1500 || cfg.autoHideDelayMs > 30000) cfg.autoHideDelayMs = 4500;
            if (cfg.backdropDim < 0.10 || cfg.backdropDim > 0.78) cfg.backdropDim = 0.36;
            if (string.IsNullOrEmpty(cfg.hotkeyToggleHud)) cfg.hotkeyToggleHud = "Alt+R";
            if (string.IsNullOrEmpty(cfg.hotkeyNextStation)) cfg.hotkeyNextStation = "Alt+Right";
            if (string.IsNullOrEmpty(cfg.hotkeyPrevStation)) cfg.hotkeyPrevStation = "Alt+Left";
            if (string.IsNullOrEmpty(cfg.hotkeyPlayPause)) cfg.hotkeyPlayPause = "Alt+P";
            if (string.IsNullOrEmpty(cfg.hotkeySwitchStyle)) cfg.hotkeySwitchStyle = "Alt+M";
            if (string.IsNullOrEmpty(cfg.hudPrevKey)) cfg.hudPrevKey = "ArrowLeft";
            if (string.IsNullOrEmpty(cfg.hudNextKey)) cfg.hudNextKey = "ArrowRight";
        }

        public static void ApplyStartupRegistry(bool enable)
        {
            try
            {
                using (RegistryKey key = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Run", true))
                {
                    if (key == null) return;
                    if (enable)
                    {
                        string exe = System.Diagnostics.Process.GetCurrentProcess().MainModule.FileName;
                        key.SetValue("ViceRadio", "\"" + exe + "\" --minimized");
                    }
                    else
                    {
                        if (key.GetValue("ViceRadio") != null)
                        {
                            key.DeleteValue("ViceRadio", false);
                        }
                    }
                }
            }
            catch { }
        }
    }
}
