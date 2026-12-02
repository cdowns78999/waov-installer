// WAOV helper (widget 3.44). Dropped into Assets\Editor by the We Are One Voice widget.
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
using UnityEngine.UIElements;

[InitializeOnLoad]
public static class WAOVHelper
{
    static double next;
    static bool opened;
    static string lastCmd = "";
    static string watchName = "";
    static string watchCmd = "";
    static string startId = "";
    static string fillName = "";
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
                // 3.34: only the Unity that has the WAOV upload project open answers (an older project's Unity stays quiet)
                string proj = Field(j, "project").Replace("\\\\", "/").Replace("\\", "/").TrimEnd('/');
                string mine = Path.GetDirectoryName(Application.dataPath).Replace("\\", "/").TrimEnd('/');
                if (proj != "" && !string.Equals(proj, mine, StringComparison.OrdinalIgnoreCase)) return;
                fillName = Field(j, "display");
                if (cmd == "build-ready") BuildReady(id, Field(j, "name"), false);
                else if (cmd == "prepare") BuildReady(id, Field(j, "name"), true);
                else if (cmd == "alerts") DumpAlerts(id);
                else if (cmd == "autofix") AutoFix(id);
                else if (cmd == "bones") Bones(id, Field(j, "name"));
                else if (cmd == "rebuild") { string sc = "Assets/WAOV/" + Field(j, "name") + "/WAOV_" + Field(j, "name") + ".unity";
                    if (File.Exists(sc)) { UnityEditor.SceneManagement.EditorSceneManager.NewScene(UnityEditor.SceneManagement.NewSceneSetup.EmptyScene, UnityEditor.SceneManagement.NewSceneMode.Single); AssetDatabase.DeleteAsset(sc); }
                    BuildReady(id, Field(j, "name"), true); }   // 3.42 review-rules action "rebuild": fresh scene, rig map by name
                else if (cmd == "shots") Shots(id, Field(j, "step"), "");
            }
        }
        WatchUpload();
    }

    // 3.34: build-ready <code>. The widget copied the avatar files into Assets/WAOV/<code>/.
    // If that avatar has no scene yet, PREPARE it: humanoid import, new scene, place it, add a VRC Avatar Descriptor.
    // Then open its scene and select ONLY that avatar. Never falls back to another avatar.
    static void BuildReady(string id, string want, bool prepOnly)
    {
        Type desc = FindType("VRC.SDK3.Avatars.Components.VRCAvatarDescriptor");
        if (desc == null) { Answer(id, false, "VRChat Avatars SDK not found in this project", "", "", false); return; }
        if (want == "") { Answer(id, false, "no avatar code was sent", "", "", false); return; }
        string folder = "Assets/WAOV/" + want;
        string scene = folder + "/WAOV_" + want + ".unity";
        bool prepared = false; string sizeNote = ""; string rigNote = "";
        AssetDatabase.Refresh();
        if (!AssetDatabase.IsValidFolder(folder)) { Answer(id, false, want + " is not in this project (LOCK & PREPARE copies it)", "", "", false); return; }
        // 3.40: a re-LOCK (files copied again) can leave the old scene's avatar without its humanoid Animator
        // ("This avatar does not contain an Animator"). Then rebuild the scene from the model instead of reusing it.
        string rebuilt = "";
        if (File.Exists(scene))
        {
            UnityEditor.SceneManagement.EditorSceneManager.OpenScene(scene, UnityEditor.SceneManagement.OpenSceneMode.Single);
            GameObject old = null;
            foreach (UnityEngine.Object o in UnityEngine.Object.FindObjectsOfType(desc)) { GameObject g3 = ((Component)o).gameObject; if (g3.name == want) old = g3; }
            Animator oa = old == null ? null : old.GetComponent<Animator>();
            if (old == null || oa == null || oa.avatar == null || !oa.isHuman)
            {
                UnityEditor.SceneManagement.EditorSceneManager.NewScene(UnityEditor.SceneManagement.NewSceneSetup.EmptyScene, UnityEditor.SceneManagement.NewSceneMode.Single);
                AssetDatabase.DeleteAsset(scene); rebuilt = "old scene had lost the humanoid Animator, rebuilt";
            }
        }
        if (!File.Exists(scene))
        {
            string fbx = AssetDatabase.FindAssets("t:Model", new[] { folder }).Select(g => AssetDatabase.GUIDToAssetPath(g))
                .Where(x => x.EndsWith(".fbx", StringComparison.OrdinalIgnoreCase) && x.IndexOf("Quest", StringComparison.OrdinalIgnoreCase) < 0)
                .OrderByDescending(x => x.IndexOf("/PC/", StringComparison.OrdinalIgnoreCase) >= 0).FirstOrDefault();
            if (fbx == null) { Answer(id, false, "no .fbx model found for " + want, "", "", false); return; }
            ModelImporter mi = AssetImporter.GetAtPath(fbx) as ModelImporter;
            if (mi != null && mi.animationType != ModelImporterAnimationType.Human) { mi.animationType = ModelImporterAnimationType.Human; mi.SaveAndReimport(); }
            if (mi != null) rigNote = MapRigByName(mi, fbx);
            UnityEditor.SceneManagement.EditorSceneManager.NewScene(UnityEditor.SceneManagement.NewSceneSetup.DefaultGameObjects, UnityEditor.SceneManagement.NewSceneMode.Single);
            GameObject model = AssetDatabase.LoadAssetAtPath<GameObject>(fbx);
            GameObject av = (GameObject)PrefabUtility.InstantiatePrefab(model);
            av.name = want;
            Component d = av.AddComponent(desc);
            try
            {
                Animator an = av.GetComponent<Animator>();
                Transform head = (an != null && an.isHuman) ? an.GetBoneTransform(HumanBodyBones.Head) : null;
                FieldInfo vp = desc.GetField("ViewPosition", BindingFlags.Public | BindingFlags.Instance);
                if (vp != null && head != null) vp.SetValue(d, av.transform.InverseTransformPoint(head.position) + new Vector3(0f, 0.06f, 0.1f));
            }
            catch { }
            // 3.36 SIZE CHECK: a model far too small or too big is scaled to about 1.6 m tall
            float h = Height(av);
            if (h > 0.0001f && (h < 0.5f || h > 5f)) { float k = 1.6f / h; av.transform.localScale = av.transform.localScale * k; sizeNote = "scaled x" + k.ToString("0.##") + " to 1.6 m (was " + h.ToString("0.##") + " m)"; }
            else sizeNote = "height " + h.ToString("0.##") + " m";
            UnityEditor.SceneManagement.EditorSceneManager.SaveScene(UnityEngine.SceneManagement.SceneManager.GetActiveScene(), scene);
            prepared = true;
        }
        else UnityEditor.SceneManagement.EditorSceneManager.OpenScene(scene, UnityEditor.SceneManagement.OpenSceneMode.Single);
        GameObject go = null;
        UnityEngine.Object[] found = UnityEngine.Object.FindObjectsOfType(desc);
        if (found != null) foreach (UnityEngine.Object o in found) { GameObject g2 = ((Component)o).gameObject; if (g2.name == want) { go = g2; break; } }
        if (go == null) { Answer(id, false, "could not set up " + want + " (no avatar of that name in its scene)", "", "", false); return; }
        // 3.36 ID CHECK 4: the SDK builder lists the avatars of the open scene; this scene must hold ONLY the pick
        if (found.Length != 1) { Answer(id, false, "ID CHECK 4: the scene has " + found.Length + " avatars, expected only " + want, go.name, "", false); return; }
        if (sizeNote == "") sizeNote = "height " + Height(go).ToString("0.##") + " m";
        string shot = EnsureThumb(want, go); string fill = FillNameThumb(want, fillName == "" ? want : fillName); if (shot != "") fill = shot + ", " + fill; if (rigNote != "") fill = rigNote + ", " + fill; if (rebuilt != "") fill = rebuilt + ", " + fill;
        if (prepOnly) { Selection.activeGameObject = go; try { EditorApplication.ExecuteMenuItem("VRChat SDK/Show Control Panel"); } catch { } try { if (SceneView.lastActiveSceneView != null) SceneView.lastActiveSceneView.FrameSelected(); } catch { } Answer(id, true, "prepared WAOV_" + want + ", " + sizeNote + ", only avatar in its scene, " + fill, go.name, "", false); return; }
        Selection.activeGameObject = go;
        EditorGUIUtility.PingObject(go);
        try { if (SceneView.lastActiveSceneView != null) SceneView.lastActiveSceneView.FrameSelected(); } catch { }   // 3.36: zoom the view onto the picked avatar
        try { EditorApplication.ExecuteMenuItem("VRChat SDK/Show Control Panel"); } catch { }
        watchName = go.name; watchCmd = id; startId = BlueprintId(go);
        Answer(id, true, (prepared ? "ready, prepared WAOV_" : "ready, scene WAOV_") + want + ", " + sizeNote + ", only avatar in its scene, " + fill, go.name, startId, false);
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

    // 3.37: the SDK builder reads AvatarBuilderSessionState (public) for a NEW avatar's name + thumbnail.
    // Set both, and push them into an already open builder. Never clicks Build & Publish.
    static string FillNameThumb(string code, string display)
    {
        string thumb = Path.GetFullPath("Assets/WAOV/" + code + "/thumbnail.png").Replace("\\", "/");
        if (!File.Exists(thumb)) return "thumbnail MISSING";
        bool nameOk = false, thumbOk = false;
        try
        {
            Type st = FindType("VRC.SDK3A.Editor.AvatarBuilderSessionState");
            if (st != null)
            {
                PropertyInfo pn = st.GetProperty("AvatarName", BindingFlags.Public | BindingFlags.Static);
                PropertyInfo pt = st.GetProperty("AvatarThumbPath", BindingFlags.Public | BindingFlags.Static);
                if (pn != null) { pn.SetValue(null, display, null); nameOk = (pn.GetValue(null, null) as string) == display; }
                if (pt != null) { pt.SetValue(null, thumb, null); thumbOk = (pt.GetValue(null, null) as string) == thumb; }
            }
            Type bt = FindType("VRC.SDK3A.Editor.VRCSdkControlPanelAvatarBuilder");
            object inst = bt == null ? null : bt.GetField("_instance", BindingFlags.NonPublic | BindingFlags.Static)?.GetValue(null);
            if (inst != null)
            {
                object nf = bt.GetField("_nameField", BindingFlags.NonPublic | BindingFlags.Instance)?.GetValue(inst);
                PropertyInfo vp = nf == null ? null : nf.GetType().GetProperty("value");
                if (vp != null) vp.SetValue(nf, display, null);
                MethodInfo ht = bt.GetMethod("HandleThumbnailChanged", BindingFlags.NonPublic | BindingFlags.Instance);
                if (ht != null) ht.Invoke(inst, new object[] { null, thumb });
            }
        }
        catch (Exception e) { return "name/thumbnail fill failed: " + e.Message; }
        return (nameOk ? "name set '" + display + "'" : "name NOT set") + ", " + (thumbOk ? "thumbnail set" : "thumbnail NOT set");
    }

    // 3.39: read the SDK builder's own review list (errors, warnings, infos) so the widget can show and log it
    static void DumpAlerts(string id)
    {
        var sb = new System.Text.StringBuilder(); int nErr = 0;
        try
        {
            Type pt = FindType("VRCSdkControlPanel");
            UnityEngine.Object[] wins = pt == null ? new UnityEngine.Object[0] : Resources.FindObjectsOfTypeAll(pt);
            if (wins.Length == 0) { Answer(id, false, "the VRChat SDK panel is not open", "", "", false); return; }
            foreach (string kind in new[] { "GUIErrors", "GUIWarnings", "GUIInfos" })
            {
                FieldInfo f = pt.GetField(kind, BindingFlags.NonPublic | BindingFlags.Instance);
                System.Collections.IDictionary d = f == null ? null : f.GetValue(wins[0]) as System.Collections.IDictionary;
                if (d == null) continue;
                foreach (System.Collections.IEnumerable list in d.Values)
                    foreach (object issue in list)
                    {
                        Type it = issue.GetType();
                        string text = it.GetField("issueText").GetValue(issue) as string;
                        bool fix = it.GetField("fixThisIssue").GetValue(issue) != null;
                        if (kind == "GUIErrors") nErr++;
                        sb.Append(kind.Substring(3, 1) + "|" + (fix ? "autofix" : "manual") + "|" + Safe(text).Replace("\n", " ").Replace("\r", " ") + ";;");
                    }
            }
        }
        catch (Exception e) { Answer(id, false, "alerts read failed: " + e.Message, "", "", false); return; }
        Answer(id, nErr == 0, "alerts " + nErr + " errors;; " + sb.ToString(), "", "", false);
    }

    // 3.39: press every SDK "Auto Fix" (errors + infos) for the open avatar, like clicking each Auto Fix button. Never Build & Publish.
    static void AutoFix(string id)
    {
        int n = 0;
        try
        {
            Type pt = FindType("VRCSdkControlPanel");
            UnityEngine.Object[] wins = pt == null ? new UnityEngine.Object[0] : Resources.FindObjectsOfTypeAll(pt);
            if (wins.Length == 0) { Answer(id, false, "the VRChat SDK panel is not open", "", "", false); return; }
            var todo = new System.Collections.Generic.List<Action>();
            foreach (string kind in new[] { "GUIErrors", "GUIWarnings", "GUIInfos" })
            {
                FieldInfo f = pt.GetField(kind, BindingFlags.NonPublic | BindingFlags.Instance);
                System.Collections.IDictionary d = f == null ? null : f.GetValue(wins[0]) as System.Collections.IDictionary;
                if (d == null) continue;
                foreach (System.Collections.IEnumerable list in d.Values)
                    foreach (object issue in list) { Action a = issue.GetType().GetField("fixThisIssue").GetValue(issue) as Action; if (a != null) todo.Add(a); }
            }
            foreach (Action a in todo) { try { a(); n++; } catch { } }
            AssetDatabase.SaveAssets();
            UnityEditor.SceneManagement.EditorSceneManager.SaveScene(UnityEngine.SceneManagement.SceneManager.GetActiveScene());
        }
        catch (Exception e) { Answer(id, false, "autofix failed: " + e.Message, "", "", false); return; }
        Answer(id, true, "autofix ran " + n + " fixes", "", "", false);
    }

    // 3.40 LIVE REVIEW: step 0 = bring the SDK panel up, focus it, open every foldout, scroll every list to the top.
    // step N = scroll every list down N screens. Answers "more" or "end" plus the panel's screen rect in pixels
    // (rect=x,y,w,h) so the WIDGET takes the screenshot (Windows capture; Unity's own pixel read gives black).
    // Read only: never clicks a button. Leaves every list back at the top on "end".
    static void Shots(string id, string stepS, string unused)
    {
        int step = 0; int.TryParse(stepS, out step);
        Type pt = FindType("VRCSdkControlPanel");
        UnityEngine.Object[] wins = pt == null ? new UnityEngine.Object[0] : Resources.FindObjectsOfTypeAll(pt);
        if (wins.Length == 0) { try { EditorApplication.ExecuteMenuItem("VRChat SDK/Show Control Panel"); } catch { } wins = pt == null ? new UnityEngine.Object[0] : Resources.FindObjectsOfTypeAll(pt); }
        if (wins.Length == 0) { Answer(id, false, "the VRChat SDK panel is not open", "", "", false); return; }
        EditorWindow w = (EditorWindow)wins[0];
        if (step == 0) { w.Show(); w.Focus(); foreach (var f in w.rootVisualElement.Query<Foldout>().ToList()) f.value = true; }
        bool more = false;
        foreach (var sv in w.rootVisualElement.Query<ScrollView>().ToList())
        {
            float view = sv.contentViewport.layout.height, full = sv.contentContainer.layout.height;
            if (view < 20 || full <= view + 2) continue;
            float y = Mathf.Min(step * view * 0.85f, full - view);
            sv.scrollOffset = new Vector2(0, step >= 12 ? 0 : y);
            if (step < 12 && y < full - view - 1) more = true;
        }
        if (!more) foreach (var sv in w.rootVisualElement.Query<ScrollView>().ToList()) sv.scrollOffset = Vector2.zero;
        w.Repaint();
        float ppp = EditorGUIUtility.pixelsPerPoint; Rect r = w.position;
        Answer(id, true, (more ? "more" : "end") + " rect=" + (int)(r.x * ppp) + "," + (int)(r.y * ppp) + "," + (int)(r.width * ppp) + "," + (int)(r.height * ppp), "", "", false);
    }

    // 3.39: list the rig: humanoid map for torso/arms + every bone name under the avatar, for diagnosing shoulders
    static void Bones(string id, string want)
    {
        GameObject go = GameObject.Find(want);
        if (go == null) { Answer(id, false, "no " + want + " in the open scene", "", "", false); return; }
        var sb = new System.Text.StringBuilder();
        Animator an = go.GetComponent<Animator>();
        sb.Append("isHuman=" + (an != null && an.isHuman) + ";; ");
        if (an != null && an.isHuman)
            foreach (HumanBodyBones hb in new[] { HumanBodyBones.Hips, HumanBodyBones.Spine, HumanBodyBones.Chest, HumanBodyBones.UpperChest, HumanBodyBones.Neck, HumanBodyBones.LeftShoulder, HumanBodyBones.LeftUpperArm, HumanBodyBones.RightShoulder, HumanBodyBones.RightUpperArm })
            { Transform t = an.GetBoneTransform(hb); sb.Append(hb + "=" + (t ? t.name + "(parent " + (t.parent ? t.parent.name : "-") + ")" : "NONE") + ";; "); }
        sb.Append("ALL: ");
        foreach (Transform t in go.GetComponentsInChildren<Transform>(true)) sb.Append(t.name + ">" + (t.parent ? t.parent.name : "") + ", ");
        Answer(id, true, sb.ToString(), go.name, "", false);
    }

    // 3.39: WAOV rigs name their bones exactly like Unity's HumanBodyBones (LeftShoulder, UpperChest ...).
    // Unity's auto guess can skip bones (Bee Guy: shoulders) or fail (Lydia: not humanoid). Map every bone by its exact name.
    static string MapRigByName(ModelImporter mi, string fbx)
    {
        try
        {
            GameObject model = AssetDatabase.LoadAssetAtPath<GameObject>(fbx);
            var byName = new System.Collections.Generic.Dictionary<string, Transform>();
            foreach (Transform t in model.GetComponentsInChildren<Transform>(true)) if (!byName.ContainsKey(t.name)) byName[t.name] = t;
            var human = new System.Collections.Generic.List<HumanBone>();
            foreach (HumanBodyBones hb in Enum.GetValues(typeof(HumanBodyBones)))
            {
                if (hb == HumanBodyBones.LastBone) continue;
                string key = hb.ToString();
                if (!byName.ContainsKey(key)) continue;
                HumanBone b = new HumanBone(); b.boneName = key; b.humanName = HumanTrait.BoneName[(int)hb]; b.limit.useDefaultValues = true; human.Add(b);
            }
            if (!human.Any(b => b.boneName == "Hips")) return "rig: no Hips bone by name, kept Unity's guess";
            var skel = new System.Collections.Generic.List<SkeletonBone>();
            foreach (Transform t in model.GetComponentsInChildren<Transform>(true))
            { SkeletonBone sb = new SkeletonBone(); sb.name = t.name; sb.position = t.localPosition; sb.rotation = t.localRotation; sb.scale = t.localScale; skel.Add(sb); }
            HumanDescription hd = mi.humanDescription; hd.human = human.ToArray(); hd.skeleton = skel.ToArray();
            mi.humanDescription = hd; mi.avatarSetup = ModelImporterAvatarSetup.CreateFromThisModel; mi.SaveAndReimport();
            bool shoulders = human.Any(b => b.boneName == "LeftShoulder") && human.Any(b => b.boneName == "RightShoulder");
            return "rig mapped by name (" + human.Count + " bones" + (shoulders ? ", shoulders" : ", NO shoulders") + ")";
        }
        catch (Exception e) { return "rig map failed: " + e.Message; }
    }

    // 3.44 PER-AVATAR THUMBNAIL (fallback for old zips): thumbnail.png missing or the global black square ->
    // photograph THIS avatar in its scene (temp camera, slight 3/4 turn, 1200x900, dark purple background).
    // New zips already carry a Blender render from pack-zip; this keeps the SDK fill moment right for every zip.
    static string EnsureThumb(string code, GameObject go)
    {
        try
        {
            string p = Path.GetFullPath("Assets/WAOV/" + code + "/thumbnail.png");
            if (File.Exists(p))
            {
                var t0 = new Texture2D(2, 2); t0.LoadImage(File.ReadAllBytes(p)); bool black = true;
                for (int y = 0; y < t0.height && black; y += Mathf.Max(1, t0.height / 24)) for (int x = 0; x < t0.width; x += Mathf.Max(1, t0.width / 24)) { Color c = t0.GetPixel(x, y); if (c.r + c.g + c.b > 0.06f) { black = false; break; } }
                UnityEngine.Object.DestroyImmediate(t0);
                if (!black) return "";
            }
            Renderer[] rs = go.GetComponentsInChildren<Renderer>(true); if (rs.Length == 0) return "thumbnail: no renderer";
            Bounds b = rs[0].bounds; foreach (Renderer r in rs) b.Encapsulate(r.bounds);
            var cg = new GameObject("WAOV_ThumbCam"); var cam = cg.AddComponent<Camera>();
            cam.clearFlags = CameraClearFlags.SolidColor; cam.backgroundColor = new Color(0.20f, 0.12f, 0.30f); cam.orthographic = true;
            cam.orthographicSize = Mathf.Max(b.size.y * 0.53f, b.size.x * 0.53f * 0.75f); cam.nearClipPlane = 0.01f; cam.farClipPlane = 100f;
            cam.transform.position = b.center + Quaternion.Euler(0, 20f, 0) * Vector3.forward * 6f; cam.transform.LookAt(b.center); var lg = new GameObject("WAOV_ThumbLight"); var li = lg.AddComponent<Light>(); li.type = LightType.Directional; li.intensity = 1.3f; lg.transform.rotation = cam.transform.rotation * Quaternion.Euler(-15f, 0, 0);
            var rt = new RenderTexture(1200, 900, 24); cam.targetTexture = rt; cam.Render();
            var prev = RenderTexture.active; RenderTexture.active = rt;
            var tex = new Texture2D(1200, 900, TextureFormat.RGB24, false); tex.ReadPixels(new Rect(0, 0, 1200, 900), 0, 0); tex.Apply();
            RenderTexture.active = prev; File.WriteAllBytes(p, tex.EncodeToPNG());
            cam.targetTexture = null; UnityEngine.Object.DestroyImmediate(tex); UnityEngine.Object.DestroyImmediate(rt); UnityEngine.Object.DestroyImmediate(cg); UnityEngine.Object.DestroyImmediate(lg);
            AssetDatabase.ImportAsset("Assets/WAOV/" + code + "/thumbnail.png");
            return "thumbnail rendered in Unity";
        }
        catch (Exception e) { return "thumbnail render failed: " + e.Message; }
    }

    static float Height(GameObject go)
    {
        Renderer[] rs = go.GetComponentsInChildren<Renderer>();
        if (rs.Length == 0) return 0f;
        Bounds b = rs[0].bounds; foreach (Renderer r in rs) b.Encapsulate(r.bounds);
        return b.size.y;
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
