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
    float nativeRatio;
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

    TextView text(View v, String text) {
        if (v.getVisibility() != View.VISIBLE) return null;
        if (v instanceof TextView t && t.getText().toString().equals(text)) return t;
        if (v instanceof ViewGroup g)
            for (int i = 0; i < g.getChildCount(); i++) {
                TextView x = text(g.getChildAt(i), text);
                if (x != null) return x;
            }
        return null;
    }

    EditText searchBox(View v) {
        if (v instanceof EditText e && e.getId() != R.id.profile_name_input) return e;
        if (v instanceof ViewGroup g)
            for (int i = 0; i < g.getChildCount(); i++) {
                EditText x = searchBox(g.getChildAt(i));
                if (x != null) return x;
            }
        return null;
    }

    ListView listView(View v) {
        if (v instanceof ListView l) return l;
        if (v instanceof ViewGroup g)
            for (int i = 0; i < g.getChildCount(); i++) {
                ListView x = listView(g.getChildAt(i));
                if (x != null) return x;
            }
        return null;
    }

    void choose(int field, String value) {
        find(root(), a.getString(field) + ", ").performClick();
        Dialog choices = org.robolectric.shadows.ShadowDialog.getLatestDialog();
        assertNotSame(dialog, choices);
        ListView values = listView(choices.getWindow().getDecorView());
        for (int i = 0; i < values.getAdapter().getCount(); i++) {
            if (values.getAdapter().getItem(i).toString().equals(value)) {
                values.performItemClick(null, i, values.getAdapter().getItemId(i));
                Shadows.shadowOf(android.os.Looper.getMainLooper()).idle();
                assertFalse(choices.isShowing());
                return;
            }
        }
        fail(value);
    }

    /** Opens the emulation editor of a profile from the profile list. */
    Button editor(BrowserProfileManagerSheet sheet, String name) {
        sheet.showManager();
        find(root(), a.getString(R.string.browser_profile_more_options, name)).performClick();
        find(root(), a.getString(R.string.emulation_title)).performClick();
        return button(root(), R.string.save);
    }

    void scrollTo(ScrollView scroll, View view) {
        Rect r = new Rect(0, 0, 1, 1);
        scroll.offsetDescendantRectToMyCoords(view, r);
        scroll.scrollTo(0, Math.max(0, r.top - 60));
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
                            float ratio,
                            String vendor,
                            String gpu) {
                        applied = enabled;
                        nativeRatio = ratio;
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
                        assertTrue(nativeRatio > 0);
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
        String id = BrowserProfileDeviceCatalog.popular().get(0).id;
        for (var device : BrowserProfileDeviceCatalog.popular()) {
            View option = root().findViewWithTag(device.id);
            assertNotNull(option);
            option.performClick();
            assertTrue(option.isActivated());
        }
        // One tap makes a setup that no other profile has.
        button(root(), R.string.emulation_random).performClick();
        assertTrue(create.isEnabled());
        assertNotNull(text(root(), a.getString(R.string.emulation_unique)));
        snap("random");
        root().findViewWithTag("").performClick();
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
        var phone = BrowserProfileDeviceCatalog.find(id);
        // A value from another phone is refused at its own field.
        int wrong =
                BrowserProfileDeviceCatalog.coreCounts().stream()
                        .filter(count -> count != phone.cores)
                        .findFirst()
                        .get();
        choose(
                R.string.emulation_cores,
                a.getString(R.string.emulation_unfit, String.valueOf(wrong)));
        assertNotNull(text(root(), a.getString(R.string.emulation_fix)));
        TextView problem =
                text(
                        root(),
                        a.getString(R.string.emulation_bad_cores, phone.name, phone.cores));
        assertNotNull(problem);
        assertFalse(create.isEnabled());
        snap("measure");
        scrollTo(scroll, find(root(), a.getString(R.string.browser_profile_fp_row_language) + ", "));
        snap("locale");
        scrollTo(scroll, find(root(), a.getString(R.string.emulation_screen) + ", "));
        snap("advanced");
        choose(R.string.emulation_cores, String.valueOf(phone.cores));
        assertNull(text(root(), a.getString(R.string.emulation_fix)));
        assertTrue(create.isEnabled());
        advanced.performClick();
        assertFalse(advanced.isActivated());
        // Search every phone, not only the popular ones.
        int total = BrowserProfileDeviceCatalog.all().size();
        Button all = (Button) text(root(), a.getString(R.string.emulation_all_phones, total));
        all.performClick();
        EditText search = searchBox(root());
        search.setText("xperia");
        View found =
                root().findViewWithTag(BrowserProfileDeviceCatalog.search("xperia", "").get(0).id);
        assertNotNull(found);
        snap("measure");
        scrollTo(scroll, all);
        snap("search");
        found.performClick();
        assertFalse(root().findViewWithTag(id).isActivated());
        assertTrue(create.isEnabled());
        all.performClick();
        root().findViewWithTag(id).performClick();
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
        assertEquals(id, BrowserProfileFingerprintStore.get("New3").getPreset().deviceId);
        sheet.showManager();
        snap("list");
        View studio = find(root(), "Studio · " + phone.name);
        assertNotNull(studio);
        find(root(), a.getString(R.string.browser_profile_more_options, "Studio")).performClick();
        snap("menu");
        find(root(), a.getString(R.string.emulation_title)).performClick();
        assertTrue(root().findViewWithTag(id).isActivated());
        snap("edit");
        root().findViewWithTag("sweet_1").performClick();
        button(root(), R.string.save).performClick();
        var made = BrowserProfileFingerprintStore.get("New3");
        assertEquals("sweet_1", made.getPreset().deviceId);
        Button save = editor(sheet, "Studio");
        // Turning off and on restores the saved locale, and a new setup must keep that one.
        String locale = a.getString(R.string.browser_profile_fp_row_language) + ", ";
        String language = find(root(), locale).getContentDescription().toString();
        choose(
                R.string.browser_profile_fp_row_language,
                BrowserProfileDeviceFields.languageName(a, "ja-JP"));
        assertNull(find(root(), language));
        CompoundButton toggle = root().findViewById(R.id.fp_enable_switch);
        toggle.setChecked(false);
        toggle.setChecked(true);
        button(root(), R.string.emulation_random).performClick();
        assertNotNull(find(root(), language));
        ((CompoundButton) root().findViewById(R.id.fp_enable_switch)).setChecked(false);
        save.performClick();
        save = editor(sheet, "Studio");
        ((CompoundButton) root().findViewById(R.id.fp_enable_switch)).setChecked(true);
        assertTrue(save.isEnabled());
        // Another window takes the same values, with another seed, while this draft is open.
        String twin = made.withRegeneratedSeed().toJson();
        prefs.edit().putString("profile_fp_B", twin).commit();
        save.performClick();
        assertFalse(BrowserProfileFingerprintStore.get("New3").enabled);
        assertFalse(save.isEnabled());
        String owner = list.get(1).displayName;
        assertNotNull(text(root(), a.getString(R.string.emulation_duplicate, owner)));
        snap("duplicate");
        button(root(), R.string.emulation_another).performClick();
        assertTrue(save.isEnabled());
        save.performClick();
        assertTrue(BrowserProfileFingerprintStore.get("New3").enabled);
        // Duplicates that already exist are reported and never changed.
        prefs.edit().putString("profile_fp_New3", made.toJson()).commit();
        sheet.showManager();
        snap("same");
        // Both rows name the other profile.
        String warning = a.getString(R.string.emulation_same_as, "Studio");
        assertTrue(find(root(), owner).getContentDescription().toString().contains(warning));
        warning = a.getString(R.string.emulation_same_as, owner);
        assertTrue(find(root(), "Studio").getContentDescription().toString().contains(warning));
        save = editor(sheet, "Studio");
        assertFalse(save.isEnabled());
        assertNotNull(text(root(), a.getString(R.string.emulation_duplicate, owner)));
        assertEquals(twin, prefs.getString("profile_fp_B", null));
        assertEquals(made.toJson(), prefs.getString("profile_fp_New3", null));
        // An unreadable record blocks other profiles until its owner clears it.
        prefs.edit().putString("profile_fp_B", "{broken").commit();
        editor(sheet, "Studio");
        assertNotNull(text(root(), a.getString(R.string.emulation_unverified, owner)));
        save = editor(sheet, owner);
        assertFalse(save.isEnabled());
        assertFalse(root().findViewById(R.id.fp_preset_group).isShown());
        snap("unreadable");
        root().findViewById(R.id.fp_clear).performClick();
        root().findViewById(R.id.fp_accept).performClick();
        assertFalse(prefs.contains("profile_fp_B"));
        editor(sheet, "Studio");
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
        assertEquals(7, changes);
        sheet.dismiss();
    }
}
