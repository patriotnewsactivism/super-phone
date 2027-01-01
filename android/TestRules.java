import com.donmatthews.superphone.Rules;

public class TestRules {
    private static int pass, fail;
    private static void check(String in, boolean expectLaunch, String label) {
        Rules.Result r = Rules.translate(in);
        boolean ok = r.ok == expectLaunch;
        if (ok) pass++; else fail++;
        System.out.printf("%-5s %-28s -> %-6s %s%n",
                ok ? "PASS" : "FAIL", "\"" + in + "\"", r.ok ? "LAUNCH" : "REFUSE",
                r.ok ? r.label + " (" + r.pkg + ")" : r.reason);
    }

    public static void main(String[] args) {
        check("open maps", true, "basic");
        check("open google maps", true, "alias");
        check("open the camera", true, "filler+the");
        check("fire up the map app", true, "map alias");
        check("open youtube", true, "other app");
        check("do not open maps", false, "negation do not");
        check("don't open maps", false, "negation don't");
        check("don open maps", false, "negation don (ASR)");
        check("dont open maps", false, "negation dont");
        check("open maps and chrome", false, "compound");
        check("open maps maps", false, "repeated");
        check("open maps blah", false, "unaccounted word");
        check("set an alarm", false, "task word");
        check("open spot", false, "ambiguous app");
        check("open", false, "only verb");
        check("", false, "empty");
        System.out.println("\n" + pass + " passed, " + fail + " failed");
        System.exit(fail == 0 ? 0 : 1);
    }
}
