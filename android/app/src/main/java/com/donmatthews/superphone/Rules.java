package com.donmatthews.superphone;

import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.regex.Pattern;

/** Pure, Android-free allowlist parser: same rules as the voxbridge translator.
 *  Fails closed: any token it cannot account for, or any repeat/compound, -> no action.
 *  Result: {ok, label, pkg, reason}. ok=false means "no launch". */
public final class Rules {
    public static final class Result {
        public final boolean ok; public final String label; public final String pkg; public final String reason;
        Result(boolean ok, String label, String pkg, String reason) {
            this.ok = ok; this.label = label; this.pkg = pkg; this.reason = reason;
        }
        @Override public String toString() {
            return ok ? "LAUNCH " + label + " (" + pkg + ")" : "REFUSE: " + reason;
        }
    }

    private static final Map<String, String[]> APPS = new HashMap<>();
    private static final Map<String, String> ALIASES = new HashMap<>();
    private static final Set<String> FILLER = new LinkedHashSet<>();
    private static final Set<String> NEGATION = new LinkedHashSet<>();
    private static final Set<String> CONJUNCTION = new LinkedHashSet<>();
    private static final Pattern TASK_WORDS = Pattern.compile(
        "\\b(navigate|navigation|directions?|alarm|timer|text|message|call|dial|"
        + "brightness|volume|flashlight|torch|reminder|screenshot|delete|uninstall|"
        + "download|install|buy|pay|post|share|send)\\b");

    private static void put(String k, String label, String pkg) { APPS.put(k, new String[]{label, pkg}); }
    private static void alias(String k, String v) { ALIASES.put(k, v); }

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
        String[] n = {"don't", "dont", "don", "do", "not", "never", "no", "stop", "cancel",
                "cannot", "can't", "won't", "wouldn't", "shouldn't", "couldn't",
                "doesn't", "isn't", "aren't", "wasn't", "weren't"};
        Collections.addAll(NEGATION, n);
        String[] c = {"and", "then", "also", "before", "after", "while", "plus"};
        Collections.addAll(CONJUNCTION, c);
    }

    public static Result translate(String raw) {
        if (raw == null) return new Result(false, null, null, "Nothing recognized.");
        String text = raw.toLowerCase(Locale.ROOT)
                .replace("\u2019", "'").replace("\u2018", "'")
                .replace("\u2014", " ").replace("\u2013", " ").replace("\u2026", " ")
                .replaceAll("[.,!?;:\"']", " ").replaceAll("\\s+", " ").trim();
        if (text.isEmpty()) return new Result(false, null, null, "I heard nothing. Tap Speak and try again.");

        List<String> toks = new ArrayList<>(List.of(text.split(" ")));

        // 1. Any negation word -> refuse (never an action)
        for (String w : toks) if (NEGATION.contains(w))
            return new Result(false, null, null, "That sounded like a 'don't'. Say just the app name.");

        // 2. More than one request -> refuse (never a guess)
        for (String w : toks) if (CONJUNCTION.contains(w))
            return new Result(false, null, null, "That sounded like two requests. Say just one app.");

        // 3. Task wording outside the allowlist -> refuse
        if (TASK_WORDS.matcher(text).find())
            return new Result(false, null, null, "That's a task I can't do yet. v0.1 opens apps only.");

        // 4. Strip filler and keep everything else for coverage
        List<String> kept = new ArrayList<>();
        for (String w : toks) if (!FILLER.contains(w)) kept.add(w);
        if (kept.isEmpty()) return new Result(false, null, null, "Say an app name, like 'open maps'.");

        // 5. Repeated words -> refuse (coverage alone doesn't show one intent)
        Set<String> seen = new LinkedHashSet<>(kept);
        if (seen.size() != kept.size())
            return new Result(false, null, null, "That repeats a word. Say just one app, without repeating it.");

        // 6. Bounded grammar: EVERY kept token must resolve to the same app
        String resolved = null;
        for (String w : kept) {
            String key = APPS.containsKey(w) ? w : ALIASES.get(w);
            if (key == null)
                return new Result(false, null, null,
                        "I only understood part of that. I don't understand: " + w);
            if (resolved == null) resolved = key;
            else if (!resolved.equals(key))
                return new Result(false, null, null, "That could be more than one app. Say just one.");
        }

        String[] app = APPS.get(resolved);
        return new Result(true, app[0], app[1], null);
    }

    private Rules() { }
}
