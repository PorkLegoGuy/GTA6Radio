using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.IO;
using System.Windows.Forms;

namespace ViceRadioWin
{
    // 只显示主播放器的状态。小窗不创建浏览器或音频会话。
    internal sealed class MiniPlayerForm : Form
    {
        private readonly Action<string> command;
        private readonly Action<Point> moved;
        private bool album, through, locked, playing, drag;
        private Point anchor, origin;
        private float scale = 1;
        private int hot = -1;
        private string station = "Vice Radio", title = "", artist = "", artKey = "";
        private Bitmap art;
        private static readonly Color Mint = Color.FromArgb(96, 238, 215);

        public MiniPlayerForm(Action<string> command, Action<Point> moved)
        {
            this.command = command;
            this.moved = moved;
            FormBorderStyle = FormBorderStyle.None;
            StartPosition = FormStartPosition.Manual;
            ShowInTaskbar = false;
            AutoScaleMode = AutoScaleMode.None;
            DoubleBuffered = true;
            BackColor = Color.FromArgb(22, 19, 33);
            Text = "Vice Radio";
            AccessibleName = "Vice Radio";
        }

        protected override bool ShowWithoutActivation { get { return true; } }
        protected override CreateParams CreateParams
        {
            get
            {
                CreateParams cp = base.CreateParams;
                cp.ExStyle |= 0x08000000 | 0x80; // 不激活，隐藏任务栏入口
                if (through) cp.ExStyle |= 0x80000 | 0x20; // 分层窗口与鼠标穿透
                return cp;
            }
        }

        protected override void WndProc(ref Message m)
        {
            if (m.Msg == 0x21) { m.Result = (IntPtr)3; return; } // 点击按钮时保持前台窗口
            base.WndProc(ref m);
            if (m.Msg == 0x02E0 && !IsDisposed) ResizeForDpi();
        }

        private void ResizeForDpi()
        {
            scale = NativeShell.GetDpiScale(Handle);
            ClientSize = new Size((int)Math.Round((album ? 238 : 386) * scale), (int)Math.Round((album ? 322 : 86) * scale));
            using (GraphicsPath path = Round(new RectangleF(0, 0, Width, Height), 18 * scale))
            {
                Region previous = Region;
                Region = new Region(path);
                if (previous != null) previous.Dispose();
            }
            Invalidate();
        }

        private static Point Clamp(Point p, Size size, Rectangle area)
        {
            return new Point(Math.Max(area.Left, Math.Min(p.X, area.Right - size.Width)),
                Math.Max(area.Top, Math.Min(p.Y, area.Bottom - size.Height)));
        }

        public void Configure(AppConfig cfg, Screen preferred)
        {
            if (drag) return;
            bool layoutChanged = album != cfg.miniAlbumLayout || !IsHandleCreated;
            album = cfg.miniAlbumLayout;
            locked = cfg.miniLocked;
            if (through != cfg.miniClickThrough)
            {
                through = cfg.miniClickThrough;
                if (IsHandleCreated) RecreateHandle();
                hot = -1;
            }
            TopMost = cfg.miniAlwaysOnTop;
            Opacity = Math.Min(through ? 0.999 : 1, cfg.miniOpacity / 100.0);
            bool saved = cfg.miniX.HasValue && cfg.miniY.HasValue;
            Point p = saved ? new Point(cfg.miniX.Value, cfg.miniY.Value) : preferred.WorkingArea.Location;
            Screen target = saved ? Screen.FromPoint(p) : preferred;
            Rectangle area = target.WorkingArea;
            if (layoutChanged || Screen.FromControl(this).DeviceName != target.DeviceName)
            {
                Location = area.Location;
                ResizeForDpi();
            }
            if (!saved) p = new Point(area.Right - Width - 24, area.Bottom - Height - 24);
            Location = Clamp(p, Size, area);
            Invalidate();
        }

        public void SetTrack(string label, string track, string by, bool active, string key)
        {
            station = label;
            title = track;
            artist = by;
            playing = active;
            AccessibleName = label + " — " + title;
            if (artKey != key)
            {
                artKey = key;
                if (art != null) art.Dispose();
                art = null;
            }
            Invalidate();
        }

        public void SetArt(string key, string png)
        {
            if (key != artKey || string.IsNullOrEmpty(png) || png.Length > 500000) return;
            try
            {
                using (var stream = new MemoryStream(Convert.FromBase64String(png)))
                using (var image = Image.FromStream(stream))
                {
                    if (image.Width > 256 || image.Height > 256) return;
                    Bitmap next = new Bitmap(image);
                    if (art != null) art.Dispose();
                    art = next;
                }
                Invalidate();
            }
            catch (ArgumentException) { }
            catch (FormatException) { }
        }

        private PointF Center(int i)
        {
            return album ? new PointF(119 + (i - 1) * 53, 291) : new PointF(323 + (i - 1) * 37, 43);
        }

        private int Hit(Point p)
        {
            for (int i = 0; i < 3; i++)
            {
                PointF c = Center(i);
                if (Math.Abs(p.X / scale - c.X) <= 18 && Math.Abs(p.Y / scale - c.Y) <= 19) return i;
            }
            return -1;
        }

        protected override void OnMouseDown(MouseEventArgs e)
        {
            if (through) return;
            if (e.Button == MouseButtons.Right) { command("settings"); return; }
            if (e.Button != MouseButtons.Left) return;
            int i = Hit(e.Location);
            if (i >= 0) { command(new[] { "mini-prev", "toggle-play", "mini-next" }[i]); return; }
            if (e.Clicks == 2) { command("hud"); return; }
            if (locked) return;
            anchor = Cursor.Position;
            origin = Location;
            drag = Capture = true;
        }

        protected override void OnMouseMove(MouseEventArgs e)
        {
            if (drag)
            {
                Point p = Cursor.Position;
                Location = new Point(origin.X + p.X - anchor.X, origin.Y + p.Y - anchor.Y);
                return;
            }
            int i = Hit(e.Location);
            if (i != hot) { hot = i; Cursor = i >= 0 ? Cursors.Hand : (locked ? Cursors.Default : Cursors.SizeAll); Invalidate(); }
        }

        protected override void OnMouseLeave(EventArgs e) { hot = -1; Invalidate(); }
        protected override void OnMouseCaptureChanged(EventArgs e)
        {
            if (!drag || Capture) return;
            drag = false;
            Location = Clamp(Location, Size, Screen.FromControl(this).WorkingArea);
            if (Location != origin) moved(Location);
        }

        protected override void OnMouseUp(MouseEventArgs e) { if (drag) Capture = false; }

        private static GraphicsPath Round(RectangleF r, float radius)
        {
            var p = new GraphicsPath();
            float d = radius * 2;
            p.AddArc(r.X, r.Y, d, d, 180, 90);
            p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
            p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
            p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
            p.CloseFigure();
            return p;
        }

        private void Line(Graphics g, string value, float y, float pixels, Color color, bool bold)
        {
            using (Font font = new Font("Segoe UI", pixels, bold ? FontStyle.Bold : FontStyle.Regular, GraphicsUnit.Pixel))
            using (Brush brush = new SolidBrush(color))
            using (StringFormat format = new StringFormat(StringFormatFlags.NoWrap))
            {
                format.Trimming = StringTrimming.EllipsisCharacter;
                format.Alignment = album ? StringAlignment.Center : StringAlignment.Near;
                g.DrawString(value, font, brush, new RectangleF(album ? 10 : 84, y, album ? 218 : 178, 23), format);
            }
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            g.ScaleTransform(scale, scale);
            float w = Width / scale, h = Height / scale;
            using (var bg = new LinearGradientBrush(new RectangleF(0, 0, w, h), Color.FromArgb(54, 31, 63), Color.FromArgb(15, 25, 38), 23f))
                g.FillRectangle(bg, 0, 0, w, h);
            using (var border = new Pen(Color.FromArgb(70, 255, 255, 255)))
            using (var frame = Round(new RectangleF(0.7f, 0.7f, w - 1.4f, h - 1.4f), 18)) g.DrawPath(border, frame);
            int size = album ? 180 : 62;
            Rectangle cover = new Rectangle(album ? 29 : 12, album ? 15 : 12, size, size);
            using (var shape = Round(cover, 12))
            {
                var state = g.Save();
                g.SetClip(shape);
                using (var mat = new SolidBrush(Color.FromArgb(78, 0, 0, 0))) g.FillRectangle(mat, cover);
                if (art != null) g.DrawImage(art, cover);
                else using (Brush ink = new SolidBrush(Mint))
                    for (int i = 0; i < 5; i++)
                    {
                        int bar = new[] { 12, 24, 34, 18, 10 }[i];
                        g.FillRectangle(ink, cover.Left + size / 2 - 16 + i * 7, cover.Top + (size - bar) / 2, 4, bar);
                    }
                g.Restore(state);
            }
            float y = album ? 205 : 12;
            Line(g, station, y, 11.5f, Mint, true);
            Line(g, title, y + 18, 15, Color.White, true);
            Line(g, artist, y + 41, 12, Color.FromArgb(198, 194, 210), false);
            for (int i = 0; i < 3; i++)
            {
                PointF c = Center(i);
                float x = c.X;
                y = c.Y;
                if (i == 1 || hot == i)
                {
                    using (Brush fill = new SolidBrush(i == 1 ? (hot == i ? Mint : Color.White) : Color.FromArgb(45, 255, 255, 255)))
                        g.FillEllipse(fill, x - 17, y - 17, 34, 34);
                }
                using (Brush brush = new SolidBrush(i == 1 ? BackColor : Color.White))
                {
                    if (i == 1 && playing)
                    {
                        g.FillRectangle(brush, x - 5, y - 6, 3, 12);
                        g.FillRectangle(brush, x + 2, y - 6, 3, 12);
                    }
                    else
                    {
                        int dir = i == 0 ? -1 : 1;
                        g.FillPolygon(brush, new[] { new PointF(x - dir * 4, y - 6), new PointF(x + dir * 5, y), new PointF(x - dir * 4, y + 6) });
                        if (i != 1) g.FillRectangle(brush, x + dir * 6 - 1, y - 6, 2, 12);
                    }
                }
            }
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing && art != null) { art.Dispose(); art = null; }
            base.Dispose(disposing);
        }
    }
}
