package pascaljavabridge.maven;

import java.io.File;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.Set;

import org.apache.maven.plugin.AbstractMojo;
import org.apache.maven.plugin.MojoExecutionException;
import org.apache.maven.plugins.annotations.Component;
import org.apache.maven.plugins.annotations.LifecyclePhase;
import org.apache.maven.plugins.annotations.Mojo;
import org.apache.maven.plugins.annotations.Parameter;
import org.apache.maven.plugins.annotations.ResolutionScope;
import org.apache.maven.project.MavenProject;
import org.eclipse.aether.RepositorySystem;
import org.eclipse.aether.RepositorySystemSession;
import org.eclipse.aether.artifact.Artifact;
import org.eclipse.aether.artifact.DefaultArtifact;
import org.eclipse.aether.collection.CollectRequest;
import org.eclipse.aether.graph.Dependency;
import org.eclipse.aether.graph.DependencyFilter;
import org.eclipse.aether.repository.RemoteRepository;
import org.eclipse.aether.resolution.ArtifactResult;
import org.eclipse.aether.resolution.DependencyRequest;
import org.eclipse.aether.resolution.DependencyResolutionException;

import pascaljavabridge.BindingGenerator;
import pascaljavabridge.MavenJars;

/**
 * Generates an Object Pascal unit with wrappers for Java classes of this project and its
 * dependencies. Runs after compilation, so the project's own classes can be wrapped.
 *
 * <pre>{@code
 * <plugin>
 *   <groupId>io.github.maartenkroon</groupId>
 *   <artifactId>pascal-java-bridge-maven-plugin</artifactId>
 *   <version>...</version>
 *   <executions>
 *     <execution>
 *       <goals><goal>generate</goal></goals>
 *       <configuration>
 *         <unit>MyJava</unit>
 *         <includes><include>com.example.**</include></includes>
 *       </configuration>
 *     </execution>
 *   </executions>
 * </plugin>
 * }</pre>
 */
@Mojo(name = "generate", defaultPhase = LifecyclePhase.PROCESS_CLASSES, threadSafe = true,
        requiresDependencyResolution = ResolutionScope.RUNTIME)
public class GenerateMojo extends AbstractMojo {

    /** Name of the generated Pascal unit (and of the .pas file). */
    @Parameter(property = "pascal.unit", required = true)
    private String unit;

    /**
     * Classes to wrap: class names (java.util.ArrayList, java.util.Map$Entry) or wildcard
     * patterns: {@code com.example.*} (one package), {@code com.example.**} (with subpackages),
     * {@code com.example.*Service} ('*' within one name segment, '**' across packages).
     * Not needed when {@link #artifacts} are given.
     */
    @Parameter
    private List<String> includes;

    /**
     * Maven artifacts to wrap, {@code groupId:artifactId[:extension[:classifier]]:version}. They
     * are resolved with their runtime dependencies from the project's repositories (settings.xml
     * applies), all their public classes are wrapped, and all the jars are copied to
     * {@link #libDirectory}; the unit then has {@code <unit>ClassPath(Dir)} for
     * {@code -Djava.class.path}.
     */
    @Parameter
    private List<String> artifacts;

    /** Also wrap all public classes of the artifacts' dependencies (default: what depth reaches). */
    @Parameter(property = "pascal.wrapDependencies", defaultValue = "false")
    private boolean wrapDependencies;

    /** Where the artifacts' jars go, with {@code <unit>.classpath}. Default: lib in the output directory. */
    @Parameter(property = "pascal.libDirectory")
    private File libDirectory;

    /** Copy the artifacts' jars (false: no lib directory, no class path function). */
    @Parameter(property = "pascal.copyJars", defaultValue = "true")
    private boolean copyJars;

    @Component
    private RepositorySystem repositorySystem;

    @Parameter(defaultValue = "${repositorySystemSession}", readonly = true, required = true)
    private RepositorySystemSession repositorySession;

    @Parameter(defaultValue = "${project.remoteProjectRepositories}", readonly = true, required = true)
    private List<RemoteRepository> remoteRepositories;

    /** Patterns of classes to leave out (same syntax as includes). */
    @Parameter
    private List<String> excludes;

    /** Also wrap the public types referenced by the selected classes, this many levels deep. */
    @Parameter(property = "pascal.depth", defaultValue = "0")
    private int depth;

    /** Directory the unit is written to. */
    @Parameter(property = "pascal.outputDirectory",
            defaultValue = "${project.build.directory}/generated-sources/pascal")
    private File outputDirectory;

    /** Also write the Pascal runtime (JavaBridge.pas, JavaBridgeCom.pas, JavaBridgeAuto.pas, .inc files) to the output directory. */
    @Parameter(property = "pascal.withRuntime", defaultValue = "true")
    private boolean withRuntime;

    /**
     * Write the interface types to the unit {@code unit} and the records and implementation code
     * to one unit per Java package, named {@code <unit>_<package>} (e.g. JJava_java_util).
     */
    @Parameter(property = "pascal.unitPerPackage", defaultValue = "false")
    private boolean unitPerPackage;

    /**
     * Also write {@code <unit>Com.pas} (Delphi only): early-bound COM Automation wrappers with a
     * type library, and the COM server project {@code <unit>ComServer.dpr}.
     */
    @Parameter(property = "pascal.com", defaultValue = "false")
    private boolean com;

    /** Skip this goal. */
    @Parameter(property = "pascal.skip", defaultValue = "false")
    private boolean skip;

    @Parameter(defaultValue = "${project}", readonly = true, required = true)
    private MavenProject project;

    @Override
    public void execute() throws MojoExecutionException {
        if (skip) {
            getLog().info("Skipping Pascal wrapper generation");
            return;
        }
        BindingGenerator.Options o = new BindingGenerator.Options();
        o.unit = unit;
        o.outputDirectory = outputDirectory.toPath();
        if (includes != null) o.includes = new ArrayList<>(includes);
        if (libDirectory != null) o.libDirectory = libDirectory.toPath();
        if (excludes != null) o.excludes = new ArrayList<>(excludes);
        o.depth = depth;
        o.withRuntime = withRuntime;
        o.unitPerPackage = unitPerPackage;
        o.com = com;
        o.info = getLog()::info;
        o.warn = getLog()::warn;
        try {
            // project classes + runtime dependencies (target/classes comes first)
            for (String e : project.getRuntimeClasspathElements()) {
                Path p = Path.of(e);
                if (p.toFile().exists()) o.classpath.add(p);
            }
            if (artifacts != null && !artifacts.isEmpty())
                MavenJars.apply(o, resolveArtifacts(), wrapDependencies, copyJars);
            BindingGenerator.generate(o);
        } catch (MojoExecutionException e) {
            throw e;
        } catch (Exception e) {
            throw new MojoExecutionException("Pascal wrapper generation failed: " + e.getMessage(), e);
        }
    }

    /**
     * The artifacts and their runtime dependencies, in class path order, like {@code <dependency>}
     * entries: as dependencies of a nameless root, so their optional dependencies are left out.
     */
    private List<MavenJars.Jar> resolveArtifacts() throws MojoExecutionException {
        List<Artifact> wanted = new ArrayList<>();
        CollectRequest collect = new CollectRequest();
        for (String c : artifacts) {
            Artifact a;
            try {
                a = new DefaultArtifact(c.strip());
            } catch (IllegalArgumentException e) {
                throw new MojoExecutionException("Bad artifact coordinates '" + c
                        + "', expected groupId:artifactId[:extension[:classifier]]:version");
            }
            wanted.add(a);
            collect.addDependency(new Dependency(a, "runtime"));
        }
        collect.setRepositories(remoteRepositories);
        Set<String> scopes = Set.of("compile", "runtime", "");
        DependencyFilter runtime = (node, parents) ->
                node.getDependency() == null || scopes.contains(node.getDependency().getScope());
        List<ArtifactResult> results;
        try {
            results = repositorySystem.resolveDependencies(repositorySession,
                    new DependencyRequest(collect, runtime)).getArtifactResults();
        } catch (DependencyResolutionException e) {
            throw new MojoExecutionException("Cannot resolve " + String.join(", ", artifacts) + ": "
                    + e.getMessage(), e);
        }
        List<MavenJars.Jar> jars = new ArrayList<>();
        for (ArtifactResult r : results) {
            Artifact a = r.getArtifact();
            if (a == null || a.getFile() == null || !"jar".equals(a.getExtension())) continue;
            boolean requested = wanted.stream().anyMatch(w -> w.getGroupId().equals(a.getGroupId())
                    && w.getArtifactId().equals(a.getArtifactId()) && w.getClassifier().equals(a.getClassifier()));
            jars.add(new MavenJars.Jar(a.getGroupId(), a.getArtifactId(), a.getVersion(), a.getClassifier(),
                    a.getFile().toPath(), requested));
        }
        getLog().info("Resolved " + String.join(", ", artifacts) + ": " + jars.size() + " jars");
        return jars;
    }
}
