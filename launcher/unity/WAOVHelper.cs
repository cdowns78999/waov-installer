// WAOV helper (widget 3.22). Dropped into Assets\Editor by the We Are One Voice widget.
// SIGN IN: only while %LOCALAPPDATA%\WAOV\signin-request.json exists, opens VRChat SDK > Show Control Panel
// and reports signed in yes/no + display name (unity-status.json).
// QUICK BUILD: on a "build-ready" command (unity-cmd.json) it selects the avatar in the open scene,
// opens the SDK panel and answers in unity-build.json; it then watches for the avtr_ id the SDK writes after
// the USER clicks Build & Publish. It never clicks publish, never reads or stores a password or token.
// Everything VRChat is read by reflection so an SDK change can not break the build.
using System;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Text.RegularExpressions;
using UnityEditor;
using UnityEngine;

[InitializeOnLoad]
public static class WAOVHelper
{
    static double next;
    static bool opened;
    static string lastCmd = "";
    static string watchName = "";
    static string watchCmd = "";
    static string startId = "";
    static readonly string Dir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "WAOV");
    static string Req { get { return Path.Combine(Dir, "signin-request.json"); } }
    static string Stat { get { return Path.Combine(Dir, "unity-status.json"); } }
    static string Cmd { get { return Path.Combine(Dir, "unity-cmd.json"); } }
    static string Build { get { return Path.Combine(Dir, "unity-build.json"); } }

    static WAOVHelper() { EditorApplication.update += Tick; }

    static void Tick()
    {
        if (EditorApplication.timeSinceStartup < next) return;
        next = EditorApplication.timeSinceStartup + 1;
        if (EditorApplication.isCompiling || EditorApplication.isUpdating) { if (File.Exists(Req)) Write("loading", false, ""); return; }
        try { HandleCmd(); } catch (Exception e) { Answer(lastCmd, false, "helper error: " + e.Message, "", "", false); }
        if (!File.Exists(Req)) return;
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

    static void HandleCmd()
    {
        if (File.Exists(Cmd))
        {
            string j = File.ReadAllText(Cmd);
            string id = Field(j, "id"), cmd = Field(j, "cmd");
            if (id != "" && id != lastCmd)
            {
                lastCmd = id;
                if (cmd == "build-ready") BuildReady(id, Field(j, "name"));
            }
        }
        WatchUpload();
    }

    static void BuildReady(string id, string want)
    {
        Type desc = FindType("VRC.SDK3.Avatars.Components.VRCAvatarDescriptor");
        if (desc == null) { Answer(id, false, "VRChat Avatars SDK not found in this project", "", "", false); return; }
        UnityEngine.Object[] found = UnityEngine.Object.FindObjectsOfType(desc);
        if (found == null || found.Length == 0) { Answer(id, false, "no avatar with a VRC Avatar Descriptor in the open scene", "", "", false); return; }
        GameObject go = ((Component)found[0]).gameObject;
        if (want != "") foreach (UnityEngine.Object o in found) { GameObject g2 = ((Component)o).gameObject; if (g2.name.IndexOf(want, StringComparison.OrdinalIgnoreCase) >= 0 || want.IndexOf(g2.name, StringComparison.OrdinalIgnoreCase) >= 0) { go = g2; break; } }
        Selection.activeGameObject = go;
        EditorGUIUtility.PingObject(go);
        try { EditorApplication.ExecuteMenuItem("VRChat SDK/Show Control Panel"); } catch { }
        watchName = go.name; watchCmd = id; startId = BlueprintId(go);
        Answer(id, true, "ready", go.name, startId, false);
    }

    // the SDK writes blueprintId (avtr_...) on the avatar after the user's Build & Publish succeeds
    static void WatchUpload()
    {
        if (watchName == "") return;
        GameObject go = GameObject.Find(watchName);
        if (go == null) return;
        string id = BlueprintId(go);
        if (id.StartsWith("avtr_") && id != startId)
        {
            Answer(watchCmd, true, "uploaded", watchName, id, true);
            watchName = "";
        }
    }

    static string BlueprintId(GameObject go)
    {
        try
        {
            Type pm = FindType("VRC.Core.PipelineManager");
            if (pm == null) return "";
            Component c = go.GetComponent(pm);
            if (c == null) return "";
            FieldInfo f = pm.GetField("blueprintId", BindingFlags.Public | BindingFlags.Instance);
            return f != null ? (f.GetValue(c) as string ?? "") : "";
        }
        catch { return ""; }
    }

    static Type FindType(string full)
    {
        return AppDomain.CurrentDomain.GetAssemblies().Select(a => a.GetType(full)).FirstOrDefault(x => x != null);
    }

    static string Field(string json, string key)
    {
        Match m = Regex.Match(json, "\"" + key + "\"\\s*:\\s*\"([^\"]*)\"");
        return m.Success ? m.Groups[1].Value : "";
    }

    static bool SignedIn(out string name)
    {
        name = "";
        try
        {
            Type t = FindType("VRC.Core.APIUser");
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

    static string Safe(string s) { return (s ?? "").Replace("\\", "").Replace("\"", ""); }

    static void Write(string stage, bool signedIn, string name)
    {
        try
        {
            Directory.CreateDirectory(Dir);
            File.WriteAllText(Stat, "{\"stage\":\"" + stage + "\",\"signedIn\":" + (signedIn ? "true" : "false") + ",\"name\":\"" + Safe(name) + "\",\"at\":\"" + DateTime.UtcNow.ToString("o") + "\"}");
        }
        catch { }
    }

    static void Answer(string id, bool ok, string msg, string avatar, string avtr, bool uploaded)
    {
        try
        {
            Directory.CreateDirectory(Dir);
            File.WriteAllText(Build, "{\"id\":\"" + Safe(id) + "\",\"ok\":" + (ok ? "true" : "false") + ",\"msg\":\"" + Safe(msg) + "\",\"avatar\":\"" + Safe(avatar) + "\",\"avtr\":\"" + Safe(avtr) + "\",\"uploaded\":" + (uploaded ? "true" : "false") + ",\"at\":\"" + DateTime.UtcNow.ToString("o") + "\"}");
        }
        catch { }
    }
}
