using System.Drawing;
using System.Drawing.Drawing2D;
#if BUILD_ICON
using System.Drawing.Imaging;
using System.IO;
#endif

namespace Roadward
{
    // The launcher and the multi-resolution Windows icon use the same artwork.
    internal static class Badge
    {
        internal static void Draw(Graphics g, float x, float y, float side)
        {
            var state = g.Save();
            g.TranslateTransform(x, y);
            g.ScaleTransform(side / 128, side / 128);
            g.SmoothingMode = SmoothingMode.AntiAlias;
            using (var night = new SolidBrush(Color.FromArgb(21, 48, 51)))
            using (var ridge = new SolidBrush(Color.FromArgb(49, 93, 92)))
            using (var gold = new SolidBrush(Color.FromArgb(255, 190, 94)))
            using (var light = new SolidBrush(Color.FromArgb(255, 250, 220)))
            using (var sky = new LinearGradientBrush(new Point(0, 0), new Point(0, 80),
                Color.FromArgb(43, 102, 117), Color.FromArgb(255, 168, 96)))
            using (var road = new GraphicsPath())
            {
                g.FillEllipse(night, 1, 1, 126, 126);
                g.FillEllipse(sky, 5, 5, 118, 118);
                using (var circle = new GraphicsPath())
                {
                    circle.AddEllipse(5, 5, 118, 118);
                    g.SetClip(circle, CombineMode.Intersect);
                }
                g.FillEllipse(gold, 25, 30, 50, 50);
                g.FillPolygon(ridge, new[] { new Point(5, 63), new Point(26, 51), new Point(55, 66),
                    new Point(85, 49), new Point(121, 57), new Point(118, 85), new Point(11, 85) });
                g.FillPolygon(light, new[] { new Point(82, 40), new Point(94, 40),
                    new Point(100, 72), new Point(76, 72) });
                g.FillRectangle(night, 76, 34, 24, 8);
                g.FillRectangle(light, 80, 23, 16, 11);
                g.FillPolygon(night, new[] { new Point(75, 24), new Point(88, 14), new Point(101, 24) });
                g.FillPolygon(light, new[] { new Point(75, 27), new Point(75, 32),
                    new Point(43, 35), new Point(45, 22) });
                g.FillPolygon(night, new[] { new Point(5, 63), new Point(45, 73), new Point(95, 60),
                    new Point(123, 66), new Point(123, 123), new Point(5, 123) });
                road.AddBezier(72, 65, 26, 82, 136, 81, 41, 126);
                road.AddLine(41, 126, 9, 111);
                road.AddBezier(9, 111, 130, 80, 13, 87, 72, 65);
                g.FillPath(gold, road);
            }
            g.Restore(state);
        }

#if BUILD_ICON
        private static void Main(string[] args)
        {
            int[] sizes = { 16, 24, 32, 48, 64, 128, 256 };
            using (var icon = new BinaryWriter(File.Create(args[0])))
            using (var images = new MemoryStream())
            {
                icon.Write((ushort)0);
                icon.Write((ushort)1);
                icon.Write((ushort)sizes.Length);
                foreach (int size in sizes)
                using (var image = new Bitmap(size, size))
                using (var g = Graphics.FromImage(image))
                using (var png = new MemoryStream())
                {
                    Draw(g, 0, 0, size);
                    image.Save(png, ImageFormat.Png);
                    icon.Write((byte)size);
                    icon.Write((byte)size);
                    icon.Write((ushort)0);
                    icon.Write((ushort)1);
                    icon.Write((ushort)32);
                    icon.Write((int)png.Length);
                    icon.Write((int)images.Length + 6 + 16 * sizes.Length);
                    png.WriteTo(images);
                }
                images.WriteTo(icon.BaseStream);
            }
        }
#endif
    }
}
