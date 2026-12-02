// WAOV sign in helper (widget 3.17). Dropped into Assets\Editor by the We Are One Voice widget.
// It only acts while %LOCALAPPDATA%\WAOV\signin-request.json exists (the widget writes it on SIGN IN HERE).
// It opens VRChat SDK > Show Control Panel and reports signed in yes/no + display name.
// It never reads, stores or sends a password or token. Everything is read by reflection so an SDK change can not break the build.
using System;
using System.IO;
using System.Linq;
using System.Reflection;
using UnityEditor;

[InitializeOnLoad]
public static class WAOVHelper
{
    static double next;
    static bool opened;
    static readonly string Dir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "WAOV");
    static string Req { get { return Path.Combine(Dir, "signin-request.json"); } }
    static string Stat { get { return Path.Combine(Dir, "unity-status.json"); } }

    static WAOVHelper() { EditorApplication.update += Tick; }

    static void Tick()
    {
        if (EditorApplication.timeSinceStartup < next) return;
        next = EditorApplication.timeSinceStartup + 2;
        if (!File.Exists(Req)) return;
        if (EditorApplication.isCompiling || EditorApplication.isUpdating) { Write("loading", false, ""); return; }
        if (!opened)
        {
            opened = true;
            bool ok = false;
            try { ok = EditorApplication.ExecuteMenuItem("VRChat SDK/Show Control Panel"); } catch { }
            Write(ok ? "panel" : "nopanel", false, "");
            return;
        }
        string name;
        bool signedIn = SignedIn(out name);
        Write(signedIn ? "signedin" : "panel", signedIn, name);
        if (signedIn) { try { File.Delete(Req); } catch { } }
    }

    static bool SignedIn(out string name)
    {
        name = "";
        try
        {
            Type t = AppDomain.CurrentDomain.GetAssemblies().Select(a => a.GetType("VRC.Core.APIUser")).FirstOrDefault(x => x != null);
            if (t == null) return false;
            const BindingFlags S = BindingFlags.Public | BindingFlags.Static;
            PropertyInfo li = t.GetProperty("IsLoggedIn", S);
            if (li == null || !(bool)li.GetValue(null, null)) return false;
            PropertyInfo cu = t.GetProperty("CurrentUser", S);
            object user = cu != null ? cu.GetValue(null, null) : null;
            if (user != null)
            {
                PropertyInfo dn = t.GetProperty("displayName", BindingFlags.Public | BindingFlags.Instance);
                name = dn != null ? (dn.GetValue(user, null) as string ?? "") : "";
            }
            return true;
        }
        catch { return false; }
    }

    static void Write(string stage, bool signedIn, string name)
    {
        try
        {
            Directory.CreateDirectory(Dir);
            string safe = (name ?? "").Replace("\\", "").Replace("\"", "");
            File.WriteAllText(Stat, "{\"stage\":\"" + stage + "\",\"signedIn\":" + (signedIn ? "true" : "false") + ",\"name\":\"" + safe + "\",\"at\":\"" + DateTime.UtcNow.ToString("o") + "\"}");
        }
        catch { }
    }
}
