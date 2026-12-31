// Built with the Windows .NET Framework compiler by tools/build_launcher.py.
using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Security.Cryptography;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace Roadward
{
    internal static partial class Launcher
    {
        private sealed class Asset
        {
            public readonly string Name, Digest;
            public readonly long Size;

            public Asset(string name, long size, string digest)
            {
                Name = name;
                Size = size;
                Digest = digest;
            }

            public bool Matches(string path)
            {
                if (!File.Exists(path) || new FileInfo(path).Length != Size) return false;
                using (var stream = File.OpenRead(path)) return Hash(stream) == Digest;
            }
        }

        private static string Hash(Stream stream)
        {
            using (var sha = SHA256.Create())
                return BitConverter.ToString(sha.ComputeHash(stream)).Replace("-", "").ToLowerInvariant();
        }

        // The build supplies a fixed list of filenames and hashes. Never use an
        // archive entry's name as the destination or inspect the user's saves.
        private static void Prepare(string folder, bool interactive)
        {
            Directory.CreateDirectory(folder);
            var missing = Array.FindAll(Assets, file => !file.Matches(Path.Combine(folder, file.Name)));
            if (missing.Length == 0) return;
            if (!interactive)
            {
                Extract(folder, missing, null);
                return;
            }

            Application.EnableVisualStyles();
            Exception failure = null;
            using (var window = new ProgressWindow())
            {
                window.Shown += async delegate
                {
                    var progress = new Progress<int>(window.UpdateProgress);
                    try { await Task.Run(() => Extract(folder, missing, progress)); }
                    catch (Exception error) { failure = error; }
                    finally { window.Close(); }
                };
                Application.Run(window);
            }
            if (failure != null) throw failure;
        }

        private static void Extract(string folder, Asset[] missing, IProgress<int> progress)
        {
            long total = 0, written = 0;
            foreach (var file in missing) total += file.Size;
            var buffer = new byte[128 * 1024];
            int previous = 0;
            using (var stream = Assembly.GetExecutingAssembly().GetManifestResourceStream("Roadward.zip"))
            {
                if (stream == null || Hash(stream) != ZipDigest)
                    throw new InvalidDataException("Скачанный файл повреждён. Скачайте его ещё раз.");
                stream.Position = 0;
                using (var archive = new ZipArchive(stream, ZipArchiveMode.Read))
                foreach (var file in missing)
                {
                    var entry = archive.GetEntry(file.Name);
                    if (entry == null || entry.Length != file.Size) throw new InvalidDataException(file.Name);
                    string path = Path.Combine(folder, file.Name);
                    Directory.CreateDirectory(Path.GetDirectoryName(path));
                    // Finish each file before replacing it. An interrupted launch
                    // keeps the last working copy, and a retry reuses this staging path.
                    string part = path + ".partial";
                    if (File.Exists(part)) File.Delete(part);
                    try
                    {
                        using (var input = entry.Open())
                        using (var output = new FileStream(part, FileMode.CreateNew, FileAccess.Write, FileShare.None))
                        {
                            int count;
                            while ((count = input.Read(buffer, 0, buffer.Length)) != 0)
                            {
                                output.Write(buffer, 0, count);
                                written += count;
                                int percent = (int)(written * 100 / total);
                                if (percent != previous && progress != null) progress.Report(percent);
                                previous = percent;
                            }
                        }
                        if (!file.Matches(part)) throw new InvalidDataException("Ошибка проверки " + file.Name);
                        if (File.Exists(path)) File.Replace(part, path, null);
                        else File.Move(part, path);
                    }
                    finally { if (File.Exists(part)) File.Delete(part); }
                }
            }
        }

        // ProcessStartInfo on the Windows Framework predates ArgumentList.
        // Quote an argv element, including empty values and trailing backslashes.
        private static string Quote(string value)
        {
            var result = new StringBuilder("\"");
            int slashes = 0;
            foreach (char c in value)
            {
                if (c == '\\') { slashes++; continue; }
                result.Append('\\', c == '"' ? 2 * slashes + 1 : slashes);
                result.Append(c);
                slashes = 0;
            }
            return result.Append('\\', 2 * slashes).Append('"').ToString();
        }

        [STAThread]
        private static int Main(string[] args)
        {
            bool interactive = Array.IndexOf(args, "--headless") < 0;
            try
            {
                string local = Environment.GetEnvironmentVariable("LOCALAPPDATA");
                if (String.IsNullOrEmpty(local))
                    local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
                if (!Path.IsPathRooted(local)) throw new DirectoryNotFoundException("Не найдена папка LocalAppData.");
                string folder = Path.Combine(local, "Roadward", VersionNumber);
                using (var gate = new Mutex(false, @"Local\Roadward-Unpack-" + VersionNumber))
                {
                    try
                    {
                        if (!gate.WaitOne(TimeSpan.FromMinutes(2)))
                            throw new IOException("Другой запуск ещё распаковывает игру.");
                    }
                    catch (AbandonedMutexException) { /* Validate the interrupted extraction below. */ }
                    try { Prepare(folder, interactive); }
                    finally { gate.ReleaseMutex(); }
                }
                var start = new ProcessStartInfo(Path.Combine(folder, "Roadward.exe"))
                {
                    WorkingDirectory = folder,
                    UseShellExecute = false,
                    Arguments = String.Join(" ", Array.ConvertAll(args, Quote))
                };
                using (var game = Process.Start(start))
                {
                    if (args.Length == 0) return 0;
                    game.WaitForExit();
                    return game.ExitCode;
                }
            }
            catch (Exception error)
            {
                string text = "Не удалось запустить «Дальнюю дорогу».\n\n" + error.Message;
                if (interactive) MessageBox.Show(text, "Roadward", MessageBoxButtons.OK, MessageBoxIcon.Error);
                else Console.Error.WriteLine(text);
                return 1;
            }
        }
    }

    internal sealed class ProgressWindow : Form
    {
        private int percent;

        public ProgressWindow()
        {
            Text = "Дальняя дорога";
            ClientSize = new Size(480, 152);
            StartPosition = FormStartPosition.CenterScreen;
            FormBorderStyle = FormBorderStyle.FixedSingle;
            ControlBox = false;
            Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
            BackColor = Color.FromArgb(21, 48, 51);
            DoubleBuffered = true;
        }

        public void UpdateProgress(int value)
        {
            percent = value;
            Invalidate();
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            base.OnPaint(e);
            var g = e.Graphics;
            g.ScaleTransform(ClientSize.Width / 480f, ClientSize.Height / 152f);
            Badge.Draw(g, 26, 22, 68);
            using (var title = new Font("Georgia", 26, FontStyle.Bold, GraphicsUnit.Pixel))
            using (var detail = new Font("Segoe UI", 15, FontStyle.Regular, GraphicsUnit.Pixel))
            using (var light = new SolidBrush(Color.FromArgb(255, 247, 224)))
            using (var accent = new SolidBrush(Color.FromArgb(255, 196, 107)))
            using (var track = new SolidBrush(Color.FromArgb(68, 96, 95)))
            {
                g.DrawString("Дальняя дорога", title, light, 110, 22);
                g.DrawString("Распаковываем игру…", detail, light, 111, 63);
                g.DrawString(percent + "%", detail, accent, 404, 63);
                g.FillRectangle(track, 26, 112, 428, 6);
                g.FillRectangle(accent, 26, 112, 428 * percent / 100f, 6);
            }
        }
    }
}
