using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Web.Script.Serialization;
using Microsoft.Win32;

namespace ViceRadioWin
{
    public class CustomStationConfig
    {
        public string id { get; set; }
        public string name { get; set; }
        public string frequency { get; set; }
        public string folderPath { get; set; }
        public string logoPath { get; set; }
        public bool shuffle { get; set; }

        public CustomStationConfig()
        {
            id = "";
            name = "";
            frequency = "108.0 FM";
            folderPath = "";
            logoPath = "";
            shuffle = true;
        }
    }

    public class ScreenDescriptor
    {
        public string id { get; set; }        // "primary" | "cursor" | "screen:0" ...
        public int index { get; set; }        // 0-based ordered index
        public int number { get; set; }       // 1-based display number
        public bool isPrimary { get; set; }
        public int width { get; set; }
        public int height { get; set; }
        public int left { get; set; }
        public int top { get; set; }
        public string deviceName { get; set; }
    }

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
        public List<CustomStationConfig> customStations { get; set; }

        // Desktop Overlay & Hotkey Settings
        public string targetScreen { get; set; } // "primary" (default: Screen 1), "cursor", or "screen:0" / "screen:1"...
        public bool pauseInFullscreenExclusive { get; set; } // Auto-suppress top-edge hover when a fullscreen game/video is active
        public bool topEdgeTriggerEnabled { get; set; } // Only applies in GTA VI horizontal mode
        public int topEdgeTriggerWidthPct { get; set; }
        public int topEdgeHoverDelayMs { get; set; }
        public bool autoHideEnabled { get; set; }
        public int autoHideDelayMs { get; set; }
        public bool holdToShowHotkey { get; set; }
        public double backdropDim { get; set; } // 0.15 .. 0.70
        public bool launchAtStartup { get; set; }
        public bool autoPlayOnLaunch { get; set; }

        // 桌面功能默认关闭，升级后沿用原来的播放和快捷键行为。
        public bool miniPlayerEnabled { get; set; }
        public bool miniAlwaysOnTop { get; set; }
        public bool miniClickThrough { get; set; }
        public bool miniLocked { get; set; }
        public bool miniAlbumLayout { get; set; }
        public int miniOpacity { get; set; }
        public int? miniX { get; set; }
        public int? miniY { get; set; }
        public bool favoritesWheelEnabled { get; set; }
        public int favoritesPerPage { get; set; }
        public string hotkeyFavorites { get; set; }
        public bool gameModeEnabled { get; set; }

        // Global Hotkeys
        public string hotkeyToggleHud { get; set; }
        public string hotkeyNextStation { get; set; }
        public string hotkeyPrevStation { get; set; }
        public string hotkeyPlayPause { get; set; }
        public string hotkeySwitchStyle { get; set; }
        public string hotkeyPrevGame { get; set; }
        public string hotkeyNextGame { get; set; }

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
            customStations = new List<CustomStationConfig>();

            targetScreen = "primary";
            pauseInFullscreenExclusive = true;
            topEdgeTriggerEnabled = true;
            topEdgeTriggerWidthPct = 55;
            topEdgeHoverDelayMs = 110;
            autoHideEnabled = true;
            autoHideDelayMs = 4500;
            holdToShowHotkey = true;
            backdropDim = 0.36;
            launchAtStartup = false;
            autoPlayOnLaunch = true;

            miniAlwaysOnTop = true;
            miniOpacity = 96;
            favoritesPerPage = 12;
            hotkeyFavorites = "Alt+Shift+R";
            hotkeyToggleHud = "Alt+R";
            hotkeyNextStation = "Alt+Right";
            hotkeyPrevStation = "Alt+Left";
            hotkeyPlayPause = "Alt+P";
            hotkeySwitchStyle = "Alt+M";
            hotkeyPrevGame = "Alt+Up";
            hotkeyNextGame = "Alt+Down";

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

        public static string CustomLogosDir
        {
            get
            {
                string dir = Path.Combine(DataDir, "CustomLogos");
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
            if (cfg.customStations == null) cfg.customStations = new List<CustomStationConfig>();
            for (int i = cfg.customStations.Count - 1; i >= 0; i--)
            {
                CustomStationConfig cs = cfg.customStations[i];
                if (cs == null || string.IsNullOrWhiteSpace(cs.folderPath))
                {
                    cfg.customStations.RemoveAt(i);
                    continue;
                }
                if (string.IsNullOrWhiteSpace(cs.id))
                {
                    cs.id = "custom:" + Guid.NewGuid().ToString("N").Substring(0, 8);
                }
                else if (!cs.id.StartsWith("custom:", StringComparison.OrdinalIgnoreCase))
                {
                    cs.id = "custom:" + cs.id;
                }
                if (string.IsNullOrWhiteSpace(cs.name))
                {
                    cs.name = Path.GetFileName(cs.folderPath.TrimEnd('\\', '/'));
                    if (string.IsNullOrWhiteSpace(cs.name)) cs.name = "Custom FM";
                }
                if (string.IsNullOrWhiteSpace(cs.frequency)) cs.frequency = "108.0 FM";
                if (cs.logoPath == null) cs.logoPath = "";
            }
            if (string.IsNullOrWhiteSpace(cfg.targetScreen)) cfg.targetScreen = "primary";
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
            cfg.miniOpacity = Math.Max(35, Math.Min(100, cfg.miniOpacity));
            if (cfg.favoritesPerPage != 8 && cfg.favoritesPerPage != 16) cfg.favoritesPerPage = 12;
            if (string.IsNullOrWhiteSpace(cfg.hotkeyFavorites)) cfg.hotkeyFavorites = "Alt+Shift+R";
            if (string.IsNullOrEmpty(cfg.hotkeyToggleHud)) cfg.hotkeyToggleHud = "Alt+R";
            if (string.IsNullOrEmpty(cfg.hotkeyNextStation)) cfg.hotkeyNextStation = "Alt+Right";
            if (string.IsNullOrEmpty(cfg.hotkeyPrevStation)) cfg.hotkeyPrevStation = "Alt+Left";
            if (string.IsNullOrEmpty(cfg.hotkeyPlayPause)) cfg.hotkeyPlayPause = "Alt+P";
            if (string.IsNullOrEmpty(cfg.hotkeySwitchStyle)) cfg.hotkeySwitchStyle = "Alt+M";
            if (string.IsNullOrEmpty(cfg.hotkeyPrevGame)) cfg.hotkeyPrevGame = "Alt+Up";
            if (string.IsNullOrEmpty(cfg.hotkeyNextGame)) cfg.hotkeyNextGame = "Alt+Down";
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
