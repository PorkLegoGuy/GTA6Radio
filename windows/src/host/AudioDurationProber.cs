using System;
using System.IO;
using System.Text;

namespace ViceRadioWin
{
    /// <summary>
    /// Ultra-fast pure C# audio duration prober for OGG (Vorbis & Opus), M4A/MP4, WAV, FLAC, and MP3.
    /// Probes thousands of local GTA radio files in milliseconds without spawning ffmpeg.
    /// </summary>
    public static class AudioDurationProber
    {
        public static double ProbeDurationSeconds(string filePath)
        {
            try
            {
                string ext = Path.GetExtension(filePath).ToLowerInvariant();
                if (ext == ".ogg" || ext == ".oga" || ext == ".opus")
                {
                    double d = ProbeOgg(filePath);
                    if (d > 0.2 && d < 86400) return Math.Round(d, 2);
                }
                else if (ext == ".m4a" || ext == ".mp4" || ext == ".aac")
                {
                    double d = ProbeMp4(filePath);
                    if (d > 0.2 && d < 86400) return Math.Round(d, 2);
                }
                else if (ext == ".wav")
                {
                    double d = ProbeWav(filePath);
                    if (d > 0.2 && d < 86400) return Math.Round(d, 2);
                }
                else if (ext == ".flac")
                {
                    double d = ProbeFlac(filePath);
                    if (d > 0.2 && d < 86400) return Math.Round(d, 2);
                }
                else if (ext == ".mp3")
                {
                    double d = ProbeMp3(filePath);
                    if (d > 0.2 && d < 86400) return Math.Round(d, 2);
                }
            }
            catch { }
            return 180.0;
        }

        private static double ProbeOgg(string path)
        {
            using (FileStream fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
            {
                long len = fs.Length;
                if (len < 64) return 0;

                // Read first 4096 bytes for OpusHead or Vorbis identification header
                int headLen = (int)Math.Min(4096, len);
                byte[] head = new byte[headLen];
                int readHead = fs.Read(head, 0, headLen);
                if (readHead < 44) return 0;

                int sampleRate = 0;
                long preSkip = 0;

                // Check OpusHead
                int opusPos = IndexOfAscii(head, readHead, "OpusHead");
                if (opusPos >= 0 && opusPos + 16 <= readHead)
                {
                    sampleRate = 48000; // Opus granule position is always at 48 kHz
                    preSkip = BitConverter.ToUInt16(head, opusPos + 10);
                }
                else
                {
                    // Check \x01vorbis
                    int vorbisPos = IndexOfVorbisHeader(head, readHead);
                    if (vorbisPos >= 0 && vorbisPos + 16 <= readHead)
                    {
                        sampleRate = BitConverter.ToInt32(head, vorbisPos + 12);
                    }
                }

                if (sampleRate <= 0) return 0;

                // Scan tail (last 65536 bytes) backwards for the final valid OggS page with non-negative granule
                int tailLen = (int)Math.Min(65536, len);
                byte[] tail = new byte[tailLen];
                fs.Seek(len - tailLen, SeekOrigin.Begin);
                int readTail = fs.Read(tail, 0, tailLen);

                for (int i = readTail - 14; i >= 0; i--)
                {
                    if (tail[i] == (byte)'O' && tail[i + 1] == (byte)'g' && tail[i + 2] == (byte)'g' && tail[i + 3] == (byte)'S' && tail[i + 4] == 0)
                    {
                        long granule = BitConverter.ToInt64(tail, i + 6);
                        if (granule > 0)
                        {
                            double samples = Math.Max(0, granule - preSkip);
                            return samples / (double)sampleRate;
                        }
                    }
                }
            }
            return 0;
        }

        private static int IndexOfAscii(byte[] buf, int count, string needle)
        {
            byte[] n = Encoding.ASCII.GetBytes(needle);
            int limit = count - n.Length;
            for (int i = 0; i <= limit; i++)
            {
                bool ok = true;
                for (int j = 0; j < n.Length; j++)
                {
                    if (buf[i + j] != n[j]) { ok = false; break; }
                }
                if (ok) return i;
            }
            return -1;
        }

        private static int IndexOfVorbisHeader(byte[] buf, int count)
        {
            int limit = count - 7;
            for (int i = 0; i <= limit; i++)
            {
                if (buf[i] == 1 && buf[i + 1] == (byte)'v' && buf[i + 2] == (byte)'o' && buf[i + 3] == (byte)'r'
                    && buf[i + 4] == (byte)'b' && buf[i + 5] == (byte)'i' && buf[i + 6] == (byte)'s')
                {
                    return i;
                }
            }
            return -1;
        }

        private static double ProbeMp4(string path)
        {
            using (FileStream fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
            {
                return FindMvhdDuration(fs, 0, fs.Length, 0);
            }
        }

        private static double FindMvhdDuration(FileStream fs, long start, long end, int depth)
        {
            if (depth > 4) return 0;
            byte[] hdr = new byte[8];
            long pos = start;
            while (pos + 8 <= end)
            {
                fs.Seek(pos, SeekOrigin.Begin);
                if (fs.Read(hdr, 0, 8) < 8) break;
                long boxSize = ReadUInt32BE(hdr, 0);
                string boxType = Encoding.ASCII.GetString(hdr, 4, 4);
                long headerLen = 8;
                if (boxSize == 1)
                {
                    byte[] ext = new byte[8];
                    if (fs.Read(ext, 0, 8) < 8) break;
                    boxSize = (long)ReadUInt64BE(ext, 0);
                    headerLen = 16;
                }
                else if (boxSize == 0)
                {
                    boxSize = end - pos;
                }
                if (boxSize < headerLen || pos + boxSize > end) break;

                if (boxType == "moov")
                {
                    double d = FindMvhdDuration(fs, pos + headerLen, pos + boxSize, depth + 1);
                    if (d > 0) return d;
                }
                else if (boxType == "mvhd")
                {
                    int payloadLen = (int)Math.Min(36, boxSize - headerLen);
                    if (payloadLen >= 20)
                    {
                        byte[] data = new byte[payloadLen];
                        fs.Seek(pos + headerLen, SeekOrigin.Begin);
                        if (fs.Read(data, 0, payloadLen) >= 20)
                        {
                            byte version = data[0];
                            if (version == 0 && payloadLen >= 20)
                            {
                                uint timescale = ReadUInt32BE(data, 12);
                                uint duration = ReadUInt32BE(data, 16);
                                if (timescale > 0) return (double)duration / (double)timescale;
                            }
                            else if (version == 1 && payloadLen >= 32)
                            {
                                uint timescale = ReadUInt32BE(data, 20);
                                ulong duration = ReadUInt64BE(data, 24);
                                if (timescale > 0) return (double)duration / (double)timescale;
                            }
                        }
                    }
                }
                pos += boxSize;
            }
            return 0;
        }

        private static double ProbeWav(string path)
        {
            using (FileStream fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
            {
                byte[] buf = new byte[12];
                if (fs.Read(buf, 0, 12) < 12) return 0;
                if (Encoding.ASCII.GetString(buf, 0, 4) != "RIFF" || Encoding.ASCII.GetString(buf, 8, 4) != "WAVE") return 0;

                int byteRate = 0;
                long dataBytes = 0;
                byte[] chunkHdr = new byte[8];
                while (fs.Position + 8 <= fs.Length)
                {
                    if (fs.Read(chunkHdr, 0, 8) < 8) break;
                    string id = Encoding.ASCII.GetString(chunkHdr, 0, 4);
                    uint sz = BitConverter.ToUInt32(chunkHdr, 4);
                    if (id == "fmt " && sz >= 16)
                    {
                        byte[] fmt = new byte[16];
                        if (fs.Read(fmt, 0, 16) == 16)
                        {
                            byteRate = BitConverter.ToInt32(fmt, 8);
                        }
                        if (sz > 16) fs.Seek(sz - 16, SeekOrigin.Current);
                    }
                    else if (id == "data")
                    {
                        dataBytes = sz;
                        break;
                    }
                    else
                    {
                        fs.Seek(sz + (sz & 1), SeekOrigin.Current);
                    }
                }
                if (byteRate > 0 && dataBytes > 0) return (double)dataBytes / (double)byteRate;
            }
            return 0;
        }

        private static double ProbeFlac(string path)
        {
            using (FileStream fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
            {
                byte[] buf = new byte[42];
                if (fs.Read(buf, 0, 42) < 42) return 0;
                if (Encoding.ASCII.GetString(buf, 0, 4) != "fLaC") return 0;
                // STREAMINFO starts at offset 8 (4 byte block header + 34 byte payload)
                // bytes 18..25 inside buf contain sampleRate (20 bits), channels (3 bits), bps (5 bits), totalSamples (36 bits)
                int sampleRate = (buf[18] << 12) | (buf[19] << 4) | ((buf[20] >> 4) & 0x0F);
                long totalSamples = ((long)(buf[21] & 0x0F) << 32)
                    | ((long)buf[22] << 24)
                    | ((long)buf[23] << 16)
                    | ((long)buf[24] << 8)
                    | (long)buf[25];
                if (sampleRate > 0 && totalSamples > 0) return (double)totalSamples / (double)sampleRate;
            }
            return 0;
        }

        private static double ProbeMp3(string path)
        {
            int[] bitratesV1L3 = { 0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 0 };
            int[] sampleRatesV1 = { 44100, 48000, 32000, 0 };

            using (FileStream fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
            {
                long len = fs.Length;
                if (len < 128) return 0;
                long offset = 0;
                byte[] id3 = new byte[10];
                if (fs.Read(id3, 0, 10) == 10 && id3[0] == (byte)'I' && id3[1] == (byte)'D' && id3[2] == (byte)'3')
                {
                    int tagSize = ((id3[6] & 0x7F) << 21) | ((id3[7] & 0x7F) << 14) | ((id3[8] & 0x7F) << 7) | (id3[9] & 0x7F);
                    offset = 10 + tagSize;
                }
                fs.Seek(offset, SeekOrigin.Begin);
                byte[] buf = new byte[(int)Math.Min(16384, len - offset)];
                int read = fs.Read(buf, 0, buf.Length);
                for (int i = 0; i < read - 4; i++)
                {
                    if (buf[i] == 0xFF && (buf[i + 1] & 0xE0) == 0xE0)
                    {
                        int ver = (buf[i + 1] >> 3) & 0x03;
                        int layer = (buf[i + 1] >> 1) & 0x03;
                        int brIdx = (buf[i + 2] >> 4) & 0x0F;
                        int srIdx = (buf[i + 2] >> 2) & 0x03;
                        if (ver == 3 && layer == 1 && brIdx > 0 && brIdx < 15 && srIdx < 3)
                        {
                            int sr = sampleRatesV1[srIdx];
                            int br = bitratesV1L3[brIdx] * 1000;
                            // Check Xing / Info VBR frame count
                            int xingOff = ((buf[i + 3] >> 6) == 3) ? i + 21 : i + 36;
                            if (xingOff + 12 < read)
                            {
                                string tag = Encoding.ASCII.GetString(buf, xingOff, 4);
                                if (tag == "Xing" || tag == "Info")
                                {
                                    uint flags = ReadUInt32BE(buf, xingOff + 4);
                                    if ((flags & 1) != 0)
                                    {
                                        uint frames = ReadUInt32BE(buf, xingOff + 8);
                                        if (frames > 0 && sr > 0) return (double)frames * 1152.0 / (double)sr;
                                    }
                                }
                            }
                            if (br > 0) return (double)(len - offset) * 8.0 / (double)br;
                        }
                    }
                }
            }
            return 0;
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
