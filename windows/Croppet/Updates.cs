using System;
using System.Net.Http;
using System.Reflection;
using System.Text.RegularExpressions;
using System.Threading.Tasks;

namespace Croppet
{
    /// <summary>Finds out whether a newer version has been published. It downloads nothing: the user does that from the release page.</summary>
    internal static class Updates
    {
        /// <summary>GitHub sends this address on to the newest published version, so where it points says which one that is.</summary>
        public const string Page = "https://github.com/PURDUEJA/croppet/releases/latest";

        /// <summary>Null when this is the newest.</summary>
        public static string NewVersion { get; private set; }
        private static DateTime checkedAt;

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
                            NewVersion = Newer(reply.Headers.Location.OriginalString, Assembly.GetExecutingAssembly().GetName().Version);
                        else checkedAt = before;
                    }
                }
            }
            catch (Exception)  // Most likely offline.
            {
                checkedAt = before;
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
