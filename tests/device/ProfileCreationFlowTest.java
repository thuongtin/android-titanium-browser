package org.chromium.chrome.browser.profiles;

import static org.junit.Assert.*;

import android.app.*;
import android.content.*;
import android.graphics.*;
import android.view.*;
import android.widget.*;

import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.*;
import org.robolectric.annotation.*;

import org.chromium.base.Callback;
import org.chromium.base.ContextUtils;
import org.chromium.chrome.R;

import java.io.*;
import java.lang.reflect.Proxy;
import java.util.*;

@RunWith(RobolectricTestRunner.class)
@Config(
        sdk = 36,
        application = Application.class,
        qualifiers = "vi-w376dp-h820dp-port-notnight-mdpi")
@GraphicsMode(GraphicsMode.Mode.NATIVE)
/**
 * Run with Robolectric SDK 36, ChromePublic resources and the matching Chromium jars. Use
 * -Dspec=vi,376,820,1,notnight and -Dout=/path to capture the interaction. Only the native boundary
 * and failed preference commit are simulated.
 */
public class ProfileCreationFlowTest implements BrowserProfileManagerSheet.Delegate {
    Activity a;
    Dialog dialog;
    List<BrowserProfileInfo> list = new ArrayList<>();
    int calls, changes;
    boolean applied, fail;
    Runnable finish;
    int w, h;
    String tag;

    public void onSwitchToProfile(String d) {
        fail("unrequested switch");
    }

    public void onProfilesChanged() {
        changes++;
    }

    ViewGroup root() {
        return dialog.findViewById(android.R.id.content);
    }

    View find(View v, String text) {
        if (v.getContentDescription() != null
                && v.getContentDescription().toString().startsWith(text)) return v;
        if (v instanceof ViewGroup g)
            for (int i = 0; i < g.getChildCount(); i++) {
                View x = find(g.getChildAt(i), text);
                if (x != null) return x;
            }
        return null;
    }

    Button button(View v, int label) {
        if (v instanceof Button b && b.getText().toString().equals(a.getString(label))) return b;
        if (v instanceof ViewGroup g)
            for (int i = 0; i < g.getChildCount(); i++) {
                Button x = button(g.getChildAt(i), label);
                if (x != null) return x;
            }
        return null;
    }

    void snap(String name) throws Exception {
        View v = root().getChildAt(0);
        int width = dialog.getWindow().getAttributes().width;
        if (width <= 0) width = w;
        for (int i = 0; i < 2; i++) {
            v.measure(
                    View.MeasureSpec.makeMeasureSpec(width, 1073741824),
                    View.MeasureSpec.makeMeasureSpec(
                            h,
                            dialog.getWindow().getAttributes().height == -2
                                    ? Integer.MIN_VALUE
                                    : 1073741824));
            v.layout(0, 0, width, v.getMeasuredHeight());
            if (i == 0)
                Shadows.shadowOf(android.os.Looper.getMainLooper())
                        .idleFor(java.time.Duration.ofMillis(400));
        }
        v.jumpDrawablesToCurrentState();
        if (System.getProperty("out") == null) return;
        Bitmap b = Bitmap.createBitmap(width, v.getHeight(), Bitmap.Config.ARGB_8888);
        v.draw(new Canvas(b));
        try (var stream =
                new FileOutputStream(
                        System.getProperty("out", "shots") + "/" + tag + "-" + name + ".png")) {
            b.compress(Bitmap.CompressFormat.PNG, 100, stream);
        }
    }

    void install() {
        Context context = a.getApplicationContext();
        ContextUtils.initApplicationContextForTests(
                new ContextWrapper(context) {
                    @Override
                    public SharedPreferences getSharedPreferences(String name, int mode) {
                        var prefs = super.getSharedPreferences(name, mode);
                        if (!fail || !name.equals("titanium_browser_profiles")) return prefs;
                        return (SharedPreferences)
                                Proxy.newProxyInstance(
                                        getClassLoader(),
                                        new Class[] {SharedPreferences.class},
                                        (o, m, args) -> {
                                            if (!m.getName().equals("edit"))
                                                return m.invoke(prefs, args);
                                            var editor = prefs.edit();
                                            return Proxy.newProxyInstance(
                                                    getClassLoader(),
                                                    new Class[] {SharedPreferences.Editor.class},
                                                    (eo, em, ea) -> {
                                                        Object r = em.invoke(editor, ea);
                                                        if (em.getName().equals("commit"))
                                                            return false;
                                                        return r == editor ? eo : r;
                                                    });
                                        });
                    }
                });
        ProfileManager.onProfileAdded(null);
        ProfileManagerJni.setInstanceForTesting(
                new ProfileManagerJni() {
                    @Override
                    public BrowserProfileInfo[] getBrowserProfiles() {
                        return list.toArray(new BrowserProfileInfo[0]);
                    }

                    @Override
                    public void applyBrowserProfileFingerprint(
                            String d,
                            boolean enabled,
                            String seed,
                            String tz,
                            String lang,
                            String ua,
                            String version,
                            String model,
                            int cores,
                            float mem,
                            int width,
                            int height,
                            String vendor,
                            String gpu) {
                        applied = enabled;
                    }

                    @Override
                    public void createBrowserProfile(
                            String name,
                            int color,
                            boolean now,
                            ProfileManager.NewProfileSettings setup,
                            Callback cb) {
                        String dir = "New" + (++calls);
                        if (!ProfileManager.prepareNewProfile(setup, dir)) {
                            cb.onResult("");
                            return;
                        }
                        assertTrue(applied);
                        assertTrue(BrowserProfileFingerprintStore.get(dir).enabled);
                        list.add(new BrowserProfileInfo(dir, name, color, false, false));
                        finish = () -> cb.onResult(dir);
                    }
                });
    }

    @Test
    public void flow() throws Exception {
        String[] spec = System.getProperty("spec", "vi,376,820,1,notnight").split(",");
        w = Integer.parseInt(spec[1]);
        h = Integer.parseInt(spec[2]);
        tag = spec[0] + "-" + w + "-" + spec[4];
        RuntimeEnvironment.setQualifiers(
                spec[0]
                        + "-w"
                        + w
                        + "dp-h"
                        + h
                        + "dp-"
                        + (w > h ? "land" : "port")
                        + "-"
                        + spec[4]
                        + "-mdpi");
        RuntimeEnvironment.setFontScale(Float.parseFloat(spec[3]));
        a = Robolectric.buildActivity(Activity.class).setup().get();
        a.setTheme(R.style.Theme_Chromium_TabbedMode);
        install();
        boolean vi = spec[0].equals("vi");
        list.add(new BrowserProfileInfo("A", vi ? "Cá nhân" : "Personal", 0, true, true));
        list.add(new BrowserProfileInfo("B", vi ? "Công việc" : "Work", 1, false, false));
        list.add(new BrowserProfileInfo("C", vi ? "Mua sắm" : "Shopping", 2, false, false));
        BrowserProfileManagerSheet sheet = new BrowserProfileManagerSheet(a, this);
        var f = sheet.getClass().getDeclaredField("mDialog");
        f.setAccessible(true);
        dialog = (Dialog) f.get(sheet);
        sheet.show();
        snap("quick");
        find(root(), a.getString(R.string.browser_profile_new_button)).performClick();
        EditText input = root().findViewById(R.id.profile_name_input);
        Button create = button(root(), R.string.browser_profile_create_confirm);
        assertFalse(create.isEnabled());
        assertTrue(root().findViewWithTag("").isActivated());
        snap("create");
        input.setText("Studio");
        String id = BrowserProfileFingerprintConfig.PRESET_VN_S23;
        for (var preset : BrowserProfileFingerprintConfig.getPresets()) {
            View option = root().findViewWithTag(preset.id);
            assertNotNull(option);
            option.performClick();
            assertTrue(option.isActivated());
        }
        root().findViewWithTag(id).performClick();
        assertFalse(root().findViewWithTag("").isActivated());
        View parent = root().findViewWithTag(id);
        while (!(parent instanceof ScrollView)) parent = (View) parent.getParent();
        ScrollView scroll = (ScrollView) parent;
        scroll.scrollTo(0, 0);
        snap("named");
        if (w < 600) scroll.fullScroll(View.FOCUS_DOWN);
        snap("selected");
        Button details = button(root(), R.string.emulation_preview);
        Button advanced = button(root(), R.string.emulation_advanced);
        details.performClick();
        assertTrue(details.isActivated());
        details.performClick();
        advanced.performClick();
        assertTrue(advanced.isActivated());
        button(root(), R.string.emulation_vary).performClick();
        advanced.performClick();
        assertFalse(advanced.isActivated());
        if (w == 376) {
            scroll.scrollTo(0, 0);
            input.requestFocus();
            h = 350;
            snap("ime");
            assertTrue(create.getGlobalVisibleRect(new Rect()));
            assertTrue(input.getGlobalVisibleRect(new Rect()));
            RuntimeEnvironment.setQualifiers(spec[0] + "-w820dp-h376dp-land-" + spec[4] + "-mdpi");
            h = 376;
            w = 820;
            snap("rotate");
            assertEquals("Studio", input.getText().toString());
            assertTrue(root().findViewWithTag(id).isActivated());
            RuntimeEnvironment.setQualifiers(spec[0] + "-w376dp-h820dp-port-" + spec[4] + "-mdpi");
            h = 820;
            w = 376;
        }
        var prefs = a.getSharedPreferences("titanium_browser_profiles", 0);
        prefs.edit().putString("profile_fp_New1", "keep").commit();
        create.performClick();
        assertEquals("keep", prefs.getString("profile_fp_New1", null));
        assertEquals(3, list.size());
        assertTrue(create.isEnabled());
        fail = true;
        create.performClick();
        fail = false;
        assertEquals(3, list.size());
        assertTrue(create.isEnabled());
        assertFalse(prefs.contains("profile_fp_New2"));
        create.performClick();
        create.performClick();
        assertEquals(3, calls);
        assertEquals(4, list.size());
        assertFalse(create.isEnabled());
        finish.run();
        assertEquals(1, changes);
        assertEquals(id, BrowserProfileFingerprintStore.get("New3").presetId);
        sheet.showManager();
        snap("list");
        View studio = find(root(), "Studio · Galaxy S23");
        assertNotNull(studio);
        find(root(), a.getString(R.string.browser_profile_more_options, "Studio")).performClick();
        snap("menu");
        find(root(), a.getString(R.string.emulation_title)).performClick();
        assertTrue(root().findViewWithTag(id).isActivated());
        snap("edit");
        ((CompoundButton) root().findViewById(R.id.fp_enable_switch)).setChecked(false);
        button(root(), R.string.save).performClick();
        assertFalse(applied);
        assertFalse(BrowserProfileFingerprintStore.get("New3").enabled);
        assertTrue(prefs.contains("profile_fp_New3"));
        find(root(), a.getString(R.string.emulation_title)).performClick();
        root().findViewById(R.id.fp_clear).performClick();
        snap("clear");
        root().findViewById(R.id.fp_accept).performClick();
        assertFalse(prefs.contains("profile_fp_New3"));
        assertEquals("keep", prefs.getString("profile_fp_New1", null));
        assertEquals(3, changes);
        sheet.dismiss();
    }
}
