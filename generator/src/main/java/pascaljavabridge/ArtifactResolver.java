package pascaljavabridge;

import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.function.Consumer;

import org.apache.maven.repository.internal.MavenRepositorySystemUtils;
import org.eclipse.aether.DefaultRepositorySystemSession;
import org.eclipse.aether.RepositorySystem;
import org.eclipse.aether.artifact.Artifact;
import org.eclipse.aether.artifact.DefaultArtifact;
import org.eclipse.aether.collection.CollectRequest;
import org.eclipse.aether.graph.Dependency;
import org.eclipse.aether.repository.LocalRepository;
import org.eclipse.aether.repository.RemoteRepository;
import org.eclipse.aether.resolution.ArtifactResult;
import org.eclipse.aether.resolution.DependencyRequest;
import org.eclipse.aether.supplier.RepositorySystemSupplier;
import org.eclipse.aether.util.artifact.JavaScopes;
import org.eclipse.aether.util.filter.DependencyFilterUtils;
import org.eclipse.aether.util.repository.SimpleArtifactDescriptorPolicy;

/**
 * Command line {@code --artifact}: resolves Maven artifacts and their runtime dependencies with an
 * embedded Maven Resolver (shaded into the generator jar), from Maven Central plus any
 * {@code --repo}, into the local repository ({@code ~/.m2/repository}, or the system property
 * {@code maven.repo.local}). Like a {@code <dependency>} in a pom: optional dependencies of the
 * artifacts and test/provided scopes are left out, version conflicts are settled nearest-first.
 * {@code settings.xml} (mirrors, proxies, credentials) is not read; the Maven plugin is the
 * alternative for that.
 */
final class ArtifactResolver {

    static final String CENTRAL = "https://repo.maven.apache.org/maven2/";

    private ArtifactResolver() { }

    /** coordinates: {@code groupId:artifactId[:extension[:classifier]]:version}. */
    static List<MavenJars.Jar> resolve(List<String> coordinates, List<String> repositories, Consumer<String> info)
            throws Exception {
        RepositorySystem system = new RepositorySystemSupplier().get();
        try {
            DefaultRepositorySystemSession session = MavenRepositorySystemUtils.newSession();
            // a POM that is missing or can't be read (e.g. its parent is not reachable) would
            // otherwise silently drop all dependencies of that artifact
            session.setArtifactDescriptorPolicy(new SimpleArtifactDescriptorPolicy(false, false));
            // as Maven does: POM profiles activated by JDK version or OS need java.version, os.name...
            session.setSystemProperties(System.getProperties());
            Path local = localRepository();
            session.setLocalRepositoryManager(system.newLocalRepositoryManager(session,
                    new LocalRepository(local.toFile())));
            List<RemoteRepository> repos = new ArrayList<>();
            repos.add(new RemoteRepository.Builder("central", "default", CENTRAL).build());
            for (int i = 0; i < repositories.size(); i++)
                repos.add(new RemoteRepository.Builder("repo" + (i + 1), "default", repositories.get(i)).build());

            List<Artifact> wanted = new ArrayList<>();
            CollectRequest collect = new CollectRequest();
            for (String c : coordinates) {
                Artifact a = new DefaultArtifact(c);
                wanted.add(a);
                // as dependencies of a nameless root, so their optional dependencies are left out
                collect.addDependency(new Dependency(a, JavaScopes.RUNTIME));
            }
            collect.setRepositories(repos);
            info.accept("Resolving " + String.join(", ", coordinates) + " (local repository " + local + ")");
            List<ArtifactResult> results = system.resolveDependencies(session, new DependencyRequest(collect,
                    DependencyFilterUtils.classpathFilter(JavaScopes.RUNTIME))).getArtifactResults();

            List<MavenJars.Jar> jars = new ArrayList<>();
            for (ArtifactResult r : results) {
                Artifact a = r.getArtifact();
                if (a == null || a.getFile() == null || !"jar".equals(a.getExtension())) continue;
                boolean requested = wanted.stream().anyMatch(w -> w.getGroupId().equals(a.getGroupId())
                        && w.getArtifactId().equals(a.getArtifactId()) && w.getClassifier().equals(a.getClassifier()));
                jars.add(new MavenJars.Jar(a.getGroupId(), a.getArtifactId(), a.getVersion(), a.getClassifier(),
                        a.getFile().toPath(), requested));
            }
            info.accept("Resolved " + jars.size() + " jars");
            return jars;
        } finally {
            system.shutdown();
        }
    }

    static Path localRepository() {
        String p = System.getProperty("maven.repo.local");
        if (p != null && !p.isBlank()) return Path.of(p);
        return Path.of(System.getProperty("user.home"), ".m2", "repository");
    }
}
