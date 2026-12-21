using System;
using System.IO;
using System.Text;

namespace ViceRadioWin
{
    public class ProbedTrackMetadata
    {
        public string title { get; set; }
        public string artist { get; set; }
        public string album { get; set; }
        public string year { get; set; }
        public bool hasCover { get; set; }
        public string coverMime { get; set; }
        public long coverOffset { get; set; } // >0 for raw byte slice in audio file; -1 for base64 Vorbis/Opus METADATA_BLOCK_PICTURE
        public int coverLength { get; set; }
    }

    /// <summary>
    /// Zero-dependency pure C# binary audio tag & embedded cover art reader.
    /// Supports MP3 (ID3v2.2 / v2.3 / v2.4), FLAC (VORBIS_COMMENT + PICTURE),
    /// M4A/MP4 (moov.udta.meta.ilst: ©nam / ©ART / ©alb / ©day / covr),
    /// and OGG Vorbis / Opus (Vorbis comments + METADATA_BLOCK_PICTURE).
    /// Also detects folder cover images (cover.jpg, folder.png, album.webp, etc.).
    /// </summary>
    public static class AudioMetadataReader
    {
        private static readonly string[] SidecarCoverNames = new string[]
        {
            "cover.jpg", "cover.jpeg", "cover.png", "cover.webp",
            "folder.jpg", "folder.jpeg", "folder.png", "folder.webp",
            "album.jpg", "album.jpeg", "album.png", "album.webp",
            "front.jpg", "front.png"
        };

        public static ProbedTrackMetadata Probe(string filePath)
        {
            var meta = new ProbedTrackMetadata
            {
                title = "",
                artist = "",
                album = "",
                year = "",
                hasCover = false,
                coverMime = "",
                coverOffset = 0,
                coverLength = 0
            };

            try
            {
                string ext = Path.GetExtension(filePath).ToLowerInvariant();
                if (ext == ".mp3") ProbeId3v2(filePath, meta);
                else if (ext == ".flac") ProbeFlac(filePath, meta);
                else if (ext == ".m4a" || ext == ".mp4" || ext == ".aac") ProbeMp4(filePath, meta);
                else if (ext == ".ogg" || ext == ".oga" || ext == ".opus") ProbeOgg(filePath, meta);

                if (!meta.hasCover)
                {
                    string sidecar = FindSidecarCover(filePath);
                    if (!string.IsNullOrEmpty(sidecar))
                    {
                        meta.hasCover = true;
                        meta.coverOffset = -2; // -2 signals sidecar image in same/parent folder
                        meta.coverMime = GuessImageMimeFromPath(sidecar);
                    }
                }
            }
            catch { }

            meta.title = CleanText(meta.title);
            meta.artist = CleanText(meta.artist);
            meta.album = CleanText(meta.album);
            meta.year = CleanYear(meta.year);
            return meta;
        }

        public static byte[] ExtractCoverBytes(string filePath, out string mimeType)
        {
            mimeType = "image/jpeg";
            try
            {
                var meta = Probe(filePath);
                if (!meta.hasCover) return null;

                if (meta.coverOffset > 0 && meta.coverLength > 16 && meta.coverLength <= 16 * 1024 * 1024)
                {
                    using (var fs = new FileStream(filePath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
                    {
                        if (meta.coverOffset + meta.coverLength <= fs.Length)
                        {
                            fs.Seek(meta.coverOffset, SeekOrigin.Begin);
                            byte[] raw = new byte[meta.coverLength];
                            int read = 0;
                            while (read < raw.Length)
                            {
                                int n = fs.Read(raw, read, raw.Length - read);
                                if (n <= 0) break;
                                read += n;
                            }
                            if (read == raw.Length)
                            {
                                mimeType = !string.IsNullOrEmpty(meta.coverMime) ? meta.coverMime : SniffImageMime(raw);
                                return raw;
                            }
                        }
                    }
                }
                else if (meta.coverOffset == -1)
                {
                    byte[] oggPic = ExtractOggPictureBytes(filePath, out mimeType);
                    if (oggPic != null && oggPic.Length > 16) return oggPic;
                }
                else if (meta.coverOffset == -2)
                {
                    string sidecar = FindSidecarCover(filePath);
                    if (!string.IsNullOrEmpty(sidecar) && File.Exists(sidecar))
                    {
                        mimeType = GuessImageMimeFromPath(sidecar);
                        return File.ReadAllBytes(sidecar);
                    }
                }
            }
            catch { }
            return null;
        }

        public static string FindSidecarCover(string audioFilePath)
        {
            try
            {
                string dir = Path.GetDirectoryName(audioFilePath);
                if (string.IsNullOrEmpty(dir) || !Directory.Exists(dir)) return null;

                // 1. Exact same stem image (e.g. SongA.jpg next to SongA.mp3)
                string stem = Path.GetFileNameWithoutExtension(audioFilePath);
                string[] imgExts = new string[] { ".jpg", ".jpeg", ".png", ".webp" };
                for (int i = 0; i < imgExts.Length; i++)
                {
                    string sameStem = Path.Combine(dir, stem + imgExts[i]);
                    if (File.Exists(sameStem)) return sameStem;
                }

                // 2. Standard album folder cover names
                for (int i = 0; i < SidecarCoverNames.Length; i++)
                {
                    string candidate = Path.Combine(dir, SidecarCoverNames[i]);
                    if (File.Exists(candidate)) return candidate;
                }
            }
            catch { }
            return null;
        }

        // ==================== 1. MP3 ID3v2.2 / v2.3 / v2.4 ====================

        private static void ProbeId3v2(string path, ProbedTrackMetadata meta)
        {
            using (var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
            {
                if (fs.Length < 16) return;
                byte[] hdr = new byte[10];
                if (fs.Read(hdr, 0, 10) != 10) return;
                if (hdr[0] != (byte)'I' || hdr[1] != (byte)'D' || hdr[2] != (byte)'3') return;

                int majorVer = hdr[3]; // 2, 3, or 4
                byte flags = hdr[5];
                int tagSize = ReadSynchsafeInt32(hdr, 6);
                if (tagSize <= 0) return;

                long tagEnd = Math.Min(fs.Length, 10L + tagSize);
                long pos = 10;

                // Skip extended header if present
                if ((flags & 0x40) != 0 && pos + 4 <= tagEnd)
                {
                    byte[] extHdr = new byte[4];
                    if (fs.Read(extHdr, 0, 4) == 4)
                    {
                        int extSize = (majorVer == 4) ? ReadSynchsafeInt32(extHdr, 0) : (int)ReadUInt32BE(extHdr, 0);
                        pos += (majorVer == 4) ? extSize : (extSize + 4);
                    }
                }

                int frameHeaderLen = (majorVer == 2) ? 6 : 10;
                byte[] fHdr = new byte[frameHeaderLen];

                while (pos + frameHeaderLen <= tagEnd)
                {
                    fs.Seek(pos, SeekOrigin.Begin);
                    if (fs.Read(fHdr, 0, frameHeaderLen) != frameHeaderLen) break;
                    if (fHdr[0] == 0) break; // Padding reached

                    string frameId;
                    int frameSize;
                    ushort frameFlags = 0;

                    if (majorVer == 2)
                    {
                        frameId = Encoding.ASCII.GetString(fHdr, 0, 3);
                        frameSize = (fHdr[3] << 16) | (fHdr[4] << 8) | fHdr[5];
                    }
                    else
                    {
                        frameId = Encoding.ASCII.GetString(fHdr, 0, 4);
                        frameSize = (majorVer == 4) ? ReadSynchsafeInt32(fHdr, 4) : (int)ReadUInt32BE(fHdr, 4);
                        frameFlags = (ushort)((fHdr[8] << 8) | fHdr[9]);
                    }

                    if (frameSize <= 0 || pos + frameHeaderLen + frameSize > tagEnd) break;
                    long dataPos = pos + frameHeaderLen;

                    // Skip compressed/encrypted frames
                    bool skipFrame = (majorVer == 3 && (frameFlags & 0x00C0) != 0) || (majorVer == 4 && (frameFlags & 0x000E) != 0);
                    if (!skipFrame)
                    {
                        if (frameId == "TIT2" || frameId == "TT2")
                        {
                            meta.title = ReadId3TextFrame(fs, dataPos, frameSize);
                        }
                        else if (frameId == "TPE1" || frameId == "TP1")
                        {
                            meta.artist = ReadId3TextFrame(fs, dataPos, frameSize);
                        }
                        else if ((frameId == "TPE2" || frameId == "TP2") && string.IsNullOrEmpty(meta.artist))
                        {
                            meta.artist = ReadId3TextFrame(fs, dataPos, frameSize);
                        }
                        else if (frameId == "TALB" || frameId == "TAL")
                        {
                            meta.album = ReadId3TextFrame(fs, dataPos, frameSize);
                        }
                        else if (frameId == "TDRC" || frameId == "TYER" || frameId == "TYE")
                        {
                            if (string.IsNullOrEmpty(meta.year))
                            {
                                meta.year = ReadId3TextFrame(fs, dataPos, frameSize);
                            }
                        }
                        else if ((frameId == "APIC" || frameId == "PIC") && !meta.hasCover && frameSize > 24)
                        {
                            ParseId3PictureFrame(fs, dataPos, frameSize, majorVer == 2, meta);
                        }
                    }

                    pos = dataPos + frameSize;
                }
            }
        }

        private static string ReadId3TextFrame(FileStream fs, long pos, int size)
        {
            if (size <= 1 || size > 65536) return "";
            fs.Seek(pos, SeekOrigin.Begin);
            byte[] buf = new byte[size];
            if (fs.Read(buf, 0, size) != size) return "";
            byte enc = buf[0];
            return DecodeId3String(buf, 1, size - 1, enc);
        }

        private static void ParseId3PictureFrame(FileStream fs, long pos, int size, bool isV22, ProbedTrackMetadata meta)
        {
            int inspectLen = Math.Min(size, 512);
            byte[] head = new byte[inspectLen];
            fs.Seek(pos, SeekOrigin.Begin);
            if (fs.Read(head, 0, inspectLen) != inspectLen) return;

            byte enc = head[0];
            int idx = 1;
            string mime = "image/jpeg";

            if (isV22)
            {
                if (idx + 3 > inspectLen) return;
                string fmt = Encoding.ASCII.GetString(head, idx, 3).ToUpperInvariant();
                mime = fmt == "PNG" ? "image/png" : "image/jpeg";
                idx += 3;
            }
            else
            {
                int zero = Array.IndexOf<byte>(head, 0, idx);
                if (zero < 0 || zero >= inspectLen - 2) return;
                mime = Encoding.ASCII.GetString(head, idx, zero - idx).Trim().ToLowerInvariant();
                idx = zero + 1;
            }

            if (idx >= inspectLen) return;
            idx++; // Skip picture type byte

            // Skip null-terminated description string (1-byte or 2-byte null depending on encoding)
            if (enc == 1 || enc == 2)
            {
                while (idx + 1 < inspectLen)
                {
                    if (head[idx] == 0 && head[idx + 1] == 0) { idx += 2; break; }
                    idx += 2;
                }
            }
            else
            {
                int descEnd = Array.IndexOf<byte>(head, 0, idx);
                if (descEnd >= 0) idx = descEnd + 1;
            }

            // Fallback magic-byte scan in case a non-standard tag writer omitted description terminator
            if (idx >= inspectLen || !LooksLikeImageHeader(head, idx, inspectLen))
            {
                int magic = FindImageMagicOffset(head, 1, inspectLen);
                if (magic > 0) idx = magic;
            }

            int imgLen = size - idx;
            if (idx > 0 && imgLen > 32)
            {
                meta.hasCover = true;
                meta.coverOffset = pos + idx;
                meta.coverLength = imgLen;
                meta.coverMime = NormalizeImageMime(mime, head, idx, inspectLen);
            }
        }

        // ==================== 2. FLAC (VORBIS_COMMENT + PICTURE) ====================

        private static void ProbeFlac(string path, ProbedTrackMetadata meta)
        {
            using (var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
            {
                if (fs.Length < 42) return;
                byte[] magic = new byte[4];
                if (fs.Read(magic, 0, 4) != 4 || Encoding.ASCII.GetString(magic, 0, 4) != "fLaC") return;

                byte[] blkHdr = new byte[4];
                while (fs.Position + 4 <= fs.Length)
                {
                    if (fs.Read(blkHdr, 0, 4) != 4) break;
                    bool isLast = (blkHdr[0] & 0x80) != 0;
                    int blockType = blkHdr[0] & 0x7F;
                    int blockLen = (blkHdr[1] << 16) | (blkHdr[2] << 8) | blkHdr[3];
                    long blockStart = fs.Position;
                    if (blockLen < 0 || blockStart + blockLen > fs.Length) break;

                    if (blockType == 4 && blockLen > 8 && blockLen <= 1024 * 1024) // VORBIS_COMMENT
                    {
                        byte[] vc = new byte[blockLen];
                        if (fs.Read(vc, 0, blockLen) == blockLen)
                        {
                            ParseVorbisCommentBlock(vc, 0, vc.Length, meta, false);
                        }
                    }
                    else if (blockType == 6 && !meta.hasCover && blockLen > 32) // PICTURE
                    {
                        ParseFlacPictureBlock(fs, blockStart, blockLen, meta);
                    }

                    if (isLast) break;
                    fs.Seek(blockStart + blockLen, SeekOrigin.Begin);
                }
            }
        }

        private static void ParseFlacPictureBlock(FileStream fs, long blockStart, int blockLen, ProbedTrackMetadata meta)
        {
            int headLen = Math.Min(blockLen, 1024);
            byte[] buf = new byte[headLen];
            fs.Seek(blockStart, SeekOrigin.Begin);
            if (fs.Read(buf, 0, headLen) != headLen) return;

            int o = 4; // skip picture type (uint32 BE)
            if (o + 4 > headLen) return;
            int mimeLen = (int)ReadUInt32BE(buf, o); o += 4;
            if (mimeLen < 0 || o + mimeLen + 4 > headLen) return;
            string mime = Encoding.ASCII.GetString(buf, o, mimeLen).Trim().ToLowerInvariant();
            o += mimeLen;

            int descLen = (int)ReadUInt32BE(buf, o); o += 4;
            o += descLen + 16; // skip description + width/height/depth/colors (4 * uint32)
            if (o + 4 > blockLen) return;

            byte[] lenBytes = new byte[4];
            fs.Seek(blockStart + o, SeekOrigin.Begin);
            if (fs.Read(lenBytes, 0, 4) != 4) return;
            int dataLen = (int)ReadUInt32BE(lenBytes, 0);
            long dataOffset = blockStart + o + 4;

            if (dataLen > 32 && dataOffset + dataLen <= fs.Length)
            {
                meta.hasCover = true;
                meta.coverOffset = dataOffset;
                meta.coverLength = dataLen;
                meta.coverMime = string.IsNullOrEmpty(mime) ? "image/jpeg" : mime;
            }
        }

        // ==================== 3. M4A / MP4 (moov.udta.meta.ilst) ====================

        private static void ProbeMp4(string path, ProbedTrackMetadata meta)
        {
            using (var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
            {
                WalkMp4Atoms(fs, 0, fs.Length, 0, meta);
            }
        }

        private static void WalkMp4Atoms(FileStream fs, long start, long end, int depth, ProbedTrackMetadata meta)
        {
            if (depth > 7) return;
            byte[] hdr = new byte[8];
            long pos = start;

            while (pos + 8 <= end)
            {
                fs.Seek(pos, SeekOrigin.Begin);
                if (fs.Read(hdr, 0, 8) != 8) break;
                long size = ReadUInt32BE(hdr, 0);
                string type = Encoding.GetEncoding("ISO-8859-1").GetString(hdr, 4, 4);
                long hdrLen = 8;

                if (size == 1)
                {
                    byte[] ext = new byte[8];
                    if (fs.Read(ext, 0, 8) != 8) break;
                    size = (long)ReadUInt64BE(ext, 0);
                    hdrLen = 16;
                }
                else if (size == 0)
                {
                    size = end - pos;
                }
                if (size < hdrLen || pos + size > end) break;

                long payloadStart = pos + hdrLen;
                long boxEnd = pos + size;

                if (type == "moov" || type == "udta" || type == "ilst")
                {
                    WalkMp4Atoms(fs, payloadStart, boxEnd, depth + 1, meta);
                }
                else if (type == "meta")
                {
                    // MP4 'meta' is a FullBox (4-byte version/flags) before child atoms
                    if (payloadStart + 4 < boxEnd)
                    {
                        WalkMp4Atoms(fs, payloadStart + 4, boxEnd, depth + 1, meta);
                    }
                }
                else if (type == "\u00A9nam")
                {
                    meta.title = ReadMp4DataText(fs, payloadStart, boxEnd);
                }
                else if (type == "\u00A9ART")
                {
                    meta.artist = ReadMp4DataText(fs, payloadStart, boxEnd);
                }
                else if (type == "aART" && string.IsNullOrEmpty(meta.artist))
                {
                    meta.artist = ReadMp4DataText(fs, payloadStart, boxEnd);
                }
                else if (type == "\u00A9alb")
                {
                    meta.album = ReadMp4DataText(fs, payloadStart, boxEnd);
                }
                else if (type == "\u00A9day")
                {
                    meta.year = ReadMp4DataText(fs, payloadStart, boxEnd);
                }
                else if (type == "covr" && !meta.hasCover)
                {
                    ReadMp4CoverAtom(fs, payloadStart, boxEnd, meta);
                }

                pos = boxEnd;
            }
        }

        private static string ReadMp4DataText(FileStream fs, long start, long end)
        {
            byte[] hdr = new byte[16];
            long pos = start;
            while (pos + 16 <= end)
            {
                fs.Seek(pos, SeekOrigin.Begin);
                if (fs.Read(hdr, 0, 16) != 16) break;
                long dSize = ReadUInt32BE(hdr, 0);
                string dType = Encoding.ASCII.GetString(hdr, 4, 4);
                if (dSize < 16 || pos + dSize > end) break;
                if (dType == "data")
                {
                    int strLen = (int)Math.Min(16384, dSize - 16);
                    if (strLen <= 0) return "";
                    byte[] raw = new byte[strLen];
                    if (fs.Read(raw, 0, strLen) == strLen)
                    {
                        return Encoding.UTF8.GetString(raw);
                    }
                }
                pos += dSize;
            }
            return "";
        }

        private static void ReadMp4CoverAtom(FileStream fs, long start, long end, ProbedTrackMetadata meta)
        {
            byte[] hdr = new byte[16];
            long pos = start;
            while (pos + 16 <= end)
            {
                fs.Seek(pos, SeekOrigin.Begin);
                if (fs.Read(hdr, 0, 16) != 16) break;
                long dSize = ReadUInt32BE(hdr, 0);
                string dType = Encoding.ASCII.GetString(hdr, 4, 4);
                if (dSize < 16 || pos + dSize > end) break;
                if (dType == "data" && dSize > 48)
                {
                    uint flagType = ReadUInt32BE(hdr, 8);
                    meta.hasCover = true;
                    meta.coverOffset = pos + 16;
                    meta.coverLength = (int)(dSize - 16);
                    meta.coverMime = (flagType == 14) ? "image/png" : "image/jpeg";
                    return;
                }
                pos += dSize;
            }
        }

        // ==================== 4. OGG Vorbis / Opus ====================

        private static void ProbeOgg(string path, ProbedTrackMetadata meta)
        {
            byte[] payload = ReadFirstOggCommentPacket(path, 262144);
            if (payload == null || payload.Length < 12) return;
            ParseOggCommentPayload(payload, meta, true);
        }

        private static byte[] ExtractOggPictureBytes(string path, out string mimeType)
        {
            mimeType = "image/jpeg";
            byte[] payload = ReadFirstOggCommentPacket(path, 8 * 1024 * 1024);
            if (payload == null) return null;

            string b64 = FindVorbisCommentField(payload, "METADATA_BLOCK_PICTURE");
            if (string.IsNullOrEmpty(b64)) return null;

            try
            {
                byte[] block = Convert.FromBase64String(b64.Trim());
                if (block.Length < 32) return null;
                int o = 4;
                int mimeLen = (int)ReadUInt32BE(block, o); o += 4;
                if (mimeLen < 0 || o + mimeLen + 4 > block.Length) return null;
                string m = Encoding.ASCII.GetString(block, o, mimeLen).Trim().ToLowerInvariant();
                if (!string.IsNullOrEmpty(m)) mimeType = m;
                o += mimeLen;
                int descLen = (int)ReadUInt32BE(block, o); o += 4;
                o += descLen + 16;
                if (o + 4 > block.Length) return null;
                int imgLen = (int)ReadUInt32BE(block, o); o += 4;
                if (imgLen <= 16 || o + imgLen > block.Length) return null;
                byte[] img = new byte[imgLen];
                Buffer.BlockCopy(block, o, img, 0, imgLen);
                return img;
            }
            catch
            {
                return null;
            }
        }

        private static byte[] ReadFirstOggCommentPacket(string path, int maxBytes)
        {
            using (var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
            using (var ms = new MemoryStream())
            {
                byte[] pageHdr = new byte[27];
                int pagesRead = 0;
                bool collectingComment = false;

                while (fs.Position + 27 <= fs.Length && pagesRead < 48 && ms.Length < maxBytes)
                {
                    if (fs.Read(pageHdr, 0, 27) != 27) break;
                    if (pageHdr[0] != (byte)'O' || pageHdr[1] != (byte)'g' || pageHdr[2] != (byte)'g' || pageHdr[3] != (byte)'S') break;
                    pagesRead++;

                    int segCount = pageHdr[26];
                    byte[] lace = new byte[segCount];
                    if (segCount > 0 && fs.Read(lace, 0, segCount) != segCount) break;

                    for (int i = 0; i < segCount; i++)
                    {
                        int segLen = lace[i];
                        byte[] seg = new byte[segLen];
                        if (segLen > 0 && fs.Read(seg, 0, segLen) != segLen) return ms.Length > 0 ? ms.ToArray() : null;

                        if (!collectingComment)
                        {
                            if ((segLen >= 7 && seg[0] == 3 && seg[1] == (byte)'v' && seg[2] == (byte)'o' && seg[3] == (byte)'r' && seg[4] == (byte)'b' && seg[5] == (byte)'i' && seg[6] == (byte)'s')
                                || (segLen >= 8 && Encoding.ASCII.GetString(seg, 0, 8) == "OpusTags"))
                            {
                                collectingComment = true;
                                ms.Write(seg, 0, segLen);
                                if (segLen < 255) return ms.ToArray();
                            }
                        }
                        else
                        {
                            ms.Write(seg, 0, segLen);
                            if (segLen < 255 || ms.Length >= maxBytes) return ms.ToArray();
                        }
                    }
                }
                return ms.Length > 0 ? ms.ToArray() : null;
            }
        }

        private static void ParseOggCommentPayload(byte[] payload, ProbedTrackMetadata meta, bool detectBase64Pic)
        {
            int offset = 0;
            if (payload.Length >= 7 && payload[0] == 3 && payload[1] == (byte)'v') offset = 7;
            else if (payload.Length >= 8 && Encoding.ASCII.GetString(payload, 0, 8) == "OpusTags") offset = 8;
            else return;

            ParseVorbisCommentBlock(payload, offset, payload.Length - offset, meta, detectBase64Pic);
        }

        private static string FindVorbisCommentField(byte[] payload, string keyName)
        {
            int offset = 0;
            if (payload.Length >= 7 && payload[0] == 3 && payload[1] == (byte)'v') offset = 7;
            else if (payload.Length >= 8 && Encoding.ASCII.GetString(payload, 0, 8) == "OpusTags") offset = 8;
            else return null;

            int end = payload.Length;
            if (offset + 4 > end) return null;
            int vendorLen = BitConverter.ToInt32(payload, offset);
            offset += 4 + vendorLen;
            if (offset + 4 > end || vendorLen < 0) return null;
            int count = BitConverter.ToInt32(payload, offset);
            offset += 4;

            string prefix = keyName + "=";
            for (int i = 0; i < count && i < 256 && offset + 4 <= end; i++)
            {
                int len = BitConverter.ToInt32(payload, offset);
                offset += 4;
                if (len < 0 || offset + len > end) break;
                if (len > prefix.Length)
                {
                    string head = Encoding.ASCII.GetString(payload, offset, prefix.Length);
                    if (head.Equals(prefix, StringComparison.OrdinalIgnoreCase))
                    {
                        return Encoding.ASCII.GetString(payload, offset + prefix.Length, len - prefix.Length);
                    }
                }
                offset += len;
            }
            return null;
        }

        private static void ParseVorbisCommentBlock(byte[] buf, int offset, int length, ProbedTrackMetadata meta, bool detectBase64Pic)
        {
            int end = offset + length;
            if (offset + 4 > end) return;
            int vendorLen = BitConverter.ToInt32(buf, offset);
            if (vendorLen < 0 || offset + 4 + vendorLen + 4 > end) return;
            offset += 4 + vendorLen;

            int count = BitConverter.ToInt32(buf, offset);
            offset += 4;

            for (int i = 0; i < count && i < 256 && offset + 4 <= end; i++)
            {
                int cLen = BitConverter.ToInt32(buf, offset);
                offset += 4;
                if (cLen <= 0 || offset + cLen > end) break;

                // Avoid allocating giant strings if this entry is a base64 picture
                int eqSearchLen = Math.Min(cLen, 48);
                int eqRel = -1;
                for (int k = 0; k < eqSearchLen; k++)
                {
                    if (buf[offset + k] == (byte)'=') { eqRel = k; break; }
                }

                if (eqRel > 0)
                {
                    string key = Encoding.ASCII.GetString(buf, offset, eqRel).Trim().ToUpperInvariant();
                    int valStart = offset + eqRel + 1;
                    int valLen = cLen - eqRel - 1;

                    if (key == "METADATA_BLOCK_PICTURE")
                    {
                        if (detectBase64Pic && valLen > 64 && !meta.hasCover)
                        {
                            meta.hasCover = true;
                            meta.coverOffset = -1;
                            meta.coverMime = "image/jpeg";
                        }
                    }
                    else if (valLen > 0 && valLen <= 16384)
                    {
                        string val = Encoding.UTF8.GetString(buf, valStart, valLen);
                        if (key == "TITLE" && string.IsNullOrEmpty(meta.title)) meta.title = val;
                        else if (key == "ARTIST" && string.IsNullOrEmpty(meta.artist)) meta.artist = val;
                        else if (key == "ALBUMARTIST" && string.IsNullOrEmpty(meta.artist)) meta.artist = val;
                        else if (key == "ALBUM" && string.IsNullOrEmpty(meta.album)) meta.album = val;
                        else if ((key == "DATE" || key == "YEAR") && string.IsNullOrEmpty(meta.year)) meta.year = val;
                    }
                }
                offset += cLen;
            }
        }

        // ==================== Helpers ====================

        private static string DecodeId3String(byte[] buf, int offset, int len, byte enc)
        {
            if (len <= 0) return "";
            try
            {
                if (enc == 0) return Encoding.Default.GetString(buf, offset, len);
                if (enc == 1)
                {
                    if (len >= 2 && buf[offset] == 0xFE && buf[offset + 1] == 0xFF)
                        return Encoding.BigEndianUnicode.GetString(buf, offset + 2, len - 2);
                    if (len >= 2 && buf[offset] == 0xFF && buf[offset + 1] == 0xFE)
                        return Encoding.Unicode.GetString(buf, offset + 2, len - 2);
                    return Encoding.Unicode.GetString(buf, offset, len);
                }
                if (enc == 2) return Encoding.BigEndianUnicode.GetString(buf, offset, len);
                return Encoding.UTF8.GetString(buf, offset, len);
            }
            catch
            {
                return "";
            }
        }

        private static string CleanText(string s)
        {
            if (string.IsNullOrEmpty(s)) return "";
            int nul = s.IndexOf('\0');
            if (nul >= 0) s = s.Substring(0, nul);
            return s.Trim();
        }

        private static string CleanYear(string s)
        {
            s = CleanText(s);
            if (s.Length >= 4)
            {
                string sub = s.Substring(0, 4);
                int yr;
                if (int.TryParse(sub, out yr) && yr >= 1900 && yr <= 2100) return sub;
            }
            return s;
        }

        private static bool LooksLikeImageHeader(byte[] b, int o, int limit)
        {
            if (o + 4 > limit) return false;
            if (b[o] == 0xFF && b[o + 1] == 0xD8 && b[o + 2] == 0xFF) return true; // JPEG
            if (b[o] == 0x89 && b[o + 1] == 0x50 && b[o + 2] == 0x4E && b[o + 3] == 0x47) return true; // PNG
            if (b[o] == (byte)'R' && b[o + 1] == (byte)'I' && b[o + 2] == (byte)'F' && b[o + 3] == (byte)'F') return true; // WEBP
            return false;
        }

        private static int FindImageMagicOffset(byte[] b, int start, int limit)
        {
            for (int i = start; i < limit - 4; i++)
            {
                if (LooksLikeImageHeader(b, i, limit)) return i;
            }
            return -1;
        }

        private static string NormalizeImageMime(string rawMime, byte[] head, int o, int limit)
        {
            if (o + 4 <= limit)
            {
                if (head[o] == 0x89 && head[o + 1] == 0x50) return "image/png";
                if (head[o] == 0xFF && head[o + 1] == 0xD8) return "image/jpeg";
                if (head[o] == (byte)'R' && head[o + 1] == (byte)'I') return "image/webp";
            }
            if (!string.IsNullOrEmpty(rawMime) && rawMime.StartsWith("image/")) return rawMime;
            return "image/jpeg";
        }

        private static string SniffImageMime(byte[] raw)
        {
            if (raw != null && raw.Length >= 4)
            {
                if (raw[0] == 0x89 && raw[1] == 0x50) return "image/png";
                if (raw[0] == (byte)'R' && raw[1] == (byte)'I') return "image/webp";
                if (raw[0] == (byte)'G' && raw[1] == (byte)'I') return "image/gif";
            }
            return "image/jpeg";
        }

        private static string GuessImageMimeFromPath(string path)
        {
            string ext = Path.GetExtension(path).ToLowerInvariant();
            if (ext == ".png") return "image/png";
            if (ext == ".webp") return "image/webp";
            if (ext == ".gif") return "image/gif";
            return "image/jpeg";
        }

        private static int ReadSynchsafeInt32(byte[] b, int o)
        {
            return ((b[o] & 0x7F) << 21) | ((b[o + 1] & 0x7F) << 14) | ((b[o + 2] & 0x7F) << 7) | (b[o + 3] & 0x7F);
        }

        private static uint ReadUInt32BE(byte[] b, int o)
        {
            return ((uint)b[o] << 24) | ((uint)b[o + 1] << 16) | ((uint)b[o + 2] << 8) | (uint)b[o + 3];
        }

        private static ulong ReadUInt64BE(byte[] b, int o)
        {
            return ((ulong)ReadUInt32BE(b, o) << 32) | (ulong)ReadUInt32BE(b, o + 4);
        }
    }
}
