package pascaljavabridge;

import java.nio.file.Path;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/**
 * Resolved Maven artifacts as input for {@link BindingGenerator.Options}: the command line
 * ({@code --artifact}, through {@link ArtifactResolver}) and the Maven plugin ({@code <artifacts>},
 * through Maven's own resolver) both describe their result as a list of {@link Jar}s.
 */
public final class MavenJars {

    private MavenJars() { }

    /**
     * One resolved jar, in class path order. {@code requested}: one of the artifacts asked for
     * (not a dependency).
     */
    public record Jar(String groupId, String artifactId, String version, String classifier, Path file,
                      boolean requested) {
        String plainName() {
            return artifactId + "-" + version + (classifier == null || classifier.isEmpty() ? "" : "-" + classifier)
                    + ".jar";
        }
    }

    /**
     * Adds the jars to the options: all of them to the class path and to the lib directory, and the
     * requested ones (or, with wrapDependencies, all of them) to the jars whose classes are wrapped.
     * copy = false leaves {@link BindingGenerator.Options#libJars} empty (no lib directory, no class
     * path function).
     */
    public static void apply(BindingGenerator.Options o, List<Jar> jars, boolean wrapDependencies, boolean copy) {
        for (Jar j : jars) {
            if (!o.classpath.contains(j.file())) o.classpath.add(j.file());
            if (j.requested() || wrapDependencies) o.wrapJars.add(j.file());
        }
        if (copy) o.libJars.putAll(libNames(jars));
    }

    /**
     * File names for the lib directory: {@code artifactId-version[-classifier].jar}, with the groupId
     * in front when two jars would get the same name (case-insensitively, for Windows), and
     * characters other than letters, digits and {@code ._+-} replaced by '_'.
     */
    public static Map<String, Path> libNames(List<Jar> jars) {
        Map<String, Integer> count = new HashMap<>();
        for (Jar j : jars) count.merge(key(safe(j.plainName())), 1, Integer::sum);
        Map<String, Path> r = new LinkedHashMap<>();
        for (Jar j : jars) {
            String n = safe(j.plainName());
            if (count.get(key(n)) > 1) n = safe(j.groupId() + "-" + j.plainName());
            r.put(n, j.file());
        }
        return r;
    }

    private static String key(String n) { return n.toLowerCase(Locale.ROOT); }

    private static String safe(String n) { return n.replaceAll("[^A-Za-z0-9._+-]", "_"); }
}
