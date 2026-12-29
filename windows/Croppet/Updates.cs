using System;
using System.Diagnostics;
using System.IO;
using System.Net.Http;
using System.Reflection;
using System.Text.RegularExpressions;
using System.Threading.Tasks;

namespace Croppet
{
    /// <summary>Finds out whether a newer version has been published, and installs it when the user asks for it.</summary>
    internal static class Updates
    {
        /// <summary>GitHub sends this address on to the newest published version, so where it points says which one that is.</summary>
        public const string Page = "https://github.com/PURDUEJA/croppet/releases/latest";

        /// <summary>Null when this is the newest.</summary>
        public static string NewVersion { get; private set; }
        public static bool IsInstalling { get; private set; }
        /// <summary>Croppet could not replace itself, so the user has to do it from the download page.</summary>
        public static bool HasFailed { get; private set; }
        private static DateTime checkedAt;
        private static string Folder { get { return Path.Combine(Path.GetTempPath(), "Croppet update"); } }

        /// <summary>Called when the dropdown opens. Asks at most once an hour, and keeps quiet if there is no answer.</summary>
        public static async Task Check()
        {
            if (DateTime.UtcNow - checkedAt < TimeSpan.FromHours(1)) return;
            var before = checkedAt;
            checkedAt = DateTime.UtcNow;
            try
            {
                // The address is all that is needed, so it is not followed.
                using (var web = new HttpClient(new HttpClientHandler { AllowAutoRedirect = false, UseCookies = false }) { Timeout = TimeSpan.FromSeconds(15) })
                using (var request = new HttpRequestMessage(HttpMethod.Head, Page))
                {
                    request.Headers.UserAgent.ParseAdd("Croppet");
                    using (var reply = await web.SendAsync(request))
                    {
                        if (reply.Headers.Location != null)
                        {
                            NewVersion = Newer(reply.Headers.Location.OriginalString, Assembly.GetExecutingAssembly().GetName().Version);
                            HasFailed = false;
                        }
                        else checkedAt = before;
                    }
                }
            }
            catch (Exception)  // Most likely offline.
            {
                checkedAt = before;
            }
        }

        /// <summary>Downloads the new version's installer and runs it. The installer closes this copy, replaces it and opens the new one.
        /// Waits while the user is busy, so no screenshot is lost.</summary>
        public static async Task Install(string version, Func<bool> isBusy)
        {
            if (version == null || IsInstalling) return;
            IsInstalling = true;
            try
            {
                Clear();
                Directory.CreateDirectory(Folder);
                var file = Path.Combine(Folder, "Croppet-" + version + "-Installer.msi");
                File.WriteAllBytes(file, await Download("https://github.com/PURDUEJA/croppet/releases/download/v" + version + "/" + Path.GetFileName(file)));
                while (isBusy()) await Task.Delay(500);
                // Shows only a progress bar, and a message if something goes wrong.
                var start = new ProcessStartInfo(Path.Combine(Environment.SystemDirectory, "msiexec.exe"), "/i \"" + file + "\" /qb! /norestart") { UseShellExecute = false };
                using (var installer = Process.Start(start))
                {
                    await Task.Run(() => installer.WaitForExit());
                    HasFailed = installer.ExitCode != 0;
                }
            }
            catch (Exception)
            {
                HasFailed = true;
            }
            finally
            {
                IsInstalling = false;
            }
        }

        /// <summary>GitHub passes downloads on to its own file servers. Nowhere else will do.</summary>
        private static async Task<byte[]> Download(string address)
        {
            using (var web = new HttpClient(new HttpClientHandler { AllowAutoRedirect = false, UseCookies = false }) { Timeout = TimeSpan.FromMinutes(5) })
            {
                Uri file;
                using (var reply = await web.GetAsync(address)) file = reply.Headers.Location;
                if (!IsFileServer(file)) throw new HttpRequestException("Unexpected address");
                using (var reply = await web.GetAsync(file))
                {
                    reply.EnsureSuccessStatusCode();
                    if (reply.StatusCode != System.Net.HttpStatusCode.OK) throw new HttpRequestException("Unexpected reply");
                    return await reply.Content.ReadAsByteArrayAsync();
                }
            }
        }

        public static bool IsFileServer(Uri address)
        {
            return address != null && address.IsAbsoluteUri && address.Scheme == "https" && address.Host.EndsWith(".githubusercontent.com", StringComparison.Ordinal);
        }

        /// <summary>Removes the last installer, which is not needed once it has run.</summary>
        public static void Clear()
        {
            try
            {
                if (Directory.Exists(Folder)) Directory.Delete(Folder, true);
            }
            catch (Exception error)
            {
                if (!(error is IOException || error is UnauthorizedAccessException)) throw;  // Still in use. The next start tries again.
            }
        }

        /// <summary>The version a release address is for, if it is newer than this one.</summary>
        public static string Newer(string address, Version current)
        {
            var release = Regex.Match(address, @"\Ahttps://github\.com/PURDUEJA/croppet/releases/tag/v([0-9]{1,5}\.[0-9]{1,5}\.[0-9]{1,5})\z");
            // The app's own version has a fourth number, always 0.
            return release.Success && new Version(release.Groups[1].Value + ".0") > current ? release.Groups[1].Value : null;
        }
    }
}
