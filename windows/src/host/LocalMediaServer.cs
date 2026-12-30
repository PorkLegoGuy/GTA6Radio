using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Web.Script.Serialization;

namespace ViceRadioWin
{
    public class LocalMediaServer : IDisposable
    {
        private readonly string uiRoot;
        private readonly string assetsRoot;
        private readonly OggPackScanner scanner;
        private readonly Func<AppConfig> getConfig;
        private readonly Action<Dictionary<string, object>> saveConfig;
        private readonly Action<string> notifyUi;
        private readonly JavaScriptSerializer json = new JavaScriptSerializer { MaxJsonLength = 64 * 1024 * 1024 };

        private HttpListener listener;
        private CancellationTokenSource cts;
        private LibraryScanResult latestLibrary;
        private readonly object libraryLock = new object();
        private readonly ConcurrentDictionary<string, bool> downloadingStations = new ConcurrentDictionary<string, bool>(StringComparer.OrdinalIgnoreCase);
        private const long MaxAutoCacheBytes = 2500000000L; // 2.5 GB

        public int Port { get; private set; }
        private string boundHost = "127.0.0.1";
        public string BaseUrl { get { return "http://" + boundHost + ":" + Port; } }

        public LocalMediaServer(
            string uiRoot,
            string assetsRoot,
            OggPackScanner scanner,
            Func<AppConfig> getConfig,
            Action<Dictionary<string, object>> saveConfig,
            Action<string> notifyUi)
        {
            this.uiRoot = uiRoot;
            this.assetsRoot = assetsRoot;
            this.scanner = scanner;
            this.getConfig = getConfig;
            this.saveConfig = saveConfig;
            this.notifyUi = notifyUi;
        }

        public void Start()
        {
            ServicePointManager.SecurityProtocol = SecurityProtocolType.Tls12 | (SecurityProtocolType)12288;
            ServicePointManager.DefaultConnectionLimit = 32;
            ServicePointManager.Expect100Continue = false;
            Port = PickFreePort();
            listener = new HttpListener();
            try
            {
                boundHost = "127.0.0.1";
                listener.Prefixes.Add("http://127.0.0.1:" + Port + "/");
                listener.Start();
            }
            catch
            {
                listener = new HttpListener();
                boundHost = "localhost";
                listener.Prefixes.Add("http://localhost:" + Port + "/");
                listener.Start();
            }

            RescanLibrary();

            cts = new CancellationTokenSource();
            Task.Factory.StartNew(AcceptLoop, cts.Token, TaskCreationOptions.LongRunning, TaskScheduler.Default);
        }

        public LibraryScanResult RescanLibrary()
        {
            var res = scanner.Scan(getConfig());
            lock (libraryLock) { latestLibrary = res; }
            return res;
        }

        public LibraryScanResult GetLibrarySnapshot()
        {
            lock (libraryLock)
            {
                if (latestLibrary == null) latestLibrary = scanner.Scan(getConfig());
                return latestLibrary;
            }
        }

        private static int PickFreePort()
        {
            var l = new TcpListener(IPAddress.Loopback, 0);
            l.Start();
            int p = ((IPEndPoint)l.LocalEndpoint).Port;
            l.Stop();
            return p;
        }

        private void AcceptLoop()
        {
            while (cts != null && !cts.IsCancellationRequested)
            {
                try
                {
                    var ctx = listener.GetContext();
                    ThreadPool.QueueUserWorkItem(delegate { HandleContext(ctx); });
                }
                catch
                {
                    if (cts == null || cts.IsCancellationRequested) break;
                }
            }
        }

        private void HandleContext(HttpListenerContext ctx)
        {
            try
            {
                ctx.Response.Headers["Access-Control-Allow-Origin"] = "*";
                ctx.Response.Headers["Access-Control-Allow-Methods"] = "GET, POST, OPTIONS";
                ctx.Response.Headers["Access-Control-Allow-Headers"] = "Content-Type, Range";

                if (ctx.Request.HttpMethod == "OPTIONS")
                {
                    ctx.Response.StatusCode = 204;
                    ctx.Response.Close();
                    return;
                }

                string path = ctx.Request.Url.AbsolutePath;
                if (path == "/api/config") { HandleConfig(ctx); return; }
                if (path == "/api/screens") { WriteJson(ctx, NativeShell.GetScreenDescriptors()); return; }
                if (path == "/api/library") { WriteJson(ctx, GetLibrarySnapshot()); return; }
                if (path == "/api/rescan") { WriteJson(ctx, RescanLibrary()); return; }
                if (path == "/api/custom-logo") { HandleCustomLogo(ctx); return; }
                if (path == "/api/media-cover") { HandleMediaCover(ctx); return; }
                if (path == "/api/media") { HandleLocalMedia(ctx); return; }
                if (path == "/api/proxy-audio") { HandleProxyAudio(ctx); return; }
                if (path == "/api/proxy-manifest") { HandleProxyManifest(ctx); return; }
                if (path == "/api/cache/station") { HandleCacheStation(ctx); return; }
                if (path == "/api/cache/clip") { HandleCacheSingleClip(ctx); return; }
                if (path == "/api/cache/clear") { HandleClearCache(ctx); return; }
                if (path == "/api/cache/downloading")
                {
                    WriteJson(ctx, new Dictionary<string, object> { { "downloading", new List<string>(downloadingStations.Keys) } });
                    return;
                }

                ServeStatic(ctx, path);
            }
            catch
            {
                try { ctx.Response.StatusCode = 500; ctx.Response.Close(); } catch { }
            }
        }

        private void HandleConfig(HttpListenerContext ctx)
        {
            if (ctx.Request.HttpMethod == "POST")
            {
                string body = ReadBody(ctx.Request);
                var updated = json.Deserialize<Dictionary<string, object>>(body);
                if (updated != null)
                {
                    saveConfig(updated);
                }
            }
            WriteJson(ctx, getConfig());
        }

        private static string GetQueryParam(HttpListenerRequest req, string key)
        {
            if (req == null || req.Url == null || string.IsNullOrEmpty(req.Url.Query)) return "";
            string q = req.Url.Query.TrimStart('?');
            string[] pairs = q.Split('&');
            string prefix = key + "=";
            for (int i = 0; i < pairs.Length; i++)
            {
                string p = pairs[i];
                if (p.StartsWith(prefix, StringComparison.OrdinalIgnoreCase))
                {
                    string rawVal = p.Substring(prefix.Length).Replace("+", "%20");
                    try { return Uri.UnescapeDataString(rawVal); }
                    catch { return rawVal; }
                }
            }
            return "";
        }

        private void HandleLocalMedia(HttpListenerContext ctx)
        {
            string token = GetQueryParam(ctx.Request, "id");
            if (string.IsNullOrEmpty(token))
            {
                ctx.Response.StatusCode = 400;
                ctx.Response.Close();
                return;
            }
            string fullPath = scanner.ResolveTokenToPath(token);
            if (string.IsNullOrEmpty(fullPath) || !File.Exists(fullPath))
            {
                ctx.Response.StatusCode = 404;
                ctx.Response.Close();
                return;
            }
            ServeFileWithRange(ctx, fullPath, MimeTypeFor(fullPath), false);
        }

        private void HandleMediaCover(HttpListenerContext ctx)
        {
            string token = GetQueryParam(ctx.Request, "id");
            if (string.IsNullOrEmpty(token))
            {
                ctx.Response.StatusCode = 400;
                ctx.Response.Close();
                return;
            }
            string fullPath = scanner.ResolveTokenToPath(token);
            if (string.IsNullOrEmpty(fullPath) || !File.Exists(fullPath))
            {
                ctx.Response.StatusCode = 404;
                ctx.Response.Close();
                return;
            }
            string mime;
            byte[] cover = AudioMetadataReader.ExtractCoverBytes(fullPath, out mime);
            if (cover != null && cover.Length > 16)
            {
                ctx.Response.StatusCode = 200;
                ctx.Response.ContentType = string.IsNullOrEmpty(mime) ? "image/jpeg" : mime;
                ctx.Response.Headers["Cache-Control"] = "public, max-age=86400";
                ctx.Response.ContentLength64 = cover.Length;
                ctx.Response.OutputStream.Write(cover, 0, cover.Length);
                ctx.Response.Close();
                return;
            }
            ctx.Response.StatusCode = 404;
            ctx.Response.Close();
        }

        private void HandleCustomLogo(HttpListenerContext ctx)
        {
            string safePath = GetQueryParam(ctx.Request, "path").Trim();
            if (!string.IsNullOrEmpty(safePath) && File.Exists(safePath))
            {
                string ext = Path.GetExtension(safePath).ToLowerInvariant();
                if (ext == ".png" || ext == ".webp" || ext == ".jpg" || ext == ".jpeg" || ext == ".gif" || ext == ".bmp" || ext == ".svg")
                {
                    ServeFileWithRange(ctx, safePath, MimeTypeFor(safePath), false);
                    return;
                }
            }
            string stationId = GetQueryParam(ctx.Request, "id");
            AppConfig cfg = getConfig();
            if (!string.IsNullOrEmpty(stationId) && cfg != null && cfg.customStations != null)
            {
                foreach (CustomStationConfig cs in cfg.customStations)
                {
                    if (cs != null && string.Equals(cs.id, stationId, StringComparison.OrdinalIgnoreCase))
                    {
                        if (!string.IsNullOrWhiteSpace(cs.logoPath) && File.Exists(cs.logoPath))
                        {
                            ServeFileWithRange(ctx, cs.logoPath, MimeTypeFor(cs.logoPath), false);
                            return;
                        }
                        break;
                    }
                }
            }
            string fallback = Path.Combine(assetsRoot, "brand-mark-cutout.png");
            if (!File.Exists(fallback)) fallback = Path.Combine(assetsRoot, "AppIcon.png");
            if (File.Exists(fallback))
            {
                ServeFileWithRange(ctx, fallback, MimeTypeFor(fallback), true);
                return;
            }
            ctx.Response.StatusCode = 404;
            ctx.Response.Close();
        }

        private void HandleProxyAudio(HttpListenerContext ctx)
        {
            string rawUrl = GetQueryParam(ctx.Request, "url");
            if (string.IsNullOrWhiteSpace(rawUrl) ||
                (!rawUrl.StartsWith("https://", StringComparison.OrdinalIgnoreCase) &&
                 !rawUrl.StartsWith("http://", StringComparison.OrdinalIgnoreCase)))
            {
                ctx.Response.StatusCode = 400;
                ctx.Response.Close();
                return;
            }

            HttpWebRequest req = null;
            HttpWebResponse resp = null;
            try
            {
                req = (HttpWebRequest)WebRequest.Create(rawUrl);
                req.Method = ctx.Request.HttpMethod == "HEAD" ? "HEAD" : "GET";
                req.AllowAutoRedirect = true;
                req.Timeout = 20000;
                req.ReadWriteTimeout = 30000;
                req.UserAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) ViceRadio/1.0";
                req.Accept = "*/*";
                req.KeepAlive = true;

                string rangeHeader = ctx.Request.Headers["Range"];
                if (!string.IsNullOrEmpty(rangeHeader) && rangeHeader.StartsWith("bytes=", StringComparison.OrdinalIgnoreCase))
                {
                    string spec = rangeHeader.Substring(6).Trim();
                    int dash = spec.IndexOf('-');
                    if (dash >= 0)
                    {
                        string sPart = spec.Substring(0, dash).Trim();
                        string ePart = spec.Substring(dash + 1).Trim();
                        long fromVal, toVal;
                        if (long.TryParse(sPart, out fromVal))
                        {
                            if (!string.IsNullOrEmpty(ePart) && long.TryParse(ePart, out toVal))
                                req.AddRange("bytes", fromVal, toVal);
                            else
                                req.AddRange("bytes", fromVal);
                        }
                    }
                }

                try
                {
                    resp = (HttpWebResponse)req.GetResponse();
                }
                catch (WebException wex)
                {
                    resp = wex.Response as HttpWebResponse;
                    if (resp == null)
                    {
                        ctx.Response.StatusCode = 502;
                        ctx.Response.Close();
                        return;
                    }
                }

                ctx.Response.StatusCode = (int)resp.StatusCode;
                string ct = resp.ContentType;
                ctx.Response.ContentType = string.IsNullOrEmpty(ct) ? "audio/mp4" : ct;
                ctx.Response.Headers["Accept-Ranges"] = "bytes";
                string cr = resp.Headers["Content-Range"];
                if (!string.IsNullOrEmpty(cr)) ctx.Response.Headers["Content-Range"] = cr;
                if (resp.ContentLength >= 0) ctx.Response.ContentLength64 = resp.ContentLength;

                if (req.Method != "HEAD")
                {
                    using (var upstream = resp.GetResponseStream())
                    {
                        if (upstream != null)
                        {
                            byte[] buffer = new byte[32768];
                            int n;
                            while ((n = upstream.Read(buffer, 0, buffer.Length)) > 0)
                            {
                                try
                                {
                                    ctx.Response.OutputStream.Write(buffer, 0, n);
                                }
                                catch
                                {
                                    // WebView2 aborted range request (normal when seeking or switching stations)
                                    try { req.Abort(); } catch { }
                                    break;
                                }
                            }
                        }
                    }
                }
                try { ctx.Response.Close(); } catch { }
            }
            catch
            {
                try { if (req != null) req.Abort(); } catch { }
                try { ctx.Response.StatusCode = 502; ctx.Response.Close(); } catch { }
            }
            finally
            {
                try { if (resp != null) resp.Close(); } catch { }
            }
        }

        private void HandleProxyManifest(HttpListenerContext ctx)
        {
            string rawUrl = GetQueryParam(ctx.Request, "url");
            if (string.IsNullOrWhiteSpace(rawUrl))
            {
                ctx.Response.StatusCode = 400;
                WriteJson(ctx, new Dictionary<string, object> { { "error", "Missing url" } });
                return;
            }
            try
            {
                var req = (HttpWebRequest)WebRequest.Create(rawUrl);
                req.Timeout = 20000;
                req.UserAgent = "ViceRadio-Windows/1.0";
                using (var resp = (HttpWebResponse)req.GetResponse())
                using (var sr = new StreamReader(resp.GetResponseStream(), Encoding.UTF8))
                {
                    string text = sr.ReadToEnd();
                    byte[] bytes = Encoding.UTF8.GetBytes(text);
                    ctx.Response.ContentType = "application/json; charset=utf-8";
                    ctx.Response.ContentLength64 = bytes.Length;
                    ctx.Response.OutputStream.Write(bytes, 0, bytes.Length);
                    ctx.Response.Close();
                }
            }
            catch (Exception ex)
            {
                ctx.Response.StatusCode = 502;
                WriteJson(ctx, new Dictionary<string, object> { { "error", ex.Message } });
            }
        }

        private void HandleCacheStation(HttpListenerContext ctx)
        {
            string body = ReadBody(ctx.Request);
            var req = json.Deserialize<Dictionary<string, object>>(body);
            string stationId = req != null && req.ContainsKey("stationId") ? Convert.ToString(req["stationId"]) : "";
            var clipsObj = req != null && req.ContainsKey("clips") ? req["clips"] as System.Collections.ArrayList : null;

            if (string.IsNullOrEmpty(stationId) || clipsObj == null || clipsObj.Count == 0)
            {
                ctx.Response.StatusCode = 400;
                WriteJson(ctx, new Dictionary<string, object> { { "error", "Invalid station or clips" } });
                return;
            }

            if (!downloadingStations.TryAdd(stationId, true))
            {
                WriteJson(ctx, new Dictionary<string, object> { { "started", false }, { "alreadyDownloading", true } });
                return;
            }

            var jobs = new List<KeyValuePair<string, string>>();
            foreach (var item in clipsObj)
            {
                var dict = item as Dictionary<string, object>;
                if (dict == null) continue;
                string url = dict.ContainsKey("url") ? Convert.ToString(dict["url"]) : "";
                string rel = dict.ContainsKey("relativePath") ? Convert.ToString(dict["relativePath"]) : "";
                if (!string.IsNullOrEmpty(url)) jobs.Add(new KeyValuePair<string, string>(url, rel));
            }

            Task.Factory.StartNew(delegate
            {
                int saved = 0;
                try
                {
                    foreach (var job in jobs)
                    {
                        if (DownloadToCache(stationId, job.Key, job.Value)) saved++;
                    }
                    EnforceCacheLimit(stationId);
                }
                finally
                {
                    bool dummy;
                    downloadingStations.TryRemove(stationId, out dummy);
                    RescanLibrary();
                    if (notifyUi != null)
                    {
                        notifyUi(json.Serialize(new Dictionary<string, object>
                        {
                            { "type", "cache-updated" },
                            { "stationId", stationId },
                            { "saved", saved },
                            { "total", jobs.Count }
                        }));
                    }
                }
            });

            WriteJson(ctx, new Dictionary<string, object> { { "started", true }, { "total", jobs.Count } });
        }

        private void HandleCacheSingleClip(HttpListenerContext ctx)
        {
            string body = ReadBody(ctx.Request);
            var req = json.Deserialize<Dictionary<string, object>>(body);
            string stationId = req != null && req.ContainsKey("stationId") ? Convert.ToString(req["stationId"]) : "";
            string url = req != null && req.ContainsKey("url") ? Convert.ToString(req["url"]) : "";
            string rel = req != null && req.ContainsKey("relativePath") ? Convert.ToString(req["relativePath"]) : "";

            if (string.IsNullOrEmpty(stationId) || string.IsNullOrEmpty(url))
            {
                WriteJson(ctx, new Dictionary<string, object> { { "ok", false } });
                return;
            }

            Task.Factory.StartNew(delegate
            {
                if (DownloadToCache(stationId, url, rel))
                {
                    EnforceCacheLimit(stationId);
                    RescanLibrary();
                    if (notifyUi != null)
                    {
                        notifyUi(json.Serialize(new Dictionary<string, object>
                        {
                            { "type", "cache-updated" },
                            { "stationId", stationId },
                            { "silent", true }
                        }));
                    }
                }
            });

            WriteJson(ctx, new Dictionary<string, object> { { "ok", true } });
        }

        private void HandleClearCache(HttpListenerContext ctx)
        {
            string body = ReadBody(ctx.Request);
            var req = string.IsNullOrWhiteSpace(body) ? null : json.Deserialize<Dictionary<string, object>>(body);
            string stationId = req != null && req.ContainsKey("stationId") ? Convert.ToString(req["stationId"]) : "";

            try
            {
                if (string.IsNullOrEmpty(stationId))
                {
                    if (Directory.Exists(ConfigStore.CacheDir)) Directory.Delete(ConfigStore.CacheDir, true);
                    Directory.CreateDirectory(ConfigStore.CacheDir);
                }
                else
                {
                    string dir = Path.Combine(ConfigStore.CacheDir, SanitizeSegment(stationId));
                    if (Directory.Exists(dir)) Directory.Delete(dir, true);
                }
            }
            catch { }

            WriteJson(ctx, RescanLibrary());
        }

        private bool DownloadToCache(string stationId, string remoteUrl, string relativePath)
        {
            try
            {
                string safeStation = SanitizeSegment(stationId);
                string rel = string.IsNullOrWhiteSpace(relativePath)
                    ? Path.GetFileName(new Uri(remoteUrl).AbsolutePath)
                    : relativePath.Replace('\\', '/').TrimStart('/');
                if (rel.StartsWith(safeStation + "/", StringComparison.OrdinalIgnoreCase))
                {
                    rel = rel.Substring(safeStation.Length + 1);
                }
                if (string.IsNullOrWhiteSpace(rel)) rel = "stream.m4a";

                string targetPath = Path.Combine(ConfigStore.CacheDir, safeStation, rel.Replace('/', Path.DirectorySeparatorChar));
                if (File.Exists(targetPath) && new FileInfo(targetPath).Length > 4096) return true;

                string parent = Path.GetDirectoryName(targetPath);
                if (!Directory.Exists(parent)) Directory.CreateDirectory(parent);

                string partPath = targetPath + ".part";
                var req = (HttpWebRequest)WebRequest.Create(remoteUrl);
                req.Timeout = 30000;
                req.ReadWriteTimeout = 60000;
                req.UserAgent = "ViceRadio-Windows/1.0";

                using (var resp = (HttpWebResponse)req.GetResponse())
                {
                    if ((int)resp.StatusCode < 200 || (int)resp.StatusCode >= 300) return false;
                    using (var input = resp.GetResponseStream())
                    using (var output = new FileStream(partPath, FileMode.Create, FileAccess.Write, FileShare.None))
                    {
                        byte[] buf = new byte[65536];
                        int n;
                        while ((n = input.Read(buf, 0, buf.Length)) > 0)
                        {
                            output.Write(buf, 0, n);
                        }
                    }
                }

                if (new FileInfo(partPath).Length <= 4096)
                {
                    try { File.Delete(partPath); } catch { }
                    return false;
                }
                if (File.Exists(targetPath)) File.Delete(targetPath);
                File.Move(partPath, targetPath);
                try { Directory.SetLastWriteTimeUtc(Path.Combine(ConfigStore.CacheDir, safeStation), DateTime.UtcNow); } catch { }
                return true;
            }
            catch
            {
                return false;
            }
        }

        private void EnforceCacheLimit(string protectedStationId)
        {
            try
            {
                if (!Directory.Exists(ConfigStore.CacheDir)) return;
                var dirs = new List<DirectoryInfo>(new DirectoryInfo(ConfigStore.CacheDir).GetDirectories());
                long total = 0;
                foreach (var d in dirs) total += GetDirectorySize(d);
                if (total <= MaxAutoCacheBytes) return;

                dirs.Sort(delegate(DirectoryInfo a, DirectoryInfo b) { return a.LastWriteTimeUtc.CompareTo(b.LastWriteTimeUtc); });
                foreach (var d in dirs)
                {
                    if (total <= MaxAutoCacheBytes) break;
                    if (d.Name.Equals(protectedStationId, StringComparison.OrdinalIgnoreCase)) continue;
                    long sz = GetDirectorySize(d);
                    try { d.Delete(true); total -= sz; } catch { }
                }
            }
            catch { }
        }

        private static long GetDirectorySize(DirectoryInfo dir)
        {
            long sum = 0;
            try
            {
                foreach (var f in dir.GetFiles("*", SearchOption.AllDirectories)) sum += f.Length;
            }
            catch { }
            return sum;
        }

        private static string SanitizeSegment(string s)
        {
            foreach (char c in Path.GetInvalidFileNameChars()) s = s.Replace(c, '_');
            return s;
        }

        private void ServeStatic(HttpListenerContext ctx, string path)
        {
            if (path == "/" || string.IsNullOrEmpty(path)) path = "/index.html";
            string rel = Uri.UnescapeDataString(path.TrimStart('/')).Replace('/', Path.DirectorySeparatorChar);
            if (rel.Contains(".."))
            {
                ctx.Response.StatusCode = 403;
                ctx.Response.Close();
                return;
            }

            string candidate;
            if (rel.StartsWith("assets" + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase))
            {
                candidate = Path.Combine(assetsRoot, rel.Substring(7));
            }
            else
            {
                candidate = Path.Combine(uiRoot, rel);
            }

            if (!File.Exists(candidate))
            {
                ctx.Response.StatusCode = 404;
                ctx.Response.Close();
                return;
            }

            bool cacheable = rel.StartsWith("assets" + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase);
            ServeFileWithRange(ctx, candidate, MimeTypeFor(candidate), cacheable);
        }

        private void ServeFileWithRange(HttpListenerContext ctx, string filePath, string contentType, bool cacheable)
        {
            FileInfo fi = new FileInfo(filePath);
            long totalLen = fi.Length;
            ctx.Response.ContentType = contentType;
            ctx.Response.Headers["Accept-Ranges"] = "bytes";
            if (cacheable) ctx.Response.Headers["Cache-Control"] = "public, max-age=86400";
            else ctx.Response.Headers["Cache-Control"] = "no-cache";

            string rangeHeader = ctx.Request.Headers["Range"];
            long start = 0;
            long end = totalLen - 1;
            bool isPartial = false;

            if (!string.IsNullOrEmpty(rangeHeader) && rangeHeader.StartsWith("bytes=", StringComparison.OrdinalIgnoreCase))
            {
                string spec = rangeHeader.Substring(6).Trim();
                int dash = spec.IndexOf('-');
                if (dash >= 0)
                {
                    string sPart = spec.Substring(0, dash).Trim();
                    string ePart = spec.Substring(dash + 1).Trim();
                    long parsedStart;
                    long parsedEnd;
                    if (long.TryParse(sPart, out parsedStart))
                    {
                        start = Math.Max(0, parsedStart);
                        if (!string.IsNullOrEmpty(ePart) && long.TryParse(ePart, out parsedEnd))
                        {
                            end = Math.Min(totalLen - 1, parsedEnd);
                        }
                        isPartial = true;
                    }
                    else if (!string.IsNullOrEmpty(ePart) && long.TryParse(ePart, out parsedEnd))
                    {
                        start = Math.Max(0, totalLen - parsedEnd);
                        end = totalLen - 1;
                        isPartial = true;
                    }
                }
            }

            if (start > end || start >= totalLen)
            {
                ctx.Response.StatusCode = 416;
                ctx.Response.Headers["Content-Range"] = "bytes */" + totalLen;
                ctx.Response.Close();
                return;
            }

            long length = end - start + 1;
            if (isPartial)
            {
                ctx.Response.StatusCode = 206;
                ctx.Response.Headers["Content-Range"] = string.Format("bytes {0}-{1}/{2}", start, end, totalLen);
            }
            else
            {
                ctx.Response.StatusCode = 200;
            }
            ctx.Response.ContentLength64 = length;

            using (var fs = new FileStream(filePath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
            {
                fs.Seek(start, SeekOrigin.Begin);
                byte[] buffer = new byte[65536];
                long remaining = length;
                while (remaining > 0)
                {
                    int toRead = (int)Math.Min(buffer.Length, remaining);
                    int n = fs.Read(buffer, 0, toRead);
                    if (n <= 0) break;
                    try
                    {
                        ctx.Response.OutputStream.Write(buffer, 0, n);
                    }
                    catch
                    {
                        break; // Client aborted range stream (normal during audio seeking)
                    }
                    remaining -= n;
                }
            }
            try { ctx.Response.Close(); } catch { }
        }

        private void WriteJson(HttpListenerContext ctx, object payload)
        {
            byte[] bytes = Encoding.UTF8.GetBytes(json.Serialize(payload));
            ctx.Response.ContentType = "application/json; charset=utf-8";
            ctx.Response.ContentLength64 = bytes.Length;
            ctx.Response.OutputStream.Write(bytes, 0, bytes.Length);
            ctx.Response.Close();
        }

        private static string ReadBody(HttpListenerRequest req)
        {
            using (var sr = new StreamReader(req.InputStream, req.ContentEncoding ?? Encoding.UTF8))
            {
                return sr.ReadToEnd();
            }
        }

        private static string MimeTypeFor(string path)
        {
            string ext = Path.GetExtension(path).ToLowerInvariant();
            if (ext == ".html") return "text/html; charset=utf-8";
            if (ext == ".css") return "text/css; charset=utf-8";
            if (ext == ".js") return "application/javascript; charset=utf-8";
            if (ext == ".json") return "application/json; charset=utf-8";
            if (ext == ".png") return "image/png";
            if (ext == ".webp") return "image/webp";
            if (ext == ".jpg" || ext == ".jpeg") return "image/jpeg";
            if (ext == ".gif") return "image/gif";
            if (ext == ".bmp") return "image/bmp";
            if (ext == ".svg") return "image/svg+xml";
            if (ext == ".ico") return "image/x-icon";
            if (ext == ".ogg" || ext == ".oga") return "audio/ogg";
            if (ext == ".opus") return "audio/ogg; codecs=opus";
            if (ext == ".m4a" || ext == ".mp4") return "audio/mp4";
            if (ext == ".aac") return "audio/aac";
            if (ext == ".mp3") return "audio/mpeg";
            if (ext == ".wav") return "audio/wav";
            if (ext == ".flac") return "audio/flac";
            return "application/octet-stream";
        }

        public void Dispose()
        {
            try { if (cts != null) cts.Cancel(); } catch { }
            try { if (listener != null) listener.Stop(); } catch { }
            try { if (listener != null) listener.Close(); } catch { }
        }
    }
}
