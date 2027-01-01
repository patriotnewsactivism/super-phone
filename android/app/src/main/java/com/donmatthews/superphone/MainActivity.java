package com.donmatthews.superphone;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.os.Bundle;
import android.speech.RecognizerIntent;
import android.widget.Button;
import android.widget.TextView;

import java.io.File;
import java.io.FileWriter;
import java.io.PrintWriter;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Date;
import java.util.HashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.regex.Pattern;

/**
 * Super-Phone v0.1 — one screen, one voice input, one proposed action.
 *
 * Speech -> transcript -> voxbridge-style guarded allowlist match ->
 * explicit Yes/No dialog showing the resolved app and package -> launch.
 * Nothing runs without a tap on Yes. Default is No.
 */
public class MainActivity extends Activity {

    private static final int SPEAK = 42;

    /** keyword -> (label, package). Mirrors the voxbridge allowlist. */
    private static final Map<String, String[]> APPS = new HashMap<>();
    private static final Map<String, String> ALIASES = new HashMap<>();
    private static final Set<String> FILLER = new LinkedHashSet<>();
    private static final Set<String> NEGATION = new LinkedHashSet<>();
    private static final Set<String> CONJUNCTION = new LinkedHashSet<>();
    private static final Pattern TASK_WORDS = Pattern.compile(
        "\\b(navigate|navigation|directions?|alarm|timer|text|message|call|dial|"
        + "brightness|volume|flashlight|torch|reminder|screenshot|delete|uninstall|"
        + "download|install|buy|pay|post|share|send)\\b");

    static {
        put("maps", "Google Maps", "com.google.android.apps.maps");
        put("chrome", "Chrome", "com.android.chrome");
        put("youtube", "YouTube", "com.google.android.youtube");
        put("gmail", "Gmail", "com.google.android.gm");
        put("camera", "Camera", "com.android.camera2");
        put("settings", "Settings", "com.android.settings");
        put("phone", "Phone", "com.android.dialer");
        put("messages", "Messages", "com.google.android.apps.messaging");
        put("termux", "Termux", "com.termux");

        alias("map", "maps"); alias("google maps", "maps"); alias("googlemaps", "maps");
        alias("browser", "chrome"); alias("internet", "chrome");
        alias("mail", "gmail"); alias("email", "gmail");
        alias("texts", "messages"); alias("messaging", "messages"); alias("sms", "messages");
        alias("dialer", "phone"); alias("terminal", "termux");
        alias("setting", "settings");

        String[] f = {"open", "launch", "start", "go", "to", "the", "my", "please",
            "app", "up", "pull", "show", "me", "fire", "hey", "can", "you", "gimme",
            "give", "run", "bring", "just", "would", "could", "uh", "um", "a", "an",
            "google"};
        Collections.addAll(FILLER, f);
        String[] n = {"don't", "dont", "do", "not", "never", "no", "stop", "cancel",
                "cannot", "can't", "won't", "wouldn't", "shouldn't", "couldn't",
                "doesn't", "isn't", "aren't", "wasn't", "weren't"};
        Collections.addAll(NEGATION, n);
        String[] c = {"and", "then", "also", "before", "after", "while", "plus"};
        Collections.addAll(CONJUNCTION, c);
    }

    private static void put(String k, String label, String pkg) { APPS.put(k, new String[]{label, pkg}); }
    private static void alias(String k, String v) { ALIASES.put(k, v); }

    private TextView transcript;
    private TextView result;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        setContentView(R.layout.activity_main);
        transcript = findViewById(R.id.transcript);
        result = findViewById(R.id.result);
        Button speak = findViewById(R.id.speak);
        speak.setOnClickListener(v -> startSpeech());
        if (savedInstanceState != null) {
            // survived rotation: show state again, but NEVER auto-resume an approval
            transcript.setText(savedInstanceState.getString("t", ""));
            result.setText(savedInstanceState.getString("r", ""));
        }
    }

    @Override
    protected void onSaveInstanceState(Bundle out) {
        out.putString("t", transcript.getText().toString());
        out.putString("r", result.getText().toString());
        super.onSaveInstanceState(out);
    }

    private void startSpeech() {
        result.setText("");
        Intent it = new Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH);
        it.putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                   RecognizerIntent.LANGUAGE_MODEL_FREE_FORM);
        it.putExtra(RecognizerIntent.EXTRA_LANGUAGE, Locale.getDefault());
        it.putExtra(RecognizerIntent.EXTRA_PROMPT, "Say: open maps");
        try {
            startActivityForResult(it, SPEAK);
        } catch (ActivityNotFoundException e) {
            result.setText("No speech service on this phone. Install/update the Google app, or type to me later.");
        }
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        if (requestCode != SPEAK) { super.onActivityResult(requestCode, resultCode, data); return; }
        if (resultCode != RESULT_OK || data == null) {
            result.setText("Didn't hear anything. Tap Speak and try again.");
            return;
        }
        List<String> heard = data.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS);
        if (heard == null || heard.isEmpty()) { result.setText("Nothing recognized."); return; }
        String text = heard.get(0).trim();
        transcript.setText("You said: " + text);
        handle(text);
    }

    /** Delegates to the pure Rules parser (same guarded allowlist); fails closed. */
    private void handle(String raw) {
        Rules.Result r = Rules.translate(raw);
        if (!r.ok) { refuse(raw, r.reason); return; }
        if (!isInstalled(r.pkg)) { refuse(raw, r.label + " is not installed on this phone."); return; }
        confirm(raw, r.label, r.pkg);
    }

    private void refuse(String raw, String why) {
        if (log(raw, "-", "refused", why)) {
            result.setText(why);
        } else {
            result.setText(why + "\n\nAudit log could not be written.");
        }
    }

    private void confirm(final String raw, final String label, final String pkg) {
        String resolved = label + " (" + pkg + ")";
        result.setText("Ready: " + label);
        if (!log(raw, resolved, "proposed", null)) {
            result.setText("Audit log unavailable; approval not shown.");
            return;
        }
        new AlertDialog.Builder(this)
                .setTitle("Open " + label + "?")
                .setMessage("App: " + label + "\nPackage: " + pkg
                        + "\nAction: open the app (launcher intent)\n\nNothing runs until you tap Yes.")
                .setPositiveButton("Yes", (d, w) -> {
                    Intent it = new Intent(Intent.ACTION_MAIN);
                    it.addCategory(Intent.CATEGORY_LAUNCHER);
                    it.setPackage(pkg);
                    it.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                    try {
                        startActivity(it);
                        if (!log(raw, resolved, "launched", null)) {
                            result.setText("Opened " + label + ". Audit log could not be updated.");
                        } else {
                            result.setText("Opened " + label + ".");
                        }
                    } catch (Exception e) {
                        if (!log(raw, resolved, "failed", e.toString())) {
                            result.setText("Could not open " + label + ": " + e.getMessage()
                                    + "\n\nAudit log could not be updated.");
                        } else {
                            result.setText("Could not open " + label + ": " + e.getMessage());
                        }
                    }
                })
                .setNegativeButton("No", (d, w) -> {
                    if (!log(raw, resolved, "declined", null)) {
                        result.setText("Cancelled. Nothing was opened.\n\nAudit log could not be written.");
                    } else {
                        result.setText("Cancelled. Nothing was opened.");
                    }
                })
                .setOnCancelListener(d -> {
                    if (!log(raw, resolved, "declined", "dialog dismissed")) {
                        result.setText("Cancelled. Nothing was opened.\n\nAudit log could not be written.");
                    } else {
                        result.setText("Cancelled. Nothing was opened.");
                    }
                })
                .show();
    }

    private boolean isInstalled(String pkg) {
        try { getPackageManager().getPackageInfo(pkg, 0); return true; }
        catch (PackageManager.NameNotFoundException e) { return false; }
    }

    /** App-private audit log. Records transcript, resolved target and outcome. */
    private boolean log(String raw, String resolved, String decision, String detail) {
        try {
            File dir = getFilesDir();
            try (PrintWriter w = new PrintWriter(new FileWriter(new File(dir, "superphone.log"), true))) {
                w.println(new SimpleDateFormat("yyyy-MM-dd HH:mm:ss", Locale.US).format(new Date())
                        + " | transcript=" + escape(raw)
                        + " | resolved=" + escape(resolved)
                        + " | decision=" + decision
                        + (detail == null ? "" : " | detail=" + escape(detail)));
            }
            return true;
        } catch (Exception e) {
            result.setText("Could not write the audit log: " + e.getMessage());
            return false;
        }
    }

    private static String escape(String value) {
        if (value == null) return "-";
        return value.replace("\r", " ").replace("\n", " ").replace("|", "\\|");
    }
}
