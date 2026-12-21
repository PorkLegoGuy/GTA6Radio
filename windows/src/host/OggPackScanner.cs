using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.IO;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Web.Script.Serialization;

namespace ViceRadioWin
{
    public class ScannedClip
    {
        public string id { get; set; }
        public string title { get; set; }
        public string artist { get; set; }
        public string album { get; set; }
        public string year { get; set; }
        public string coverUrl { get; set; }
        public string kind { get; set; } // music, dj, ad, ident, news, talk
        public double duration { get; set; }
        public string localUrl { get; set; }
        public string relativePath { get; set; }
        public long byteSize { get; set; }
        public string format { get; set; }
    }

    public class ScannedStationLibrary
    {
        public string stationId { get; set; }
        public string sourceStatus { get; set; } // local, cached
        public ScannedClip continuous { get; set; }
        public List<ScannedClip> tracks { get; set; }
        public List<ScannedClip> djClips { get; set; }
        public List<ScannedClip> ads { get; set; }
        public List<ScannedClip> idents { get; set; }
        public List<ScannedClip> news { get; set; }

        public ScannedStationLibrary()
        {
            tracks = new List<ScannedClip>();
            djClips = new List<ScannedClip>();
            ads = new List<ScannedClip>();
            idents = new List<ScannedClip>();
            news = new List<ScannedClip>();
        }
    }

    public class ScannedPodcastEpisode
    {
        public string id { get; set; }
        public string showName { get; set; }
        public string title { get; set; }
        public string host { get; set; }
        public double duration { get; set; }
        public string description { get; set; }
        public string accentHex { get; set; }
        public string artworkName { get; set; }
        public string localUrl { get; set; }
        public string format { get; set; }
    }

    public class PackFolderSummary
    {
        public string path { get; set; }
        public bool exists { get; set; }
        public int stationCount { get; set; }
        public int fileCount { get; set; }
        public int oggCount { get; set; }
    }

    public class LibraryScanResult
    {
        public Dictionary<string, ScannedStationLibrary> localStations { get; set; }
        public Dictionary<string, ScannedStationLibrary> cachedStations { get; set; }
        public List<ScannedPodcastEpisode> localPodcasts { get; set; }
        public List<PackFolderSummary> folderSummaries { get; set; }
        public long totalCacheBytes { get; set; }
        public int totalLocalFiles { get; set; }
        public int totalOggFiles { get; set; }
        public long scanMs { get; set; }
    }

    /// <summary>
    /// PC-Exclusive OGG/M4A Data Pack Scanner matching the exact Google Drive radio folder layout
    /// (https://drive.google.com/drive/folders/1QNCQVNYk6GPxA85HwvD_E6B81v_vSYJX) and scripts/build_from_downloads.py.
    /// Zero transcoding required — streams .ogg (Vorbis/Opus), .m4a, .mp3, .wav, .flac natively in-place.
    /// </summary>
    public class OggPackScanner
    {
        private static readonly HashSet<string> SupportedExts = new HashSet<string>(StringComparer.OrdinalIgnoreCase)
        {
            ".ogg", ".oga", ".opus", ".m4a", ".mp3", ".wav", ".flac", ".aac", ".mp4"
        };

        private static readonly Dictionary<string, string> ExactFolderToStationId = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase)
        {
            { "AfroBank FM", "afrobank-fm" },
            { "Back Country Radio", "back-country-radio" },
            { "Circoloco Records Radio", "circoloco-records-radio" },
            { "Cocoteo FM", "cocoteo-fm" },
            { "Dirty South Classics", "dirty-south-classics" },
            { "Drunk Kings", "drunk-kings" },
            { "Emotion 98.3", "emotion-98-3" },
            { "Final Act", "final-act" },
            { "Flash FM", "flash-fm" },
            { "Fuck, Marry, Murder", "fuck-marry-murder" },
            { "Gloriana Blues Radio", "gloriana-blues-radio" },
            { "Honey FM", "honey-fm" },
            { "Kaleidoscope FM", "kaleidoscope-fm" },
            { "Leonida Jazz Radio", "leonida-jazz-radio" },
            { "Radio La Ola", "radio-la-ola" },
            { "Radio On-U", "radio-on-u" },
            { "Stockyard FM", "stockyard-fm" },
            { "Symphony FM", "symphony-fm" },
            { "The Chamber 106.6", "the-chamber-106-6" },
            { "The Safe Trap", "the-safe-trap" },
            { "The Sniper of La Perle", "the-sniper-of-la-perle" },
            { "The Vault", "the-vault-radio" },
            { "The Wipe", "the-wipe" },
            { "Thrillbilly Mud Club Radio", "thrillbilly-mud-club-radio" },
            { "V-Rock", "v-rock" },
            { "VCRR (Vice City Rap Radio)", "vcrr" },
            { "Vice City FM", "vice-city-fm" },
            { "Vice City True Stories", "vice-city-true-stories" },
            { "WKTT", "wktt" },
            { "Worldwide FM", "worldwide-fm" }
        };

        private static readonly HashSet<string> PodcastOnlyStationIds = new HashSet<string>(StringComparer.OrdinalIgnoreCase)
        {
            "drunk-kings",
            "fuck-marry-murder",
            "the-sniper-of-la-perle",
            "final-act",
            "the-safe-trap",
            "vice-city-true-stories",
            "thrillbilly-mud-club-radio"
        };

        private static readonly HashSet<string> TalkAlsoPodcastIds = new HashSet<string>(StringComparer.OrdinalIgnoreCase)
        {
            "drunk-kings",
            "fuck-marry-murder",
            "the-sniper-of-la-perle",
            "final-act",
            "the-safe-trap",
            "vice-city-true-stories",
            "thrillbilly-mud-club-radio",
            "the-wipe",
            "wktt"
        };

        private static readonly Regex HexSuffixRegex = new Regex(@"\s*@[0-9a-fA-F]+(?:\s*\([^)]+\))?$", RegexOptions.Compiled);
        private static readonly Regex ApostropheRegex = new Regex(@"(?<=[A-Za-z])_(?=[A-Za-z])", RegexOptions.Compiled);
        private static readonly Regex TrackPrefixRegex = new Regex(@"^\d{1,5}(?:\s*-\s*|[._]\s*|\s+)", RegexOptions.Compiled);

        private readonly ConcurrentDictionary<string, string> tokenToFilePath = new ConcurrentDictionary<string, string>();
        private Dictionary<string, double> durationCache = new Dictionary<string, double>();
        private Dictionary<string, ProbedTrackMetadata> metadataCache = new Dictionary<string, ProbedTrackMetadata>();
        private readonly object cacheLock = new object();
        private bool durationCacheDirty = false;
        private bool metadataCacheDirty = false;
        private readonly JavaScriptSerializer json = new JavaScriptSerializer { MaxJsonLength = 64 * 1024 * 1024 };

        public OggPackScanner()
        {
            LoadDurationCache();
            LoadMetadataCache();
        }

        public string ResolveTokenToPath(string token)
        {
            string p;
            if (tokenToFilePath.TryGetValue(token, out p)) return p;
            return null;
        }

        public LibraryScanResult Scan(AppConfig cfg)
        {
            var sw = System.Diagnostics.Stopwatch.StartNew();
            tokenToFilePath.Clear();

            var localStations = new Dictionary<string, ScannedStationLibrary>(StringComparer.OrdinalIgnoreCase);
            var cachedStations = new Dictionary<string, ScannedStationLibrary>(StringComparer.OrdinalIgnoreCase);
            var localPodcasts = new List<ScannedPodcastEpisode>();
            var folderSummaries = new List<PackFolderSummary>();
            var seenPodcastKeys = new HashSet<string>(StringComparer.OrdinalIgnoreCase);

            int totalLocalFiles = 0;
            int totalOggFiles = 0;

            // 1. Scan user-linked OGG/M4A data pack folders (in-place, zero copy!)
            if (cfg.packFolders != null)
            {
                foreach (string rawFolder in cfg.packFolders)
                {
                    if (string.IsNullOrWhiteSpace(rawFolder)) continue;
                    string folder = rawFolder.Trim();
                    var summary = new PackFolderSummary { path = folder, exists = Directory.Exists(folder) };
                    if (summary.exists)
                    {
                        var touchedStations = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                        int filesInFolder = 0;
                        int oggsInFolder = 0;
                        ScanRootFolder(folder, localStations, localPodcasts, seenPodcastKeys, touchedStations, ref filesInFolder, ref oggsInFolder);
                        summary.stationCount = touchedStations.Count;
                        summary.fileCount = filesInFolder;
                        summary.oggCount = oggsInFolder;
                        totalLocalFiles += filesInFolder;
                        totalOggFiles += oggsInFolder;
                    }
                    folderSummaries.Add(summary);
                }
            }

            // 2. Scan default %LocalAppData%\ViceRadio\Stations folder
            if (Directory.Exists(ConfigStore.StationsDir))
            {
                var touched = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                int fCount = 0, oCount = 0;
                ScanRootFolder(ConfigStore.StationsDir, localStations, localPodcasts, seenPodcastKeys, touched, ref fCount, ref oCount);
                totalLocalFiles += fCount;
                totalOggFiles += oCount;
            }

                // 3. Scan individual imported files
            if (cfg.importedFiles != null)
            {
                foreach (string filePath in cfg.importedFiles)
                {
                    if (string.IsNullOrWhiteSpace(filePath) || !File.Exists(filePath)) continue;
                    string ext = Path.GetExtension(filePath);
                    if (!SupportedExts.Contains(ext)) continue;
                    string stem = Path.GetFileNameWithoutExtension(filePath);
                    string stationId = ResolveStationId(stem);
                    var clip = BuildClip(filePath, Path.GetFileName(filePath), stationId, "music", true, -1, -1, true);
                    var lib = GetOrCreate(localStations, stationId, "local");
                    if (clip.duration >= 1200 && lib.continuous == null) lib.continuous = clip;
                    else lib.tracks.Add(clip);
                    totalLocalFiles++;
                    if (IsOggExt(ext)) totalOggFiles++;
                }
            }

            // 3.5. Scan user-defined Custom Stations (arbitrary local folder + custom logo!)
            if (cfg.customStations != null)
            {
                foreach (CustomStationConfig cs in cfg.customStations)
                {
                    if (cs == null || string.IsNullOrWhiteSpace(cs.id) || string.IsNullOrWhiteSpace(cs.folderPath)) continue;
                    string folder = cs.folderPath.Trim();
                    if (!Directory.Exists(folder)) continue;

                    string stName = string.IsNullOrWhiteSpace(cs.name) ? Path.GetFileName(folder.TrimEnd('\\', '/')) : cs.name.Trim();
                    var lib = new ScannedStationLibrary { stationId = cs.id, sourceStatus = "local" };
                    int csFiles = 0, csOggs = 0;
                    ScanCustomStationDirectory(folder, cs.id, stName, lib, ref csFiles, ref csOggs);
                    if (!IsLibraryEmpty(lib))
                    {
                        localStations[cs.id] = lib;
                        totalLocalFiles += csFiles;
                        totalOggFiles += csOggs;
                    }
                }
            }

            // 4. Scan offline cache directory (%LocalAppData%\ViceRadio\StationCache)
            long totalCacheBytes = 0;
            if (Directory.Exists(ConfigStore.CacheDir))
            {
                foreach (string stationDir in Directory.GetDirectories(ConfigStore.CacheDir))
                {
                    string sid = ResolveCachedStationId(Path.GetFileName(stationDir));
                    var lib = new ScannedStationLibrary { stationId = sid, sourceStatus = "cached" };
                    ScanSingleStationDirectory(stationDir, sid, Path.GetFileName(stationDir), lib, null, null, ref totalCacheBytes);
                    if (!IsLibraryEmpty(lib))
                    {
                        cachedStations[sid] = lib;
                    }
                }
            }

            SaveDurationCacheIfDirty();
            SaveMetadataCacheIfDirty();
            sw.Stop();

            return new LibraryScanResult
            {
                localStations = localStations,
                cachedStations = cachedStations,
                localPodcasts = localPodcasts,
                folderSummaries = folderSummaries,
                totalCacheBytes = totalCacheBytes,
                totalLocalFiles = totalLocalFiles,
                totalOggFiles = totalOggFiles,
                scanMs = sw.ElapsedMilliseconds
            };
        }

        private void ScanRootFolder(
            string rootFolder,
            Dictionary<string, ScannedStationLibrary> stations,
            List<ScannedPodcastEpisode> podcasts,
            HashSet<string> seenPodcastKeys,
            HashSet<string> touchedStations,
            ref int fileCount,
            ref int oggCount)
        {
            // Check if the user selected a single station folder directly (e.g. "Flash FM")
            string rootName = Path.GetFileName(rootFolder.TrimEnd('\\', '/'));
            if (ExactFolderToStationId.ContainsKey(rootName))
            {
                string directId = ExactFolderToStationId[rootName];
                ScanMappedStationDir(rootFolder, directId, rootName, stations, podcasts, seenPodcastKeys, touchedStations, ref fileCount, ref oggCount);
                return;
            }

            // Check if there is a nested "radio" folder containing the stations (e.g. user extracted radio.zip into a parent folder)
            string nestedRadio = Path.Combine(rootFolder, "radio");
            if (Directory.Exists(nestedRadio) && Directory.GetDirectories(nestedRadio).Length >= 3)
            {
                ScanRootFolder(nestedRadio, stations, podcasts, seenPodcastKeys, touchedStations, ref fileCount, ref oggCount);
            }

            // Scan top-level subfolders
            foreach (string subDir in Directory.GetDirectories(rootFolder))
            {
                string folderName = Path.GetFileName(subDir);
                if (folderName.StartsWith(".")) continue;
                string lower = folderName.ToLowerInvariant();

                if (lower == "radio") continue; // already scanned above
                if (lower == "podcasts" || lower == "ondemand" || lower == "on-demand")
                {
                    ScanPodcastDirectory(subDir, "Imported On Demand", podcasts, seenPodcastKeys, ref fileCount, ref oggCount);
                    continue;
                }
                if (lower == "gta-vi" || lower == "gtavi" || lower == "vi" || lower == "stations")
                {
                    ScanFlatFolder(subDir, stations, touchedStations, ref fileCount, ref oggCount);
                    continue;
                }

                string stationId = ResolveStationId(folderName);
                ScanMappedStationDir(subDir, stationId, folderName, stations, podcasts, seenPodcastKeys, touchedStations, ref fileCount, ref oggCount);
            }

            // Also scan flat audio files at root (e.g. flash-fm.ogg)
            ScanFlatFolder(rootFolder, stations, touchedStations, ref fileCount, ref oggCount);
        }

        private void ScanFlatFolder(
            string dir,
            Dictionary<string, ScannedStationLibrary> stations,
            HashSet<string> touchedStations,
            ref int fileCount,
            ref int oggCount)
        {
            string[] files;
            try { files = Directory.GetFiles(dir); } catch { return; }
            Array.Sort(files, StringComparer.OrdinalIgnoreCase);
            foreach (string file in files)
            {
                string name = Path.GetFileName(file);
                if (name.StartsWith(".")) continue;
                string ext = Path.GetExtension(file);
                if (!SupportedExts.Contains(ext)) continue;

                string stem = Path.GetFileNameWithoutExtension(file);
                string stationId = ResolveStationId(stem);
                var clip = BuildClip(file, name, stationId, "music", true);
                var lib = GetOrCreate(stations, stationId, "local");
                if (clip.duration >= 1200 || lib.continuous == null) lib.continuous = clip;
                else lib.tracks.Add(clip);

                touchedStations.Add(stationId);
                fileCount++;
                if (IsOggExt(ext)) oggCount++;
            }
        }

        private void ScanMappedStationDir(
            string dir,
            string stationId,
            string displayStationName,
            Dictionary<string, ScannedStationLibrary> stations,
            List<ScannedPodcastEpisode> podcasts,
            HashSet<string> seenPodcastKeys,
            HashSet<string> touchedStations,
            ref int fileCount,
            ref int oggCount)
        {
            bool isPodcastOnly = PodcastOnlyStationIds.Contains(stationId);
            ScannedStationLibrary lib = isPodcastOnly ? null : GetOrCreate(stations, stationId, "local");

            string[] files;
            try { files = Directory.GetFiles(dir, "*", SearchOption.AllDirectories); } catch { return; }
            Array.Sort(files, StringComparer.OrdinalIgnoreCase);

            foreach (string file in files)
            {
                string fn = Path.GetFileName(file);
                if (fn.StartsWith(".")) continue;
                string ext = Path.GetExtension(file);
                if (!SupportedExts.Contains(ext)) continue;

                // Exact parity with build_from_downloads.py: skip stem 3 duplicate on The Vault
                if (stationId == "the-vault-radio" && fn.ToLowerInvariant().Contains("(stem 3)"))
                {
                    continue;
                }

                string rel = file.Substring(dir.Length).TrimStart('\\', '/').Replace('\\', '/');
                double duration = GetCachedDuration(file);
                string bucket = ClassifyClip(rel, fn, duration);

                fileCount++;
                if (IsOggExt(ext)) oggCount++;

                string cleanedStem = CleanDisplayStem(fn);
                string title, artist;
                ParseTrackMetadata(cleanedStem, displayStationName, out title, out artist);

                string token = RegisterMediaToken(file);
                string mediaUrl = "/api/media?id=" + token;
                long size = 0;
                try { size = new FileInfo(file).Length; } catch { }

                if (isPodcastOnly || (TalkAlsoPodcastIds.Contains(stationId) && (bucket == "tracks" || bucket == "continuous")))
                {
                    string podKey = stationId + "|" + rel;
                    if (!seenPodcastKeys.Contains(podKey))
                    {
                        seenPodcastKeys.Add(podKey);
                        string accent, artwork;
                        GetPodcastVisuals(stationId, displayStationName, rel, out accent, out artwork);
                        podcasts.Add(new ScannedPodcastEpisode
                        {
                            id = "local-pod-" + token,
                            showName = displayStationName,
                            title = title,
                            host = (string.IsNullOrEmpty(artist) || artist.Equals(displayStationName, StringComparison.OrdinalIgnoreCase)) ? DefaultShowHost(stationId, displayStationName) : artist,
                            duration = Math.Max(15.0, duration),
                            description = displayStationName + " • " + fn,
                            accentHex = accent,
                            artworkName = artwork,
                            localUrl = mediaUrl,
                            format = ext.TrimStart('.').ToUpperInvariant()
                        });
                    }
                    if (isPodcastOnly)
                    {
                        touchedStations.Add(stationId);
                        continue;
                    }
                }

                var clip = new ScannedClip
                {
                    id = token,
                    title = title,
                    artist = artist,
                    kind = BucketToSegmentKind(bucket, stationId),
                    duration = duration,
                    localUrl = mediaUrl,
                    relativePath = rel,
                    byteSize = size,
                    format = ext.TrimStart('.').ToUpperInvariant()
                };

                if ((stationId == "the-vault-radio" && bucket == "continuous" && lib.continuous == null)
                    || (bucket == "continuous" && lib.continuous == null && lib.tracks.Count == 0 && lib.djClips.Count == 0))
                {
                    lib.continuous = clip;
                }
                else if (bucket == "dj") lib.djClips.Add(clip);
                else if (bucket == "ads") lib.ads.Add(clip);
                else if (bucket == "idents") lib.idents.Add(clip);
                else if (bucket == "news") lib.news.Add(clip);
                else lib.tracks.Add(clip);

                touchedStations.Add(stationId);
            }

            if (lib != null && IsLibraryEmpty(lib))
            {
                stations.Remove(stationId);
            }
        }

        private void ScanCustomStationDirectory(
            string dir,
            string stationId,
            string displayStationName,
            ScannedStationLibrary lib,
            ref int fileCount,
            ref int oggCount)
        {
            string[] files;
            try { files = Directory.GetFiles(dir, "*", SearchOption.AllDirectories); } catch { return; }
            Array.Sort(files, StringComparer.OrdinalIgnoreCase);

            foreach (string file in files)
            {
                string fn = Path.GetFileName(file);
                if (fn.StartsWith(".")) continue;
                string ext = Path.GetExtension(file);
                if (!SupportedExts.Contains(ext)) continue;

                string rel = file.Substring(dir.Length).TrimStart('\\', '/').Replace('\\', '/');
                double duration = GetCachedDuration(file);
                string bucket = ClassifyClip(rel, fn, duration);
                // Keep all regular tracks (< 45 min) as discrete playlist items unless it's truly a single giant mix
                if (bucket == "continuous" && duration < 2700.0) bucket = "tracks";

                fileCount++;
                if (IsOggExt(ext)) oggCount++;

                var clip = BuildClip(file, rel, displayStationName, BucketToSegmentKind(bucket, stationId), true, duration, -1, true);

                if (bucket == "continuous" && lib.continuous == null && lib.tracks.Count == 0 && lib.djClips.Count == 0)
                {
                    lib.continuous = clip;
                }
                else if (bucket == "dj") lib.djClips.Add(clip);
                else if (bucket == "ads") lib.ads.Add(clip);
                else if (bucket == "idents") lib.idents.Add(clip);
                else if (bucket == "news") lib.news.Add(clip);
                else lib.tracks.Add(clip);
            }
        }

        private void ScanSingleStationDirectory(
            string dir,
            string stationId,
            string displayStationName,
            ScannedStationLibrary lib,
            List<ScannedPodcastEpisode> podcasts,
            HashSet<string> seenPodcastKeys,
            ref long totalBytes)
        {
            string[] files;
            try { files = Directory.GetFiles(dir, "*", SearchOption.AllDirectories); } catch { return; }
            Array.Sort(files, StringComparer.OrdinalIgnoreCase);

            foreach (string file in files)
            {
                string fn = Path.GetFileName(file);
                if (fn.StartsWith(".") || fn.EndsWith(".part", StringComparison.OrdinalIgnoreCase)) continue;
                long size = 0;
                try { size = new FileInfo(file).Length; } catch { }
                totalBytes += size;
                if (size < 4096) continue;
                string ext = Path.GetExtension(file);
                if (!SupportedExts.Contains(ext)) continue;

                string rel = file.Substring(dir.Length).TrimStart('\\', '/').Replace('\\', '/');
                double duration = GetCachedDuration(file);
                string bucket = ClassifyClip(rel, fn, duration);
                var clip = BuildClip(file, rel, displayStationName, BucketToSegmentKind(bucket, stationId), false, duration, size);

                if (bucket == "continuous" && lib.continuous == null) lib.continuous = clip;
                else if (bucket == "dj") lib.djClips.Add(clip);
                else if (bucket == "ads") lib.ads.Add(clip);
                else if (bucket == "idents") lib.idents.Add(clip);
                else if (bucket == "news") lib.news.Add(clip);
                else lib.tracks.Add(clip);
            }
        }

        private void ScanPodcastDirectory(
            string dir,
            string showName,
            List<ScannedPodcastEpisode> podcasts,
            HashSet<string> seenPodcastKeys,
            ref int fileCount,
            ref int oggCount)
        {
            string[] files;
            try { files = Directory.GetFiles(dir, "*", SearchOption.AllDirectories); } catch { return; }
            Array.Sort(files, StringComparer.OrdinalIgnoreCase);

            foreach (string file in files)
            {
                string fn = Path.GetFileName(file);
                if (fn.StartsWith(".")) continue;
                string ext = Path.GetExtension(file);
                if (!SupportedExts.Contains(ext)) continue;

                fileCount++;
                if (IsOggExt(ext)) oggCount++;

                string key = "pod|" + file;
                if (seenPodcastKeys.Contains(key)) continue;
                seenPodcastKeys.Add(key);

                double dur = GetCachedDuration(file);
                string cleaned = CleanDisplayStem(fn);
                string title, artist;
                ParseTrackMetadata(cleaned, showName, out title, out artist);
                string token = RegisterMediaToken(file);
                string accent, artwork;
                GetPodcastVisuals("", showName, fn, out accent, out artwork);

                podcasts.Add(new ScannedPodcastEpisode
                {
                    id = "local-pod-" + token,
                    showName = showName,
                    title = title,
                    host = string.IsNullOrEmpty(artist) ? "Local Audio" : artist,
                    duration = Math.Max(30.0, dur),
                    description = "Imported local episode (" + fn + ")",
                    accentHex = accent,
                    artworkName = artwork,
                    localUrl = "/api/media?id=" + token,
                    format = ext.TrimStart('.').ToUpperInvariant()
                });
            }
        }

        private ScannedClip BuildClip(string filePath, string relPath, string stationDisplay, string kind, bool isLocal, double knownDur = -1, long knownSize = -1, bool probeRichTags = false)
        {
            double dur = knownDur > 0 ? knownDur : GetCachedDuration(filePath);
            long size = knownSize >= 0 ? knownSize : (File.Exists(filePath) ? new FileInfo(filePath).Length : 0);
            string fn = Path.GetFileName(filePath);
            string cleaned = CleanDisplayStem(fn);
            string title, artist;
            ParseTrackMetadata(cleaned, stationDisplay, out title, out artist);
            string album = "";
            string year = "";
            bool hasCover = false;

            if (probeRichTags)
            {
                ProbedTrackMetadata meta = GetCachedMetadata(filePath);
                if (meta != null)
                {
                    if (!string.IsNullOrEmpty(meta.title)) title = meta.title;
                    if (!string.IsNullOrEmpty(meta.artist)) artist = meta.artist;
                    if (!string.IsNullOrEmpty(meta.album)) album = meta.album;
                    if (!string.IsNullOrEmpty(meta.year)) year = meta.year;
                    hasCover = meta.hasCover;
                }
            }

            string token = RegisterMediaToken(filePath);
            string ext = Path.GetExtension(filePath).TrimStart('.').ToUpperInvariant();

            return new ScannedClip
            {
                id = token,
                title = title,
                artist = artist,
                album = album,
                year = year,
                coverUrl = hasCover ? ("/api/media-cover?id=" + token) : null,
                kind = kind,
                duration = dur,
                localUrl = "/api/media?id=" + token,
                relativePath = relPath,
                byteSize = size,
                format = ext
            };
        }

        private string RegisterMediaToken(string fullPath)
        {
            using (SHA1 sha1 = SHA1.Create())
            {
                byte[] hash = sha1.ComputeHash(Encoding.UTF8.GetBytes(fullPath.ToLowerInvariant()));
                StringBuilder sb = new StringBuilder(24);
                for (int i = 0; i < 12; i++) sb.Append(hash[i].ToString("x2"));
                string tok = sb.ToString();
                tokenToFilePath[tok] = fullPath;
                return tok;
            }
        }

        private double GetCachedDuration(string filePath)
        {
            try
            {
                FileInfo fi = new FileInfo(filePath);
                string key = filePath.ToLowerInvariant() + "|" + fi.Length + "|" + fi.LastWriteTimeUtc.Ticks;
                lock (cacheLock)
                {
                    double cached;
                    if (durationCache.TryGetValue(key, out cached) && cached > 0) return cached;
                }
                double probed = AudioDurationProber.ProbeDurationSeconds(filePath);
                lock (cacheLock)
                {
                    durationCache[key] = probed;
                    durationCacheDirty = true;
                }
                return probed;
            }
            catch
            {
                return 180.0;
            }
        }

        private void LoadDurationCache()
        {
            try
            {
                string path = Path.Combine(ConfigStore.DataDir, "duration_cache.json");
                if (File.Exists(path))
                {
                    var loaded = json.Deserialize<Dictionary<string, double>>(File.ReadAllText(path));
                    if (loaded != null) durationCache = loaded;
                }
            }
            catch { }
        }

        private void SaveDurationCacheIfDirty()
        {
            lock (cacheLock)
            {
                if (!durationCacheDirty) return;
                durationCacheDirty = false;
                try
                {
                    string path = Path.Combine(ConfigStore.DataDir, "duration_cache.json");
                    File.WriteAllText(path, json.Serialize(durationCache));
                }
                catch { }
            }
        }

        private ProbedTrackMetadata GetCachedMetadata(string filePath)
        {
            try
            {
                FileInfo fi = new FileInfo(filePath);
                string key = filePath.ToLowerInvariant() + "|" + fi.Length + "|" + fi.LastWriteTimeUtc.Ticks;
                lock (cacheLock)
                {
                    ProbedTrackMetadata cached;
                    if (metadataCache.TryGetValue(key, out cached) && cached != null) return cached;
                }
                ProbedTrackMetadata probed = AudioMetadataReader.Probe(filePath);
                lock (cacheLock)
                {
                    metadataCache[key] = probed;
                    metadataCacheDirty = true;
                }
                return probed;
            }
            catch
            {
                return null;
            }
        }

        private void LoadMetadataCache()
        {
            try
            {
                string path = Path.Combine(ConfigStore.DataDir, "metadata_cache.json");
                if (File.Exists(path))
                {
                    var loaded = json.Deserialize<Dictionary<string, ProbedTrackMetadata>>(File.ReadAllText(path));
                    if (loaded != null) metadataCache = loaded;
                }
            }
            catch { }
        }

        private void SaveMetadataCacheIfDirty()
        {
            lock (cacheLock)
            {
                if (!metadataCacheDirty) return;
                metadataCacheDirty = false;
                try
                {
                    string path = Path.Combine(ConfigStore.DataDir, "metadata_cache.json");
                    File.WriteAllText(path, json.Serialize(metadataCache));
                }
                catch { }
            }
        }

        private static readonly HashSet<string> MultiGamePrefixes = new HashSet<string>(StringComparer.OrdinalIgnoreCase)
        {
            "gta1", "london", "gta2", "gta3", "vc", "sa", "lcs", "vcs", "iv", "ctw", "v", "vi"
        };

        public static string ResolveCachedStationId(string folderName)
        {
            if (string.IsNullOrWhiteSpace(folderName)) return "unknown";
            string trimmed = folderName.Trim();
            int sep = trimmed.IndexOf('_');
            if (sep > 0 && sep < trimmed.Length - 1)
            {
                string prefix = trimmed.Substring(0, sep).ToLowerInvariant();
                if (MultiGamePrefixes.Contains(prefix))
                {
                    return prefix + ":" + trimmed.Substring(sep + 1);
                }
            }
            return ResolveStationId(trimmed);
        }

        public static string ResolveStationId(string rawName)
        {
            if (string.IsNullOrWhiteSpace(rawName)) return "unknown";
            string trimmed = rawName.Trim();
            string exact;
            if (ExactFolderToStationId.TryGetValue(trimmed, out exact)) return exact;

            string slug = trimmed.ToLowerInvariant().Replace("_", "-").Replace(" ", "-");
            while (slug.Contains("--")) slug = slug.Replace("--", "-");
            slug = slug.Trim('-');

            if (slug.Contains("flash")) return "flash-fm";
            if (slug.Contains("cocoteo")) return "cocoteo-fm";
            if (slug.Contains("dirty-south")) return "dirty-south-classics";
            if (slug.Contains("back-country")) return "back-country-radio";
            if (slug.Contains("afrobank")) return "afrobank-fm";
            if (slug.Contains("chamber")) return "the-chamber-106-6";
            if (slug.Contains("vice-city")) return "vice-city-fm";
            if (slug.Contains("v-rock") || slug.Contains("vrock")) return "v-rock";
            if (slug.Contains("emotion")) return "emotion-98-3";
            if (slug.Contains("vcrr") || slug.Contains("rap-radio")) return "vcrr";
            if (slug.Contains("honey")) return "honey-fm";
            if (slug.Contains("stockyard")) return "stockyard-fm";
            if (slug.Contains("worldwide")) return "worldwide-fm";
            if (slug.Contains("circoloco")) return "circoloco-records-radio";
            if (slug.Contains("kaleidoscope")) return "kaleidoscope-fm";
            if (slug.Contains("la-ola")) return "radio-la-ola";
            if (slug.Contains("on-u")) return "radio-on-u";
            if (slug.Contains("gloriana")) return "gloriana-blues-radio";
            if (slug.Contains("leonida-jazz")) return "leonida-jazz-radio";
            if (slug.Contains("symphony")) return "symphony-fm";
            if (slug.Contains("vault")) return "the-vault-radio";
            if (slug.Contains("wktt")) return "wktt";
            if (slug.Contains("wipe")) return "the-wipe";
            if (slug.Contains("drunk-kings")) return "drunk-kings";
            if (slug.Contains("fuck-marry") || slug.Contains("fuck,-marry")) return "fuck-marry-murder";
            if (slug.Contains("sniper") || slug.Contains("la-perle")) return "the-sniper-of-la-perle";
            if (slug.Contains("final-act")) return "final-act";
            if (slug.Contains("safe-trap")) return "the-safe-trap";
            if (slug.Contains("true-stories")) return "vice-city-true-stories";
            if (slug.Contains("thrillbilly") || slug.Contains("mud-club")) return "thrillbilly-mud-club-radio";
            return slug;
        }

        private static string CleanDisplayStem(string filename)
        {
            string stem = Path.GetFileNameWithoutExtension(filename);
            stem = HexSuffixRegex.Replace(stem, "").Trim();
            stem = ApostropheRegex.Replace(stem, "'");
            stem = stem.Replace("_ ", ": ");
            return stem.Trim();
        }

        private static void ParseTrackMetadata(string rawStem, string stationName, out string title, out string artist)
        {
            string cleaned = TrackPrefixRegex.Replace(rawStem, "").Trim();
            int idx = cleaned.IndexOf(" - ", StringComparison.Ordinal);
            if (idx > 0)
            {
                string a = cleaned.Substring(0, idx).Trim();
                string t = cleaned.Substring(idx + 3).Trim();
                if (a.Equals(stationName, StringComparison.OrdinalIgnoreCase))
                {
                    title = t;
                    artist = stationName;
                    return;
                }
                title = t;
                artist = a;
                return;
            }
            title = string.IsNullOrEmpty(cleaned) ? stationName : cleaned;
            artist = stationName;
        }

        private static string ClassifyClip(string relPath, string filename, double duration)
        {
            string lower = "/" + relPath.ToLowerInvariant().Replace('\\', '/');
            string fn = filename.ToLowerInvariant();

            if (lower.Contains("dj & idents") || lower.Contains("/dj/") || fn.StartsWith("dj ") || fn.StartsWith("dj_") || fn.Contains("dj-intro-") || fn.Contains("dj-outro-") || lower.Contains("banter") || lower.Contains("host"))
            {
                if (fn.Contains("ident") || fn.Contains("jingle") || fn.Contains("bumper")) return "idents";
                if (fn.Contains("into ads") || fn.Contains("into_ads") || fn.Contains("advert") || fn.Contains("commercial")) return "ads";
                if (fn.Contains("into news") || fn.Contains("into_news") || fn.Contains("news") || fn.Contains("weazel")) return "news";
                return "dj";
            }
            if (lower.Contains("/ads/") || lower.Contains("/commercial") || fn.Contains("advert") || fn.StartsWith("ad_")) return "ads";
            if (lower.Contains("/idents/") || fn.Contains("ident") || fn.Contains("jingle") || fn.Contains("bumper")) return "idents";
            if (lower.Contains("/news/") || fn.Contains("weazel") || fn.Contains("weather") || fn.Contains("traffic")) return "news";
            if (duration >= 1800.0 || fn.StartsWith("mix ")) return "continuous";
            return "tracks";
        }

        private static string BucketToSegmentKind(string bucket, string stationId)
        {
            if (bucket == "dj") return "dj";
            if (bucket == "ads") return "ad";
            if (bucket == "idents") return "ident";
            if (bucket == "news") return "news";
            if (stationId == "wktt" || stationId == "the-wipe") return "talk";
            return "music";
        }

        private static void GetPodcastVisuals(string stationId, string showName, string path, out string accentHex, out string artworkName)
        {
            string key = (stationId + " " + showName + " " + path).ToLowerInvariant();
            if (key.Contains("drunk-kings") || key.Contains("drunk kings")) { accentHex = "#FF9F1C"; artworkName = "drunk-kings"; return; }
            if (key.Contains("fuck-marry-murder") || key.Contains("fuck, marry")) { accentHex = "#EF233C"; artworkName = "fuck-marry-murder"; return; }
            if (key.Contains("sniper") || key.Contains("la-perle")) { accentHex = "#FFD166"; artworkName = "the-sniper-of-la-perle"; return; }
            if (key.Contains("the-wipe") || key.Contains("the wipe")) { accentHex = "#00C2CB"; artworkName = "the-wipe"; return; }
            if (key.Contains("wktt")) { accentHex = "#FF595E"; artworkName = "wktt"; return; }
            if (key.Contains("vault")) { accentHex = "#3A86FF"; artworkName = "the-vault-radio"; return; }
            if (key.Contains("final-act") || key.Contains("final act")) { accentHex = "#C77DFF"; artworkName = "final-act"; return; }
            if (key.Contains("safe-trap") || key.Contains("safe trap")) { accentHex = "#00F5D4"; artworkName = "the-safe-trap"; return; }
            if (key.Contains("true-stories") || key.Contains("true stories")) { accentHex = "#FF4F7A"; artworkName = "vice-city-true-stories"; return; }
            if (key.Contains("thrillbilly") || key.Contains("mud-club")) { accentHex = "#F77F00"; artworkName = "thrillbilly-mud-club-radio"; return; }
            accentHex = "#8B3DFF";
            artworkName = "gta-vi-badge";
        }

        private static string DefaultShowHost(string stationId, string fallback)
        {
            if (stationId == "the-sniper-of-la-perle") return "Kodak Black • Michaël Brun";
            if (stationId == "drunk-kings") return "DJ EFN, DJ Stevie J, Wax & N.O.R.E.";
            if (stationId == "final-act") return "Reagan Carter (Renée Felice Smith)";
            if (stationId == "fuck-marry-murder") return "Chloe Fineman & Sarah Sherman";
            if (stationId == "the-safe-trap") return "Freddie Gibbs & The Alchemist";
            if (stationId == "vice-city-true-stories") return "Billy Corben & Bradley Walker";
            if (stationId == "thrillbilly-mud-club-radio") return "Kelly County Pirate Feed";
            if (stationId == "the-wipe") return "Dr. Nita";
            if (stationId == "wktt") return "Richard Bastion";
            return fallback;
        }

        private static ScannedStationLibrary GetOrCreate(Dictionary<string, ScannedStationLibrary> map, string id, string status)
        {
            ScannedStationLibrary lib;
            if (!map.TryGetValue(id, out lib))
            {
                lib = new ScannedStationLibrary { stationId = id, sourceStatus = status };
                map[id] = lib;
            }
            return lib;
        }

        private static bool IsLibraryEmpty(ScannedStationLibrary lib)
        {
            return lib.continuous == null && lib.tracks.Count == 0 && lib.djClips.Count == 0 && lib.ads.Count == 0 && lib.idents.Count == 0 && lib.news.Count == 0;
        }

        private static bool IsOggExt(string ext)
        {
            return ext.Equals(".ogg", StringComparison.OrdinalIgnoreCase)
                || ext.Equals(".oga", StringComparison.OrdinalIgnoreCase)
                || ext.Equals(".opus", StringComparison.OrdinalIgnoreCase);
        }
    }
}
